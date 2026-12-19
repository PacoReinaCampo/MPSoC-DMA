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
--              MPSoC-RISCV CPU                                               --
--              Direct Access Memory Interface                                --
--              AMBA4 AXI-Lite Bus Interface                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2018-2019 by the author(s)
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
--   Michael Tempelmeier <michael.tempelmeier@tum.de>
--   Stefan Wallentowitz <stefan@wallentowitz.de>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

use work.vhdl_pkg.all;
use work.peripheral_dma_pkg.all;
use work.peripheral_axi4_pkg.all;

entity peripheral_dma_top_axi4 is
  generic (
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32;

    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
    TILEID                 : integer := 0;
    NOC_PACKET_SIZE        : integer := 16;
    GENERATE_INTERRUPT     : integer := 1
  );
  port (
    clk : in std_logic;
    rst : in std_logic;

    noc_in_req_flit  : in  std_logic_vector(FLIT_WIDTH-1 downto 0);
    noc_in_req_valid : in  std_logic;
    noc_in_req_ready : out std_logic;

    noc_in_res_flit  : in  std_logic_vector(FLIT_WIDTH-1 downto 0);
    noc_in_res_valid : in  std_logic;
    noc_in_res_ready : out std_logic;

    noc_out_req_flit  : out std_logic_vector(FLIT_WIDTH-1 downto 0);
    noc_out_req_valid : out std_logic;
    noc_out_req_ready : in  std_logic;

    noc_out_res_flit  : out std_logic_vector(FLIT_WIDTH-1 downto 0);
    noc_out_res_valid : out std_logic;
    noc_out_res_ready : in  std_logic;

    -- AXI4-Lite Slave Interface (DMA Configuration)
    axi4_if_awaddr  : in  std_logic_vector(ADDR_WIDTH-1 downto 0);
    axi4_if_awprot  : in  std_logic_vector(2 downto 0);
    axi4_if_awvalid : in  std_logic;
    axi4_if_awready : out std_logic;

    axi4_if_wdata  : in  std_logic_vector(DATA_WIDTH-1 downto 0);
    axi4_if_wstrb  : in  std_logic_vector(3 downto 0);
    axi4_if_wvalid : in  std_logic;
    axi4_if_wready : out std_logic;

    axi4_if_bresp  : out std_logic_vector(1 downto 0);
    axi4_if_bvalid : out std_logic;
    axi4_if_bready : in  std_logic;

    axi4_if_araddr  : in  std_logic_vector(ADDR_WIDTH-1 downto 0);
    axi4_if_arprot  : in  std_logic_vector(2 downto 0);
    axi4_if_arvalid : in  std_logic;
    axi4_if_arready : out std_logic;

    axi4_if_rdata  : out std_logic_vector(DATA_WIDTH-1 downto 0);
    axi4_if_rresp  : out std_logic_vector(1 downto 0);
    axi4_if_rvalid : out std_logic;
    axi4_if_rready : in  std_logic;

    -- AXI4-Lite Master Interface (Local Memory)
    axi4_awaddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
    axi4_awprot  : out std_logic_vector(2 downto 0);
    axi4_awvalid : out std_logic;
    axi4_awready : in  std_logic;

    axi4_wdata  : out std_logic_vector(DATA_WIDTH-1 downto 0);
    axi4_wstrb  : out std_logic_vector(3 downto 0);
    axi4_wvalid : out std_logic;
    axi4_wready : in  std_logic;

    axi4_bresp  : in  std_logic_vector(1 downto 0);
    axi4_bvalid : in  std_logic;
    axi4_bready : out std_logic;

    axi4_araddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
    axi4_arprot  : out std_logic_vector(2 downto 0);
    axi4_arvalid : out std_logic;
    axi4_arready : in  std_logic;

    axi4_rdata  : in  std_logic_vector(DATA_WIDTH-1 downto 0);
    axi4_rresp  : in  std_logic_vector(1 downto 0);
    axi4_rvalid : in  std_logic;
    axi4_rready : out std_logic;

    irq : out std_logic_vector(TABLE_ENTRIES-1 downto 0)
  );
end peripheral_dma_top_axi4;

architecture rtl of peripheral_dma_top_axi4 is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------

  component peripheral_dma_interface_axi4
    generic (
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := 2;

      TILEID : integer := 0
    );
    port (
      clk : in std_logic;
      rst : in std_logic;

      axi4_if_awaddr  : in  std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_if_awprot  : in  std_logic_vector(2 downto 0);
      axi4_if_awvalid : in  std_logic;
      axi4_if_awready : out std_logic;

      axi4_if_wdata  : in  std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_if_wstrb  : in  std_logic_vector(3 downto 0);
      axi4_if_wvalid : in  std_logic;
      axi4_if_wready : out std_logic;

      axi4_if_bresp  : out std_logic_vector(1 downto 0);
      axi4_if_bvalid : out std_logic;
      axi4_if_bready : in  std_logic;

      axi4_if_araddr  : in  std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_if_arprot  : in  std_logic_vector(2 downto 0);
      axi4_if_arvalid : in  std_logic;
      axi4_if_arready : out std_logic;

      axi4_if_rdata  : out std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_if_rresp  : out std_logic_vector(1 downto 0);
      axi4_if_rvalid : out std_logic;
      axi4_if_rready : in  std_logic;

      if_write_req    : out std_logic_vector(DMA_REQUEST_WIDTH-1 downto 0);
      if_write_pos    : out std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
      if_write_select : out std_logic_vector(DMA_REQMASK_WIDTH-1 downto 0);
      if_write_en     : out std_logic;

      if_valid_pos  : out std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
      if_valid_set  : out std_logic;
      if_valid_en   : out std_logic;
      if_validrd_en : out std_logic;

      done : in std_logic_vector(TABLE_ENTRIES-1 downto 0)
    );
  end component;

  component peripheral_dma_request_table
    generic (
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      GENERATE_INTERRUPT     : integer := 1
    );
    port (
      clk : in std_logic;
      rst : in std_logic;

      if_write_req    : in std_logic_vector(DMA_REQUEST_WIDTH-1 downto 0);
      if_write_pos    : in std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
      if_write_select : in std_logic_vector(DMA_REQMASK_WIDTH-1 downto 0);
      if_write_en     : in std_logic;

      if_valid_pos  : in std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
      if_valid_set  : in std_logic;
      if_valid_en   : in std_logic;
      if_validrd_en : in std_logic;

      ctrl_read_req : out std_logic_vector(DMA_REQUEST_WIDTH-1 downto 0);
      ctrl_read_pos : in  std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);

      ctrl_done_pos : in std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
      ctrl_done_en  : in std_logic;

      valid : out std_logic_vector(TABLE_ENTRIES-1 downto 0);
      done  : out std_logic_vector(TABLE_ENTRIES-1 downto 0);

      irq : out std_logic_vector(TABLE_ENTRIES-1 downto 0)
    );
  end component;

  component peripheral_dma_initiator_axi4
    generic (
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      TILEID                 : integer := 0;
      NOC_PACKET_SIZE        : integer := 16
    );
    port (
      clk : in std_logic;
      rst : in std_logic;

      ctrl_read_pos : out std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
      ctrl_read_req : in  std_logic_vector(DMA_REQUEST_WIDTH-1 downto 0);

      valid : in std_logic_vector(TABLE_ENTRIES-1 downto 0);

      ctrl_done_pos : out std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
      ctrl_done_en  : out std_logic;

      noc_out_flit  : out std_logic_vector(FLIT_WIDTH-1 downto 0);
      noc_out_valid : out std_logic;
      noc_out_ready : in  std_logic;

      noc_in_flit  : in  std_logic_vector(FLIT_WIDTH-1 downto 0);
      noc_in_valid : in  std_logic;
      noc_in_ready : out std_logic;

      axi4_req_awaddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_req_awprot  : out std_logic_vector(2 downto 0);
      axi4_req_awvalid : out std_logic;
      axi4_req_awready : in  std_logic;

      axi4_req_wdata  : out std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_req_wstrb  : out std_logic_vector(3 downto 0);
      axi4_req_wvalid : out std_logic;
      axi4_req_wready : in  std_logic;

      axi4_req_bresp  : in  std_logic_vector(1 downto 0);
      axi4_req_bvalid : in  std_logic;
      axi4_req_bready : out std_logic;

      axi4_req_araddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_req_arprot  : out std_logic_vector(2 downto 0);
      axi4_req_arvalid : out std_logic;
      axi4_req_arready : in  std_logic;

      axi4_req_rdata  : in  std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_req_rresp  : in  std_logic_vector(1 downto 0);
      axi4_req_rvalid : in  std_logic;
      axi4_req_rready : out std_logic;

      axi4_res_awaddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_res_awprot  : out std_logic_vector(2 downto 0);
      axi4_res_awvalid : out std_logic;
      axi4_res_awready : in  std_logic;

      axi4_res_wdata  : out std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_res_wstrb  : out std_logic_vector(3 downto 0);
      axi4_res_wvalid : out std_logic;
      axi4_res_wready : in  std_logic;

      axi4_res_bresp  : in  std_logic_vector(1 downto 0);
      axi4_res_bvalid : in  std_logic;
      axi4_res_bready : out std_logic;

      axi4_res_araddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_res_arprot  : out std_logic_vector(2 downto 0);
      axi4_res_arvalid : out std_logic;
      axi4_res_arready : in  std_logic;

      axi4_res_rdata  : in  std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_res_rresp  : in  std_logic_vector(1 downto 0);
      axi4_res_rvalid : in  std_logic;
      axi4_res_rready : out std_logic
    );
  end component;

  component peripheral_dma_target_axi4
    generic (
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      FLIT_WIDTH         : integer                      := 34;
      STATE_WIDTH        : integer                      := 4;
      STATE_IDLE         : std_logic_vector(3 downto 0) := "0000";
      STATE_L2R_GETADDR  : std_logic_vector(3 downto 0) := "0001";
      STATE_L2R_AW_W     : std_logic_vector(3 downto 0) := "0010";
      STATE_L2R_B        : std_logic_vector(3 downto 0) := "0011";
      STATE_L2R_SENDRESP : std_logic_vector(3 downto 0) := "0100";
      STATE_R2L_GETLADDR : std_logic_vector(3 downto 0) := "0101";
      STATE_R2L_GETRADDR : std_logic_vector(3 downto 0) := "0110";
      STATE_R2L_GENHDR   : std_logic_vector(3 downto 0) := "0111";
      STATE_R2L_GENADDR  : std_logic_vector(3 downto 0) := "1000";
      STATE_R2L_DATA     : std_logic_vector(3 downto 0) := "1001";

      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      TILEID                 : integer := 0;
      NOC_PACKET_SIZE        : integer := 16
    );
    port (
      clk : in std_logic;
      rst : in std_logic;

      noc_out_flit  : out std_logic_vector(FLIT_WIDTH-1 downto 0);
      noc_out_valid : out std_logic;
      noc_out_ready : in  std_logic;

      noc_in_flit  : in  std_logic_vector(FLIT_WIDTH-1 downto 0);
      noc_in_valid : in  std_logic;
      noc_in_ready : out std_logic;

      axi4_awaddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_awprot  : out std_logic_vector(2 downto 0);
      axi4_awvalid : out std_logic;
      axi4_awready : in  std_logic;

      axi4_wdata  : out std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_wstrb  : out std_logic_vector(3 downto 0);
      axi4_wvalid : out std_logic;
      axi4_wready : in  std_logic;

      axi4_bresp  : in  std_logic_vector(1 downto 0);
      axi4_bvalid : in  std_logic;
      axi4_bready : out std_logic;

      axi4_araddr  : out std_logic_vector(ADDR_WIDTH-1 downto 0);
      axi4_arprot  : out std_logic_vector(2 downto 0);
      axi4_arvalid : out std_logic;
      axi4_arready : in  std_logic;

      axi4_rdata  : in  std_logic_vector(DATA_WIDTH-1 downto 0);
      axi4_rresp  : in  std_logic_vector(1 downto 0);
      axi4_rvalid : in  std_logic;
      axi4_rready : out std_logic
    );
  end component;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------

  constant axi4_arb_req    : std_logic_vector(1 downto 0) := "00";
  constant axi4_arb_res    : std_logic_vector(1 downto 0) := "01";
  constant axi4_arb_target : std_logic_vector(1 downto 0) := "10";

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------

  signal axi4_req_awaddr  : std_logic_vector(ADDR_WIDTH-1 downto 0);
  signal axi4_req_awprot  : std_logic_vector(2 downto 0);
  signal axi4_req_awvalid : std_logic;
  signal axi4_req_awready : std_logic;
  signal axi4_req_wdata   : std_logic_vector(DATA_WIDTH-1 downto 0);
  signal axi4_req_wstrb   : std_logic_vector(3 downto 0);
  signal axi4_req_wvalid  : std_logic;
  signal axi4_req_wready  : std_logic;
  signal axi4_req_bresp   : std_logic_vector(1 downto 0);
  signal axi4_req_bvalid  : std_logic;
  signal axi4_req_bready  : std_logic;
  signal axi4_req_araddr  : std_logic_vector(ADDR_WIDTH-1 downto 0);
  signal axi4_req_arprot  : std_logic_vector(2 downto 0);
  signal axi4_req_arvalid : std_logic;
  signal axi4_req_arready : std_logic;
  signal axi4_req_rdata   : std_logic_vector(DATA_WIDTH-1 downto 0);
  signal axi4_req_rresp   : std_logic_vector(1 downto 0);
  signal axi4_req_rvalid  : std_logic;
  signal axi4_req_rready  : std_logic;

  signal axi4_res_awaddr  : std_logic_vector(ADDR_WIDTH-1 downto 0);
  signal axi4_res_awprot  : std_logic_vector(2 downto 0);
  signal axi4_res_awvalid : std_logic;
  signal axi4_res_awready : std_logic;
  signal axi4_res_wdata   : std_logic_vector(DATA_WIDTH-1 downto 0);
  signal axi4_res_wstrb   : std_logic_vector(3 downto 0);
  signal axi4_res_wvalid  : std_logic;
  signal axi4_res_wready  : std_logic;
  signal axi4_res_bresp   : std_logic_vector(1 downto 0);
  signal axi4_res_bvalid  : std_logic;
  signal axi4_res_bready  : std_logic;
  signal axi4_res_araddr  : std_logic_vector(ADDR_WIDTH-1 downto 0);
  signal axi4_res_arprot  : std_logic_vector(2 downto 0);
  signal axi4_res_arvalid : std_logic;
  signal axi4_res_arready : std_logic;
  signal axi4_res_rdata   : std_logic_vector(DATA_WIDTH-1 downto 0);
  signal axi4_res_rresp   : std_logic_vector(1 downto 0);
  signal axi4_res_rvalid  : std_logic;
  signal axi4_res_rready  : std_logic;

  signal axi4_target_awaddr  : std_logic_vector(ADDR_WIDTH-1 downto 0);
  signal axi4_target_awprot  : std_logic_vector(2 downto 0);
  signal axi4_target_awvalid : std_logic;
  signal axi4_target_awready : std_logic;
  signal axi4_target_wdata   : std_logic_vector(DATA_WIDTH-1 downto 0);
  signal axi4_target_wstrb   : std_logic_vector(3 downto 0);
  signal axi4_target_wvalid  : std_logic;
  signal axi4_target_wready  : std_logic;
  signal axi4_target_bresp   : std_logic_vector(1 downto 0);
  signal axi4_target_bvalid  : std_logic;
  signal axi4_target_bready  : std_logic;
  signal axi4_target_araddr  : std_logic_vector(ADDR_WIDTH-1 downto 0);
  signal axi4_target_arprot  : std_logic_vector(2 downto 0);
  signal axi4_target_arvalid : std_logic;
  signal axi4_target_arready : std_logic;
  signal axi4_target_rdata   : std_logic_vector(DATA_WIDTH-1 downto 0);
  signal axi4_target_rresp   : std_logic_vector(1 downto 0);
  signal axi4_target_rvalid  : std_logic;
  signal axi4_target_rready  : std_logic;

  signal ctrl_done_en    : std_logic;
  signal ctrl_done_pos   : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
  signal ctrl_read_pos   : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
  signal ctrl_read_req   : std_logic_vector(DMA_REQUEST_WIDTH-1 downto 0);
  signal done            : std_logic_vector(TABLE_ENTRIES-1 downto 0);
  signal if_valid_en     : std_logic;
  signal if_valid_pos    : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
  signal if_valid_set    : std_logic;
  signal if_validrd_en   : std_logic;
  signal if_write_en     : std_logic;
  signal if_write_pos    : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
  signal if_write_req    : std_logic_vector(DMA_REQUEST_WIDTH-1 downto 0);
  signal if_write_select : std_logic_vector(DMA_REQMASK_WIDTH-1 downto 0);
  signal valid           : std_logic_vector(TABLE_ENTRIES-1 downto 0);

  signal ctrl_out_read_pos : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
  signal ctrl_in_read_pos  : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);
  signal ctrl_write_pos    : std_logic_vector(TABLE_ENTRIES_PTRWIDTH-1 downto 0);

  signal axi4_arb     : std_logic_vector(1 downto 0);
  signal nxt_axi4_arb : std_logic_vector(1 downto 0);

  signal axi4_req_active    : std_logic;
  signal axi4_res_active    : std_logic;
  signal axi4_target_active : std_logic;
  signal axi4_arb_active    : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  ctrl_out_read_pos <= (others => '0');
  ctrl_in_read_pos  <= (others => '0');
  ctrl_write_pos    <= (others => '0');

  dma_interface_axi4 : peripheral_dma_interface_axi4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID
    )
    port map (
      clk => clk,
      rst => rst,

      axi4_if_awaddr  => axi4_if_awaddr(ADDR_WIDTH-1 downto 0),
      axi4_if_awprot  => axi4_if_awprot(2 downto 0),
      axi4_if_awvalid => axi4_if_awvalid,
      axi4_if_awready => axi4_if_awready,

      axi4_if_wdata  => axi4_if_wdata(DATA_WIDTH-1 downto 0),
      axi4_if_wstrb  => axi4_if_wstrb(3 downto 0),
      axi4_if_wvalid => axi4_if_wvalid,
      axi4_if_wready => axi4_if_wready,

      axi4_if_bresp  => axi4_if_bresp(1 downto 0),
      axi4_if_bvalid => axi4_if_bvalid,
      axi4_if_bready => axi4_if_bready,

      axi4_if_araddr  => axi4_if_araddr(ADDR_WIDTH-1 downto 0),
      axi4_if_arprot  => axi4_if_arprot(2 downto 0),
      axi4_if_arvalid => axi4_if_arvalid,
      axi4_if_arready => axi4_if_arready,

      axi4_if_rdata  => axi4_if_rdata(DATA_WIDTH-1 downto 0),
      axi4_if_rresp  => axi4_if_rresp(1 downto 0),
      axi4_if_rvalid => axi4_if_rvalid,
      axi4_if_rready => axi4_if_rready,

      if_write_req    => if_write_req(DMA_REQUEST_WIDTH-1 downto 0),
      if_write_pos    => if_write_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),
      if_write_select => if_write_select(DMA_REQMASK_WIDTH-1 downto 0),
      if_write_en     => if_write_en,

      if_valid_pos  => if_valid_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),
      if_valid_set  => if_valid_set,
      if_valid_en   => if_valid_en,
      if_validrd_en => if_validrd_en,

      done => done(TABLE_ENTRIES-1 downto 0)
    );

  dma_request_table : peripheral_dma_request_table
    generic map (
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      GENERATE_INTERRUPT     => GENERATE_INTERRUPT
    )
    port map (
      clk => clk,
      rst => rst,

      if_write_req    => if_write_req(DMA_REQUEST_WIDTH-1 downto 0),
      if_write_pos    => if_write_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),
      if_write_select => if_write_select(DMA_REQMASK_WIDTH-1 downto 0),
      if_write_en     => if_write_en,

      if_valid_pos  => if_valid_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),
      if_valid_set  => if_valid_set,
      if_valid_en   => if_valid_en,
      if_validrd_en => if_validrd_en,

      ctrl_read_req => ctrl_read_req(DMA_REQUEST_WIDTH-1 downto 0),
      ctrl_read_pos => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),

      ctrl_done_pos => ctrl_done_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),
      ctrl_done_en  => ctrl_done_en,

      valid => valid(TABLE_ENTRIES-1 downto 0),
      done  => done(TABLE_ENTRIES-1 downto 0),

      irq => irq(TABLE_ENTRIES-1 downto 0)
    );

  dma_initiator_axi4 : peripheral_dma_initiator_axi4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      clk => clk,
      rst => rst,

      ctrl_read_pos => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),
      ctrl_read_req => ctrl_read_req(DMA_REQUEST_WIDTH-1 downto 0),

      ctrl_done_pos => ctrl_done_pos(TABLE_ENTRIES_PTRWIDTH-1 downto 0),
      ctrl_done_en  => ctrl_done_en,

      valid => valid(TABLE_ENTRIES-1 downto 0),

      noc_out_flit  => noc_out_req_flit(FLIT_WIDTH-1 downto 0),
      noc_out_valid => noc_out_req_valid,
      noc_out_ready => noc_out_req_ready,

      noc_in_flit  => noc_in_res_flit(FLIT_WIDTH-1 downto 0),
      noc_in_valid => noc_in_res_valid,
      noc_in_ready => noc_in_res_ready,

      axi4_req_awaddr  => axi4_req_awaddr(ADDR_WIDTH-1 downto 0),
      axi4_req_awprot  => axi4_req_awprot(2 downto 0),
      axi4_req_awvalid => axi4_req_awvalid,
      axi4_req_awready => axi4_req_awready,

      axi4_req_wdata  => axi4_req_wdata(DATA_WIDTH-1 downto 0),
      axi4_req_wstrb  => axi4_req_wstrb(3 downto 0),
      axi4_req_wvalid => axi4_req_wvalid,
      axi4_req_wready => axi4_req_wready,

      axi4_req_bresp  => axi4_req_bresp(1 downto 0),
      axi4_req_bvalid => axi4_req_bvalid,
      axi4_req_bready => axi4_req_bready,

      axi4_req_araddr  => axi4_req_araddr(ADDR_WIDTH-1 downto 0),
      axi4_req_arprot  => axi4_req_arprot(2 downto 0),
      axi4_req_arvalid => axi4_req_arvalid,
      axi4_req_arready => axi4_req_arready,

      axi4_req_rdata  => axi4_req_rdata(DATA_WIDTH-1 downto 0),
      axi4_req_rresp  => axi4_req_rresp(1 downto 0),
      axi4_req_rvalid => axi4_req_rvalid,
      axi4_req_rready => axi4_req_rready,

      axi4_res_awaddr  => axi4_res_awaddr(ADDR_WIDTH-1 downto 0),
      axi4_res_awprot  => axi4_res_awprot(2 downto 0),
      axi4_res_awvalid => axi4_res_awvalid,
      axi4_res_awready => axi4_res_awready,

      axi4_res_wdata  => axi4_res_wdata(DATA_WIDTH-1 downto 0),
      axi4_res_wstrb  => axi4_res_wstrb(3 downto 0),
      axi4_res_wvalid => axi4_res_wvalid,
      axi4_res_wready => axi4_res_wready,

      axi4_res_bresp  => axi4_res_bresp(1 downto 0),
      axi4_res_bvalid => axi4_res_bvalid,
      axi4_res_bready => axi4_res_bready,

      axi4_res_araddr  => axi4_res_araddr(ADDR_WIDTH-1 downto 0),
      axi4_res_arprot  => axi4_res_arprot(2 downto 0),
      axi4_res_arvalid => axi4_res_arvalid,
      axi4_res_arready => axi4_res_arready,

      axi4_res_rdata  => axi4_res_rdata(DATA_WIDTH-1 downto 0),
      axi4_res_rresp  => axi4_res_rresp(1 downto 0),
      axi4_res_rvalid => axi4_res_rvalid,
      axi4_res_rready => axi4_res_rready
    );

  dma_target_axi4 : peripheral_dma_target_axi4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      clk => clk,
      rst => rst,

      noc_out_flit  => noc_out_res_flit(FLIT_WIDTH-1 downto 0),
      noc_out_valid => noc_out_res_valid,
      noc_out_ready => noc_out_res_ready,

      noc_in_flit  => noc_in_req_flit(FLIT_WIDTH-1 downto 0),
      noc_in_valid => noc_in_req_valid,
      noc_in_ready => noc_in_req_ready,

      axi4_awaddr  => axi4_target_awaddr(ADDR_WIDTH-1 downto 0),
      axi4_awprot  => axi4_target_awprot(2 downto 0),
      axi4_awvalid => axi4_target_awvalid,
      axi4_awready => axi4_target_awready,

      axi4_wdata  => axi4_target_wdata(DATA_WIDTH-1 downto 0),
      axi4_wstrb  => axi4_target_wstrb(3 downto 0),
      axi4_wvalid => axi4_target_wvalid,
      axi4_wready => axi4_target_wready,

      axi4_bresp  => axi4_target_bresp(1 downto 0),
      axi4_bvalid => axi4_target_bvalid,
      axi4_bready => axi4_target_bready,

      axi4_araddr  => axi4_target_araddr(ADDR_WIDTH-1 downto 0),
      axi4_arprot  => axi4_target_arprot(2 downto 0),
      axi4_arvalid => axi4_target_arvalid,
      axi4_arready => axi4_target_arready,

      axi4_rdata  => axi4_target_rdata(DATA_WIDTH-1 downto 0),
      axi4_rresp  => axi4_target_rresp(1 downto 0),
      axi4_rvalid => axi4_target_rvalid,
      axi4_rready => axi4_target_rready
    );

  processing_0 : process (clk)
  begin
    if (rising_edge(clk)) then
      if (rst = '1') then
        axi4_arb <= axi4_arb_target;
      else
        axi4_arb <= nxt_axi4_arb;
      end if;
    end if;
  end process;

  axi4_req_active    <= axi4_req_arvalid or axi4_req_rready;
  axi4_res_active    <= axi4_res_awvalid or axi4_res_wvalid or axi4_res_bready;
  axi4_target_active <= axi4_target_awvalid or axi4_target_wvalid or axi4_target_bready or axi4_target_arvalid or axi4_target_rready;

  axi4_arb_active <= (to_stdlogic(axi4_arb = axi4_arb_req) and axi4_req_active) or
                     (to_stdlogic(axi4_arb = axi4_arb_res) and axi4_res_active) or
                     (to_stdlogic(axi4_arb = axi4_arb_target) and axi4_target_active);

  processing_1 : process (axi4_arb_active, axi4_arb, axi4_target_active, axi4_res_active, axi4_req_active)
  begin
    if (axi4_arb_active = '1') then
      nxt_axi4_arb <= axi4_arb;
    else
      if (axi4_target_active = '1') then
        nxt_axi4_arb <= axi4_arb_target;
      elsif (axi4_res_active = '1') then
        nxt_axi4_arb <= axi4_arb_res;
      elsif (axi4_req_active = '1') then
        nxt_axi4_arb <= axi4_arb_req;
      else
        nxt_axi4_arb <= axi4_arb_target;
      end if;
    end if;
  end process;

  processing_2 : process (axi4_arb, axi4_awready, axi4_wready, axi4_bresp, axi4_bvalid,
                          axi4_arready, axi4_rdata, axi4_rresp, axi4_rvalid,
                          axi4_target_awaddr, axi4_target_awprot, axi4_target_awvalid,
                          axi4_target_wdata, axi4_target_wstrb, axi4_target_wvalid,
                          axi4_target_bready, axi4_target_araddr, axi4_target_arprot,
                          axi4_target_arvalid, axi4_target_rready,
                          axi4_res_awaddr, axi4_res_awprot, axi4_res_awvalid,
                          axi4_res_wdata, axi4_res_wstrb, axi4_res_wvalid,
                          axi4_res_bready, axi4_res_araddr, axi4_res_arprot,
                          axi4_res_arvalid, axi4_res_rready,
                          axi4_req_awaddr, axi4_req_awprot, axi4_req_awvalid,
                          axi4_req_wdata, axi4_req_wstrb, axi4_req_wvalid,
                          axi4_req_bready, axi4_req_araddr, axi4_req_arprot,
                          axi4_req_arvalid, axi4_req_rready)
  begin
    axi4_awaddr         <= (others => '0');
    axi4_awprot         <= AXI_PROTECTION_NORMAL;
    axi4_awvalid        <= '0';
    axi4_wdata          <= (others => '0');
    axi4_wstrb          <= "0000";
    axi4_wvalid         <= '0';
    axi4_bready         <= '0';
    axi4_araddr         <= (others => '0');
    axi4_arprot         <= AXI_PROTECTION_NORMAL;
    axi4_arvalid        <= '0';
    axi4_rready         <= '0';

    axi4_req_awready    <= '0';
    axi4_req_wready     <= '0';
    axi4_req_bresp      <= AXI_RESPONSE_OKAY;
    axi4_req_bvalid     <= '0';
    axi4_req_arready    <= '0';
    axi4_req_rdata      <= (others => '0');
    axi4_req_rresp      <= AXI_RESPONSE_OKAY;
    axi4_req_rvalid     <= '0';

    axi4_res_awready    <= '0';
    axi4_res_wready     <= '0';
    axi4_res_bresp      <= AXI_RESPONSE_OKAY;
    axi4_res_bvalid     <= '0';
    axi4_res_arready    <= '0';
    axi4_res_rdata      <= (others => '0');
    axi4_res_rresp      <= AXI_RESPONSE_OKAY;
    axi4_res_rvalid     <= '0';

    axi4_target_awready <= '0';
    axi4_target_wready  <= '0';
    axi4_target_bresp   <= AXI_RESPONSE_OKAY;
    axi4_target_bvalid  <= '0';
    axi4_target_arready <= '0';
    axi4_target_rdata   <= (others => '0');
    axi4_target_rresp   <= AXI_RESPONSE_OKAY;
    axi4_target_rvalid  <= '0';

    if (axi4_arb = axi4_arb_target) then
      axi4_awaddr         <= axi4_target_awaddr;
      axi4_awprot         <= axi4_target_awprot;
      axi4_awvalid        <= axi4_target_awvalid;
      axi4_wdata          <= axi4_target_wdata;
      axi4_wstrb          <= axi4_target_wstrb;
      axi4_wvalid         <= axi4_target_wvalid;
      axi4_bready         <= axi4_target_bready;
      axi4_araddr         <= axi4_target_araddr;
      axi4_arprot         <= axi4_target_arprot;
      axi4_arvalid        <= axi4_target_arvalid;
      axi4_rready         <= axi4_target_rready;
      axi4_target_awready <= axi4_awready;
      axi4_target_wready  <= axi4_wready;
      axi4_target_bresp   <= axi4_bresp;
      axi4_target_bvalid  <= axi4_bvalid;
      axi4_target_arready <= axi4_arready;
      axi4_target_rdata   <= axi4_rdata;
      axi4_target_rresp   <= axi4_rresp;
      axi4_target_rvalid  <= axi4_rvalid;
    elsif (axi4_arb = axi4_arb_res) then
      axi4_awaddr      <= axi4_res_awaddr;
      axi4_awprot      <= axi4_res_awprot;
      axi4_awvalid     <= axi4_res_awvalid;
      axi4_wdata       <= axi4_res_wdata;
      axi4_wstrb       <= axi4_res_wstrb;
      axi4_wvalid      <= axi4_res_wvalid;
      axi4_bready      <= axi4_res_bready;
      axi4_araddr      <= axi4_res_araddr;
      axi4_arprot      <= axi4_res_arprot;
      axi4_arvalid     <= axi4_res_arvalid;
      axi4_rready      <= axi4_res_rready;
      axi4_res_awready <= axi4_awready;
      axi4_res_wready  <= axi4_wready;
      axi4_res_bresp   <= axi4_bresp;
      axi4_res_bvalid  <= axi4_bvalid;
      axi4_res_arready <= axi4_arready;
      axi4_res_rdata   <= axi4_rdata;
      axi4_res_rresp   <= axi4_rresp;
      axi4_res_rvalid  <= axi4_rvalid;
    elsif (axi4_arb = axi4_arb_req) then
      axi4_awaddr      <= axi4_req_awaddr;
      axi4_awprot      <= axi4_req_awprot;
      axi4_awvalid     <= axi4_req_awvalid;
      axi4_wdata       <= axi4_req_wdata;
      axi4_wstrb       <= axi4_req_wstrb;
      axi4_wvalid      <= axi4_req_wvalid;
      axi4_bready      <= axi4_req_bready;
      axi4_araddr      <= axi4_req_araddr;
      axi4_arprot      <= axi4_req_arprot;
      axi4_arvalid     <= axi4_req_arvalid;
      axi4_rready      <= axi4_req_rready;
      axi4_req_awready <= axi4_awready;
      axi4_req_wready  <= axi4_wready;
      axi4_req_bresp   <= axi4_bresp;
      axi4_req_bvalid  <= axi4_bvalid;
      axi4_req_arready <= axi4_arready;
      axi4_req_rdata   <= axi4_rdata;
      axi4_req_rresp   <= axi4_rresp;
      axi4_req_rvalid  <= axi4_rvalid;
    end if;
  end process;
end rtl;
