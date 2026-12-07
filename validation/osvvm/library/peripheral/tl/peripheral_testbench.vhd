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
use ieee.numeric_std.all;
use std.env.all;
library osvvm;
use osvvm.CoveragePkg.all;
use work.peripheral_tl_pkg.all;
use work.peripheral_osvvm_design_pkg.all;
use work.peripheral_osvvm_model_pkg.all;

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

architecture test of peripheral_osvvm_testbench is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal a_opcode, a_param, d_opcode, d_param : std_logic_vector(2 downto 0) := (others => '0');
  signal a_size, d_size : std_logic_vector(TL_SZW-1 downto 0) := TL_SIZE_WORD;
  signal a_source, d_source : std_logic_vector(TL_SRCW-1 downto 0) := (others => '0');
  signal a_address, a_data, d_data : std_logic_vector(31 downto 0) := (others => '0');
  signal a_mask : std_logic_vector(TL_DBW-1 downto 0) := x"F";
  signal a_corrupt, a_valid, a_ready, d_sink, d_denied, d_corrupt, d_valid, d_ready : std_logic := '0';
begin
  clk <= not clk after 5 ns;

  dut : entity work.peripheral_osvvm_design
    port map (
      clk => clk, rst => rst, a_opcode => a_opcode, a_param => a_param, a_size => a_size, a_source => a_source,
      a_address => a_address, a_mask => a_mask, a_data => a_data, a_corrupt => a_corrupt, a_valid => a_valid, a_ready => a_ready,
      d_opcode => d_opcode, d_param => d_param, d_size => d_size, d_source => d_source, d_sink => d_sink, d_denied => d_denied,
      d_data => d_data, d_corrupt => d_corrupt, d_valid => d_valid, d_ready => d_ready
    );

  stimulus : process
    variable cov   : bus_cov_bins_t := init_bus_cov;
    variable rdata : std_logic_vector(31 downto 0);
    variable done  : boolean := false;
    procedure reset_bus is
    begin
      rst <= '1'; a_valid <= '0'; d_ready <= '0';
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      rst <= '0';
      wait until falling_edge(clk);
    end procedure;

    procedure bus_write(constant addr : in std_logic_vector(31 downto 0); constant data : in std_logic_vector(31 downto 0)) is
    begin
      wait until falling_edge(clk);
      a_opcode <= TL_A_PUT_FULL_DATA; a_param <= "000"; a_size <= TL_SIZE_WORD; a_source <= (others => '0');
      a_address <= addr; a_mask <= x"F"; a_data <= data; a_corrupt <= '0'; a_valid <= '1'; d_ready <= '1';
      for cyc in 0 to 31 loop
        wait until rising_edge(clk);
        wait for 1 ns;
        exit when a_ready = '1';
      end loop;
      wait until falling_edge(clk);
      a_valid <= '0';
      for cyc in 0 to 31 loop
        wait until rising_edge(clk);
        wait for 1 ns;
        exit when d_valid = '1';
      end loop;
      assert d_valid = '1' and d_denied = '0' report "TL write error" severity failure;
      wait until falling_edge(clk);
      d_ready <= '0';
    end procedure;

    procedure bus_read(constant addr : in std_logic_vector(31 downto 0); variable data : out std_logic_vector(31 downto 0)) is
    begin
      wait until falling_edge(clk);
      a_opcode <= TL_A_GET; a_param <= "000"; a_size <= TL_SIZE_WORD; a_source <= (others => '0');
      a_address <= addr; a_mask <= x"F"; a_data <= (others => '0'); a_corrupt <= '0'; a_valid <= '1'; d_ready <= '1';
      for cyc in 0 to 31 loop
        wait until rising_edge(clk);
        wait for 1 ns;
        exit when a_ready = '1';
      end loop;
      wait until falling_edge(clk);
      a_valid <= '0';
      for cyc in 0 to 31 loop
        wait until rising_edge(clk);
        wait for 1 ns;
        exit when d_valid = '1';
      end loop;
      assert d_valid = '1' and d_denied = '0' report "TL read error" severity failure;
      data := d_data;
      wait until falling_edge(clk);
      d_ready <= '0';
    end procedure;
  begin
    reset_bus;

    -- 1. Initialize Tile 0 local RAM
    bus_write(x"00000100", x"11110001");
    bus_write(x"00000104", x"22220002");
    bus_write(x"00000108", x"33330003");
    bus_write(x"0000010C", x"44440004");
    bus_read(x"00000100", rdata);
    assert rdata = x"11110001" report "TL DMA mem0 readback mismatch" severity failure;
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
    assert done report "TL DMA transfer timeout" severity failure;
    mark_bus_bin(cov, COV_BIN_DMA_DONE);

    -- 4. Verify Tile 1 local RAM
    bus_read(x"00000220", rdata);
    assert rdata = x"11110001" report "TL DMA mem1[0] mismatch" severity failure;
    bus_read(x"00000224", rdata);
    assert rdata = x"22220002" report "TL DMA mem1[1] mismatch" severity failure;
    bus_read(x"00000228", rdata);
    assert rdata = x"33330003" report "TL DMA mem1[2] mismatch" severity failure;
    bus_read(x"0000022C", rdata);
    assert rdata = x"44440004" report "TL DMA mem1[3] mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_MEM_VERIFY);

    assert all_bus_bins_covered(cov) report "TL DMA incomplete OSVVM coverage" severity failure;
    report "TL DMA OSVVM verification PASS" severity note;
    finish;
    wait;
  end process;
end architecture test;
