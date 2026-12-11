-- Copyright (c) 2020-2024 by the author(s)                                      --
--                                                                               --
-- Permission is hereby granted, free of charge, to any person obtaining a copy  --
-- of this software and associated documentation files (the "Software"), to deal --
-- in the Software without restriction, including without limitation the rights  --
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     --
-- copies of the Software, and to permit persons to whom the Software is         --
-- furnished to do so, subject to the following conditions:                      --
--                                                                               --
-- The above copyright notice and this permission notice shall be included in    --
-- all copies or substantial portions of the Software.                           --
--                                                                               --
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    --
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      --
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   --
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        --
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, --
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     --
-- THE SOFTWARE.                                                                 --
--                                                                               --
-- ============================================================================= --
-- Author(s):                                                                    --
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           --
--                                                                               --

with Interfaces; use Interfaces;

package body Peripheral_Design is
   subtype Wide is Unsigned_64;

   --  Translate a byte address to its aligned register or RAM word offset.
   function Decode (Device : Model; Address : Word) return Word is
      Offset : Word;
   begin
      if Address < Device.Config.Base_Address or else
        Wide (Address - Device.Config.Base_Address) >= Device.Window
      then
         raise Decode_Error;
      end if;
      Offset := (Address - Device.Config.Base_Address) and not 3;

      return Offset;
   end Decode;

   --  Compute the lane enables for naturally aligned byte, halfword, or word access.
   function Transfer_Lanes (Address : Word; Size : Natural) return Word is
   begin
      if Size > 2 or else Address mod (2 ** Size) /= 0 then
         raise Access_Error;
      end if;
      return Shift_Left (2 ** (2 ** Size) - 1, Natural (Address and 3));
   end Transfer_Lanes;

   function Byte_Mask (Lanes : Word) return Word is
      Mask : Word := 0;
   begin
      if Lanes > 15 then
         raise Access_Error;
      end if;
      for Lane in 0 .. 3 loop
         if (Lanes and Shift_Left (1, Lane)) /= 0 then
            Mask := Mask or Shift_Left (255, 8 * Lane);
         end if;
      end loop;
      return Mask;
   end Byte_Mask;

   function Merge (Old_Value, Data, Mask : Word) return Word is
     ((Old_Value and not Mask) or (Data and Mask));

   function Bit (Enabled : Boolean; Position : Natural := 0) return Word is
     (Shift_Left (Word (Boolean'Pos (Enabled)), Position));

   procedure Fail (Core : in out Core_State; Address : Word) is
   begin
      Core.Fault := Address;
      Core.Failed := True;
      Core.Phase := Idle;
   end Fail;

   --  An overlapping destination above the source is copied toward lower addresses.
   procedure Start_Copy (Core : in out Core_State) is
      Tail : Word := 0;
   begin
      Core.Done := False;
      Core.Failed := False;
      Core.Fault := 0;
      Core.Remaining := Core.Length;
      if Core.Length = 0 then
         Core.Done := True;
      elsif Wide (Core.Source) + Wide (Core.Length) > 2 ** 32 then
         Fail (Core, Core.Source);
      elsif Wide (Core.Destination) + Wide (Core.Length) > 2 ** 32 then
         Fail (Core, Core.Destination);
      else
         Core.Reverse_Copy := Core.Destination > Core.Source and
           Core.Destination - Core.Source < Core.Length;
         if Core.Reverse_Copy then
            Tail := Core.Length - 1;
         end if;
         Core.Source_Cursor := Core.Source + Tail;
         Core.Dest_Cursor := Core.Destination + Tail;
         Core.Phase := Read_Request;
      end if;
   end Start_Copy;

   function Full_Word (Core : Core_State) return Boolean is
      Lane : constant Word := (if Core.Reverse_Copy then 3 else 0);
   begin
      return Core.Remaining >= 4 and (Core.Source_Cursor and 3) = Lane and
        (Core.Dest_Cursor and 3) = Lane;
   end Full_Word;
   --  Use wider arithmetic to detect overflow before truncating an address.
   function Beat_Address (Burst : Burst_State; Index : Natural) return Wide is
      Step : constant Wide := 2 ** Burst.Size;
      Span : constant Wide := Wide (Burst.Count) * Step;
      First : constant Wide := Wide (Burst.Start);
      Boundary : constant Wide := First / Span * Span;
   begin
      case Burst.Kind is
         when 0 =>
            return First;
         when 2 =>
            return Boundary + (First - Boundary + Wide (Index) * Step) mod Span;
         when others =>
            return First + Wide (Index) * Step;
      end case;
   end Beat_Address;

   --  Reject invalid sizes, burst encodings, and 4 KiB crossings.
   function Start_Burst
     (Address : Word; Length, Size, Kind, Id, Id_Width : Natural;
      Locked : Boolean) return Burst_State
   is
      Result : Burst_State :=
        (Active => True, Start => Address, Count => Natural'Min (Length, 255) + 1,
         Size => Size, Kind => Kind, Id => Id, Response => 2, others => <>);
      Last : Wide;
   begin
      if Length > 255 or else Size > 2 or else Kind > 2 or else Locked
        or else Id >= 2 ** Id_Width
        or else Address mod (2 ** Size) /= 0
        or else (Kind = 0 and Result.Count > 16)
        or else (Kind = 2 and Result.Count not in 2 | 4 | 8 | 16)
      then
         return Result;
      end if;

      for Index in 0 .. Result.Count - 1 loop
         Last := Beat_Address (Result, Index) + (2 ** Size) - 1;
         if Last / 4096 /= Wide (Address) / 4096 then
            return Result;
         end if;
      end loop;
      Result.Valid := True;
      Result.Response := 0;
      return Result;
   end Start_Burst;

   procedure Reset_Core (Device : in out Model) is
   begin
      Device.Core := (others => <>);
   end Reset_Core;

   procedure Initialize (Device : in out Model; Config : Configuration := (others => <>))
   is
      Window : constant Wide := 32;
   begin
      if Config.Base_Address mod 4 /= 0 or Wide (Config.Base_Address) + Window > 2 ** 32 then
         raise Constraint_Error with "invalid peripheral address window";
      end if;

      Device := (Config => Config, Window => Window, others => <>);
      Device.Port := (others => <>);
      Reset_Core (Device);
   end Initialize;

   function Read_Register
     (Device : in out Model; Offset, Lanes : Word; Commit : Boolean) return Word
   is
      pragma Unreferenced (Lanes);
      pragma Unreferenced (Commit);

   begin
      case Offset is
         when Reg_Source      => return Device.Core.Source;
         when Reg_Destination => return Device.Core.Destination;
         when Reg_Length      => return Device.Core.Length;
         when Reg_Command     => return 0;
         when Reg_Status      => return Bit (Device.Core.Phase /= Idle) or
           Bit (Device.Core.Done, 1) or Bit (Device.Core.Failed, 2);
         when Reg_IRQ_Enable  => return Device.Core.IRQ_Enable;
         when Reg_Remaining   => return Device.Core.Remaining;
         when Reg_Fault       => return Device.Core.Fault;
         when others         => raise Decode_Error;
      end case;
   end Read_Register;

   procedure Write_Register (Device : in out Model; Offset, Data, Mask : Word) is

      Value : constant Word := Merge
        (Read_Register (Device, Offset, 15, False), Data, Mask);
   begin
      if Offset in Reg_Source | Reg_Destination | Reg_Length and Device.Core.Phase /= Idle then
         raise Access_Error;
      end if;
      case Offset is
         when Reg_Source =>
            Device.Core.Source := Value;
         when Reg_Destination =>
            Device.Core.Destination := Value;
         when Reg_Length =>
            Device.Core.Length := Value;
         when Reg_Command =>
            if (Value and 1) /= 0 then
               if Device.Core.Phase /= Idle then
                  raise Access_Error;
               end if;
               Start_Copy (Device.Core);
            end if;
         when Reg_Status =>
            Device.Core.Done := Device.Core.Done and (Data and Mask and 2) = 0;
            Device.Core.Failed := Device.Core.Failed and (Data and Mask and 4) = 0;
         when Reg_IRQ_Enable =>
            Device.Core.IRQ_Enable := Value and 3;
         when others =>
            raise Access_Error;
      end case;
   end Write_Register;

   function Access_Read
     (Device : in out Model; Address, Lanes : Word) return Word
   is
      Offset : constant Word := Decode (Device, Address);
   begin
      if Lanes = 0 then
         return 0;
      end if;
      return Read_Register (Device, Offset, Lanes, True) and Byte_Mask (Lanes);
   end Access_Read;

   procedure Access_Write
     (Device : in out Model; Port_State : in out Peripheral_Design.Port_State;
      Address, Data, Lanes : Word)
   is
      pragma Unreferenced (Port_State);
      Offset : constant Word := Decode (Device, Address);
      Mask : constant Word := Byte_Mask (Lanes);
   begin
      if Mask /= 0 then
         Write_Register (Device, Offset, Data, Mask);
      end if;
   end Access_Write;

   procedure Tick_Bus
     (Device : in out Model; Port_State : in out Peripheral_Design.Port_State;
      Signals : Bus_Input; Reply : out Bus_Output)
   is
      Address, Lanes : Word;
      Expected_Last : Boolean;
   begin
      --  Ready is sampled before any buffers are consumed or filled.
      Reply := Port_State.Response;
      if not Reply.Bvalid then
         Reply.Bid := 0;
         Reply.Bresp := 0;
      end if;
      if not Reply.Rvalid then
         Reply.Rid := 0;
         Reply.Rresp := 0;
         Reply.Rdata := 0;
         Reply.Rlast := False;
      end if;
      Reply.Awready := not (Port_State.AW.Active or Reply.Bvalid);
      Reply.Wready := not (Port_State.W_Full or Reply.Bvalid);
      Reply.Arready := not (Port_State.AR.Active or Reply.Rvalid);

      if Reply.Bvalid and Signals.Bready then
         Port_State.Response.Bvalid := False;
      end if;
      if Reply.Rvalid and Signals.Rready then
         Port_State.Response.Rvalid := False;
         if Reply.Rlast then
            Port_State.AR.Active := False;
         end if;
      end if;

      if Reply.Awready and Signals.Awvalid then
         Port_State.AW := Start_Burst
           (Signals.Awaddr, Signals.Awlen, Signals.Awsize, Signals.Awburst,
            Signals.Awid, Device.Config.Id_Width, Signals.Awlock);
      end if;
      if Reply.Wready and Signals.Wvalid then
         Port_State.W_Full := True;
         Port_State.Wdata := Signals.Wdata;
         Port_State.Wstrb := Signals.Wstrb;
         Port_State.Wlast := Signals.Wlast;
      end if;
      if Reply.Arready and Signals.Arvalid then
         Port_State.AR := Start_Burst
           (Signals.Araddr, Signals.Arlen, Signals.Arsize, Signals.Arburst,
            Signals.Arid, Device.Config.Id_Width, Signals.Arlock);
      end if;

      --  A W beat can arrive before AW. Retire it only once its address is known.
      if Port_State.AW.Active and Port_State.W_Full then
         Expected_Last := Port_State.AW.Index + 1 = Port_State.AW.Count;
         if Port_State.Wlast /= Expected_Last then
            Port_State.AW.Response := Natural'Max (2, Port_State.AW.Response);
         elsif Port_State.AW.Valid then
            begin
               Address := Word (Beat_Address (Port_State.AW, Port_State.AW.Index));
               Lanes := Transfer_Lanes (Address, Port_State.AW.Size);
               if (Port_State.Wstrb and not Lanes) /= 0 then
                  raise Access_Error;
               end if;
               Access_Write (Device, Port_State, Address,
                             Port_State.Wdata, Port_State.Wstrb);
            exception
               when Decode_Error =>
                  Port_State.AW.Response := 3;
               when Access_Error =>
                  Port_State.AW.Response := Natural'Max (2, Port_State.AW.Response);
            end;
         end if;
         Port_State.W_Full := False;
         Port_State.AW.Index := Port_State.AW.Index + 1;
         if Expected_Last or Port_State.Wlast then
            Port_State.Response.Bvalid := True;
            Port_State.Response.Bid := Port_State.AW.Id;
            Port_State.Response.Bresp := Port_State.AW.Response;
            Port_State.AW.Active := False;
         end if;
      elsif Port_State.AR.Active and not Port_State.Response.Rvalid then
         Port_State.Response.Rdata := 0;
         Port_State.Response.Rresp := Port_State.AR.Response;
         if Port_State.AR.Valid then
            begin
               Address := Word (Beat_Address (Port_State.AR, Port_State.AR.Index));
               Lanes := Transfer_Lanes (Address, Port_State.AR.Size);
               Port_State.Response.Rdata := Access_Read (Device, Address, Lanes);
            exception
               when Decode_Error =>
                  Port_State.Response.Rresp := 3;
               when Access_Error =>
                  Port_State.Response.Rresp := 2;
            end;
         end if;
         Port_State.AR.Index := Port_State.AR.Index + 1;
         Port_State.Response.Rlast := Port_State.AR.Index = Port_State.AR.Count;
         Port_State.Response.Rvalid := True;
         Port_State.Response.Rid := Port_State.AR.Id;
      end if;
   end Tick_Bus;

   procedure Advance_Core (Device : in out Model; Inputs : Core_Input; Outputs : Core_Output) is
      Amount, Increment : Word;

   begin
      --  Test pre-edge handshake outputs. A new START cannot respond on this edge.
      if Outputs.Request_Valid and Inputs.Request_Ready then
         Device.Core.Phase := (if Outputs.Request_Write then Write_Response else Read_Response);
      elsif Outputs.Response_Ready and Inputs.Response_Valid then
         if Device.Core.Phase = Read_Response then
            if Inputs.Response_Error then
               Fail (Device.Core, Device.Core.Source_Cursor);
            else
               Device.Core.Write_Data := (if Full_Word (Device.Core) then Inputs.Response_Data
                 else Shift_Left
                   (Shift_Right (Inputs.Response_Data,
                      8 * Natural (Device.Core.Source_Cursor and 3)) and 255,
                    8 * Natural (Device.Core.Dest_Cursor and 3)));
               Device.Core.Phase := Write_Request;
            end if;
         elsif Inputs.Response_Error then
            Fail (Device.Core, Device.Core.Dest_Cursor);
         else
            Amount := (if Full_Word (Device.Core) then 4 else 1);
            Device.Core.Remaining := Device.Core.Remaining - Amount;
            if Device.Core.Remaining = 0 then
               Device.Core.Done := True;
               Device.Core.Phase := Idle;
            else
               Increment := (if Device.Core.Reverse_Copy then -Amount else Amount);
               Device.Core.Source_Cursor := Device.Core.Source_Cursor + Increment;
               Device.Core.Dest_Cursor := Device.Core.Dest_Cursor + Increment;
               Device.Core.Phase := Read_Request;
            end if;
         end if;
      end if;
   end Advance_Core;
   procedure Tick
     (Device  : in out Model;
      Signals : Bus_Input;
      Inputs  : Core_Input;
      Reply   : out Bus_Output;
      Outputs : out Core_Output)
   is
      Port_Copy : Port_State := Device.Port;
   begin
      Outputs := (others => <>);
      if not Signals.Aresetn then
         Device.Port := (others => <>);
         Reset_Core (Device);
         Reply := (others => <>);

         return;
      end if;

      Outputs.IRQ := (Device.Core.IRQ_Enable and
        (Bit (Device.Core.Done) or Bit (Device.Core.Failed, 1))) /= 0;
      Outputs.Busy := Device.Core.Phase /= Idle;
      Outputs.Request_Valid := Device.Core.Phase in Read_Request | Write_Request;
      Outputs.Response_Ready := Device.Core.Phase in Read_Response | Write_Response;
      Outputs.Request_Write := Device.Core.Phase = Write_Request;
      if Outputs.Request_Write then
         Outputs.Address := Device.Core.Dest_Cursor and not 3;
         Outputs.Write_Data := Device.Core.Write_Data;
         Outputs.Write_Strobe := (if Full_Word (Device.Core) then 15
           else Shift_Left (1, Natural (Device.Core.Dest_Cursor and 3)));
      elsif Outputs.Request_Valid then
         Outputs.Address := Device.Core.Source_Cursor and not 3;
      end if;
      Tick_Bus (Device, Port_Copy, Signals, Reply);
      Device.Port := Port_Copy;
      Advance_Core (Device, Inputs, Outputs);
   end Tick;

end Peripheral_Design;
