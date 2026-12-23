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
--              MPSoC-DMA Verification                                        --
--              Peripheral DMA DUT Wrapper                    --
--              BackBone Bus Interface                        --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2018-2025 by the author(s)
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
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_bb_pkg.all;

-- Expose the two-tile DMA fixture on the BB bus.

entity peripheral_dma_dut is
  port (
    -- Clock, reset and BB interface signals.
    clk       : in    std_logic;
    rst       : in    std_logic;
    bb_addr_i : in    std_logic_vector(31 downto 0);
    bb_din_i  : in    std_logic_vector(31 downto 0);
    bb_en_i   : in    std_logic;
    bb_we_i   : in    std_logic;
    bb_dout_o : out   std_logic_vector(31 downto 0)
  );
end entity peripheral_dma_dut;

-- Connect local memories and route packets between the two DMA tiles.

architecture rtl of peripheral_dma_dut is

  -- Words indexed by the decoded bus address.

  type mem_t is array (0 to 63) of std_logic_vector(31 downto 0);

  -- Separate local RAM arrays for the two tiles.
  signal mem0 : mem_t := (others => (others => '0'));
  signal mem1 : mem_t := (others => (others => '0'));

  -- Request and response paths between the DMA tiles.
  signal req_flit_01   : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal res_flit_10   : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal req_valid_01  : std_logic;
  signal req_ready_01  : std_logic;
  signal res_valid_10  : std_logic;
  signal res_ready_10  : std_logic;
  signal unused_flit_0 : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal unused_flit_1 : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal unused_v0     : std_logic;
  signal unused_v1     : std_logic;
  signal unused_r0     : std_logic;
  signal unused_r1     : std_logic;
  signal irq0          : std_logic_vector(3 downto 0);
  signal irq1          : std_logic_vector(3 downto 0);

  -- Select the local memory or DMA register interface.
  signal sel_dma        : std_logic;
  signal sel_mem0       : std_logic;
  signal sel_mem1       : std_logic;
  signal dma0_en        : std_logic;
  signal dma0_if_dout_o : std_logic_vector(31 downto 0);
  signal m0_addr        : std_logic_vector(31 downto 0);
  signal m0_din         : std_logic_vector(31 downto 0);
  signal m0_dout        : std_logic_vector(31 downto 0);
  signal m1_addr        : std_logic_vector(31 downto 0);
  signal m1_din         : std_logic_vector(31 downto 0);
  signal m1_dout        : std_logic_vector(31 downto 0);
  signal m0_en          : std_logic;
  signal m0_we          : std_logic;
  signal m1_en          : std_logic;
  signal m1_we          : std_logic;

begin

  sel_dma  <= '1' when bb_addr_i(11 downto 8) = x"0" else '0';
  sel_mem0 <= '1' when bb_addr_i(11 downto 8) = x"1" else '0';
  sel_mem1 <= '1' when bb_addr_i(11 downto 8) = x"2" else '0';
  dma0_en  <= bb_en_i and sel_dma;

  m0_dout <= mem0(to_integer(unsigned(m0_addr(7 downto 2))));
  m1_dout <= mem1(to_integer(unsigned(m1_addr(7 downto 2))));

  -- Service the two tile memories and clear their contents on reset.
  p_tile_memory : process (clk)
  begin

    if rising_edge(clk) then
      if rst = '1' then
        mem0 <= (others => (others => '0'));
        mem1 <= (others => (others => '0'));
      else
        if bb_en_i = '1' and bb_we_i = '1' and sel_mem0 = '1' then
          mem0(to_integer(unsigned(bb_addr_i(7 downto 2)))) <= bb_din_i;
        elsif m0_en = '1' and m0_we = '1' then
          mem0(to_integer(unsigned(m0_addr(7 downto 2)))) <= m0_din;
        end if;

        if bb_en_i = '1' and bb_we_i = '1' and sel_mem1 = '1' then
          mem1(to_integer(unsigned(bb_addr_i(7 downto 2)))) <= bb_din_i;
        elsif m1_en = '1' and m1_we = '1' then
          mem1(to_integer(unsigned(m1_addr(7 downto 2)))) <= m1_din;
        end if;
      end if;
    end if;

  end process p_tile_memory;

  bb_dout_o <= dma0_if_dout_o when sel_dma = '1' else
               mem0(to_integer(unsigned(bb_addr_i(7 downto 2)))) when sel_mem0 = '1' else
               mem1(to_integer(unsigned(bb_addr_i(7 downto 2)))) when sel_mem1 = '1' else
               (others => '0');

  -- Connect DMA tile 0 to its local memory and peer.
  u_dma_tile0 : entity work.peripheral_dma_top_bb
    generic map (TILEID => 0)
    port map (
      clk               => clk,
      rst               => rst,
      noc_in_req_flit   => (others => '0'),
      noc_in_req_valid  => '0',
      noc_in_req_ready  => unused_r0,
      noc_in_res_flit   => res_flit_10,
      noc_in_res_valid  => res_valid_10,
      noc_in_res_ready  => res_ready_10,
      noc_out_req_flit  => req_flit_01,
      noc_out_req_valid => req_valid_01,
      noc_out_req_ready => req_ready_01,
      noc_out_res_flit  => unused_flit_0,
      noc_out_res_valid => unused_v0,
      noc_out_res_ready => '1',
      bb_if_addr_i      => bb_addr_i,
      bb_if_din_i       => bb_din_i,
      bb_if_en_i        => dma0_en,
      bb_if_we_i        => bb_we_i,
      bb_if_dout_o      => dma0_if_dout_o,
      bb_addr_o         => m0_addr,
      bb_din_o          => m0_din,
      bb_en_o           => m0_en,
      bb_we_o           => m0_we,
      bb_dout_i         => m0_dout,
      irq               => irq0
    );

  -- Connect DMA tile 1 to its local memory and peer.
  u_dma_tile1 : entity work.peripheral_dma_top_bb
    generic map (TILEID => 1)
    port map (
      clk               => clk,
      rst               => rst,
      noc_in_req_flit   => req_flit_01,
      noc_in_req_valid  => req_valid_01,
      noc_in_req_ready  => req_ready_01,
      noc_in_res_flit   => (others => '0'),
      noc_in_res_valid  => '0',
      noc_in_res_ready  => unused_r1,
      noc_out_req_flit  => unused_flit_1,
      noc_out_req_valid => unused_v1,
      noc_out_req_ready => '1',
      noc_out_res_flit  => res_flit_10,
      noc_out_res_valid => res_valid_10,
      noc_out_res_ready => res_ready_10,
      bb_if_addr_i      => (others => '0'),
      bb_if_din_i       => (others => '0'),
      bb_if_en_i        => '0',
      bb_if_we_i        => '0',
      bb_if_dout_o      => open,
      bb_addr_o         => m1_addr,
      bb_din_o          => m1_din,
      bb_en_o           => m1_en,
      bb_we_o           => m1_we,
      bb_dout_i         => m1_dout,
      irq               => irq1
    );

end architecture rtl;
