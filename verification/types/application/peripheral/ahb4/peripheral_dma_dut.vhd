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
--              AMBA4 AHB-Lite Bus Interface                  --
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
  use work.peripheral_ahb4_pkg.all;

-- Expose the two-tile DMA fixture on the AHB4 bus.

entity peripheral_dma_dut is
  port (
    -- Clock, reset and AHB4 interface signals.
    hclk      : in    std_logic;
    hresetn   : in    std_logic;
    hsel      : in    std_logic;
    haddr     : in    std_logic_vector(31 downto 0);
    hwdata    : in    std_logic_vector(31 downto 0);
    hwrite    : in    std_logic;
    hsize     : in    std_logic_vector(2 downto 0);
    hburst    : in    std_logic_vector(2 downto 0);
    hprot     : in    std_logic_vector(3 downto 0);
    htrans    : in    std_logic_vector(1 downto 0);
    hmastlock : in    std_logic;
    hrdata    : out   std_logic_vector(31 downto 0);
    hready    : out   std_logic;
    hresp     : out   std_logic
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

  -- AHB4 transaction signals for the test fixture.
  signal dma0_if_hsel   : std_logic;
  signal dma0_if_hrdata : std_logic_vector(31 downto 0);
  signal dma0_if_hready : std_logic;
  signal dma0_if_hresp  : std_logic;

  -- Bus connections for the two DMA masters.
  signal m0_hsel      : std_logic;
  signal m0_hwrite    : std_logic;
  signal m0_hmastlock : std_logic;
  signal m1_hsel      : std_logic;
  signal m1_hwrite    : std_logic;
  signal m1_hmastlock : std_logic;
  signal m0_haddr     : std_logic_vector(31 downto 0);
  signal m0_hwdata    : std_logic_vector(31 downto 0);
  signal m1_haddr     : std_logic_vector(31 downto 0);
  signal m1_hwdata    : std_logic_vector(31 downto 0);
  signal m0_hsize     : std_logic_vector(2 downto 0);
  signal m0_hburst    : std_logic_vector(2 downto 0);
  signal m1_hsize     : std_logic_vector(2 downto 0);
  signal m1_hburst    : std_logic_vector(2 downto 0);
  signal m0_hprot     : std_logic_vector(3 downto 0);
  signal m1_hprot     : std_logic_vector(3 downto 0);
  signal m0_htrans    : std_logic_vector(1 downto 0);
  signal m1_htrans    : std_logic_vector(1 downto 0);

  -- Select the local memory or DMA register interface.
  signal ext_active_r : std_logic                     := '0';
  signal ext_write_r  : std_logic                     := '0';
  signal ext_addr_r   : std_logic_vector(31 downto 0) := (others => '0');
  signal ext_rdata_r  : std_logic_vector(31 downto 0) := (others => '0');

  -- Bus connections for the two DMA masters.
  signal m0_active_r : std_logic                     := '0';
  signal m0_write_r  : std_logic                     := '0';
  signal m1_active_r : std_logic                     := '0';
  signal m1_write_r  : std_logic                     := '0';
  signal m0_addr_r   : std_logic_vector(31 downto 0) := (others => '0');
  signal m1_addr_r   : std_logic_vector(31 downto 0) := (others => '0');
  signal m0_hrdata_r : std_logic_vector(31 downto 0) := (others => '0');
  signal m1_hrdata_r : std_logic_vector(31 downto 0) := (others => '0');

begin

  rst          <= not hresetn;
  dma0_if_hsel <= hsel when haddr(11 downto 8) = x"0" else '0';

  -- Service the two tile memories and clear their contents on reset.
  p_tile_memory : process (hclk)
  begin

    if rising_edge(hclk) then
      if rst = '1' then
        mem0         <= (others => (others => '0'));
        mem1         <= (others => (others => '0'));
        ext_active_r <= '0'; ext_write_r <= '0'; ext_addr_r <= (others => '0'); ext_rdata_r <= (others => '0');
        m0_active_r  <= '0'; m0_write_r  <= '0'; m0_addr_r  <= (others => '0'); m0_hrdata_r <= (others => '0');
        m1_active_r  <= '0'; m1_write_r  <= '0'; m1_addr_r  <= (others => '0'); m1_hrdata_r <= (others => '0');
      else
        if ext_active_r = '1' and ext_write_r = '1' and ext_addr_r(11 downto 8) = x"1" then
          mem0(to_integer(unsigned(ext_addr_r(7 downto 2)))) <= hwdata;
        elsif m0_active_r = '1' and m0_write_r = '1' then
          mem0(to_integer(unsigned(m0_addr_r(7 downto 2)))) <= m0_hwdata;
        end if;

        if ext_active_r = '1' and ext_write_r = '1' and ext_addr_r(11 downto 8) = x"2" then
          mem1(to_integer(unsigned(ext_addr_r(7 downto 2)))) <= hwdata;
        elsif m1_active_r = '1' and m1_write_r = '1' then
          mem1(to_integer(unsigned(m1_addr_r(7 downto 2)))) <= m1_hwdata;
        end if;

        ext_active_r <= hsel and htrans(1);
        ext_write_r  <= hwrite;
        ext_addr_r   <= haddr;
        if hsel = '1' and htrans(1) = '1' and hwrite = '0' then
          if haddr(11 downto 8) = x"1" then
            ext_rdata_r <= mem0(to_integer(unsigned(haddr(7 downto 2))));
          elsif haddr(11 downto 8) = x"2" then
            ext_rdata_r <= mem1(to_integer(unsigned(haddr(7 downto 2))));
          else
            ext_rdata_r <= (others => '0');
          end if;
        end if;

        m0_active_r <= m0_hsel and m0_htrans(1);
        m0_write_r  <= m0_hwrite;
        m0_addr_r   <= m0_haddr;
        if m0_hsel = '1' and m0_htrans(1) = '1' and m0_hwrite = '0' then
          m0_hrdata_r <= mem0(to_integer(unsigned(m0_haddr(7 downto 2))));
        end if;

        m1_active_r <= m1_hsel and m1_htrans(1);
        m1_write_r  <= m1_hwrite;
        m1_addr_r   <= m1_haddr;
        if m1_hsel = '1' and m1_htrans(1) = '1' and m1_hwrite = '0' then
          m1_hrdata_r <= mem1(to_integer(unsigned(m1_haddr(7 downto 2))));
        end if;
      end if;
    end if;

  end process p_tile_memory;

  hrdata <= dma0_if_hrdata when ext_addr_r(11 downto 8) = x"0" else ext_rdata_r;
  hready <= dma0_if_hready when ext_addr_r(11 downto 8) = x"0" else '1';
  hresp  <= dma0_if_hresp when ext_addr_r(11 downto 8) = x"0" else
            '1' when (ext_active_r = '1' and unsigned(ext_addr_r(11 downto 8)) > 2) else '0';

  -- Connect DMA tile 0 to its local memory and peer.
  u_dma_tile0 : entity work.peripheral_dma_top_ahb4
    generic map (TILEID => 0)
    port map (
      clk               => hclk,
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
      ahb4_if_hsel      => dma0_if_hsel,
      ahb4_if_haddr     => haddr,
      ahb4_if_hwdata    => hwdata,
      ahb4_if_hwrite    => hwrite,
      ahb4_if_hsize     => hsize,
      ahb4_if_hburst    => hburst,
      ahb4_if_hprot     => hprot,
      ahb4_if_htrans    => htrans,
      ahb4_if_hmastlock => hmastlock,
      ahb4_if_hrdata    => dma0_if_hrdata,
      ahb4_if_hready    => dma0_if_hready,
      ahb4_if_hresp     => dma0_if_hresp,
      ahb4_hsel         => m0_hsel,
      ahb4_haddr        => m0_haddr,
      ahb4_hwdata       => m0_hwdata,
      ahb4_hwrite       => m0_hwrite,
      ahb4_hsize        => m0_hsize,
      ahb4_hburst       => m0_hburst,
      ahb4_hprot        => m0_hprot,
      ahb4_htrans       => m0_htrans,
      ahb4_hmastlock    => m0_hmastlock,
      ahb4_hrdata       => m0_hrdata_r,
      ahb4_hready       => '1',
      ahb4_hresp        => '0',
      irq               => irq0
    );

  -- Connect DMA tile 1 to its local memory and peer.
  u_dma_tile1 : entity work.peripheral_dma_top_ahb4
    generic map (TILEID => 1)
    port map (
      clk               => hclk,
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
      ahb4_if_hsel      => '0',
      ahb4_if_haddr     => (others => '0'),
      ahb4_if_hwdata    => (others => '0'),
      ahb4_if_hwrite    => '0',
      ahb4_if_hsize     => "010",
      ahb4_if_hburst    => "000",
      ahb4_if_hprot     => "0000",
      ahb4_if_htrans    => "00",
      ahb4_if_hmastlock => '0',
      ahb4_if_hrdata    => open,
      ahb4_if_hready    => open,
      ahb4_if_hresp     => open,
      ahb4_hsel         => m1_hsel,
      ahb4_haddr        => m1_haddr,
      ahb4_hwdata       => m1_hwdata,
      ahb4_hwrite       => m1_hwrite,
      ahb4_hsize        => m1_hsize,
      ahb4_hburst       => m1_hburst,
      ahb4_hprot        => m1_hprot,
      ahb4_htrans       => m1_htrans,
      ahb4_hmastlock    => m1_hmastlock,
      ahb4_hrdata       => m1_hrdata_r,
      ahb4_hready       => '1',
      ahb4_hresp        => '0',
      irq               => irq1
    );

end architecture rtl;
