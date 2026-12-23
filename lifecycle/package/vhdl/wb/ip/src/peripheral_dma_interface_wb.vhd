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
--              WishBone Bus Interface                                        --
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

-- Expose DMA descriptor programming and status over Wishbone.

entity peripheral_dma_interface_wb is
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

    -- Wishbone request signals for the configuration path.
    wb_if_addr_i : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    wb_if_dat_i  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    wb_if_cyc_i  : in    std_logic;
    wb_if_stb_i  : in    std_logic;
    wb_if_we_i   : in    std_logic;
    wb_if_dat_o  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    wb_if_ack_o  : out   std_logic;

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
end peripheral_dma_interface_wb;

-- Decode the request table address and generate per-field write enables.

architecture rtl of peripheral_dma_interface_wb is

begin

  if_write_req <= '0' & wb_if_dat_i(DMA_REQFIELD_LADDR_WIDTH - 1 downto 0) &
                  wb_if_dat_i(DMA_REQFIELD_SIZE_WIDTH - 1 downto 0) &
                  wb_if_dat_i(DMA_REQFIELD_RTILE_WIDTH - 1 downto 0) &
                  wb_if_dat_i(DMA_REQFIELD_RADDR_WIDTH - 1 downto 0) & wb_if_dat_i(0);

  if_write_pos <= wb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5); -- ptrwidth MUST be <= 7 (=128 entries)
  if_write_en  <= wb_if_cyc_i and wb_if_stb_i and wb_if_we_i;

  if_valid_pos  <= wb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5); -- ptrwidth MUST be <= 7 (=128 entries)
  if_valid_en   <= wb_if_cyc_i and wb_if_stb_i and to_stdlogic(wb_if_addr_i(4 downto 0) = "10100") and wb_if_we_i;
  if_validrd_en <= wb_if_cyc_i and wb_if_stb_i and to_stdlogic(wb_if_addr_i(4 downto 0) = "10100") and not wb_if_we_i;
  if_valid_set  <= wb_if_we_i or (not wb_if_we_i and not done(to_integer(unsigned(wb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5)))));

  wb_if_ack_o <= wb_if_cyc_i and wb_if_stb_i;

  -- Return the selected transfer completion bit at the status offset.
  p_read_status : process (done, wb_if_addr_i)
  begin

    if (wb_if_addr_i(4 downto 0) = "10100") then
      wb_if_dat_o <= ((DATA_WIDTH - 1 downto 1 => '0') & done(to_integer(unsigned(wb_if_addr_i(TABLE_ENTRIES_PTRWIDTH + 4 downto 5)))));
    else
      wb_if_dat_o <= (others => '0');
    end if;

  end process p_read_status;

  -- This assumes, that mask and address match

  gen_write_select : for i in 0 to DMA_REQMASK_WIDTH - 1 generate
    if_write_select(i) <= to_stdlogic(unsigned(wb_if_addr_i(4 downto 2)) = to_unsigned(i, 3));
  end generate gen_write_select;

end rtl;
