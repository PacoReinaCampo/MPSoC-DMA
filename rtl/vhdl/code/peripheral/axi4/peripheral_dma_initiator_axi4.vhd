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

-- Initiate DMA transfers using the AXI4 data path.

entity peripheral_dma_initiator_axi4 is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32;

    -- Request table capacity and index sizing.
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
    TILEID                 : integer := 0;
    NOC_PACKET_SIZE        : integer := 16
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- Control read (request) interface
    ctrl_read_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_read_req : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);

    -- Entries available for arbitration.
    valid : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);

    -- Control write (status) interface
    ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_done_en  : out   std_logic;

    -- NOC-Interface
    noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_out_valid : out   std_logic;
    noc_out_ready : in    std_logic;

    -- Incoming flits and flow control.
    noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_valid : in    std_logic;
    noc_in_ready : out   std_logic;

    -- AXI4-Lite interface for L2R data fetch
    axi4_req_awaddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_req_awprot  : out   std_logic_vector(2 downto 0);
    axi4_req_awvalid : out   std_logic;
    axi4_req_awready : in    std_logic;

    -- AXI4 write data signals for the initiator read path.
    axi4_req_wdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_req_wstrb  : out   std_logic_vector(3 downto 0);
    axi4_req_wvalid : out   std_logic;
    axi4_req_wready : in    std_logic;

    -- AXI4 write response signals for the initiator read path.
    axi4_req_bresp  : in    std_logic_vector(1 downto 0);
    axi4_req_bvalid : in    std_logic;
    axi4_req_bready : out   std_logic;

    -- AXI4 read address signals for the initiator read path.
    axi4_req_araddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_req_arprot  : out   std_logic_vector(2 downto 0);
    axi4_req_arvalid : out   std_logic;
    axi4_req_arready : in    std_logic;

    -- AXI4 read data signals for the initiator read path.
    axi4_req_rdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_req_rresp  : in    std_logic_vector(1 downto 0);
    axi4_req_rvalid : in    std_logic;
    axi4_req_rready : out   std_logic;

    -- AXI4-Lite interface for R2L data store
    axi4_res_awaddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_res_awprot  : out   std_logic_vector(2 downto 0);
    axi4_res_awvalid : out   std_logic;
    axi4_res_awready : in    std_logic;

    -- AXI4 write data signals for the response write path.
    axi4_res_wdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_res_wstrb  : out   std_logic_vector(3 downto 0);
    axi4_res_wvalid : out   std_logic;
    axi4_res_wready : in    std_logic;

    -- AXI4 write response signals for the response write path.
    axi4_res_bresp  : in    std_logic_vector(1 downto 0);
    axi4_res_bvalid : in    std_logic;
    axi4_res_bready : out   std_logic;

    -- AXI4 read address signals for the response write path.
    axi4_res_araddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_res_arprot  : out   std_logic_vector(2 downto 0);
    axi4_res_arvalid : out   std_logic;
    axi4_res_arready : in    std_logic;

    -- AXI4 read data signals for the response write path.
    axi4_res_rdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_res_rresp  : in    std_logic_vector(1 downto 0);
    axi4_res_rvalid : in    std_logic;
    axi4_res_rready : out   std_logic
  );
end peripheral_dma_initiator_axi4;

-- Connect packet generation, local reads and response handling.

architecture rtl of peripheral_dma_initiator_axi4 is

  component peripheral_dma_initiator_req_axi4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- AXI4 write address signals for the initiator read path.
      axi4_req_awaddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      axi4_req_awprot  : out   std_logic_vector(2 downto 0);
      axi4_req_awvalid : out   std_logic;
      axi4_req_awready : in    std_logic;

      -- AXI4 write data signals for the initiator read path.
      axi4_req_wdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      axi4_req_wstrb  : out   std_logic_vector(3 downto 0);
      axi4_req_wvalid : out   std_logic;
      axi4_req_wready : in    std_logic;

      -- AXI4 write response signals for the initiator read path.
      axi4_req_bresp  : in    std_logic_vector(1 downto 0);
      axi4_req_bvalid : in    std_logic;
      axi4_req_bready : out   std_logic;

      -- AXI4 read address signals for the initiator read path.
      axi4_req_araddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      axi4_req_arprot  : out   std_logic_vector(2 downto 0);
      axi4_req_arvalid : out   std_logic;
      axi4_req_arready : in    std_logic;

      -- AXI4 read data signals for the initiator read path.
      axi4_req_rdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      axi4_req_rresp  : in    std_logic_vector(1 downto 0);
      axi4_req_rvalid : in    std_logic;
      axi4_req_rready : out   std_logic;

      -- Local transfer command and payload flow control.
      req_start      : in    std_logic;
      req_is_l2r     : in    std_logic;
      req_size       : in    std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
      req_laddr      : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      req_data_valid : out   std_logic;
      req_data       : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      req_data_ready : in    std_logic
    );
  end component;

  component peripheral_dma_initiator_nocreq
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      TILEID                 : integer := 0;

      -- Maximum packet size in flits.
      NOC_PACKET_SIZE : integer := 16
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Outgoing flits and flow control.
      noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_out_valid : out   std_logic;
      noc_out_ready : in    std_logic;

      -- Index and contents of the selected descriptor.
      ctrl_read_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_read_req : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);

      -- Entries available for arbitration.
      valid : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);

      -- Completion index and write enable for the request table.
      ctrl_done_pos : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en  : in    std_logic;

      -- Local transfer command and payload flow control.
      req_start      : out   std_logic;
      req_is_l2r     : out   std_logic;
      req_laddr      : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      req_size       : out   std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
      req_data_valid : in    std_logic;
      req_data_ready : out   std_logic;
      req_data       : in    std_logic_vector(DATA_WIDTH - 1 downto 0)
    );
  end component;

  component peripheral_dma_initiator_nocres_axi4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Data path widths and transfer configuration.
      FLIT_WIDTH : integer := 34;

      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));

      -- Maximum packet size in flits.
      NOC_PACKET_SIZE : integer := 16;

      -- Width and encodings of the transaction state.
      STATE_WIDTH     : integer                      := 3;
      STATE_IDLE      : std_logic_vector(2 downto 0) := "000";
      STATE_GET_ADDR  : std_logic_vector(2 downto 0) := "001";
      STATE_DATA_AW_W : std_logic_vector(2 downto 0) := "010";
      STATE_GET_SIZE  : std_logic_vector(2 downto 0) := "011";
      STATE_DATA_B    : std_logic_vector(2 downto 0) := "100"
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Incoming flits and flow control.
      noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_in_valid : in    std_logic;
      noc_in_ready : out   std_logic;

      -- AXI4 write address signals for the local bus path.
      axi4_awaddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      axi4_awprot  : out   std_logic_vector(2 downto 0);
      axi4_awvalid : out   std_logic;
      axi4_awready : in    std_logic;

      -- AXI4 write data signals for the local bus path.
      axi4_wdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      axi4_wstrb  : out   std_logic_vector(3 downto 0);
      axi4_wvalid : out   std_logic;
      axi4_wready : in    std_logic;

      -- AXI4 write response signals for the local bus path.
      axi4_bresp  : in    std_logic_vector(1 downto 0);
      axi4_bvalid : in    std_logic;
      axi4_bready : out   std_logic;

      -- AXI4 read address signals for the local bus path.
      axi4_araddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      axi4_arprot  : out   std_logic_vector(2 downto 0);
      axi4_arvalid : out   std_logic;
      axi4_arready : in    std_logic;

      -- AXI4 read data signals for the local bus path.
      axi4_rdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      axi4_rresp  : in    std_logic_vector(1 downto 0);
      axi4_rvalid : in    std_logic;
      axi4_rready : out   std_logic;

      -- Completion index and write enable for the request table.
      ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en  : out   std_logic
    );
  end component;

  -- Local data stream for packet construction.
  signal req_data          : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal req_data_ready    : std_logic;
  signal req_data_valid    : std_logic;
  signal req_is_l2r        : std_logic;
  signal req_laddr         : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal req_size          : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal req_start         : std_logic;
  signal ctrl_done_pos_sgn : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal ctrl_done_en_sgn  : std_logic;

begin

  ctrl_done_pos <= ctrl_done_pos_sgn;
  ctrl_done_en  <= ctrl_done_en_sgn;

  -- Read payload data from the local AXI4 interface.
  u_dma_initiator_req_axi4 : peripheral_dma_initiator_req_axi4
    generic map (
      ADDR_WIDTH => ADDR_WIDTH,
      DATA_WIDTH => DATA_WIDTH
    )
    port map (
      clk => clk,
      rst => rst,

      axi4_req_awaddr  => axi4_req_awaddr(ADDR_WIDTH - 1 downto 0),
      axi4_req_awprot  => axi4_req_awprot(2 downto 0),
      axi4_req_awvalid => axi4_req_awvalid,
      axi4_req_awready => axi4_req_awready,

      axi4_req_wdata  => axi4_req_wdata(DATA_WIDTH - 1 downto 0),
      axi4_req_wstrb  => axi4_req_wstrb(3 downto 0),
      axi4_req_wvalid => axi4_req_wvalid,
      axi4_req_wready => axi4_req_wready,

      axi4_req_bresp  => axi4_req_bresp(1 downto 0),
      axi4_req_bvalid => axi4_req_bvalid,
      axi4_req_bready => axi4_req_bready,

      axi4_req_araddr  => axi4_req_araddr(ADDR_WIDTH - 1 downto 0),
      axi4_req_arprot  => axi4_req_arprot(2 downto 0),
      axi4_req_arvalid => axi4_req_arvalid,
      axi4_req_arready => axi4_req_arready,

      axi4_req_rdata  => axi4_req_rdata(DATA_WIDTH - 1 downto 0),
      axi4_req_rresp  => axi4_req_rresp(1 downto 0),
      axi4_req_rvalid => axi4_req_rvalid,
      axi4_req_rready => axi4_req_rready,

      req_start      => req_start,
      req_is_l2r     => req_is_l2r,
      req_size       => req_size(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0),
      req_laddr      => req_laddr(ADDR_WIDTH - 1 downto 0),
      req_data_valid => req_data_valid,
      req_data       => req_data(DATA_WIDTH - 1 downto 0),
      req_data_ready => req_data_ready
    );

  -- Select a pending transfer and build its request packets.
  u_dma_initiator_nocreq : peripheral_dma_initiator_nocreq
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

      noc_out_flit  => noc_out_flit(FLIT_WIDTH - 1 downto 0),
      noc_out_valid => noc_out_valid,
      noc_out_ready => noc_out_ready,

      ctrl_read_pos => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_read_req => ctrl_read_req(DMA_REQUEST_WIDTH - 1 downto 0),

      valid => valid(TABLE_ENTRIES - 1 downto 0),

      ctrl_done_pos => ctrl_done_pos_sgn(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en  => ctrl_done_en_sgn,

      req_start      => req_start,
      req_is_l2r     => req_is_l2r,
      req_laddr      => req_laddr(ADDR_WIDTH - 1 downto 0),
      req_size       => req_size(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0),
      req_data_valid => req_data_valid,
      req_data_ready => req_data_ready,
      req_data       => req_data(DATA_WIDTH - 1 downto 0)
    );

  -- Decode incoming responses and report completed requests.
  u_dma_initiator_nocres_axi4 : peripheral_dma_initiator_nocres_axi4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      clk => clk,
      rst => rst,

      noc_in_flit  => noc_in_flit(FLIT_WIDTH - 1 downto 0),
      noc_in_valid => noc_in_valid,
      noc_in_ready => noc_in_ready,

      axi4_awaddr  => axi4_res_awaddr(ADDR_WIDTH - 1 downto 0),
      axi4_awprot  => axi4_res_awprot(2 downto 0),
      axi4_awvalid => axi4_res_awvalid,
      axi4_awready => axi4_res_awready,

      axi4_wdata  => axi4_res_wdata(DATA_WIDTH - 1 downto 0),
      axi4_wstrb  => axi4_res_wstrb(3 downto 0),
      axi4_wvalid => axi4_res_wvalid,
      axi4_wready => axi4_res_wready,

      axi4_bresp  => axi4_res_bresp(1 downto 0),
      axi4_bvalid => axi4_res_bvalid,
      axi4_bready => axi4_res_bready,

      axi4_araddr  => axi4_res_araddr(ADDR_WIDTH - 1 downto 0),
      axi4_arprot  => axi4_res_arprot(2 downto 0),
      axi4_arvalid => axi4_res_arvalid,
      axi4_arready => axi4_res_arready,

      axi4_rdata  => axi4_res_rdata(DATA_WIDTH - 1 downto 0),
      axi4_rresp  => axi4_res_rresp(1 downto 0),
      axi4_rvalid => axi4_res_rvalid,
      axi4_rready => axi4_res_rready,

      ctrl_done_pos => ctrl_done_pos_sgn(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en  => ctrl_done_en_sgn
    );

end rtl;
