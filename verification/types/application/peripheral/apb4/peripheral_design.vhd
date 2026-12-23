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
--              TYPES Peripheral Design Wrapper               --
--              AMBA4 APB4 Bus Interface                      --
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
  use work.peripheral_apb4_pkg.all;

-- Declare the APB4 interface used to bind the design under test.
package peripheral_types_design_pkg is

  component peripheral_types_design is
    port (
      -- Clock, reset and APB4 interface signals.
      pclk    : in    std_logic;
      presetn : in    std_logic;
      psel    : in    std_logic;
      penable : in    std_logic;
      paddr   : in    std_logic_vector(31 downto 0);
      pwrite  : in    std_logic;
      pwdata  : in    std_logic_vector(31 downto 0);
      pstrb   : in    std_logic_vector(3 downto 0);
      pprot   : in    std_logic_vector(2 downto 0);
      prdata  : out   std_logic_vector(31 downto 0);
      pready  : out   std_logic;
      pslverr : out   std_logic
    );
  end component peripheral_types_design;

end package peripheral_types_design_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use work.peripheral_apb4_pkg.all;

-- Present the APB4 interface to the DMA testbench.

entity peripheral_types_design is
  port (
    -- Clock, reset and APB4 interface signals.
    pclk    : in    std_logic;
    presetn : in    std_logic;
    psel    : in    std_logic;
    penable : in    std_logic;
    paddr   : in    std_logic_vector(31 downto 0);
    pwrite  : in    std_logic;
    pwdata  : in    std_logic_vector(31 downto 0);
    pstrb   : in    std_logic_vector(3 downto 0);
    pprot   : in    std_logic_vector(2 downto 0);
    prdata  : out   std_logic_vector(31 downto 0);
    pready  : out   std_logic;
    pslverr : out   std_logic
  );
end entity peripheral_types_design;

-- Forward bus transactions to the two-tile DMA fixture.

architecture rtl of peripheral_types_design is

  component peripheral_dma_dut is
    port (
      -- Clock, reset and APB4 interface signals.
      pclk    : in    std_logic;
      presetn : in    std_logic;
      psel    : in    std_logic;
      penable : in    std_logic;
      paddr   : in    std_logic_vector(31 downto 0);
      pwrite  : in    std_logic;
      pwdata  : in    std_logic_vector(31 downto 0);
      pstrb   : in    std_logic_vector(3 downto 0);
      pprot   : in    std_logic_vector(2 downto 0);
      prdata  : out   std_logic_vector(31 downto 0);
      pready  : out   std_logic;
      pslverr : out   std_logic
    );
  end component peripheral_dma_dut;

begin

  -- Connect the APB4 signals to the design under test.
  u_dut : peripheral_dma_dut
    port map (
      pclk    => pclk,
      presetn => presetn,
      psel    => psel,
      penable => penable,
      paddr   => paddr,
      pwrite  => pwrite,
      pwdata  => pwdata,
      pstrb   => pstrb,
      pprot   => pprot,
      prdata  => prdata,
      pready  => pready,
      pslverr => pslverr
    );

end architecture rtl;
