////////////////////////////////////////////////////////////////////////////////
//                                            __ _      _     _               //
//                                           / _(_)    | |   | |              //
//                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              //
//               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              //
//              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              //
//               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              //
//                  | |                                                       //
//                  |_|                                                       //
//                                                                            //
//                                                                            //
//              MPSoC-RISCV CPU                                               //
//              Direct Access Memory Interface                                //
//              AMBA4 AXI-Lite Bus Interface                                  //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2019 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Michael Tempelmeier <michael.tempelmeier@tum.de>
//   Stefan Wallentowitz <stefan@wallentowitz.de>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_dma_pkg::*;
import peripheral_axi4_pkg::*;

// Connect request tracking, initiator and target logic to the shared local bus.
module peripheral_dma_top_axi4 #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32,

  // Number of request slots and associated table configuration.
  parameter TABLE_ENTRIES          = 4,
  parameter TABLE_ENTRIES_PTRWIDTH = $clog2(4),
  parameter TILEID                 = 0,
  parameter NOC_PACKET_SIZE        = 16,
  parameter GENERATE_INTERRUPT     = 1
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // NoC request flits and ready/valid flow control.
  input  [FLIT_WIDTH-1:0] noc_in_req_flit,
  input                   noc_in_req_valid,
  output                  noc_in_req_ready,

  // NoC response flits and ready/valid flow control.
  input  [FLIT_WIDTH-1:0] noc_in_res_flit,
  input                   noc_in_res_valid,
  output                  noc_in_res_ready,

  // NoC request flits and ready/valid flow control.
  output [FLIT_WIDTH-1:0] noc_out_req_flit,
  output                  noc_out_req_valid,
  input                   noc_out_req_ready,

  // NoC response flits and ready/valid flow control.
  output [FLIT_WIDTH-1:0] noc_out_res_flit,
  output                  noc_out_res_valid,
  input                   noc_out_res_ready,

  // AXI4-Lite Slave Interface (DMA Configuration)
  input  [ADDR_WIDTH-1:0] axi4_if_awaddr,
  input  [           2:0] axi4_if_awprot,
  input                   axi4_if_awvalid,
  output                  axi4_if_awready,

  // AXI write data channel for the configuration port.
  input  [DATA_WIDTH-1:0] axi4_if_wdata,
  input  [           3:0] axi4_if_wstrb,
  input                   axi4_if_wvalid,
  output                  axi4_if_wready,

  // AXI write response channel for the configuration port.
  output [1:0] axi4_if_bresp,
  output       axi4_if_bvalid,
  input        axi4_if_bready,

  // AXI read address channel for the configuration port.
  input  [ADDR_WIDTH-1:0] axi4_if_araddr,
  input  [           2:0] axi4_if_arprot,
  input                   axi4_if_arvalid,
  output                  axi4_if_arready,

  // AXI read data and handshake signals for the configuration port.
  output [DATA_WIDTH-1:0] axi4_if_rdata,
  output [           1:0] axi4_if_rresp,
  output                  axi4_if_rvalid,
  input                   axi4_if_rready,

  // AXI4-Lite Master Interface (Local Memory)
  output reg [ADDR_WIDTH-1:0] axi4_awaddr,
  output reg [           2:0] axi4_awprot,
  output reg                  axi4_awvalid,
  input                       axi4_awready,

  // AXI write data channel for the bus.
  output reg [DATA_WIDTH-1:0] axi4_wdata,
  output reg [           3:0] axi4_wstrb,
  output reg                  axi4_wvalid,
  input                       axi4_wready,

  // AXI write response channel for the bus.
  input      [1:0] axi4_bresp,
  input            axi4_bvalid,
  output reg       axi4_bready,

  // AXI read address channel for the bus.
  output reg [ADDR_WIDTH-1:0] axi4_araddr,
  output reg [           2:0] axi4_arprot,
  output reg                  axi4_arvalid,
  input                       axi4_arready,

  // AXI read data and handshake signals for the bus.
  input      [DATA_WIDTH-1:0] axi4_rdata,
  input      [           1:0] axi4_rresp,
  input                       axi4_rvalid,
  output reg                  axi4_rready,

  // Completion interrupt outputs.
  output [TABLE_ENTRIES-1:0] irq
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // State encodings for shared bus arbitration.
  localparam STATE_AXI4_ARB_REQ = 2'b00;
  localparam STATE_AXI4_ARB_RES = 2'b01;
  localparam STATE_AXI4_ARB_TARGET = 2'b10;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // AXI write address channel for the request engine.
  wire [ADDR_WIDTH-1:0] axi4_req_awaddr;
  wire [           2:0] axi4_req_awprot;
  wire                  axi4_req_awvalid;
  // AXI write address channel for the request engine.
  reg                   axi4_req_awready;
  // AXI write data channel for the request engine.
  wire [DATA_WIDTH-1:0] axi4_req_wdata;
  wire [           3:0] axi4_req_wstrb;
  wire                  axi4_req_wvalid;
  // AXI write data channel for the request engine.
  reg                   axi4_req_wready;
  reg  [           1:0] axi4_req_bresp;
  reg                   axi4_req_bvalid;
  // AXI write response and read address channels for the request engine.
  wire                  axi4_req_bready;
  wire [ADDR_WIDTH-1:0] axi4_req_araddr;
  wire [           2:0] axi4_req_arprot;
  wire                  axi4_req_arvalid;
  // AXI read data and handshake signals for the request engine.
  reg                   axi4_req_arready;
  reg  [DATA_WIDTH-1:0] axi4_req_rdata;
  reg  [           1:0] axi4_req_rresp;
  reg                   axi4_req_rvalid;
  // AXI read data and handshake signals for the request engine.
  wire                  axi4_req_rready;

  // AXI write address channel for the response engine.
  wire [ADDR_WIDTH-1:0] axi4_res_awaddr;
  wire [           2:0] axi4_res_awprot;
  wire                  axi4_res_awvalid;
  // AXI write address channel for the response engine.
  reg                   axi4_res_awready;
  // AXI write data channel for the response engine.
  wire [DATA_WIDTH-1:0] axi4_res_wdata;
  wire [           3:0] axi4_res_wstrb;
  wire                  axi4_res_wvalid;
  // AXI write data channel for the response engine.
  reg                   axi4_res_wready;
  reg  [           1:0] axi4_res_bresp;
  reg                   axi4_res_bvalid;
  // AXI write response and read address channels for the response engine.
  wire                  axi4_res_bready;
  wire [ADDR_WIDTH-1:0] axi4_res_araddr;
  wire [           2:0] axi4_res_arprot;
  wire                  axi4_res_arvalid;
  // AXI read data and handshake signals for the response engine.
  reg                   axi4_res_arready;
  reg  [DATA_WIDTH-1:0] axi4_res_rdata;
  reg  [           1:0] axi4_res_rresp;
  reg                   axi4_res_rvalid;
  // AXI read data and handshake signals for the response engine.
  wire                  axi4_res_rready;

  // AXI write address channel for the target engine.
  wire [ADDR_WIDTH-1:0] axi4_target_awaddr;
  wire [           2:0] axi4_target_awprot;
  wire                  axi4_target_awvalid;
  // AXI write address channel for the target engine.
  reg                   axi4_target_awready;
  // AXI write data channel for the target engine.
  wire [DATA_WIDTH-1:0] axi4_target_wdata;
  wire [           3:0] axi4_target_wstrb;
  wire                  axi4_target_wvalid;
  // AXI write data channel for the target engine.
  reg                   axi4_target_wready;
  reg  [           1:0] axi4_target_bresp;
  reg                   axi4_target_bvalid;
  // AXI write response and read address channels for the target engine.
  wire                  axi4_target_bready;
  wire [ADDR_WIDTH-1:0] axi4_target_araddr;
  wire [           2:0] axi4_target_arprot;
  wire                  axi4_target_arvalid;
  // AXI read data and handshake signals for the target engine.
  reg                   axi4_target_arready;
  reg  [DATA_WIDTH-1:0] axi4_target_rdata;
  reg  [           1:0] axi4_target_rresp;
  reg                   axi4_target_rvalid;
  // AXI read data and handshake signals for the target engine.
  wire                  axi4_target_rready;

  // Completion feedback for the selected request table slot.
  wire                              ctrl_done_en;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_done_pos;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_read_pos;
  wire [DMA_REQUEST_WIDTH     -1:0] ctrl_read_req;
  wire [TABLE_ENTRIES         -1:0] done;
  wire                              if_valid_en;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] if_valid_pos;
  wire                              if_valid_set;
  wire                              if_validrd_en;
  wire                              if_write_en;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] if_write_pos;
  wire [DMA_REQUEST_WIDTH     -1:0] if_write_req;
  wire [DMA_REQMASK_WIDTH     -1:0] if_write_select;
  wire [TABLE_ENTRIES         -1:0] valid;

  // Request table read and update addresses.
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_out_read_pos;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_in_read_pos;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_write_pos;

  // Arbitration ownership and transfer activity for the shared bus.
  reg [1:0] axi4_arb;
  reg [1:0] nxt_axi4_arb;

  // Active engines participating in bus arbitration.
  wire axi4_req_active;
  wire axi4_res_active;
  wire axi4_target_active;
  wire axi4_arb_active;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign ctrl_out_read_pos = 0;
  assign ctrl_in_read_pos  = 0;
  assign ctrl_write_pos    = 0;

  // Connect the dma interface axi4 interface.
  peripheral_dma_interface_axi4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID)
  ) u_dma_interface_axi4 (
    .clk(clk),
    .rst(rst),

    .axi4_if_awaddr (axi4_if_awaddr[ADDR_WIDTH-1:0]),
    .axi4_if_awprot (axi4_if_awprot[2:0]),
    .axi4_if_awvalid(axi4_if_awvalid),
    .axi4_if_awready(axi4_if_awready),

    .axi4_if_wdata (axi4_if_wdata[DATA_WIDTH-1:0]),
    .axi4_if_wstrb (axi4_if_wstrb[3:0]),
    .axi4_if_wvalid(axi4_if_wvalid),
    .axi4_if_wready(axi4_if_wready),

    .axi4_if_bresp (axi4_if_bresp[1:0]),
    .axi4_if_bvalid(axi4_if_bvalid),
    .axi4_if_bready(axi4_if_bready),

    .axi4_if_araddr (axi4_if_araddr[ADDR_WIDTH-1:0]),
    .axi4_if_arprot (axi4_if_arprot[2:0]),
    .axi4_if_arvalid(axi4_if_arvalid),
    .axi4_if_arready(axi4_if_arready),

    .axi4_if_rdata (axi4_if_rdata[DATA_WIDTH-1:0]),
    .axi4_if_rresp (axi4_if_rresp[1:0]),
    .axi4_if_rvalid(axi4_if_rvalid),
    .axi4_if_rready(axi4_if_rready),

    .if_write_req   (if_write_req[DMA_REQUEST_WIDTH-1:0]),
    .if_write_pos   (if_write_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .if_write_select(if_write_select[DMA_REQMASK_WIDTH-1:0]),
    .if_write_en    (if_write_en),

    .if_valid_pos (if_valid_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .if_valid_set (if_valid_set),
    .if_valid_en  (if_valid_en),
    .if_validrd_en(if_validrd_en),

    .done(done[TABLE_ENTRIES-1:0])
  );

  // Connect the dma request table interface.
  peripheral_dma_request_table #(
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .GENERATE_INTERRUPT    (GENERATE_INTERRUPT)
  ) u_dma_request_table (
    .clk(clk),
    .rst(rst),

    .if_write_req   (if_write_req[DMA_REQUEST_WIDTH-1:0]),
    .if_write_pos   (if_write_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .if_write_select(if_write_select[DMA_REQMASK_WIDTH-1:0]),
    .if_write_en    (if_write_en),

    .if_valid_pos (if_valid_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .if_valid_set (if_valid_set),
    .if_valid_en  (if_valid_en),
    .if_validrd_en(if_validrd_en),

    .ctrl_read_req(ctrl_read_req[DMA_REQUEST_WIDTH-1:0]),
    .ctrl_read_pos(ctrl_read_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),

    .ctrl_done_pos(ctrl_done_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_done_en (ctrl_done_en),

    .valid(valid[TABLE_ENTRIES-1:0]),
    .done (done[TABLE_ENTRIES-1:0]),

    .irq(irq[TABLE_ENTRIES-1:0])
  );

  // Connect the dma initiator axi4 interface.
  peripheral_dma_initiator_axi4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_axi4 (
    .clk(clk),
    .rst(rst),

    .ctrl_read_pos(ctrl_read_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_read_req(ctrl_read_req[DMA_REQUEST_WIDTH-1:0]),

    .ctrl_done_pos(ctrl_done_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_done_en (ctrl_done_en),

    .valid(valid[TABLE_ENTRIES-1:0]),

    .noc_out_flit (noc_out_req_flit[FLIT_WIDTH-1:0]),
    .noc_out_valid(noc_out_req_valid),
    .noc_out_ready(noc_out_req_ready),

    .noc_in_flit (noc_in_res_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_res_valid),
    .noc_in_ready(noc_in_res_ready),

    .axi4_req_awaddr (axi4_req_awaddr[ADDR_WIDTH-1:0]),
    .axi4_req_awprot (axi4_req_awprot[2:0]),
    .axi4_req_awvalid(axi4_req_awvalid),
    .axi4_req_awready(axi4_req_awready),

    .axi4_req_wdata (axi4_req_wdata[DATA_WIDTH-1:0]),
    .axi4_req_wstrb (axi4_req_wstrb[3:0]),
    .axi4_req_wvalid(axi4_req_wvalid),
    .axi4_req_wready(axi4_req_wready),

    .axi4_req_bresp (axi4_req_bresp[1:0]),
    .axi4_req_bvalid(axi4_req_bvalid),
    .axi4_req_bready(axi4_req_bready),

    .axi4_req_araddr (axi4_req_araddr[ADDR_WIDTH-1:0]),
    .axi4_req_arprot (axi4_req_arprot[2:0]),
    .axi4_req_arvalid(axi4_req_arvalid),
    .axi4_req_arready(axi4_req_arready),

    .axi4_req_rdata (axi4_req_rdata[DATA_WIDTH-1:0]),
    .axi4_req_rresp (axi4_req_rresp[1:0]),
    .axi4_req_rvalid(axi4_req_rvalid),
    .axi4_req_rready(axi4_req_rready),

    .axi4_res_awaddr (axi4_res_awaddr[ADDR_WIDTH-1:0]),
    .axi4_res_awprot (axi4_res_awprot[2:0]),
    .axi4_res_awvalid(axi4_res_awvalid),
    .axi4_res_awready(axi4_res_awready),

    .axi4_res_wdata (axi4_res_wdata[DATA_WIDTH-1:0]),
    .axi4_res_wstrb (axi4_res_wstrb[3:0]),
    .axi4_res_wvalid(axi4_res_wvalid),
    .axi4_res_wready(axi4_res_wready),

    .axi4_res_bresp (axi4_res_bresp[1:0]),
    .axi4_res_bvalid(axi4_res_bvalid),
    .axi4_res_bready(axi4_res_bready),

    .axi4_res_araddr (axi4_res_araddr[ADDR_WIDTH-1:0]),
    .axi4_res_arprot (axi4_res_arprot[2:0]),
    .axi4_res_arvalid(axi4_res_arvalid),
    .axi4_res_arready(axi4_res_arready),

    .axi4_res_rdata (axi4_res_rdata[DATA_WIDTH-1:0]),
    .axi4_res_rresp (axi4_res_rresp[1:0]),
    .axi4_res_rvalid(axi4_res_rvalid),
    .axi4_res_rready(axi4_res_rready)
  );

  // Connect the dma target axi4 interface.
  peripheral_dma_target_axi4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_target_axi4 (
    .clk(clk),
    .rst(rst),

    .noc_out_flit (noc_out_res_flit[FLIT_WIDTH-1:0]),
    .noc_out_valid(noc_out_res_valid),
    .noc_out_ready(noc_out_res_ready),

    .noc_in_flit (noc_in_req_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_req_valid),
    .noc_in_ready(noc_in_req_ready),

    .axi4_awaddr (axi4_target_awaddr[ADDR_WIDTH-1:0]),
    .axi4_awprot (axi4_target_awprot[2:0]),
    .axi4_awvalid(axi4_target_awvalid),
    .axi4_awready(axi4_target_awready),

    .axi4_wdata (axi4_target_wdata[DATA_WIDTH-1:0]),
    .axi4_wstrb (axi4_target_wstrb[3:0]),
    .axi4_wvalid(axi4_target_wvalid),
    .axi4_wready(axi4_target_wready),

    .axi4_bresp (axi4_target_bresp[1:0]),
    .axi4_bvalid(axi4_target_bvalid),
    .axi4_bready(axi4_target_bready),

    .axi4_araddr (axi4_target_araddr[ADDR_WIDTH-1:0]),
    .axi4_arprot (axi4_target_arprot[2:0]),
    .axi4_arvalid(axi4_target_arvalid),
    .axi4_arready(axi4_target_arready),

    .axi4_rdata (axi4_target_rdata[DATA_WIDTH-1:0]),
    .axi4_rresp (axi4_target_rresp[1:0]),
    .axi4_rvalid(axi4_target_rvalid),
    .axi4_rready(axi4_target_rready)
  );

  // Register ownership of the shared bus.
  always @(posedge clk) begin : p_register_owner
    if (rst) begin
      axi4_arb <= STATE_AXI4_ARB_TARGET;
    end else begin
      axi4_arb <= nxt_axi4_arb;
    end
  end

  assign axi4_req_active = axi4_req_arvalid | axi4_req_rready;
  assign axi4_res_active = axi4_res_awvalid | axi4_res_wvalid | axi4_res_bready;
  assign axi4_target_active = axi4_target_awvalid | axi4_target_wvalid | axi4_target_bready | axi4_target_arvalid |
    axi4_target_rready;

  assign axi4_arb_active = ((axi4_arb == STATE_AXI4_ARB_REQ) & axi4_req_active) |
    ((axi4_arb == STATE_AXI4_ARB_RES) & axi4_res_active) | ((axi4_arb == STATE_AXI4_ARB_TARGET) & axi4_target_active);

  // Select the next owner among request, response and target traffic.
  always @(*) begin : p_arbitrate_bus
    if (axi4_arb_active) begin
      nxt_axi4_arb = axi4_arb;
    end else begin
      if (axi4_target_active) begin
        nxt_axi4_arb = STATE_AXI4_ARB_TARGET;
      end else if (axi4_res_active) begin
        nxt_axi4_arb = STATE_AXI4_ARB_RES;
      end else if (axi4_req_active) begin
        nxt_axi4_arb = STATE_AXI4_ARB_REQ;
      end else begin
        nxt_axi4_arb = STATE_AXI4_ARB_TARGET;
      end
    end
  end

  // Route outputs from the selected engine to the shared bus.
  always @(*) begin : p_route_bus
    axi4_awaddr  = {ADDR_WIDTH{1'b0}};
    axi4_awprot  = AXI_PROTECTION_NORMAL;
    axi4_awvalid = 1'b0;
    axi4_wdata   = {DATA_WIDTH{1'b0}};
    axi4_wstrb   = 4'b0000;
    axi4_wvalid  = 1'b0;
    axi4_bready  = 1'b0;
    axi4_araddr  = {ADDR_WIDTH{1'b0}};
    axi4_arprot  = AXI_PROTECTION_NORMAL;
    axi4_arvalid = 1'b0;
    axi4_rready  = 1'b0;

    axi4_req_awready = 1'b0;
    axi4_req_wready  = 1'b0;
    axi4_req_bresp   = AXI_RESPONSE_OKAY;
    axi4_req_bvalid  = 1'b0;
    axi4_req_arready = 1'b0;
    axi4_req_rdata   = {DATA_WIDTH{1'b0}};
    axi4_req_rresp   = AXI_RESPONSE_OKAY;
    axi4_req_rvalid  = 1'b0;

    axi4_res_awready = 1'b0;
    axi4_res_wready  = 1'b0;
    axi4_res_bresp   = AXI_RESPONSE_OKAY;
    axi4_res_bvalid  = 1'b0;
    axi4_res_arready = 1'b0;
    axi4_res_rdata   = {DATA_WIDTH{1'b0}};
    axi4_res_rresp   = AXI_RESPONSE_OKAY;
    axi4_res_rvalid  = 1'b0;

    axi4_target_awready = 1'b0;
    axi4_target_wready  = 1'b0;
    axi4_target_bresp   = AXI_RESPONSE_OKAY;
    axi4_target_bvalid  = 1'b0;
    axi4_target_arready = 1'b0;
    axi4_target_rdata   = {DATA_WIDTH{1'b0}};
    axi4_target_rresp   = AXI_RESPONSE_OKAY;
    axi4_target_rvalid  = 1'b0;

    if (axi4_arb == STATE_AXI4_ARB_TARGET) begin
      axi4_awaddr         = axi4_target_awaddr;
      axi4_awprot         = axi4_target_awprot;
      axi4_awvalid        = axi4_target_awvalid;
      axi4_wdata          = axi4_target_wdata;
      axi4_wstrb          = axi4_target_wstrb;
      axi4_wvalid         = axi4_target_wvalid;
      axi4_bready         = axi4_target_bready;
      axi4_araddr         = axi4_target_araddr;
      axi4_arprot         = axi4_target_arprot;
      axi4_arvalid        = axi4_target_arvalid;
      axi4_rready         = axi4_target_rready;
      axi4_target_awready = axi4_awready;
      axi4_target_wready  = axi4_wready;
      axi4_target_bresp   = axi4_bresp;
      axi4_target_bvalid  = axi4_bvalid;
      axi4_target_arready = axi4_arready;
      axi4_target_rdata   = axi4_rdata;
      axi4_target_rresp   = axi4_rresp;
      axi4_target_rvalid  = axi4_rvalid;
    end else if (axi4_arb == STATE_AXI4_ARB_RES) begin
      axi4_awaddr      = axi4_res_awaddr;
      axi4_awprot      = axi4_res_awprot;
      axi4_awvalid     = axi4_res_awvalid;
      axi4_wdata       = axi4_res_wdata;
      axi4_wstrb       = axi4_res_wstrb;
      axi4_wvalid      = axi4_res_wvalid;
      axi4_bready      = axi4_res_bready;
      axi4_araddr      = axi4_res_araddr;
      axi4_arprot      = axi4_res_arprot;
      axi4_arvalid     = axi4_res_arvalid;
      axi4_rready      = axi4_res_rready;
      axi4_res_awready = axi4_awready;
      axi4_res_wready  = axi4_wready;
      axi4_res_bresp   = axi4_bresp;
      axi4_res_bvalid  = axi4_bvalid;
      axi4_res_arready = axi4_arready;
      axi4_res_rdata   = axi4_rdata;
      axi4_res_rresp   = axi4_rresp;
      axi4_res_rvalid  = axi4_rvalid;
    end else if (axi4_arb == STATE_AXI4_ARB_REQ) begin
      axi4_awaddr      = axi4_req_awaddr;
      axi4_awprot      = axi4_req_awprot;
      axi4_awvalid     = axi4_req_awvalid;
      axi4_wdata       = axi4_req_wdata;
      axi4_wstrb       = axi4_req_wstrb;
      axi4_wvalid      = axi4_req_wvalid;
      axi4_bready      = axi4_req_bready;
      axi4_araddr      = axi4_req_araddr;
      axi4_arprot      = axi4_req_arprot;
      axi4_arvalid     = axi4_req_arvalid;
      axi4_rready      = axi4_req_rready;
      axi4_req_awready = axi4_awready;
      axi4_req_wready  = axi4_wready;
      axi4_req_bresp   = axi4_bresp;
      axi4_req_bvalid  = axi4_bvalid;
      axi4_req_arready = axi4_arready;
      axi4_req_rdata   = axi4_rdata;
      axi4_req_rresp   = axi4_rresp;
      axi4_req_rvalid  = axi4_rvalid;
    end
  end
endmodule
