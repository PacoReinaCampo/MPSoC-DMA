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
--              WishBone B4 Bus Interface                     --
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
  use work.peripheral_wb_pkg.all;

-- Expose the two-tile DMA fixture on the Wishbone bus.

entity peripheral_dma_dut is
  port (
    -- Clock, reset and Wishbone interface signals.
    wb_clk_i : in    std_logic;
    wb_rst_i : in    std_logic;
    wb_adr_i : in    std_logic_vector(31 downto 0);
    wb_dat_i : in    std_logic_vector(31 downto 0);
    wb_sel_i : in    std_logic_vector(3 downto 0);
    wb_we_i  : in    std_logic;
    wb_cyc_i : in    std_logic;
    wb_stb_i : in    std_logic;
    wb_cti_i : in    std_logic_vector(2 downto 0);
    wb_bte_i : in    std_logic_vector(1 downto 0);
    wb_dat_o : out   std_logic_vector(31 downto 0);
    wb_ack_o : out   std_logic;
    wb_err_o : out   std_logic;
    wb_rty_o : out   std_logic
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
  signal sel_dma       : std_logic;
  signal sel_mem0      : std_logic;
  signal sel_mem1      : std_logic;
  signal sel_err       : std_logic;
  signal dma0_if_cyc   : std_logic;
  signal dma0_if_stb   : std_logic;
  signal dma0_if_dat_o : std_logic_vector(31 downto 0);
  signal dma0_if_ack_o : std_logic;
  signal dma0_if_err_o : std_logic;
  signal dma0_if_rty_o : std_logic;

  -- Bus connections for the two DMA masters.
  signal m0_adr   : std_logic_vector(31 downto 0);
  signal m0_dat_o : std_logic_vector(31 downto 0);
  signal m0_dat_i : std_logic_vector(31 downto 0);
  signal m1_adr   : std_logic_vector(31 downto 0);
  signal m1_dat_o : std_logic_vector(31 downto 0);
  signal m1_dat_i : std_logic_vector(31 downto 0);
  signal m0_cyc   : std_logic;
  signal m0_stb   : std_logic;
  signal m0_we    : std_logic;
  signal m0_cab   : std_logic;
  signal m0_ack_i : std_logic;
  signal m1_cyc   : std_logic;
  signal m1_stb   : std_logic;
  signal m1_we    : std_logic;
  signal m1_cab   : std_logic;
  signal m1_ack_i : std_logic;
  signal m0_sel   : std_logic_vector(3 downto 0);
  signal m1_sel   : std_logic_vector(3 downto 0);
  signal m0_cti   : std_logic_vector(2 downto 0);
  signal m1_cti   : std_logic_vector(2 downto 0);
  signal m0_bte   : std_logic_vector(1 downto 0);
  signal m1_bte   : std_logic_vector(1 downto 0);

begin

  sel_dma  <= '1' when wb_adr_i(11 downto 8) = x"0" else '0';
  sel_mem0 <= '1' when wb_adr_i(11 downto 8) = x"1" else '0';
  sel_mem1 <= '1' when wb_adr_i(11 downto 8) = x"2" else '0';
  sel_err  <= not (sel_dma or sel_mem0 or sel_mem1);

  dma0_if_cyc <= wb_cyc_i and sel_dma;
  dma0_if_stb <= wb_stb_i and sel_dma;

  m0_dat_i <= mem0(to_integer(unsigned(m0_adr(7 downto 2))));
  m0_ack_i <= m0_cyc and m0_stb;
  m1_dat_i <= mem1(to_integer(unsigned(m1_adr(7 downto 2))));
  m1_ack_i <= m1_cyc and m1_stb;

  -- Service the two tile memories and clear their contents on reset.
  p_tile_memory : process (wb_clk_i)
  begin

    if rising_edge(wb_clk_i) then
      if wb_rst_i = '1' then
        mem0 <= (others => (others => '0'));
        mem1 <= (others => (others => '0'));
      else
        if wb_cyc_i = '1' and wb_stb_i = '1' and wb_we_i = '1' and sel_mem0 = '1' then
          mem0(to_integer(unsigned(wb_adr_i(7 downto 2)))) <= wb_dat_i;
        elsif m0_cyc = '1' and m0_stb = '1' and m0_we = '1' then
          mem0(to_integer(unsigned(m0_adr(7 downto 2)))) <= m0_dat_o;
        end if;

        if wb_cyc_i = '1' and wb_stb_i = '1' and wb_we_i = '1' and sel_mem1 = '1' then
          mem1(to_integer(unsigned(wb_adr_i(7 downto 2)))) <= wb_dat_i;
        elsif m1_cyc = '1' and m1_stb = '1' and m1_we = '1' then
          mem1(to_integer(unsigned(m1_adr(7 downto 2)))) <= m1_dat_o;
        end if;
      end if;
    end if;

  end process p_tile_memory;

  wb_dat_o <= dma0_if_dat_o when sel_dma = '1' else
              mem0(to_integer(unsigned(wb_adr_i(7 downto 2)))) when sel_mem0 = '1' else
              mem1(to_integer(unsigned(wb_adr_i(7 downto 2)))) when sel_mem1 = '1' else
              (others => '0');
  wb_ack_o <= dma0_if_ack_o when sel_dma = '1' else
              (wb_cyc_i and wb_stb_i) when (sel_mem0 = '1' or sel_mem1 = '1') else
              '0';
  wb_err_o <= dma0_if_err_o when sel_dma = '1' else
              (wb_cyc_i and wb_stb_i) when sel_err = '1' else
              '0';
  wb_rty_o <= dma0_if_rty_o when sel_dma = '1' else '0';

  -- Connect DMA tile 0 to its local memory and peer.
  u_dma_tile0 : entity work.peripheral_dma_top_wb
    generic map (TILEID => 0)
    port map (
      clk               => wb_clk_i,
      rst               => wb_rst_i,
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
      wb_if_addr_i      => wb_adr_i,
      wb_if_dat_i       => wb_dat_i,
      wb_if_cyc_i       => dma0_if_cyc,
      wb_if_stb_i       => dma0_if_stb,
      wb_if_we_i        => wb_we_i,
      wb_if_dat_o       => dma0_if_dat_o,
      wb_if_ack_o       => dma0_if_ack_o,
      wb_if_err_o       => dma0_if_err_o,
      wb_if_rty_o       => dma0_if_rty_o,
      wb_adr_o          => m0_adr,
      wb_dat_o          => m0_dat_o,
      wb_cyc_o          => m0_cyc,
      wb_stb_o          => m0_stb,
      wb_sel_o          => m0_sel,
      wb_we_o           => m0_we,
      wb_cab_o          => m0_cab,
      wb_cti_o          => m0_cti,
      wb_bte_o          => m0_bte,
      wb_dat_i          => m0_dat_i,
      wb_ack_i          => m0_ack_i,
      irq               => irq0
    );

  -- Connect DMA tile 1 to its local memory and peer.
  u_dma_tile1 : entity work.peripheral_dma_top_wb
    generic map (TILEID => 1)
    port map (
      clk               => wb_clk_i,
      rst               => wb_rst_i,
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
      wb_if_addr_i      => (others => '0'),
      wb_if_dat_i       => (others => '0'),
      wb_if_cyc_i       => '0',
      wb_if_stb_i       => '0',
      wb_if_we_i        => '0',
      wb_if_dat_o       => open,
      wb_if_ack_o       => open,
      wb_if_err_o       => open,
      wb_if_rty_o       => open,
      wb_adr_o          => m1_adr,
      wb_dat_o          => m1_dat_o,
      wb_cyc_o          => m1_cyc,
      wb_stb_o          => m1_stb,
      wb_sel_o          => m1_sel,
      wb_we_o           => m1_we,
      wb_cab_o          => m1_cab,
      wb_cti_o          => m1_cti,
      wb_bte_o          => m1_bte,
      wb_dat_i          => m1_dat_i,
      wb_ack_i          => m1_ack_i,
      irq               => irq1
    );

end architecture rtl;
