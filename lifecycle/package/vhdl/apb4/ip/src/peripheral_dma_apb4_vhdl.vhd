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
--              APB4 Bus Interface                                            --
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

entity peripheral_dma_apb4_vhdl is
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

    -- APB4 master interface
    m_apb4_psel               : out std_logic;
    m_apb4_penable            : out std_logic;
    m_apb4_paddr              : out std_logic_vector(31 downto 0);
    m_apb4_pwrite             : out std_logic;
    m_apb4_pwdata             : out std_logic_vector(31 downto 0);
    m_apb4_pstrb              : out std_logic_vector(3 downto 0);
    m_apb4_pprot              : out std_logic_vector(2 downto 0);
    m_apb4_prdata             : in  std_logic_vector(31 downto 0);
    m_apb4_pready             : in  std_logic;
    m_apb4_pslverr            : in  std_logic;

    -- APB4 slave interface
    s_apb4_psel               : in  std_logic;
    s_apb4_penable            : in  std_logic;
    s_apb4_paddr              : in  std_logic_vector(31 downto 0);
    s_apb4_pwrite             : in  std_logic;
    s_apb4_pwdata             : in  std_logic_vector(31 downto 0);
    s_apb4_pstrb              : in  std_logic_vector(3 downto 0);
    s_apb4_pprot              : in  std_logic_vector(2 downto 0);
    s_apb4_prdata             : out std_logic_vector(31 downto 0);
    s_apb4_pready             : out std_logic;
    s_apb4_pslverr            : out std_logic
  );
end entity peripheral_dma_apb4_vhdl;

architecture rtl of peripheral_dma_apb4_vhdl is
begin

  u_peripheral : entity work.peripheral_dma_top_apb4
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
      apb4_if_psel              => s_apb4_psel,
      apb4_if_penable           => s_apb4_penable,
      apb4_if_paddr             => s_apb4_paddr,
      apb4_if_pwrite            => s_apb4_pwrite,
      apb4_if_pwdata            => s_apb4_pwdata,
      apb4_if_pstrb             => s_apb4_pstrb,
      apb4_if_pprot             => s_apb4_pprot,
      apb4_if_prdata            => s_apb4_prdata,
      apb4_if_pready            => s_apb4_pready,
      apb4_if_pslverr           => s_apb4_pslverr,
      apb4_psel                 => m_apb4_psel,
      apb4_penable              => m_apb4_penable,
      apb4_paddr                => m_apb4_paddr,
      apb4_pwrite               => m_apb4_pwrite,
      apb4_pwdata               => m_apb4_pwdata,
      apb4_pstrb                => m_apb4_pstrb,
      apb4_pprot                => m_apb4_pprot,
      apb4_prdata               => m_apb4_prdata,
      apb4_pready               => m_apb4_pready,
      apb4_pslverr              => m_apb4_pslverr,
      irq                       => irq
    );

end architecture rtl;
