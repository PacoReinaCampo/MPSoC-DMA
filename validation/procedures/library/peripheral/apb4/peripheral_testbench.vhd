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
use work.peripheral_apb4_pkg.all;
use work.peripheral_types_design_pkg.all;
use work.peripheral_types_model_pkg.all;

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

architecture test of peripheral_types_testbench is
  signal pclk    : std_logic := '0';
  signal presetn : std_logic := '0';
  signal psel    : std_logic := '0';
  signal penable : std_logic := '0';
  signal paddr   : std_logic_vector(31 downto 0) := (others => '0');
  signal pwrite  : std_logic := '0';
  signal pwdata  : std_logic_vector(31 downto 0) := (others => '0');
  signal pstrb   : std_logic_vector(3 downto 0)  := x"F";
  signal pprot   : std_logic_vector(2 downto 0)  := "000";
  signal prdata  : std_logic_vector(31 downto 0);
  signal pready, pslverr : std_logic;
begin
  pclk <= not pclk after 5 ns;

  dut : entity work.peripheral_types_design
    port map (
      pclk => pclk, presetn => presetn, psel => psel, penable => penable, paddr => paddr,
      pwrite => pwrite, pwdata => pwdata, pstrb => pstrb, pprot => pprot,
      prdata => prdata, pready => pready, pslverr => pslverr
    );

  stimulus : process
    variable rdata : std_logic_vector(31 downto 0);
    variable done  : boolean := false;
    procedure reset_bus is
    begin
      presetn <= '0'; psel <= '0'; penable <= '0'; pwrite <= '0';
      wait until falling_edge(pclk);
      wait until falling_edge(pclk);
      wait until falling_edge(pclk);
      presetn <= '1';
      wait until falling_edge(pclk);
    end procedure;

    procedure bus_write(constant addr : in std_logic_vector(31 downto 0); constant data : in std_logic_vector(31 downto 0)) is
    begin
      wait until falling_edge(pclk);
      psel <= '1'; penable <= '0'; paddr <= addr; pwrite <= '1'; pwdata <= data; pstrb <= x"F";
      wait until rising_edge(pclk);
      wait until falling_edge(pclk);
      penable <= '1';
      for cyc in 0 to 31 loop
        wait until rising_edge(pclk);
        wait for 1 ns;
        exit when pready = '1';
      end loop;
      assert pready = '1' and pslverr = '0' report "APB4 write error" severity failure;
      wait until falling_edge(pclk);
      psel <= '0'; penable <= '0'; pwrite <= '0';
    end procedure;

    procedure bus_read(constant addr : in std_logic_vector(31 downto 0); variable data : out std_logic_vector(31 downto 0)) is
    begin
      wait until falling_edge(pclk);
      psel <= '1'; penable <= '0'; paddr <= addr; pwrite <= '0'; pwdata <= (others => '0'); pstrb <= x"0";
      wait until rising_edge(pclk);
      wait until falling_edge(pclk);
      penable <= '1';
      for cyc in 0 to 31 loop
        wait until rising_edge(pclk);
        wait for 1 ns;
        exit when pready = '1';
      end loop;
      assert pready = '1' and pslverr = '0' report "APB4 read error" severity failure;
      data := prdata;
      wait until falling_edge(pclk);
      psel <= '0'; penable <= '0';
    end procedure;
  begin
    reset_bus;

    -- 1. Initialize Tile 0 local RAM
    for idx in 0 to 3 loop
      bus_write(std_logic_vector(to_unsigned(16#100# + idx * 4, 32)), DMA_TEST_WORDS(idx));
    end loop;
    bus_read(x"00000100", rdata);
    assert rdata = DMA_TEST_WORDS(0) report "APB4 DMA mem0 readback mismatch" severity failure;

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
    assert done report "APB4 DMA transfer timeout" severity failure;

    -- 4. Verify Tile 1 local RAM
    for idx in 0 to 3 loop
      bus_read(std_logic_vector(to_unsigned(16#220# + idx * 4, 32)), rdata);
      assert rdata = DMA_TEST_WORDS(idx)
        report "APB4 DMA mem1[" & integer'image(idx) & "] mismatch" severity failure;
    end loop;

    report "APB4 DMA procedures verification PASS" severity note;
    finish;
    wait;
  end process;
end architecture test;
