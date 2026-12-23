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
--              OSVVM Peripheral Design Wrapper               --
--              TileLink Bus Interface                        --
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
  use work.peripheral_tl_pkg.all;

-- Declare the TileLink interface used to bind the design under test.
package peripheral_osvvm_design_pkg is

  component peripheral_osvvm_design is
    port (
      -- Clock, reset and TileLink interface signals.
      clk       : in    std_logic;
      rst       : in    std_logic;
      a_opcode  : in    std_logic_vector(2 downto 0);
      a_param   : in    std_logic_vector(2 downto 0);
      a_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
      a_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
      a_address : in    std_logic_vector(31 downto 0);
      a_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
      a_data    : in    std_logic_vector(31 downto 0);
      a_corrupt : in    std_logic;
      a_valid   : in    std_logic;
      a_ready   : out   std_logic;
      d_opcode  : out   std_logic_vector(2 downto 0);
      d_param   : out   std_logic_vector(2 downto 0);
      d_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
      d_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
      d_sink    : out   std_logic;
      d_denied  : out   std_logic;
      d_data    : out   std_logic_vector(31 downto 0);
      d_corrupt : out   std_logic;
      d_valid   : out   std_logic;
      d_ready   : in    std_logic
    );
  end component peripheral_osvvm_design;

end package peripheral_osvvm_design_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use work.peripheral_tl_pkg.all;

-- Present the TileLink interface to the DMA testbench.

entity peripheral_osvvm_design is
  port (
    -- Clock, reset and TileLink interface signals.
    clk       : in    std_logic;
    rst       : in    std_logic;
    a_opcode  : in    std_logic_vector(2 downto 0);
    a_param   : in    std_logic_vector(2 downto 0);
    a_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    a_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    a_address : in    std_logic_vector(31 downto 0);
    a_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
    a_data    : in    std_logic_vector(31 downto 0);
    a_corrupt : in    std_logic;
    a_valid   : in    std_logic;
    a_ready   : out   std_logic;
    d_opcode  : out   std_logic_vector(2 downto 0);
    d_param   : out   std_logic_vector(2 downto 0);
    d_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    d_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    d_sink    : out   std_logic;
    d_denied  : out   std_logic;
    d_data    : out   std_logic_vector(31 downto 0);
    d_corrupt : out   std_logic;
    d_valid   : out   std_logic;
    d_ready   : in    std_logic
  );
end entity peripheral_osvvm_design;

-- Forward bus transactions to the two-tile DMA fixture.

architecture rtl of peripheral_osvvm_design is

  component peripheral_dma_dut is
    port (
      -- Clock, reset and TileLink interface signals.
      clk       : in    std_logic;
      rst       : in    std_logic;
      a_opcode  : in    std_logic_vector(2 downto 0);
      a_param   : in    std_logic_vector(2 downto 0);
      a_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
      a_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
      a_address : in    std_logic_vector(31 downto 0);
      a_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
      a_data    : in    std_logic_vector(31 downto 0);
      a_corrupt : in    std_logic;
      a_valid   : in    std_logic;
      a_ready   : out   std_logic;
      d_opcode  : out   std_logic_vector(2 downto 0);
      d_param   : out   std_logic_vector(2 downto 0);
      d_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
      d_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
      d_sink    : out   std_logic;
      d_denied  : out   std_logic;
      d_data    : out   std_logic_vector(31 downto 0);
      d_corrupt : out   std_logic;
      d_valid   : out   std_logic;
      d_ready   : in    std_logic
    );
  end component peripheral_dma_dut;

begin

  -- Connect the TileLink signals to the design under test.
  u_dut : peripheral_dma_dut
    port map (
      clk       => clk,
      rst       => rst,
      a_opcode  => a_opcode,
      a_param   => a_param,
      a_size    => a_size,
      a_source  => a_source,
      a_address => a_address,
      a_mask    => a_mask,
      a_data    => a_data,
      a_corrupt => a_corrupt,
      a_valid   => a_valid,
      a_ready   => a_ready,
      d_opcode  => d_opcode,
      d_param   => d_param,
      d_size    => d_size,
      d_source  => d_source,
      d_sink    => d_sink,
      d_denied  => d_denied,
      d_data    => d_data,
      d_corrupt => d_corrupt,
      d_valid   => d_valid,
      d_ready   => d_ready
    );

end architecture rtl;
