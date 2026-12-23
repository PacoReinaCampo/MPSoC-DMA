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
  use ieee.numeric_std.all;
  use std.env.all;

library osvvm;
  use osvvm.CoveragePkg.all;
  use work.peripheral_apb4_pkg.all;
  use work.peripheral_osvvm_design_pkg.all;
  use work.peripheral_osvvm_model_pkg.all;

-- Check a DMA transfer through the APB4 register interface.

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

-- Program the DMA and verify the destination memory through bus reads.

architecture test of peripheral_osvvm_testbench is

  -- Timing and control for the APB4 test.
  signal pclk    : std_logic                     := '0';
  signal presetn : std_logic                     := '0';
  signal psel    : std_logic                     := '0';
  signal penable : std_logic                     := '0';
  signal paddr   : std_logic_vector(31 downto 0) := (others => '0');
  signal pwrite  : std_logic                     := '0';
  signal pwdata  : std_logic_vector(31 downto 0) := (others => '0');
  signal pstrb   : std_logic_vector(3 downto 0)  := x"F";
  signal pprot   : std_logic_vector(2 downto 0)  := "000";
  signal prdata  : std_logic_vector(31 downto 0);
  signal pready  : std_logic;
  signal pslverr : std_logic;

begin

  pclk <= not pclk after 5 ns;

  -- Connect the APB4 signals to the design under test.
  u_dut : entity work.peripheral_osvvm_design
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

  -- Reset the bus and exercise transfers with checked responses.
  p_stimulus : process

    -- Record which transfer scenarios have been exercised.
    variable cov   : bus_cov_bins_t := init_bus_cov;
    variable rdata : std_logic_vector(31 downto 0);
    variable done  : boolean        := false;
    -- Hold the interface in reset before starting bus traffic.

    procedure reset_bus is
    begin

      presetn <= '0'; psel <= '0'; penable <= '0'; pwrite <= '0';
      wait until falling_edge(pclk);
      wait until falling_edge(pclk);
      wait until falling_edge(pclk);
      presetn <= '1';
      wait until falling_edge(pclk);

    end procedure;

    -- Issue an APB4 write and wait for completion.

    procedure bus_write (
      -- Inputs for this APB4 transaction.
      constant ADDR : in std_logic_vector(31 downto 0);
      constant DATA : in std_logic_vector(31 downto 0)
    ) is
    begin

      wait until falling_edge(pclk);
      psel    <= '1'; penable <= '0'; paddr <= ADDR; pwrite <= '1'; pwdata <= DATA; pstrb <= x"F";
      wait until rising_edge(pclk);
      wait until falling_edge(pclk);
      penable <= '1';

      for cyc in 0 to 31 loop

        wait until rising_edge(pclk);
        wait for 1 ns;
        exit when pready = '1';

      end loop;

      -- Check the write response on APB4.
      a_apb4_write : assert pready = '1' and pslverr = '0' report "APB4 write error" severity failure;
      wait until falling_edge(pclk);
      psel <= '0'; penable <= '0'; pwrite <= '0';

    end procedure;

    -- Issue an APB4 read and sample the response at completion.

    procedure bus_read (
      -- Inputs for this APB4 transaction.
      constant ADDR : in std_logic_vector(31 downto 0);
      -- Return the sampled bus data to the caller.
      variable data : out std_logic_vector(31 downto 0)
    ) is
    begin

      wait until falling_edge(pclk);
      psel    <= '1'; penable <= '0'; paddr <= ADDR; pwrite <= '0'; pwdata <= (others => '0'); pstrb <= x"0";
      wait until rising_edge(pclk);
      wait until falling_edge(pclk);
      penable <= '1';

      for cyc in 0 to 31 loop

        wait until rising_edge(pclk);
        wait for 1 ns;
        exit when pready = '1';

      end loop;

      -- Check the read response on APB4.
      a_apb4_read : assert pready = '1' and pslverr = '0' report "APB4 read error" severity failure;
      data := prdata;
      wait until falling_edge(pclk);
      psel <= '0'; penable <= '0';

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
    a_apb4_dma_mem0_readback : assert rdata = x"11110001" report "APB4 DMA mem0 readback mismatch" severity failure;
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
    a_apb4_dma_transfer_timeout : assert done report "APB4 DMA transfer timeout" severity failure;
    mark_bus_bin(cov, COV_BIN_DMA_DONE);

    -- 4. Verify Tile 1 local RAM
    bus_read(x"00000220", rdata);
    -- Check destination word 0 after the transfer.
    a_apb4_dma_mem1_0 : assert rdata = x"11110001" report "APB4 DMA mem1[0] mismatch" severity failure;
    bus_read(x"00000224", rdata);
    -- Check destination word 1 after the transfer.
    a_apb4_dma_mem1_1 : assert rdata = x"22220002" report "APB4 DMA mem1[1] mismatch" severity failure;
    bus_read(x"00000228", rdata);
    -- Check destination word 2 after the transfer.
    a_apb4_dma_mem1_2 : assert rdata = x"33330003" report "APB4 DMA mem1[2] mismatch" severity failure;
    bus_read(x"0000022C", rdata);
    -- Check destination word 3 after the transfer.
    a_apb4_dma_mem1_3 : assert rdata = x"44440004" report "APB4 DMA mem1[3] mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_MEM_VERIFY);

    -- Require all expected coverage bins before completion.
    a_apb4_dma_incomplete_osvvm_coverage : assert all_bus_bins_covered(cov) report "APB4 DMA incomplete OSVVM coverage" severity failure;
    report "APB4 DMA OSVVM verification PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
