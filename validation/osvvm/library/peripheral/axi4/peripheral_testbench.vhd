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
--              OSVVM Peripheral Testbench                    --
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
use ieee.numeric_std.all;
use std.env.all;
library osvvm;
use osvvm.CoveragePkg.all;
use work.peripheral_axi4_pkg.all;
use work.peripheral_osvvm_design_pkg.all;
use work.peripheral_osvvm_model_pkg.all;

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

architecture test of peripheral_osvvm_testbench is
  signal aclk    : std_logic := '0';
  signal aresetn : std_logic := '0';
  signal awaddr, wdata, araddr, rdata : std_logic_vector(31 downto 0) := (others => '0');
  signal awprot, arprot : std_logic_vector(2 downto 0) := "000";
  signal wstrb : std_logic_vector(3 downto 0) := x"F";
  signal bresp, rresp : std_logic_vector(1 downto 0);
  signal awvalid, awready, wvalid, wready, bvalid, bready : std_logic := '0';
  signal arvalid, arready, rvalid, rready : std_logic := '0';
begin
  aclk <= not aclk after 5 ns;

  dut : entity work.peripheral_osvvm_design
    port map (
      aclk => aclk, aresetn => aresetn, awaddr => awaddr, awprot => awprot, awvalid => awvalid, awready => awready,
      wdata => wdata, wstrb => wstrb, wvalid => wvalid, wready => wready, bresp => bresp, bvalid => bvalid, bready => bready,
      araddr => araddr, arprot => arprot, arvalid => arvalid, arready => arready, rdata => rdata, rresp => rresp, rvalid => rvalid, rready => rready
    );

  stimulus : process
    variable cov   : bus_cov_bins_t := init_bus_cov;
    variable rdata : std_logic_vector(31 downto 0);
    variable done  : boolean := false;
    procedure reset_bus is
    begin
      aresetn <= '0'; awvalid <= '0'; wvalid <= '0'; bready <= '0'; arvalid <= '0'; rready <= '0';
      wait until falling_edge(aclk);
      wait until falling_edge(aclk);
      wait until falling_edge(aclk);
      aresetn <= '1';
      wait until falling_edge(aclk);
    end procedure;

    procedure bus_write(constant addr : in std_logic_vector(31 downto 0); constant data : in std_logic_vector(31 downto 0)) is
    begin
      wait until falling_edge(aclk);
      awaddr <= addr; awvalid <= '1'; wdata <= data; wstrb <= x"F"; wvalid <= '1'; bready <= '1';
      for cyc in 0 to 31 loop
        wait until rising_edge(aclk);
        wait for 1 ns;
        exit when awready = '1' and wready = '1';
      end loop;
      wait until falling_edge(aclk);
      awvalid <= '0'; wvalid <= '0';
      for cyc in 0 to 31 loop
        wait until rising_edge(aclk);
        wait for 1 ns;
        exit when bvalid = '1';
      end loop;
      assert bvalid = '1' and bresp = "00" report "AXI4 write error" severity failure;
      wait until falling_edge(aclk);
      bready <= '0';
    end procedure;

    procedure bus_read(constant addr : in std_logic_vector(31 downto 0); variable data : out std_logic_vector(31 downto 0)) is
    begin
      wait until falling_edge(aclk);
      araddr <= addr; arvalid <= '1'; rready <= '1';
      for cyc in 0 to 31 loop
        wait until rising_edge(aclk);
        wait for 1 ns;
        exit when arready = '1';
      end loop;
      wait until falling_edge(aclk);
      arvalid <= '0';
      for cyc in 0 to 31 loop
        wait until rising_edge(aclk);
        wait for 1 ns;
        exit when rvalid = '1';
      end loop;
      assert rvalid = '1' and rresp = "00" report "AXI4 read error" severity failure;
      data := rdata;
      wait until falling_edge(aclk);
      rready <= '0';
    end procedure;
  begin
    reset_bus;

    -- 1. Initialize Tile 0 local RAM
    bus_write(x"00000100", x"11110001");
    bus_write(x"00000104", x"22220002");
    bus_write(x"00000108", x"33330003");
    bus_write(x"0000010C", x"44440004");
    bus_read(x"00000100", rdata);
    assert rdata = x"11110001" report "AXI4 DMA mem0 readback mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_MEM_INIT);

    -- 2. Program DMA Entry 0 for L2R transfer
    bus_write(x"00000000", x"00000000");
    bus_write(x"00000004", x"00000004");
    bus_write(x"00000008", x"00000001");
    bus_write(x"0000000C", x"00000020");
    bus_write(x"00000010", x"00000000");
    bus_write(x"00000014", x"00000001");
    mark_bus_bin(cov, COV_BIN_DMA_CFG);

    -- 3. Poll DMA done
    done := false;
    for poll in 0 to 255 loop
      bus_read(x"00000014", rdata);
      if rdata(0) = '1' then
        done := true;
        exit;
      end if;
    end loop;
    assert done report "AXI4 DMA transfer timeout" severity failure;
    mark_bus_bin(cov, COV_BIN_DMA_DONE);

    -- 4. Verify Tile 1 local RAM
    bus_read(x"00000220", rdata);
    assert rdata = x"11110001" report "AXI4 DMA mem1[0] mismatch" severity failure;
    bus_read(x"00000224", rdata);
    assert rdata = x"22220002" report "AXI4 DMA mem1[1] mismatch" severity failure;
    bus_read(x"00000228", rdata);
    assert rdata = x"33330003" report "AXI4 DMA mem1[2] mismatch" severity failure;
    bus_read(x"0000022C", rdata);
    assert rdata = x"44440004" report "AXI4 DMA mem1[3] mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_MEM_VERIFY);

    assert all_bus_bins_covered(cov) report "AXI4 DMA incomplete OSVVM coverage" severity failure;
    report "AXI4 DMA OSVVM verification PASS" severity note;
    finish;
    wait;
  end process;
end architecture test;
