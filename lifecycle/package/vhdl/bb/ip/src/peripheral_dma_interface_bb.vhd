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
--              Direct Access Memory Interface                                --
--              BackBone Bus Interface                                        --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2018-2019 by the author(s)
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
--   Stefan Wallentowitz <stefan@wallentowitz.de>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;

-- Expose DMA descriptor programming and status over BackBone.

entity peripheral_dma_interface_bb is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH             : integer := 32;
    DATA_WIDTH             : integer := 32;
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := 2;
    TILEID                 : integer := 0
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- BackBone request signals for the configuration path.
    bb_if_addr_i : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    bb_if_din_i  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    bb_if_en_i   : in    std_logic;
    bb_if_we_i   : in    std_logic;
    bb_if_dout_o : out   std_logic_vector(DATA_WIDTH - 1 downto 0);

    -- Descriptor data, field enables and entry selection.
    if_write_req    : out   std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
    if_write_pos    : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    if_write_select : out   std_logic_vector(DMA_REQMASK_WIDTH - 1 downto 0);
    if_write_en     : out   std_logic;

    -- Interface read (status) interface
    if_valid_pos  : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    if_valid_set  : out   std_logic;
    if_valid_en   : out   std_logic;
    if_validrd_en : out   std_logic;

    -- Completion state of the request table entries.
    done : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0)
  );
end peripheral_dma_interface_bb;

-- Decode the request table address and generate per-field write enables.

architecture rtl of peripheral_dma_interface_bb is

begin

  if_write_req <= '0' & bb_if_din_i(DMA_REQFIELD_LADDR_WIDTH - 1 downto 0) &
                  bb_if_din_i(DMA_REQFIELD_SIZE_WIDTH - 1 downto 0) &
                  bb_if_din_i(DMA_REQFIELD_RTILE_WIDTH - 1 downto 0) &
                  bb_if_din_i(DMA_REQFIELD_RADDR_WIDTH - 1 downto 0) & bb_if_din_i(0);

  if_write_pos <= bb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5); -- ptrwidth MUST be <= 7 (=128 entries)
  if_write_en  <= bb_if_en_i and bb_if_we_i;

  if_valid_pos  <= bb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5); -- ptrwidth MUST be <= 7 (=128 entries)
  if_valid_en   <= bb_if_en_i and to_stdlogic(bb_if_addr_i(4 downto 0) = "10100") and bb_if_we_i;
  if_validrd_en <= bb_if_en_i and to_stdlogic(bb_if_addr_i(4 downto 0) = "10100") and not bb_if_we_i;
  if_valid_set  <= bb_if_we_i or (not bb_if_we_i and not done(to_integer(unsigned(bb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5)))));

  -- Return the selected transfer completion bit at the status offset.
  p_read_status : process (done, bb_if_addr_i)
  begin

    bb_if_dout_o <= (others => '0');

    if (bb_if_addr_i(4 downto 0) = "10100") then
      bb_if_dout_o <= ((DATA_WIDTH - 1 downto 1 => '0') & done(to_integer(unsigned(bb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5)))));
    end if;

  end process p_read_status;

  -- This assumes, that mask and address match

  gen_write_select : for i in 0 to DMA_REQMASK_WIDTH - 1 generate
    if_write_select(i) <= to_stdlogic(unsigned(bb_if_addr_i(4 downto 2)) = to_unsigned(i, 3));
  end generate gen_write_select;

end rtl;
