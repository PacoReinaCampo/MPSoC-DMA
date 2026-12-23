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
--              Procedures Peripheral Testbench               --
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
  use work.peripheral_wb_pkg.all;
  use work.peripheral_types_design_pkg.all;
  use work.peripheral_types_model_pkg.all;

-- Check a DMA transfer through the Wishbone register interface.

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

-- Program the DMA and verify the destination memory through bus reads.

architecture test of peripheral_types_testbench is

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
  u_dut : entity work.peripheral_types_design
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

    -- Local data for the Wishbone transfer checks.
    variable rdata : std_logic_vector(31 downto 0);
    variable done  : boolean := false;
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
    for idx in 0 to 3 loop

      bus_write(std_logic_vector(to_unsigned(16#100# + idx * 4, 32)), DMA_TEST_WORDS(idx));

    end loop;

    bus_read(x"00000100", rdata);
    -- Verify the source data by reading it back.
    a_wb_dma_mem0_readback : assert rdata = DMA_TEST_WORDS(0) report "WB DMA mem0 readback mismatch" severity failure;

    -- 2. Program DMA Entry 0 for L2R transfer
    bus_write(x"00000000", DMA_DEFAULT_CFG.laddr);
    bus_write(x"00000004", DMA_DEFAULT_CFG.size);
    bus_write(x"00000008", DMA_DEFAULT_CFG.rtile);
    bus_write(x"0000000C", DMA_DEFAULT_CFG.raddr);
    bus_write(x"00000010", DMA_DEFAULT_CFG.dir);
    bus_write(x"00000014", x"00000001");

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

    -- 4. Verify Tile 1 local RAM
    for idx in 0 to 3 loop

      bus_read(std_logic_vector(to_unsigned(16#220# + idx * 4, 32)), rdata);
      -- Check the destination word after the transfer.
      a_wb_dma_mem1 : assert rdata = DMA_TEST_WORDS(idx)
        report "WB DMA mem1[" & integer'image(idx) & "] mismatch" severity failure;

    end loop;

    report "WB DMA procedures verification PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
