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
--              TileLink Bus Interface                                        --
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

entity peripheral_dma_tl_vhdl is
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

    -- TileLink master interface
    m_tl_a_opcode             : out std_logic_vector(2 downto 0);
    m_tl_a_param              : out std_logic_vector(2 downto 0);
    m_tl_a_size               : out std_logic_vector(1 downto 0);
    m_tl_a_source             : out std_logic_vector(7 downto 0);
    m_tl_a_address            : out std_logic_vector(31 downto 0);
    m_tl_a_mask               : out std_logic_vector(3 downto 0);
    m_tl_a_data               : out std_logic_vector(31 downto 0);
    m_tl_a_corrupt            : out std_logic;
    m_tl_a_valid              : out std_logic;
    m_tl_a_ready              : in  std_logic;
    m_tl_d_opcode             : in  std_logic_vector(2 downto 0);
    m_tl_d_param              : in  std_logic_vector(2 downto 0);
    m_tl_d_size               : in  std_logic_vector(1 downto 0);
    m_tl_d_source             : in  std_logic_vector(7 downto 0);
    m_tl_d_sink               : in  std_logic;
    m_tl_d_denied             : in  std_logic;
    m_tl_d_data               : in  std_logic_vector(31 downto 0);
    m_tl_d_corrupt            : in  std_logic;
    m_tl_d_valid              : in  std_logic;
    m_tl_d_ready              : out std_logic;

    -- TileLink slave interface
    s_tl_a_opcode             : in  std_logic_vector(2 downto 0);
    s_tl_a_param              : in  std_logic_vector(2 downto 0);
    s_tl_a_size               : in  std_logic_vector(1 downto 0);
    s_tl_a_source             : in  std_logic_vector(7 downto 0);
    s_tl_a_address            : in  std_logic_vector(31 downto 0);
    s_tl_a_mask               : in  std_logic_vector(3 downto 0);
    s_tl_a_data               : in  std_logic_vector(31 downto 0);
    s_tl_a_corrupt            : in  std_logic;
    s_tl_a_valid              : in  std_logic;
    s_tl_a_ready              : out std_logic;
    s_tl_d_opcode             : out std_logic_vector(2 downto 0);
    s_tl_d_param              : out std_logic_vector(2 downto 0);
    s_tl_d_size               : out std_logic_vector(1 downto 0);
    s_tl_d_source             : out std_logic_vector(7 downto 0);
    s_tl_d_sink               : out std_logic;
    s_tl_d_denied             : out std_logic;
    s_tl_d_data               : out std_logic_vector(31 downto 0);
    s_tl_d_corrupt            : out std_logic;
    s_tl_d_valid              : out std_logic;
    s_tl_d_ready              : in  std_logic
  );
end entity peripheral_dma_tl_vhdl;

architecture rtl of peripheral_dma_tl_vhdl is
begin

  u_peripheral : entity work.peripheral_dma_top_tl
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
      tl_if_a_opcode            => s_tl_a_opcode,
      tl_if_a_param             => s_tl_a_param,
      tl_if_a_size              => s_tl_a_size,
      tl_if_a_source            => s_tl_a_source,
      tl_if_a_address           => s_tl_a_address,
      tl_if_a_mask              => s_tl_a_mask,
      tl_if_a_data              => s_tl_a_data,
      tl_if_a_corrupt           => s_tl_a_corrupt,
      tl_if_a_valid             => s_tl_a_valid,
      tl_if_a_ready             => s_tl_a_ready,
      tl_if_d_opcode            => s_tl_d_opcode,
      tl_if_d_param             => s_tl_d_param,
      tl_if_d_size              => s_tl_d_size,
      tl_if_d_source            => s_tl_d_source,
      tl_if_d_sink              => s_tl_d_sink,
      tl_if_d_denied            => s_tl_d_denied,
      tl_if_d_data              => s_tl_d_data,
      tl_if_d_corrupt           => s_tl_d_corrupt,
      tl_if_d_valid             => s_tl_d_valid,
      tl_if_d_ready             => s_tl_d_ready,
      tl_a_opcode               => m_tl_a_opcode,
      tl_a_param                => m_tl_a_param,
      tl_a_size                 => m_tl_a_size,
      tl_a_source               => m_tl_a_source,
      tl_a_address              => m_tl_a_address,
      tl_a_mask                 => m_tl_a_mask,
      tl_a_data                 => m_tl_a_data,
      tl_a_corrupt              => m_tl_a_corrupt,
      tl_a_valid                => m_tl_a_valid,
      tl_a_ready                => m_tl_a_ready,
      tl_d_opcode               => m_tl_d_opcode,
      tl_d_param                => m_tl_d_param,
      tl_d_size                 => m_tl_d_size,
      tl_d_source               => m_tl_d_source,
      tl_d_sink                 => m_tl_d_sink,
      tl_d_denied               => m_tl_d_denied,
      tl_d_data                 => m_tl_d_data,
      tl_d_corrupt              => m_tl_d_corrupt,
      tl_d_valid                => m_tl_d_valid,
      tl_d_ready                => m_tl_d_ready,
      irq                       => irq
    );

end architecture rtl;
