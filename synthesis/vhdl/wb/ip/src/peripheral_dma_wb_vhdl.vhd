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
--              Peripheral-DMA for MPSoC                                      --
--              Network on Chip for MPSoC                                     --
--              Wishbone Bus Interface                                        --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2018-2026 by the author(s)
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

entity peripheral_dma_wb_vhdl is
  port (
    -- Common and peripheral signals
    clk                       : in  std_logic;
    rst                       : in  std_logic;
    noc_in_req_flit           : in  std_logic_vector(33 downto 0);
    noc_in_req_valid          : in  std_logic;
    noc_in_req_ready          : out std_logic;
    noc_in_res_flit           : in  std_logic_vector(33 downto 0);
    noc_in_res_valid          : in  std_logic;
    noc_in_res_ready          : out std_logic;
    noc_out_req_flit          : out std_logic_vector(33 downto 0);
    noc_out_req_valid         : out std_logic;
    noc_out_req_ready         : in  std_logic;
    noc_out_res_flit          : out std_logic_vector(33 downto 0);
    noc_out_res_valid         : out std_logic;
    noc_out_res_ready         : in  std_logic;
    irq                       : out std_logic_vector(3 downto 0);

    -- Wishbone master interface
    m_wb_adr                  : out std_logic_vector(31 downto 0);
    m_wb_dat_mosi             : out std_logic_vector(31 downto 0);
    m_wb_cyc                  : out std_logic;
    m_wb_stb                  : out std_logic;
    m_wb_sel                  : out std_logic_vector(3 downto 0);
    m_wb_we                   : out std_logic;
    m_wb_cab                  : out std_logic;
    m_wb_cti                  : out std_logic_vector(2 downto 0);
    m_wb_bte                  : out std_logic_vector(1 downto 0);
    m_wb_dat_miso             : in  std_logic_vector(31 downto 0);
    m_wb_ack                  : in  std_logic;

    -- Wishbone slave interface
    s_wb_adr                  : in  std_logic_vector(31 downto 0);
    s_wb_dat_mosi             : in  std_logic_vector(31 downto 0);
    s_wb_cyc                  : in  std_logic;
    s_wb_stb                  : in  std_logic;
    s_wb_we                   : in  std_logic;
    s_wb_dat_miso             : out std_logic_vector(31 downto 0);
    s_wb_ack                  : out std_logic;
    s_wb_err                  : out std_logic;
    s_wb_rty                  : out std_logic
  );
end entity peripheral_dma_wb_vhdl;

architecture rtl of peripheral_dma_wb_vhdl is
begin

  u_peripheral : entity work.peripheral_dma_top_wb
    port map (
      clk                       => clk,
      rst                       => rst,
      noc_in_req_flit           => noc_in_req_flit,
      noc_in_req_valid          => noc_in_req_valid,
      noc_in_req_ready          => noc_in_req_ready,
      noc_in_res_flit           => noc_in_res_flit,
      noc_in_res_valid          => noc_in_res_valid,
      noc_in_res_ready          => noc_in_res_ready,
      noc_out_req_flit          => noc_out_req_flit,
      noc_out_req_valid         => noc_out_req_valid,
      noc_out_req_ready         => noc_out_req_ready,
      noc_out_res_flit          => noc_out_res_flit,
      noc_out_res_valid         => noc_out_res_valid,
      noc_out_res_ready         => noc_out_res_ready,
      wb_if_addr_i              => s_wb_adr,
      wb_if_dat_i               => s_wb_dat_mosi,
      wb_if_cyc_i               => s_wb_cyc,
      wb_if_stb_i               => s_wb_stb,
      wb_if_we_i                => s_wb_we,
      wb_if_dat_o               => s_wb_dat_miso,
      wb_if_ack_o               => s_wb_ack,
      wb_if_err_o               => s_wb_err,
      wb_if_rty_o               => s_wb_rty,
      wb_adr_o                  => m_wb_adr,
      wb_dat_o                  => m_wb_dat_mosi,
      wb_cyc_o                  => m_wb_cyc,
      wb_stb_o                  => m_wb_stb,
      wb_sel_o                  => m_wb_sel,
      wb_we_o                   => m_wb_we,
      wb_cab_o                  => m_wb_cab,
      wb_cti_o                  => m_wb_cti,
      wb_bte_o                  => m_wb_bte,
      wb_dat_i                  => m_wb_dat_miso,
      wb_ack_i                  => m_wb_ack,
      irq                       => irq
    );

end architecture rtl;
