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
--              AHB4 Bus Interface                                            --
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

entity peripheral_dma_ahb4_vhdl is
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

    -- AHB4 master interface
    m_ahb4_hsel               : out std_logic;
    m_ahb4_haddr              : out std_logic_vector(31 downto 0);
    m_ahb4_hwdata             : out std_logic_vector(31 downto 0);
    m_ahb4_hwrite             : out std_logic;
    m_ahb4_hsize              : out std_logic_vector(2 downto 0);
    m_ahb4_hburst             : out std_logic_vector(2 downto 0);
    m_ahb4_hprot              : out std_logic_vector(3 downto 0);
    m_ahb4_htrans             : out std_logic_vector(1 downto 0);
    m_ahb4_hmastlock          : out std_logic;
    m_ahb4_hrdata             : in  std_logic_vector(31 downto 0);
    m_ahb4_hready             : in  std_logic;
    m_ahb4_hresp              : in  std_logic;

    -- AHB4 slave interface
    s_ahb4_hsel               : in  std_logic;
    s_ahb4_haddr              : in  std_logic_vector(31 downto 0);
    s_ahb4_hwdata             : in  std_logic_vector(31 downto 0);
    s_ahb4_hwrite             : in  std_logic;
    s_ahb4_hsize              : in  std_logic_vector(2 downto 0);
    s_ahb4_hburst             : in  std_logic_vector(2 downto 0);
    s_ahb4_hprot              : in  std_logic_vector(3 downto 0);
    s_ahb4_htrans             : in  std_logic_vector(1 downto 0);
    s_ahb4_hmastlock          : in  std_logic;
    s_ahb4_hrdata             : out std_logic_vector(31 downto 0);
    s_ahb4_hreadyout          : out std_logic;
    s_ahb4_hresp              : out std_logic
  );
end entity peripheral_dma_ahb4_vhdl;

architecture rtl of peripheral_dma_ahb4_vhdl is
begin

  u_peripheral : entity work.peripheral_dma_top_ahb4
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
      ahb4_if_hsel              => s_ahb4_hsel,
      ahb4_if_haddr             => s_ahb4_haddr,
      ahb4_if_hwdata            => s_ahb4_hwdata,
      ahb4_if_hwrite            => s_ahb4_hwrite,
      ahb4_if_hsize             => s_ahb4_hsize,
      ahb4_if_hburst            => s_ahb4_hburst,
      ahb4_if_hprot             => s_ahb4_hprot,
      ahb4_if_htrans            => s_ahb4_htrans,
      ahb4_if_hmastlock         => s_ahb4_hmastlock,
      ahb4_if_hrdata            => s_ahb4_hrdata,
      ahb4_if_hready            => s_ahb4_hreadyout,
      ahb4_if_hresp             => s_ahb4_hresp,
      ahb4_hsel                 => m_ahb4_hsel,
      ahb4_haddr                => m_ahb4_haddr,
      ahb4_hwdata               => m_ahb4_hwdata,
      ahb4_hwrite               => m_ahb4_hwrite,
      ahb4_hsize                => m_ahb4_hsize,
      ahb4_hburst               => m_ahb4_hburst,
      ahb4_hprot                => m_ahb4_hprot,
      ahb4_htrans               => m_ahb4_htrans,
      ahb4_hmastlock            => m_ahb4_hmastlock,
      ahb4_hrdata               => m_ahb4_hrdata,
      ahb4_hready               => m_ahb4_hready,
      ahb4_hresp                => m_ahb4_hresp,
      irq                       => irq
    );

end architecture rtl;
