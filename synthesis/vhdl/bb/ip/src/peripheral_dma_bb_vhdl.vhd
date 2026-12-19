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
--              BB Bus Interface                                              --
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

entity peripheral_dma_bb_vhdl is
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

    -- BB master interface
    m_bb_addr                 : out std_logic_vector(31 downto 0);
    m_bb_din                  : out std_logic_vector(31 downto 0);
    m_bb_en                   : out std_logic;
    m_bb_we                   : out std_logic;
    m_bb_dout                 : in  std_logic_vector(31 downto 0);

    -- BB slave interface
    s_bb_addr                 : in  std_logic_vector(31 downto 0);
    s_bb_din                  : in  std_logic_vector(31 downto 0);
    s_bb_en                   : in  std_logic;
    s_bb_we                   : in  std_logic;
    s_bb_dout                 : out std_logic_vector(31 downto 0)
  );
end entity peripheral_dma_bb_vhdl;

architecture rtl of peripheral_dma_bb_vhdl is
begin

  u_peripheral : entity work.peripheral_dma_top_bb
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
      bb_if_addr_i              => s_bb_addr,
      bb_if_din_i               => s_bb_din,
      bb_if_en_i                => s_bb_en,
      bb_if_we_i                => s_bb_we,
      bb_if_dout_o              => s_bb_dout,
      bb_addr_o                 => m_bb_addr,
      bb_din_o                  => m_bb_din,
      bb_en_o                   => m_bb_en,
      bb_we_o                   => m_bb_we,
      bb_dout_i                 => m_bb_dout,
      irq                       => irq
    );

end architecture rtl;
