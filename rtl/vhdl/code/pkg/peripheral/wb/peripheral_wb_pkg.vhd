--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              MPSoC-RISCV CPU                                               --
--              RISC-V Package                                                --
--              AMBA4 AHB-Lite Bus Interface                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;

-- Share Wishbone interface widths and transfer encodings.
package peripheral_wb_pkg is

  -- Wishbone interface widths in bits.
  constant WB_ADDR_WIDTH : integer := 32;
  constant WB_DATA_WIDTH : integer := 32;
  constant WB_SEL_WIDTH  : integer := WB_DATA_WIDTH / 8;

  -- Cycle classification used by the Wishbone helpers.
  constant CLASSIC_CYCLE : std_logic := '0';
  constant BURST_CYCLE   : std_logic := '1';

  -- Bus operation encodings.
  constant READ  : std_logic := '0';
  constant WRITE : std_logic := '1';

  -- Wishbone cycle type identifiers.
  constant CTI_CLASSIC      : std_logic_vector(2 downto 0) := "000";
  constant CTI_CONST_BURST  : std_logic_vector(2 downto 0) := "001";
  constant CTI_INC_BURST    : std_logic_vector(2 downto 0) := "010";
  constant CTI_END_OF_BURST : std_logic_vector(2 downto 0) := "111";

  -- Wishbone burst addressing and wrap lengths.
  constant BTE_LINEAR  : std_logic_vector(1 downto 0) := "00";
  constant BTE_WRAP_4  : std_logic_vector(1 downto 0) := "01";
  constant BTE_WRAP_8  : std_logic_vector(1 downto 0) := "10";
  constant BTE_WRAP_16 : std_logic_vector(1 downto 0) := "11";

  -- Distinguish classic cycles from burst transfers.

  function get_cycle_type (
    -- Cycle type supplied by the bus master.
    cti : std_logic_vector(2 downto 0)
  ) return std_logic;
  -- Identify a classic cycle or the last beat of a burst.

  function wb_is_last (
    -- Cycle type supplied by the bus master.
    cti : std_logic_vector(2 downto 0)
  ) return std_logic;
  -- Advance the word address with the selected burst wrap boundary.

  function wb_next_adr (
    -- Current address, cycle type, burst type and data width.
    adr_i : std_logic_vector(31 downto 0);
    cti_i : std_logic_vector(2 downto 0);
    bte_i : std_logic_vector(1 downto 0);
    dw    : integer
  ) return std_logic_vector;

end peripheral_wb_pkg;

-- Implement the public helpers declared above.

package body peripheral_wb_pkg is

  -- Distinguish classic cycles from burst transfers.

  function get_cycle_type (
    -- Cycle type supplied by the bus master.
    cti : std_logic_vector(2 downto 0)
  ) return std_logic is
  begin

    if (cti = CTI_CLASSIC) then
      return CLASSIC_CYCLE;
    else
      return BURST_CYCLE;
    end if;

  end get_cycle_type;

  -- Identify a classic cycle or the last beat of a burst.

  function wb_is_last (
    -- Cycle type supplied by the bus master.
    cti : std_logic_vector(2 downto 0)
  ) return std_logic is
  begin

    case cti is

      when CTI_CLASSIC =>

        return '1';

      when CTI_CONST_BURST =>

        return '0';

      when CTI_INC_BURST =>

        return '0';

      when CTI_END_OF_BURST =>

        return '1';

      when others =>

        report "Illegal Wishbone B3 cycle type" severity warning;
        return 'X';

    end case;

  end wb_is_last;

  -- Advance the word address with the selected burst wrap boundary.

  function wb_next_adr (
    -- Current address, cycle type, burst type and data width.
    adr_i : std_logic_vector(31 downto 0);
    cti_i : std_logic_vector(2 downto 0);
    bte_i : std_logic_vector(1 downto 0);
    dw    : integer
  ) return std_logic_vector is

    -- Word address and data-width scaling factor.
    variable adr   : unsigned(31 downto 0);
    variable shift : integer;

  begin

    if (dw = 64) then
      shift := 3;
    elsif (dw = 32) then
      shift := 2;
    elsif (dw = 16) then
      shift := 1;
    else
      shift := 0;
    end if;

    adr := shift_right(unsigned(adr_i), shift);

    if (cti_i = CTI_INC_BURST) then

      case bte_i is

        when BTE_LINEAR =>

          adr := adr + 1;

        when BTE_WRAP_4 =>

          adr := adr(31 downto 2) & (adr(1 downto 0) + 1);

        when BTE_WRAP_8 =>

          adr := adr(31 downto 3) & (adr(2 downto 0) + 1);

        when BTE_WRAP_16 =>

          adr := adr(31 downto 4) & (adr(3 downto 0) + 1);

        when others =>

          null;

      end case;

    end if;

    return std_logic_vector(shift_left(adr, shift));

  end wb_next_adr;

end peripheral_wb_pkg;
