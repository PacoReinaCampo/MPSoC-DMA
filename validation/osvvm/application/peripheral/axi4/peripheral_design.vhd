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
--              AMBA4 AXI4-Lite Bus Interface                 --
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
use work.peripheral_axi4_pkg.all;

package peripheral_osvvm_design_pkg is
  component peripheral_osvvm_design is
    port (
    aclk    : in  std_logic;
    aresetn : in  std_logic;
    awaddr  : in  std_logic_vector(31 downto 0);
    awprot  : in  std_logic_vector(2 downto 0);
    awvalid : in  std_logic;
    awready : out std_logic;
    wdata   : in  std_logic_vector(31 downto 0);
    wstrb   : in  std_logic_vector(3 downto 0);
    wvalid  : in  std_logic;
    wready  : out std_logic;
    bresp   : out std_logic_vector(1 downto 0);
    bvalid  : out std_logic;
    bready  : in  std_logic;
    araddr  : in  std_logic_vector(31 downto 0);
    arprot  : in  std_logic_vector(2 downto 0);
    arvalid : in  std_logic;
    arready : out std_logic;
    rdata   : out std_logic_vector(31 downto 0);
    rresp   : out std_logic_vector(1 downto 0);
    rvalid  : out std_logic;
    rready  : in  std_logic
    );
  end component peripheral_osvvm_design;
end package peripheral_osvvm_design_pkg;

library ieee;
use ieee.std_logic_1164.all;
use work.peripheral_axi4_pkg.all;

entity peripheral_osvvm_design is
  port (
    aclk    : in  std_logic;
    aresetn : in  std_logic;
    awaddr  : in  std_logic_vector(31 downto 0);
    awprot  : in  std_logic_vector(2 downto 0);
    awvalid : in  std_logic;
    awready : out std_logic;
    wdata   : in  std_logic_vector(31 downto 0);
    wstrb   : in  std_logic_vector(3 downto 0);
    wvalid  : in  std_logic;
    wready  : out std_logic;
    bresp   : out std_logic_vector(1 downto 0);
    bvalid  : out std_logic;
    bready  : in  std_logic;
    araddr  : in  std_logic_vector(31 downto 0);
    arprot  : in  std_logic_vector(2 downto 0);
    arvalid : in  std_logic;
    arready : out std_logic;
    rdata   : out std_logic_vector(31 downto 0);
    rresp   : out std_logic_vector(1 downto 0);
    rvalid  : out std_logic;
    rready  : in  std_logic
  );
end entity peripheral_osvvm_design;

architecture rtl of peripheral_osvvm_design is
  component peripheral_dma_dut is
    port (
    aclk    : in  std_logic;
    aresetn : in  std_logic;
    awaddr  : in  std_logic_vector(31 downto 0);
    awprot  : in  std_logic_vector(2 downto 0);
    awvalid : in  std_logic;
    awready : out std_logic;
    wdata   : in  std_logic_vector(31 downto 0);
    wstrb   : in  std_logic_vector(3 downto 0);
    wvalid  : in  std_logic;
    wready  : out std_logic;
    bresp   : out std_logic_vector(1 downto 0);
    bvalid  : out std_logic;
    bready  : in  std_logic;
    araddr  : in  std_logic_vector(31 downto 0);
    arprot  : in  std_logic_vector(2 downto 0);
    arvalid : in  std_logic;
    arready : out std_logic;
    rdata   : out std_logic_vector(31 downto 0);
    rresp   : out std_logic_vector(1 downto 0);
    rvalid  : out std_logic;
    rready  : in  std_logic
    );
  end component peripheral_dma_dut;
begin
  dut : peripheral_dma_dut
    port map (
      aclk => aclk, aresetn => aresetn, awaddr => awaddr, awprot => awprot, awvalid => awvalid, awready => awready,
      wdata => wdata, wstrb => wstrb, wvalid => wvalid, wready => wready, bresp => bresp, bvalid => bvalid, bready => bready,
      araddr => araddr, arprot => arprot, arvalid => arvalid, arready => arready, rdata => rdata, rresp => rresp, rvalid => rvalid, rready => rready
    );
end architecture rtl;
