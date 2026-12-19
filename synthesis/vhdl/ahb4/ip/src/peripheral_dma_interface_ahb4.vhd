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
--              AMBA4 AHB-Lite Bus Interface                                  --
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
use work.peripheral_ahb4_pkg.all;

entity peripheral_dma_interface_ahb4 is
  generic (
    ADDR_WIDTH             : integer := 32;
    DATA_WIDTH             : integer := 32;
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := 2;
    TILEID                 : integer := 0
    );
  port (
    clk : in std_logic;
    rst : in std_logic;

    ahb4_if_hsel      : in std_logic;
    ahb4_if_haddr     : in std_logic_vector(ADDR_WIDTH-1 downto 0);
    ahb4_if_hwdata    : in std_logic_vector(DATA_WIDTH-1 downto 0);
    ahb4_if_hwrite    : in std_logic;
    ahb4_if_hsize     : in std_logic_vector(2 downto 0);
    ahb4_if_hburst    : in std_logic_vector(2 downto 0);
    ahb4_if_hprot     : in std_logic_vector(3 downto 0);
    ahb4_if_htrans    : in std_logic_vector(1 downto 0);
    ahb4_if_hmastlock : in std_logic;

    ahb4_if_hrdata : out std_logic_vector(DATA_WIDTH-1 downto 0);
    ahb4_if_hready : out std_logic;
    ahb4_if_hresp  : out std_logic;

    if_write_req    : out std_logic_vector(DMA_REQUEST_WIDTH-1 downto 0);
    if_write_pos    : out std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
    if_write_select : out std_logic_vector(DMA_REQMASK_WIDTH-1 downto 0);
    if_write_en     : out std_logic;

    -- Interface read (status) interface
    if_valid_pos  : out std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
    if_valid_set  : out std_logic;
    if_valid_en   : out std_logic;
    if_validrd_en : out std_logic;

    done : in std_logic_vector(TABLE_ENTRIES-1 downto 0)
    );
end peripheral_dma_interface_ahb4;

architecture rtl of peripheral_dma_interface_ahb4 is

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  signal hvalid_r : std_logic;
  signal haddr_r  : std_logic_vector(ADDR_WIDTH-1 downto 0);
  signal hwrite_r : std_logic;

  signal if_valid_pos_sgn : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  -- Capture AHB-Lite address phase when HSEL & HTRANS is NONSEQ/SEQ
  processing_addr : process (clk)
  begin
    if (rising_edge(clk)) then
      if (rst = '1') then
        hvalid_r <= '0';
        haddr_r  <= (others => '0');
        hwrite_r <= '0';
      else
        hvalid_r <= ahb4_if_hsel and ahb4_if_htrans(1);
        haddr_r  <= ahb4_if_haddr;
        hwrite_r <= ahb4_if_hwrite;
      end if;
    end if;
  end process;

  ahb4_if_hready <= '1';
  ahb4_if_hresp  <= HRESP_OKAY;

  -- Data phase execution
  if_write_req <= ('0' & ahb4_if_hwdata(DMA_REQFIELD_LADDR_WIDTH-1 downto 0) &
                   ahb4_if_hwdata(DMA_REQFIELD_SIZE_WIDTH-1 downto 0) &
                   ahb4_if_hwdata(DMA_REQFIELD_RTILE_WIDTH-1 downto 0) &
                   ahb4_if_hwdata(DMA_REQFIELD_RADDR_WIDTH-1 downto 0) & ahb4_if_hwdata(0));

  if_write_pos <= haddr_r(TABLE_ENTRIES_PTRWIDTH+4 downto 5);
  if_write_en  <= hvalid_r and hwrite_r;

  if_valid_pos_sgn <= haddr_r(TABLE_ENTRIES_PTRWIDTH+4 downto 5);
  if_valid_en      <= hvalid_r and to_stdlogic(haddr_r(4 downto 0) = "10100") and hwrite_r;
  if_validrd_en    <= hvalid_r and to_stdlogic(haddr_r(4 downto 0) = "10100") and not hwrite_r;
  if_valid_set     <= hwrite_r or (not hwrite_r and not done(to_integer(unsigned(if_valid_pos_sgn))));
  if_valid_pos     <= if_valid_pos_sgn;

  processing_0 : process (hvalid_r, hwrite_r, haddr_r, done, if_valid_pos_sgn)
  begin
    ahb4_if_hrdata <= (others => '0');
    if (hvalid_r = '1' and hwrite_r = '0' and haddr_r(4 downto 0) = "10100") then
      ahb4_if_hrdata <= ((DATA_WIDTH-1 downto 1 => '0') & done(to_integer(unsigned(if_valid_pos_sgn))));
    end if;
  end process;

  -- This assumes, that mask and address match
  generating_0 : for i in 0 to DMA_REQMASK_WIDTH - 1 generate
    if_write_select(i) <= to_stdlogic(unsigned(haddr_r(4 downto 2)) = to_unsigned(i, 3));
  end generate;
end rtl;
