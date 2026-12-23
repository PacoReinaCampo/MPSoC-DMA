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
--              MPSoC-NoC Verification Template                               --
--              Procedures BFM Testbench                                      --
--              AMBA4 AHB-Lite Bus Interface                                  --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2022-2025 by the author(s)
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
  use work.peripheral_ahb4_pkg.all;
  use work.peripheral_types_design_pkg.all;
  use work.peripheral_types_model_pkg.all;

-- Exercise the AHB4 target against its reference model.

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

-- Drive common inputs and compare DUT and reference responses.

architecture test of peripheral_types_testbench is

  -- Timing and control for the AHB4 test.
  signal hclk      : std_logic                     := '0';
  signal hresetn   : std_logic                     := '0';
  signal hsel      : std_logic                     := '0';
  signal haddr     : std_logic_vector(31 downto 0) := (others => '0');
  signal hwdata    : std_logic_vector(31 downto 0) := (others => '0');
  signal hwrite    : std_logic                     := '0';
  signal hsize     : std_logic_vector(2 downto 0)  := HSIZE_WORD;
  signal hburst    : std_logic_vector(2 downto 0)  := HBURST_SINGLE;
  signal hprot     : std_logic_vector(3 downto 0)  := HPROT_DATA;
  signal htrans    : std_logic_vector(1 downto 0)  := HTRANS_IDLE;
  signal hmastlock : std_logic                     := '0';
  signal hready    : std_logic                     := '1';

  -- AHB4 read data and response status.
  signal hrdata_dut    : std_logic_vector(31 downto 0);
  signal hrdata_ref    : std_logic_vector(31 downto 0);
  signal hreadyout_dut : std_logic;
  signal hreadyout_ref : std_logic;
  signal hresp_dut     : std_logic;
  signal hresp_ref     : std_logic;

begin

  hclk   <= not hclk after 5 ns;
  hready <= hreadyout_dut;

  -- Connect the AHB4 signals to the design under test.
  u_dut : entity work.peripheral_types_design
    port map (
      hclk      => hclk,
      hresetn   => hresetn,
      hsel      => hsel,
      haddr     => haddr,
      hwdata    => hwdata,
      hwrite    => hwrite,
      hsize     => hsize,
      hburst    => hburst,
      hprot     => hprot,
      htrans    => htrans,
      hmastlock => hmastlock,
      hready    => hready,
      hrdata    => hrdata_dut,
      hreadyout => hreadyout_dut,
      hresp     => hresp_dut
    );

  -- Feed the same bus traffic to the independent reference target.
  u_model : entity work.peripheral_types_model
    port map (
      hclk      => hclk,
      hresetn   => hresetn,
      hsel      => hsel,
      haddr     => haddr,
      hwdata    => hwdata,
      hwrite    => hwrite,
      hsize     => hsize,
      hburst    => hburst,
      hprot     => hprot,
      htrans    => htrans,
      hmastlock => hmastlock,
      hready    => hready,
      hrdata    => hrdata_ref,
      hreadyout => hreadyout_ref,
      hresp     => hresp_ref
    );

  -- Reset the bus and exercise transfers with checked responses.
  p_stimulus : process

    -- Hold the interface in reset before starting bus traffic.

    procedure reset_bus is
    begin

      hresetn <= '0';
      hsel    <= '0';
      htrans  <= HTRANS_IDLE;
      hwrite  <= '0';
      haddr   <= (others => '0');
      hwdata  <= (others => '0');
      hsize   <= HSIZE_WORD;
      wait until falling_edge(hclk);
      wait until falling_edge(hclk);
      hresetn <= '1';
      wait until falling_edge(hclk);

    end procedure;

    -- Issue an AHB4 write and wait for completion.

    procedure ahb_write (
      -- Inputs for this AHB4 transaction.
      constant ADDR     : in std_logic_vector(31 downto 0);
      constant SIZE     : in std_logic_vector(2 downto 0);
      constant DATA     : in std_logic_vector(31 downto 0);
      constant EXP_RESP : in std_logic
    ) is
    begin

      wait until falling_edge(hclk);
      hsel   <= '1';
      htrans <= HTRANS_NONSEQ;
      hwrite <= '1';
      haddr  <= ADDR;
      hsize  <= SIZE;
      wait until rising_edge(hclk);
      -- Data phase
      wait until falling_edge(hclk);
      hsel   <= '0';
      htrans <= HTRANS_IDLE;
      hwrite <= '0';
      hwdata <= DATA;
      wait until rising_edge(hclk);

      while hreadyout_dut /= '1' loop

        -- Match wait states to the reference target.
        a_ahb4_hreadyout : assert hreadyout_dut = hreadyout_ref report "AHB4 hreadyout mismatch" severity failure;
        wait until rising_edge(hclk);

      end loop;

      check_ahb4_word("write", false, hrdata_dut, hrdata_ref, x"00000000", hresp_dut, hresp_ref, EXP_RESP);
      wait until falling_edge(hclk);

    end procedure;

    -- Issue an AHB4 read and sample the response at completion.

    procedure ahb_read (
      -- Inputs for this AHB4 transaction.
      constant ADDR     : in std_logic_vector(31 downto 0);
      constant SIZE     : in std_logic_vector(2 downto 0);
      constant EXP_DATA : in std_logic_vector(31 downto 0);
      constant EXP_RESP : in std_logic
    ) is
    begin

      wait until falling_edge(hclk);
      hsel   <= '1';
      htrans <= HTRANS_NONSEQ;
      hwrite <= '0';
      haddr  <= ADDR;
      hsize  <= SIZE;
      wait until rising_edge(hclk);
      -- Data phase
      wait until falling_edge(hclk);
      hsel   <= '0';
      htrans <= HTRANS_IDLE;
      wait until rising_edge(hclk);

      while hreadyout_dut /= '1' loop

        -- Match wait states to the reference target.
        a_ahb4_hreadyout : assert hreadyout_dut = hreadyout_ref report "AHB4 hreadyout mismatch" severity failure;
        wait until rising_edge(hclk);

      end loop;

      check_ahb4_word("read", true, hrdata_dut, hrdata_ref, EXP_DATA, hresp_dut, hresp_ref, EXP_RESP);
      wait until falling_edge(hclk);

    end procedure;

  begin

    reset_bus;
    ahb_write(x"00000004", HSIZE_WORD,  x"12345678", HRESP_OKAY);
    ahb_write(x"00000008", HSIZE_WORD,  x"96A55A69", HRESP_OKAY);
    ahb_read (x"00000004", HSIZE_WORD,  x"12345678", HRESP_OKAY);
    ahb_read (x"00000008", HSIZE_WORD,  x"96A55A69", HRESP_OKAY);
    -- Sub-word writes (byte & halfword)
    ahb_write(x"00000005", HSIZE_BYTE,  x"0000EF00", HRESP_OKAY);
    ahb_read (x"00000004", HSIZE_WORD,  x"1234EF78", HRESP_OKAY);
    ahb_write(x"0000000A", HSIZE_HWORD, x"BEEF0000", HRESP_OKAY);
    ahb_read (x"00000008", HSIZE_WORD,  x"BEEF5A69", HRESP_OKAY);
    -- Out-of-range error response check
    ahb_read (x"00000400", HSIZE_WORD,  x"00000000", HRESP_ERROR);
    report "Peripheral procedures AHB4 template PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
