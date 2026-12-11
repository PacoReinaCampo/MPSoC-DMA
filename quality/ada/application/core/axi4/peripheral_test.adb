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

with Ada.Text_IO;
with Peripheral_Design; use Peripheral_Design;

procedure Peripheral_Test is
   use type Word;

   Base : constant Word := 16#180#;
   Device : Model;
   Reply : Bus_Output;
   Pins : Core_Input;
   Peer : Core_Output;
   Cycles : Natural := 0;

   procedure Require (Condition : Boolean; Message : String) is
   begin
      if not Condition then
         raise Program_Error with Message;
      end if;
   end Require;

   --  A finite cycle budget makes deadlocked handshakes fail the test.
   procedure Step (Signals : Bus_Input) is
   begin
      Cycles := Cycles + 1;
      Require (Cycles <= 4096, "cycle budget exceeded");
      Tick (Device, Signals, Pins, Reply, Peer);
   end Step;

   procedure Reset_Bus is
   begin
      Step ((Aresetn => False, others => <>));
   end Reset_Bus;

   --  Drive a complete transaction through this protocol's public tick API.
   procedure Exchange
     (Offset : Word; Writing : Boolean; Data, Strobe : Word; Result : out Word)
   is
      Address : constant Word := Base + Offset;
      Signals : Bus_Input;
   begin

      if Writing then
         --  Supply W before AW to exercise the independent channel buffers.
         Signals := (Wvalid => True, Wdata => Data, Wstrb => Strobe, others => <>);
         Step (Signals);
         Require (Reply.Wready, "AXI write data accepted");
         Signals := (Awvalid => True, Awaddr => Address, others => <>);
         Step (Signals);
         Require (Reply.Awready, "AXI write address accepted");
         Step ((Bready => True, others => <>));
         Require (Reply.Bvalid and Reply.Bresp = 0, "AXI write response");
         Result := 0;
      else
         Step ((Arvalid => True, Araddr => Address, others => <>));
         Require (Reply.Arready, "AXI read address accepted");
         Step ((Rready => True, others => <>));
         Require (Reply.Rvalid and Reply.Rlast and Reply.Rresp = 0, "AXI read response");
         Result := Reply.Rdata;
      end if;
   end Exchange;

   procedure Write_Word (Offset, Data : Word; Strobe : Word := 15) is
      Ignored : Word;
   begin
      Exchange (Offset, True, Data, Strobe, Ignored);
   end Write_Word;

   procedure Verify_Read (Offset, Expected : Word) is
      Data : Word;
   begin
      Exchange (Offset, False, 0, 15, Data);
      Require (Data = Expected, "unexpected value at offset" & Word'Image (Offset) &
        ": expected" & Word'Image (Expected) & ", observed" & Word'Image (Data));
   end Verify_Read;

begin
   Initialize (Device, (Base_Address => Base, others => <>));
   Reset_Bus;

   Write_Word (Reg_Source, 16#101#);
   Write_Word (Reg_Destination, 16#206#);
   Write_Word (Reg_Length, 1);
   Write_Word (Reg_IRQ_Enable, 1);
   Write_Word (Reg_Command, 1);
   Step ((others => <>));
   Require (Peer.Request_Valid and not Peer.Request_Write and Peer.Address = 16#100#,
            "DMA read request");
   Pins.Request_Ready := True;
   Step ((others => <>));
   Pins.Request_Ready := False;
   Pins.Response_Valid := True;
   Pins.Response_Data := 16#AABB_CCDD#;
   Step ((others => <>));
   Require (Peer.Response_Ready, "DMA read response handshake");
   Pins.Response_Valid := False;
   Pins.Request_Ready := True;
   Step ((others => <>));
   Require (Peer.Request_Valid and Peer.Request_Write and Peer.Address = 16#204# and
              Peer.Write_Strobe = 4 and Peer.Write_Data = 16#00CC_0000#,
            "DMA byte alignment");
   Pins.Request_Ready := False;
   Pins.Response_Valid := True;
   Step ((others => <>));
   Pins.Response_Valid := False;
   Verify_Read (Reg_Remaining, 0);
   Verify_Read (Reg_Status, 2);
   Require (Peer.IRQ and not Peer.Busy, "DMA completion interrupt");
   Ada.Text_IO.Put_Line ("DMA AXI4 tests passed");
end Peripheral_Test;
