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
--              WishBone B4 Bus Interface                     --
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
  use work.peripheral_wb_pkg.all;
  use work.peripheral_osvvm_design_pkg.all;
  use work.peripheral_osvvm_model_pkg.all;

-- Check a DMA transfer through the Wishbone register interface.

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

-- Program the DMA and verify the destination memory through bus reads.

architecture test of peripheral_osvvm_testbench is

  -- Timing and control for the Wishbone test.
  signal wb_clk_i : std_logic                     := '0';
  signal wb_rst_i : std_logic                     := '1';
  signal wb_adr_i : std_logic_vector(31 downto 0) := (others => '0');
  signal wb_dat_i : std_logic_vector(31 downto 0) := (others => '0');
  signal wb_sel_i : std_logic_vector(3 downto 0)  := x"F";
  signal wb_we_i  : std_logic                     := '0';
  signal wb_cyc_i : std_logic                     := '0';
  signal wb_stb_i : std_logic                     := '0';
  signal wb_cti_i : std_logic_vector(2 downto 0)  := "000";
  signal wb_bte_i : std_logic_vector(1 downto 0)  := "00";
  signal wb_dat_o : std_logic_vector(31 downto 0);
  signal wb_ack_o : std_logic;
  signal wb_err_o : std_logic;
  signal wb_rty_o : std_logic;

begin

  wb_clk_i <= not wb_clk_i after 5 ns;

  -- Connect the Wishbone signals to the design under test.
  u_dut : entity work.peripheral_osvvm_design
    port map (
      wb_clk_i => wb_clk_i,
      wb_rst_i => wb_rst_i,
      wb_adr_i => wb_adr_i,
      wb_dat_i => wb_dat_i,
      wb_sel_i => wb_sel_i,
      wb_we_i  => wb_we_i,
      wb_cyc_i => wb_cyc_i,
      wb_stb_i => wb_stb_i,
      wb_cti_i => wb_cti_i,
      wb_bte_i => wb_bte_i,
      wb_dat_o => wb_dat_o,
      wb_ack_o => wb_ack_o,
      wb_err_o => wb_err_o,
      wb_rty_o => wb_rty_o
    );

  -- Reset the bus and exercise transfers with checked responses.
  p_stimulus : process

    -- Record which transfer scenarios have been exercised.
    variable cov   : bus_cov_bins_t := init_bus_cov;
    variable rdata : std_logic_vector(31 downto 0);
    variable done  : boolean        := false;
    -- Hold the interface in reset before starting bus traffic.

    procedure reset_bus is
    begin

      wb_rst_i <= '1'; wb_cyc_i <= '0'; wb_stb_i <= '0'; wb_we_i <= '0';
      wait until falling_edge(wb_clk_i);
      wait until falling_edge(wb_clk_i);
      wait until falling_edge(wb_clk_i);
      wb_rst_i <= '0';
      wait until falling_edge(wb_clk_i);

    end procedure;

    -- Issue a Wishbone write and wait for completion.

    procedure bus_write (
      -- Inputs for this Wishbone transaction.
      constant ADDR : in std_logic_vector(31 downto 0);
      constant DATA : in std_logic_vector(31 downto 0)
    ) is
    begin

      wait until falling_edge(wb_clk_i);
      wb_adr_i <= ADDR; wb_dat_i <= DATA; wb_sel_i <= x"F"; wb_we_i <= '1'; wb_cyc_i <= '1'; wb_stb_i <= '1';

      for cyc in 0 to 31 loop

        wait until rising_edge(wb_clk_i);
        wait for 1 ns;
        exit when wb_ack_o = '1' or wb_err_o = '1';

      end loop;

      -- Check the write response on Wishbone.
      a_wb_write : assert wb_ack_o = '1' and wb_err_o = '0' report "WB write error" severity failure;
      wait until falling_edge(wb_clk_i);
      wb_cyc_i <= '0'; wb_stb_i <= '0'; wb_we_i <= '0';

    end procedure;

    -- Issue a Wishbone read and sample the response at completion.

    procedure bus_read (
      -- Inputs for this Wishbone transaction.
      constant ADDR : in std_logic_vector(31 downto 0);
      -- Return the sampled bus data to the caller.
      variable data : out std_logic_vector(31 downto 0)
    ) is
    begin

      wait until falling_edge(wb_clk_i);
      wb_adr_i <= ADDR; wb_dat_i <= (others => '0'); wb_sel_i <= x"F"; wb_we_i <= '0'; wb_cyc_i <= '1'; wb_stb_i <= '1';

      for cyc in 0 to 31 loop

        wait until rising_edge(wb_clk_i);
        wait for 1 ns;
        exit when wb_ack_o = '1' or wb_err_o = '1';

      end loop;

      -- Check the read response on Wishbone.
      a_wb_read : assert wb_ack_o = '1' and wb_err_o = '0' report "WB read error" severity failure;
      data     := wb_dat_o;
      wait until falling_edge(wb_clk_i);
      wb_cyc_i <= '0'; wb_stb_i <= '0';

    end procedure;

  begin

    reset_bus;

    -- 1. Initialize Tile 0 local RAM
    bus_write(x"00000100", x"11110001");
    bus_write(x"00000104", x"22220002");
    bus_write(x"00000108", x"33330003");
    bus_write(x"0000010C", x"44440004");
    bus_read(x"00000100", rdata);
    -- Verify the source data by reading it back.
    a_wb_dma_mem0_readback : assert rdata = x"11110001" report "WB DMA mem0 readback mismatch" severity failure;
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

    -- Bound the wait for DMA completion.
    a_wb_dma_transfer_timeout : assert done report "WB DMA transfer timeout" severity failure;
    mark_bus_bin(cov, COV_BIN_DMA_DONE);

    -- 4. Verify Tile 1 local RAM
    bus_read(x"00000220", rdata);
    -- Check destination word 0 after the transfer.
    a_wb_dma_mem1_0 : assert rdata = x"11110001" report "WB DMA mem1[0] mismatch" severity failure;
    bus_read(x"00000224", rdata);
    -- Check destination word 1 after the transfer.
    a_wb_dma_mem1_1 : assert rdata = x"22220002" report "WB DMA mem1[1] mismatch" severity failure;
    bus_read(x"00000228", rdata);
    -- Check destination word 2 after the transfer.
    a_wb_dma_mem1_2 : assert rdata = x"33330003" report "WB DMA mem1[2] mismatch" severity failure;
    bus_read(x"0000022C", rdata);
    -- Check destination word 3 after the transfer.
    a_wb_dma_mem1_3 : assert rdata = x"44440004" report "WB DMA mem1[3] mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_MEM_VERIFY);

    -- Require all expected coverage bins before completion.
    a_wb_dma_incomplete_osvvm_coverage : assert all_bus_bins_covered(cov) report "WB DMA incomplete OSVVM coverage" severity failure;
    report "WB DMA OSVVM verification PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
