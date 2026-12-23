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

-- Check a DMA transfer through the TileLink register interface.

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

-- Program the DMA and verify the destination memory through bus reads.

architecture test of peripheral_osvvm_testbench is

  -- Timing and control for the TileLink test.
  signal clk       : std_logic                              := '0';
  signal rst       : std_logic                              := '1';
  signal a_opcode  : std_logic_vector(2 downto 0)           := (others => '0');
  signal a_param   : std_logic_vector(2 downto 0)           := (others => '0');
  signal d_opcode  : std_logic_vector(2 downto 0)           := (others => '0');
  signal d_param   : std_logic_vector(2 downto 0)           := (others => '0');
  signal a_size    : std_logic_vector(TL_SZW - 1 downto 0)  := TL_SIZE_WORD;
  signal d_size    : std_logic_vector(TL_SZW - 1 downto 0)  := TL_SIZE_WORD;
  signal a_source  : std_logic_vector(TL_SRCW - 1 downto 0) := (others => '0');
  signal d_source  : std_logic_vector(TL_SRCW - 1 downto 0) := (others => '0');
  signal a_address : std_logic_vector(31 downto 0)          := (others => '0');
  signal a_data    : std_logic_vector(31 downto 0)          := (others => '0');
  signal d_data    : std_logic_vector(31 downto 0)          := (others => '0');
  signal a_mask    : std_logic_vector(TL_DBW - 1 downto 0)  := x"F";
  signal a_corrupt : std_logic                              := '0';
  signal a_valid   : std_logic                              := '0';
  signal a_ready   : std_logic                              := '0';
  signal d_sink    : std_logic                              := '0';
  signal d_denied  : std_logic                              := '0';
  signal d_corrupt : std_logic                              := '0';
  signal d_valid   : std_logic                              := '0';
  signal d_ready   : std_logic                              := '0';

begin

  clk <= not clk after 5 ns;

  -- Connect the TileLink signals to the design under test.
  u_dut : entity work.peripheral_osvvm_design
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

  -- Reset the bus and exercise transfers with checked responses.
  p_stimulus : process

    -- Record which transfer scenarios have been exercised.
    variable cov   : bus_cov_bins_t := init_bus_cov;
    variable rdata : std_logic_vector(31 downto 0);
    variable done  : boolean        := false;
    -- Hold the interface in reset before starting bus traffic.

    procedure reset_bus is
    begin

      rst <= '1'; a_valid <= '0'; d_ready <= '0';
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      rst <= '0';
      wait until falling_edge(clk);

    end procedure;

    -- Issue a TileLink write and wait for completion.

    procedure bus_write (
      -- Inputs for this TileLink transaction.
      constant ADDR : in std_logic_vector(31 downto 0);
      constant DATA : in std_logic_vector(31 downto 0)
    ) is
    begin

      wait until falling_edge(clk);
      a_opcode  <= TL_A_PUT_FULL_DATA; a_param <= "000"; a_size <= TL_SIZE_WORD; a_source <= (others => '0');
      a_address <= ADDR; a_mask <= x"F"; a_data <= DATA; a_corrupt <= '0'; a_valid <= '1'; d_ready <= '1';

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

      -- Check the write response on TileLink.
      a_tl_write : assert d_valid = '1' and d_denied = '0' report "TL write error" severity failure;
      wait until falling_edge(clk);
      d_ready <= '0';

    end procedure;

    -- Issue a TileLink read and sample the response at completion.

    procedure bus_read (
      -- Inputs for this TileLink transaction.
      constant ADDR : in std_logic_vector(31 downto 0);
      -- Return the sampled bus data to the caller.
      variable data : out std_logic_vector(31 downto 0)
    ) is
    begin

      wait until falling_edge(clk);
      a_opcode  <= TL_A_GET; a_param <= "000"; a_size <= TL_SIZE_WORD; a_source <= (others => '0');
      a_address <= ADDR; a_mask <= x"F"; a_data <= (others => '0'); a_corrupt <= '0'; a_valid <= '1'; d_ready <= '1';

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

      -- Check the read response on TileLink.
      a_tl_read : assert d_valid = '1' and d_denied = '0' report "TL read error" severity failure;
      data    := d_data;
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
    -- Verify the source data by reading it back.
    a_tl_dma_mem0_readback : assert rdata = x"11110001" report "TL DMA mem0 readback mismatch" severity failure;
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
    a_tl_dma_transfer_timeout : assert done report "TL DMA transfer timeout" severity failure;
    mark_bus_bin(cov, COV_BIN_DMA_DONE);

    -- 4. Verify Tile 1 local RAM
    bus_read(x"00000220", rdata);
    -- Check destination word 0 after the transfer.
    a_tl_dma_mem1_0 : assert rdata = x"11110001" report "TL DMA mem1[0] mismatch" severity failure;
    bus_read(x"00000224", rdata);
    -- Check destination word 1 after the transfer.
    a_tl_dma_mem1_1 : assert rdata = x"22220002" report "TL DMA mem1[1] mismatch" severity failure;
    bus_read(x"00000228", rdata);
    -- Check destination word 2 after the transfer.
    a_tl_dma_mem1_2 : assert rdata = x"33330003" report "TL DMA mem1[2] mismatch" severity failure;
    bus_read(x"0000022C", rdata);
    -- Check destination word 3 after the transfer.
    a_tl_dma_mem1_3 : assert rdata = x"44440004" report "TL DMA mem1[3] mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_MEM_VERIFY);

    -- Require all expected coverage bins before completion.
    a_tl_dma_incomplete_osvvm_coverage : assert all_bus_bins_covered(cov) report "TL DMA incomplete OSVVM coverage" severity failure;
    report "TL DMA OSVVM verification PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
