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
--              Peripheral DMA DUT Wrapper                    --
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
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_apb4_pkg.all;

-- Expose the two-tile DMA fixture on the APB4 bus.

entity peripheral_dma_dut is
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
end entity peripheral_dma_dut;

-- Connect local memories and route packets between the two DMA tiles.

architecture rtl of peripheral_dma_dut is

  -- Words indexed by the decoded bus address.

  type mem_t is array (0 to 63) of std_logic_vector(31 downto 0);

  -- Separate local RAM arrays for the two tiles.
  signal mem0 : mem_t := (others => (others => '0'));
  signal mem1 : mem_t := (others => (others => '0'));
  signal rst  : std_logic;

  -- Request and response paths between the DMA tiles.
  signal req_flit_01   : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal res_flit_10   : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal req_valid_01  : std_logic;
  signal req_ready_01  : std_logic;
  signal res_valid_10  : std_logic;
  signal res_ready_10  : std_logic;
  signal unused_flit_0 : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal unused_flit_1 : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal unused_v0     : std_logic;
  signal unused_v1     : std_logic;
  signal unused_r0     : std_logic;
  signal unused_r1     : std_logic;
  signal irq0          : std_logic_vector(3 downto 0);
  signal irq1          : std_logic_vector(3 downto 0);

  -- Select the local memory or DMA register interface.
  signal sel_dma         : std_logic;
  signal sel_mem0        : std_logic;
  signal sel_mem1        : std_logic;
  signal sel_err         : std_logic;
  signal dma0_psel       : std_logic;
  signal dma0_penable    : std_logic;
  signal dma0_if_prdata  : std_logic_vector(31 downto 0);
  signal dma0_if_pready  : std_logic;
  signal dma0_if_pslverr : std_logic;

  -- Bus connections for the two DMA masters.
  signal m0_psel    : std_logic;
  signal m0_penable : std_logic;
  signal m0_pwrite  : std_logic;
  signal m0_pready  : std_logic;
  signal m1_psel    : std_logic;
  signal m1_penable : std_logic;
  signal m1_pwrite  : std_logic;
  signal m1_pready  : std_logic;
  signal m0_paddr   : std_logic_vector(31 downto 0);
  signal m0_pwdata  : std_logic_vector(31 downto 0);
  signal m0_prdata  : std_logic_vector(31 downto 0);
  signal m1_paddr   : std_logic_vector(31 downto 0);
  signal m1_pwdata  : std_logic_vector(31 downto 0);
  signal m1_prdata  : std_logic_vector(31 downto 0);
  signal m0_pstrb   : std_logic_vector(3 downto 0);
  signal m1_pstrb   : std_logic_vector(3 downto 0);
  signal m0_pprot   : std_logic_vector(2 downto 0);
  signal m1_pprot   : std_logic_vector(2 downto 0);

begin

  rst      <= not presetn;
  sel_dma  <= '1' when paddr(11 downto 8) = x"0" else '0';
  sel_mem0 <= '1' when paddr(11 downto 8) = x"1" else '0';
  sel_mem1 <= '1' when paddr(11 downto 8) = x"2" else '0';
  sel_err  <= not (sel_dma or sel_mem0 or sel_mem1);

  dma0_psel    <= psel and sel_dma;
  dma0_penable <= penable and sel_dma;

  m0_prdata <= mem0(to_integer(unsigned(m0_paddr(7 downto 2))));
  m0_pready <= m0_psel and m0_penable;
  m1_prdata <= mem1(to_integer(unsigned(m1_paddr(7 downto 2))));
  m1_pready <= m1_psel and m1_penable;

  -- Service the two tile memories and clear their contents on reset.
  p_tile_memory : process (pclk)
  begin

    if rising_edge(pclk) then
      if rst = '1' then
        mem0 <= (others => (others => '0'));
        mem1 <= (others => (others => '0'));
      else
        if psel = '1' and penable = '1' and pwrite = '1' and sel_mem0 = '1' then
          mem0(to_integer(unsigned(paddr(7 downto 2)))) <= pwdata;
        elsif m0_psel = '1' and m0_penable = '1' and m0_pwrite = '1' then
          mem0(to_integer(unsigned(m0_paddr(7 downto 2)))) <= m0_pwdata;
        end if;

        if psel = '1' and penable = '1' and pwrite = '1' and sel_mem1 = '1' then
          mem1(to_integer(unsigned(paddr(7 downto 2)))) <= pwdata;
        elsif m1_psel = '1' and m1_penable = '1' and m1_pwrite = '1' then
          mem1(to_integer(unsigned(m1_paddr(7 downto 2)))) <= m1_pwdata;
        end if;
      end if;
    end if;

  end process p_tile_memory;

  prdata  <= dma0_if_prdata when sel_dma = '1' else
             mem0(to_integer(unsigned(paddr(7 downto 2)))) when sel_mem0 = '1' else
             mem1(to_integer(unsigned(paddr(7 downto 2)))) when sel_mem1 = '1' else
             (others => '0');
  pready  <= dma0_if_pready when sel_dma = '1' else (psel and penable);
  pslverr <= dma0_if_pslverr when sel_dma = '1' else (psel and penable and sel_err);

  -- Connect DMA tile 0 to its local memory and peer.
  u_dma_tile0 : entity work.peripheral_dma_top_apb4
    generic map (TILEID => 0)
    port map (
      clk               => pclk,
      rst               => rst,
      noc_in_req_flit   => (others => '0'),
      noc_in_req_valid  => '0',
      noc_in_req_ready  => unused_r0,
      noc_in_res_flit   => res_flit_10,
      noc_in_res_valid  => res_valid_10,
      noc_in_res_ready  => res_ready_10,
      noc_out_req_flit  => req_flit_01,
      noc_out_req_valid => req_valid_01,
      noc_out_req_ready => req_ready_01,
      noc_out_res_flit  => unused_flit_0,
      noc_out_res_valid => unused_v0,
      noc_out_res_ready => '1',
      apb4_if_psel      => dma0_psel,
      apb4_if_penable   => dma0_penable,
      apb4_if_paddr     => paddr,
      apb4_if_pwrite    => pwrite,
      apb4_if_pwdata    => pwdata,
      apb4_if_pstrb     => pstrb,
      apb4_if_pprot     => pprot,
      apb4_if_prdata    => dma0_if_prdata,
      apb4_if_pready    => dma0_if_pready,
      apb4_if_pslverr   => dma0_if_pslverr,
      apb4_psel         => m0_psel,
      apb4_penable      => m0_penable,
      apb4_paddr        => m0_paddr,
      apb4_pwrite       => m0_pwrite,
      apb4_pwdata       => m0_pwdata,
      apb4_pstrb        => m0_pstrb,
      apb4_pprot        => m0_pprot,
      apb4_prdata       => m0_prdata,
      apb4_pready       => m0_pready,
      apb4_pslverr      => '0',
      irq               => irq0
    );

  -- Connect DMA tile 1 to its local memory and peer.
  u_dma_tile1 : entity work.peripheral_dma_top_apb4
    generic map (TILEID => 1)
    port map (
      clk               => pclk,
      rst               => rst,
      noc_in_req_flit   => req_flit_01,
      noc_in_req_valid  => req_valid_01,
      noc_in_req_ready  => req_ready_01,
      noc_in_res_flit   => (others => '0'),
      noc_in_res_valid  => '0',
      noc_in_res_ready  => unused_r1,
      noc_out_req_flit  => unused_flit_1,
      noc_out_req_valid => unused_v1,
      noc_out_req_ready => '1',
      noc_out_res_flit  => res_flit_10,
      noc_out_res_valid => res_valid_10,
      noc_out_res_ready => res_ready_10,
      apb4_if_psel      => '0',
      apb4_if_penable   => '0',
      apb4_if_paddr     => (others => '0'),
      apb4_if_pwrite    => '0',
      apb4_if_pwdata    => (others => '0'),
      apb4_if_pstrb     => (others => '0'),
      apb4_if_pprot     => (others => '0'),
      apb4_if_prdata    => open,
      apb4_if_pready    => open,
      apb4_if_pslverr   => open,
      apb4_psel         => m1_psel,
      apb4_penable      => m1_penable,
      apb4_paddr        => m1_paddr,
      apb4_pwrite       => m1_pwrite,
      apb4_pwdata       => m1_pwdata,
      apb4_pstrb        => m1_pstrb,
      apb4_pprot        => m1_pprot,
      apb4_prdata       => m1_prdata,
      apb4_pready       => m1_pready,
      apb4_pslverr      => '0',
      irq               => irq1
    );

end architecture rtl;
