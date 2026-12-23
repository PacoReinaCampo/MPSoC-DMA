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
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_axi4_pkg.all;

-- Expose the two-tile DMA fixture on the AXI4 bus.

entity peripheral_dma_dut is
  port (
    -- Clock, reset and AXI4 interface signals.
    aclk    : in    std_logic;
    aresetn : in    std_logic;
    awaddr  : in    std_logic_vector(31 downto 0);
    awprot  : in    std_logic_vector(2 downto 0);
    awvalid : in    std_logic;
    awready : out   std_logic;
    wdata   : in    std_logic_vector(31 downto 0);
    wstrb   : in    std_logic_vector(3 downto 0);
    wvalid  : in    std_logic;
    wready  : out   std_logic;
    bresp   : out   std_logic_vector(1 downto 0);
    bvalid  : out   std_logic;
    bready  : in    std_logic;
    araddr  : in    std_logic_vector(31 downto 0);
    arprot  : in    std_logic_vector(2 downto 0);
    arvalid : in    std_logic;
    arready : out   std_logic;
    rdata   : out   std_logic_vector(31 downto 0);
    rresp   : out   std_logic_vector(1 downto 0);
    rvalid  : out   std_logic;
    rready  : in    std_logic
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

  -- Route local and DMA accesses independently for reads and writes.
  signal w_sel_dma    : std_logic;
  signal w_sel_mem0   : std_logic;
  signal w_sel_mem1   : std_logic;
  signal r_sel_dma    : std_logic;
  signal r_sel_mem0   : std_logic;
  signal r_sel_mem1   : std_logic;
  signal dma0_awvalid : std_logic;
  signal dma0_wvalid  : std_logic;
  signal dma0_arvalid : std_logic;
  signal dma0_awready : std_logic;
  signal dma0_wready  : std_logic;
  signal dma0_bvalid  : std_logic;
  signal dma0_arready : std_logic;
  signal dma0_rvalid  : std_logic;
  signal dma0_bresp   : std_logic_vector(1 downto 0);
  signal dma0_rresp   : std_logic_vector(1 downto 0);
  signal dma0_rdata   : std_logic_vector(31 downto 0);

  -- AXI4 transaction signals for the test fixture.
  signal mem_bvalid : std_logic                     := '0';
  signal mem_rvalid : std_logic                     := '0';
  signal mem_bresp  : std_logic_vector(1 downto 0)  := "00";
  signal mem_rresp  : std_logic_vector(1 downto 0)  := "00";
  signal mem_rdata  : std_logic_vector(31 downto 0) := (others => '0');

  -- Bus connections for the two DMA masters.
  signal m0_awaddr  : std_logic_vector(31 downto 0);
  signal m0_wdata   : std_logic_vector(31 downto 0);
  signal m0_araddr  : std_logic_vector(31 downto 0);
  signal m1_awaddr  : std_logic_vector(31 downto 0);
  signal m1_wdata   : std_logic_vector(31 downto 0);
  signal m1_araddr  : std_logic_vector(31 downto 0);
  signal m0_awprot  : std_logic_vector(2 downto 0);
  signal m0_arprot  : std_logic_vector(2 downto 0);
  signal m1_awprot  : std_logic_vector(2 downto 0);
  signal m1_arprot  : std_logic_vector(2 downto 0);
  signal m0_wstrb   : std_logic_vector(3 downto 0);
  signal m1_wstrb   : std_logic_vector(3 downto 0);
  signal m0_awvalid : std_logic;
  signal m0_wvalid  : std_logic;
  signal m0_bready  : std_logic;
  signal m0_arvalid : std_logic;
  signal m0_rready  : std_logic;
  signal m1_awvalid : std_logic;
  signal m1_wvalid  : std_logic;
  signal m1_bready  : std_logic;
  signal m1_arvalid : std_logic;
  signal m1_rready  : std_logic;

  -- Bus connections for the two DMA masters.
  signal m0_bvalid  : std_logic                     := '0';
  signal m0_rvalid  : std_logic                     := '0';
  signal m1_bvalid  : std_logic                     := '0';
  signal m1_rvalid  : std_logic                     := '0';
  signal m0_awready : std_logic;
  signal m0_wready  : std_logic;
  signal m0_arready : std_logic;
  signal m1_awready : std_logic;
  signal m1_wready  : std_logic;
  signal m1_arready : std_logic;
  signal m0_rdata   : std_logic_vector(31 downto 0) := (others => '0');
  signal m1_rdata   : std_logic_vector(31 downto 0) := (others => '0');

begin

  rst        <= not aresetn;
  w_sel_dma  <= '1' when awaddr(11 downto 8) = x"0" else '0';
  w_sel_mem0 <= '1' when awaddr(11 downto 8) = x"1" else '0';
  w_sel_mem1 <= '1' when awaddr(11 downto 8) = x"2" else '0';
  r_sel_dma  <= '1' when araddr(11 downto 8) = x"0" else '0';
  r_sel_mem0 <= '1' when araddr(11 downto 8) = x"1" else '0';
  r_sel_mem1 <= '1' when araddr(11 downto 8) = x"2" else '0';

  dma0_awvalid <= awvalid and w_sel_dma;
  dma0_wvalid  <= wvalid and w_sel_dma;
  dma0_arvalid <= arvalid and r_sel_dma;

  m0_awready <= not m0_bvalid;
  m0_wready  <= not m0_bvalid;
  m0_arready <= not m0_rvalid;
  m1_awready <= not m1_bvalid;
  m1_wready  <= not m1_bvalid;
  m1_arready <= not m1_rvalid;

  -- Service the two tile memories and clear their contents on reset.
  p_tile_memory : process (aclk)
  begin

    if rising_edge(aclk) then
      if rst = '1' then
        mem0       <= (others => (others => '0'));
        mem1       <= (others => (others => '0'));
        mem_bvalid <= '0'; mem_bresp <= "00";
        mem_rvalid <= '0'; mem_rresp <= "00"; mem_rdata <= (others => '0');
        m0_bvalid  <= '0'; m0_rvalid <= '0';  m0_rdata  <= (others => '0');
        m1_bvalid  <= '0'; m1_rvalid <= '0';  m1_rdata  <= (others => '0');
      else
        if mem_bvalid = '1' and bready = '1' then
          mem_bvalid <= '0';
        end if;
        if awvalid = '1' and wvalid = '1' and w_sel_dma = '0' and mem_bvalid = '0' then
          mem_bvalid <= '1';
          if w_sel_mem0 = '1' then
            mem0(to_integer(unsigned(awaddr(7 downto 2)))) <= wdata;
            mem_bresp                                      <= "00";
          elsif w_sel_mem1 = '1' then
            mem1(to_integer(unsigned(awaddr(7 downto 2)))) <= wdata;
            mem_bresp                                      <= "00";
          else
            mem_bresp <= "10";
          end if;
        end if;

        if mem_rvalid = '1' and rready = '1' then
          mem_rvalid <= '0';
        end if;
        if arvalid = '1' and r_sel_dma = '0' and mem_rvalid = '0' then
          mem_rvalid <= '1';
          if r_sel_mem0 = '1' then
            mem_rdata <= mem0(to_integer(unsigned(araddr(7 downto 2))));
            mem_rresp <= "00";
          elsif r_sel_mem1 = '1' then
            mem_rdata <= mem1(to_integer(unsigned(araddr(7 downto 2))));
            mem_rresp <= "00";
          else
            mem_rdata <= (others => '0');
            mem_rresp <= "10";
          end if;
        end if;

        if m0_bvalid = '1' and m0_bready = '1' then
          m0_bvalid <= '0';
        end if;
        if m0_awvalid = '1' and m0_wvalid = '1' and m0_bvalid = '0' then
          mem0(to_integer(unsigned(m0_awaddr(7 downto 2)))) <= m0_wdata;
          m0_bvalid                                         <= '1';
        end if;
        if m0_rvalid = '1' and m0_rready = '1' then
          m0_rvalid <= '0';
        end if;
        if m0_arvalid = '1' and m0_rvalid = '0' then
          m0_rdata  <= mem0(to_integer(unsigned(m0_araddr(7 downto 2))));
          m0_rvalid <= '1';
        end if;

        if m1_bvalid = '1' and m1_bready = '1' then
          m1_bvalid <= '0';
        end if;
        if m1_awvalid = '1' and m1_wvalid = '1' and m1_bvalid = '0' then
          mem1(to_integer(unsigned(m1_awaddr(7 downto 2)))) <= m1_wdata;
          m1_bvalid                                         <= '1';
        end if;
        if m1_rvalid = '1' and m1_rready = '1' then
          m1_rvalid <= '0';
        end if;
        if m1_arvalid = '1' and m1_rvalid = '0' then
          m1_rdata  <= mem1(to_integer(unsigned(m1_araddr(7 downto 2))));
          m1_rvalid <= '1';
        end if;
      end if;
    end if;

  end process p_tile_memory;

  awready <= dma0_awready when w_sel_dma = '1' else not mem_bvalid;
  wready  <= dma0_wready when w_sel_dma = '1' else not mem_bvalid;
  bvalid  <= dma0_bvalid or mem_bvalid;
  bresp   <= dma0_bresp when dma0_bvalid = '1' else mem_bresp;
  arready <= dma0_arready when r_sel_dma = '1' else not mem_rvalid;
  rvalid  <= dma0_rvalid or mem_rvalid;
  rdata   <= dma0_rdata when dma0_rvalid = '1' else mem_rdata;
  rresp   <= dma0_rresp when dma0_rvalid = '1' else mem_rresp;

  -- Connect DMA tile 0 to its local memory and peer.
  u_dma_tile0 : entity work.peripheral_dma_top_axi4
    generic map (TILEID => 0)
    port map (
      clk               => aclk,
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
      axi4_if_awaddr    => awaddr,
      axi4_if_awprot    => awprot,
      axi4_if_awvalid   => dma0_awvalid,
      axi4_if_awready   => dma0_awready,
      axi4_if_wdata     => wdata,
      axi4_if_wstrb     => wstrb,
      axi4_if_wvalid    => dma0_wvalid,
      axi4_if_wready    => dma0_wready,
      axi4_if_bresp     => dma0_bresp,
      axi4_if_bvalid    => dma0_bvalid,
      axi4_if_bready    => bready,
      axi4_if_araddr    => araddr,
      axi4_if_arprot    => arprot,
      axi4_if_arvalid   => dma0_arvalid,
      axi4_if_arready   => dma0_arready,
      axi4_if_rdata     => dma0_rdata,
      axi4_if_rresp     => dma0_rresp,
      axi4_if_rvalid    => dma0_rvalid,
      axi4_if_rready    => rready,
      axi4_awaddr       => m0_awaddr,
      axi4_awprot       => m0_awprot,
      axi4_awvalid      => m0_awvalid,
      axi4_awready      => m0_awready,
      axi4_wdata        => m0_wdata,
      axi4_wstrb        => m0_wstrb,
      axi4_wvalid       => m0_wvalid,
      axi4_wready       => m0_wready,
      axi4_bresp        => "00",
      axi4_bvalid       => m0_bvalid,
      axi4_bready       => m0_bready,
      axi4_araddr       => m0_araddr,
      axi4_arprot       => m0_arprot,
      axi4_arvalid      => m0_arvalid,
      axi4_arready      => m0_arready,
      axi4_rdata        => m0_rdata,
      axi4_rresp        => "00",
      axi4_rvalid       => m0_rvalid,
      axi4_rready       => m0_rready,
      irq               => irq0
    );

  -- Connect DMA tile 1 to its local memory and peer.
  u_dma_tile1 : entity work.peripheral_dma_top_axi4
    generic map (TILEID => 1)
    port map (
      clk               => aclk,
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
      axi4_if_awaddr    => (others => '0'),
      axi4_if_awprot    => "000",
      axi4_if_awvalid   => '0',
      axi4_if_awready   => open,
      axi4_if_wdata     => (others => '0'),
      axi4_if_wstrb     => "0000",
      axi4_if_wvalid    => '0',
      axi4_if_wready    => open,
      axi4_if_bresp     => open,
      axi4_if_bvalid    => open,
      axi4_if_bready    => '1',
      axi4_if_araddr    => (others => '0'),
      axi4_if_arprot    => "000",
      axi4_if_arvalid   => '0',
      axi4_if_arready   => open,
      axi4_if_rdata     => open,
      axi4_if_rresp     => open,
      axi4_if_rvalid    => open,
      axi4_if_rready    => '1',
      axi4_awaddr       => m1_awaddr,
      axi4_awprot       => m1_awprot,
      axi4_awvalid      => m1_awvalid,
      axi4_awready      => m1_awready,
      axi4_wdata        => m1_wdata,
      axi4_wstrb        => m1_wstrb,
      axi4_wvalid       => m1_wvalid,
      axi4_wready       => m1_wready,
      axi4_bresp        => "00",
      axi4_bvalid       => m1_bvalid,
      axi4_bready       => m1_bready,
      axi4_araddr       => m1_araddr,
      axi4_arprot       => m1_arprot,
      axi4_arvalid      => m1_arvalid,
      axi4_arready      => m1_arready,
      axi4_rdata        => m1_rdata,
      axi4_rresp        => "00",
      axi4_rvalid       => m1_rvalid,
      axi4_rready       => m1_rready,
      irq               => irq1
    );

end architecture rtl;
