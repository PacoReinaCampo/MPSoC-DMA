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
//              AMBA4 AHB-Lite Bus Interface                                  //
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
import peripheral_ahb4_pkg::*;

// Connect request tracking, initiator and target logic to the shared local bus.
module peripheral_dma_top_ahb4 #(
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

  // AHB address, write data and transfer controls for the configuration port.
  input                  ahb4_if_hsel,
  input [ADDR_WIDTH-1:0] ahb4_if_haddr,
  input [DATA_WIDTH-1:0] ahb4_if_hwdata,
  input                  ahb4_if_hwrite,
  input [           2:0] ahb4_if_hsize,
  input [           2:0] ahb4_if_hburst,
  input [           3:0] ahb4_if_hprot,
  input [           1:0] ahb4_if_htrans,
  input                  ahb4_if_hmastlock,

  // AHB read data, completion and response status for the configuration port.
  output [DATA_WIDTH-1:0] ahb4_if_hrdata,
  output                  ahb4_if_hready,
  output                  ahb4_if_hresp,

  // AHB address, write data and transfer controls for the bus.
  output reg                  ahb4_hsel,
  output reg [ADDR_WIDTH-1:0] ahb4_haddr,
  output reg [DATA_WIDTH-1:0] ahb4_hwdata,
  output reg                  ahb4_hwrite,
  output reg [           2:0] ahb4_hsize,
  output reg [           2:0] ahb4_hburst,
  output reg [           3:0] ahb4_hprot,
  output reg [           1:0] ahb4_htrans,
  output reg                  ahb4_hmastlock,

  // AHB read data, completion and response status for the bus.
  input [DATA_WIDTH-1:0] ahb4_hrdata,
  input                  ahb4_hready,
  input                  ahb4_hresp,

  // Completion interrupt outputs.
  output [TABLE_ENTRIES-1:0] irq
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // State encodings for shared bus arbitration.
  localparam STATE_AHB4_ARB_REQ = 2'b00;
  localparam STATE_AHB4_ARB_RES = 2'b01;
  localparam STATE_AHB4_ARB_TARGET = 2'b10;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // AHB address, write data and transfer controls for the request engine.
  wire [ADDR_WIDTH-1:0] ahb4_req_haddr;
  wire [DATA_WIDTH-1:0] ahb4_req_hwdata;
  wire                  ahb4_req_hmastlock;
  wire                  ahb4_req_hsel;
  wire                  ahb4_req_hwrite;
  wire [           2:0] ahb4_req_hsize;
  wire [           3:0] ahb4_req_hprot;
  wire [           2:0] ahb4_req_hburst;
  wire [           1:0] ahb4_req_htrans;

  // AHB read data, completion and response status for the request engine.
  reg [DATA_WIDTH-1:0] ahb4_req_hrdata;
  reg                  ahb4_req_hready;
  reg                  ahb4_req_hresp;

  // AHB address, write data and transfer controls for the response engine.
  wire [ADDR_WIDTH-1:0] ahb4_res_haddr;
  wire [DATA_WIDTH-1:0] ahb4_res_hwdata;
  wire                  ahb4_res_hmastlock;
  wire                  ahb4_res_hsel;
  wire                  ahb4_res_hwrite;
  wire [           2:0] ahb4_res_hsize;
  wire [           3:0] ahb4_res_hprot;
  wire [           2:0] ahb4_res_hburst;
  wire [           1:0] ahb4_res_htrans;

  // AHB read data, completion and response status for the response engine.
  reg [DATA_WIDTH-1:0] ahb4_res_hrdata;
  reg                  ahb4_res_hready;
  reg                  ahb4_res_hresp;

  // AHB address, write data and transfer controls for the target engine.
  wire [ADDR_WIDTH-1:0] ahb4_target_haddr;
  wire [DATA_WIDTH-1:0] ahb4_target_hwdata;
  wire                  ahb4_target_hmastlock;
  wire                  ahb4_target_hsel;
  wire                  ahb4_target_hwrite;
  wire [           2:0] ahb4_target_hsize;
  wire [           3:0] ahb4_target_hprot;
  wire [           2:0] ahb4_target_hburst;
  wire [           1:0] ahb4_target_htrans;

  // AHB read data, completion and response status for the target engine.
  reg [DATA_WIDTH-1:0] ahb4_target_hrdata;
  reg                  ahb4_target_hready;
  reg                  ahb4_target_hresp;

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

  // Arbitration ownership and transfer activity for the shared bus.
  reg [1:0] ahb4_arb;
  reg [1:0] nxt_ahb4_arb;

  // Arbitration ownership and transfer activity for the shared bus.
  wire ahb4_arb_active;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Connect the dma interface ahb4 interface.
  peripheral_dma_interface_ahb4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID)
  ) u_dma_interface_ahb4 (
    .clk(clk),
    .rst(rst),

    .ahb4_if_hsel     (ahb4_if_hsel),
    .ahb4_if_haddr    (ahb4_if_haddr[ADDR_WIDTH-1:0]),
    .ahb4_if_hwdata   (ahb4_if_hwdata[DATA_WIDTH-1:0]),
    .ahb4_if_hwrite   (ahb4_if_hwrite),
    .ahb4_if_hsize    (ahb4_if_hsize[2:0]),
    .ahb4_if_hburst   (ahb4_if_hburst[2:0]),
    .ahb4_if_hprot    (ahb4_if_hprot[3:0]),
    .ahb4_if_htrans   (ahb4_if_htrans[1:0]),
    .ahb4_if_hmastlock(ahb4_if_hmastlock),

    .ahb4_if_hrdata(ahb4_if_hrdata[DATA_WIDTH-1:0]),
    .ahb4_if_hready(ahb4_if_hready),
    .ahb4_if_hresp (ahb4_if_hresp),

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

  // Connect the dma initiator ahb4 interface.
  peripheral_dma_initiator_ahb4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_ahb4 (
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

    .ahb4_req_hsel     (ahb4_req_hsel),
    .ahb4_req_haddr    (ahb4_req_haddr[ADDR_WIDTH-1:0]),
    .ahb4_req_hwdata   (ahb4_req_hwdata[DATA_WIDTH-1:0]),
    .ahb4_req_hwrite   (ahb4_req_hwrite),
    .ahb4_req_hsize    (ahb4_req_hsize[2:0]),
    .ahb4_req_hburst   (ahb4_req_hburst[2:0]),
    .ahb4_req_hprot    (ahb4_req_hprot[3:0]),
    .ahb4_req_htrans   (ahb4_req_htrans[1:0]),
    .ahb4_req_hmastlock(ahb4_req_hmastlock),

    .ahb4_req_hrdata(ahb4_req_hrdata[DATA_WIDTH-1:0]),
    .ahb4_req_hready(ahb4_req_hready),
    .ahb4_req_hresp (ahb4_req_hresp),

    .ahb4_res_hsel     (ahb4_res_hsel),
    .ahb4_res_haddr    (ahb4_res_haddr[ADDR_WIDTH-1:0]),
    .ahb4_res_hwdata   (ahb4_res_hwdata[DATA_WIDTH-1:0]),
    .ahb4_res_hwrite   (ahb4_res_hwrite),
    .ahb4_res_hsize    (ahb4_res_hsize[2:0]),
    .ahb4_res_hburst   (ahb4_res_hburst[2:0]),
    .ahb4_res_hprot    (ahb4_res_hprot[3:0]),
    .ahb4_res_htrans   (ahb4_res_htrans[1:0]),
    .ahb4_res_hmastlock(ahb4_res_hmastlock),

    .ahb4_res_hrdata(ahb4_res_hrdata[DATA_WIDTH-1:0]),
    .ahb4_res_hready(ahb4_res_hready),
    .ahb4_res_hresp (ahb4_res_hresp)
  );

  // Connect the dma target ahb4 interface.
  peripheral_dma_target_ahb4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_target_ahb4 (
    .clk(clk),
    .rst(rst),

    .noc_out_flit (noc_out_res_flit[FLIT_WIDTH-1:0]),
    .noc_out_valid(noc_out_res_valid),
    .noc_out_ready(noc_out_res_ready),

    .noc_in_flit (noc_in_req_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_req_valid),
    .noc_in_ready(noc_in_req_ready),

    .ahb4_hsel     (ahb4_target_hsel),
    .ahb4_haddr    (ahb4_target_haddr[ADDR_WIDTH-1:0]),
    .ahb4_hwdata   (ahb4_target_hwdata[DATA_WIDTH-1:0]),
    .ahb4_hwrite   (ahb4_target_hwrite),
    .ahb4_hsize    (ahb4_target_hsize[2:0]),
    .ahb4_hburst   (ahb4_target_hburst[2:0]),
    .ahb4_hprot    (ahb4_target_hprot[3:0]),
    .ahb4_htrans   (ahb4_target_htrans[1:0]),
    .ahb4_hmastlock(ahb4_target_hmastlock),

    .ahb4_hrdata(ahb4_target_hrdata[DATA_WIDTH-1:0]),
    .ahb4_hready(ahb4_target_hready),
    .ahb4_hresp (ahb4_target_hresp)
  );

  // Register ownership of the shared bus.
  always @(posedge clk) begin : p_register_owner
    if (rst) begin
      ahb4_arb <= STATE_AHB4_ARB_TARGET;
    end else begin
      ahb4_arb <= nxt_ahb4_arb;
    end
  end

  assign ahb4_arb_active = ((ahb4_arb == STATE_AHB4_ARB_REQ) & ahb4_req_hsel) |
    ((ahb4_arb == STATE_AHB4_ARB_RES) & ahb4_res_hsel) | ((ahb4_arb == STATE_AHB4_ARB_TARGET) & ahb4_target_hsel);

  // Select the next owner among request, response and target traffic.
  always @(*) begin : p_arbitrate_bus
    if (ahb4_arb_active) begin
      nxt_ahb4_arb = ahb4_arb;
    end else begin
      if (ahb4_target_hsel) begin
        nxt_ahb4_arb = STATE_AHB4_ARB_TARGET;
      end else if (ahb4_res_hsel) begin
        nxt_ahb4_arb = STATE_AHB4_ARB_RES;
      end else if (ahb4_req_hsel) begin
        nxt_ahb4_arb = STATE_AHB4_ARB_REQ;
      end else begin
        nxt_ahb4_arb = STATE_AHB4_ARB_TARGET;
      end
    end
  end

  // Route outputs from the selected engine to the shared bus.
  always @(*) begin : p_route_bus
    if (ahb4_arb == STATE_AHB4_ARB_TARGET) begin
      ahb4_haddr         = ahb4_target_haddr;
      ahb4_hwdata        = ahb4_target_hwdata;
      ahb4_hmastlock     = ahb4_target_hmastlock;
      ahb4_hsel          = ahb4_target_hsel;
      ahb4_hsize         = ahb4_target_hsize;
      ahb4_hprot         = ahb4_target_hprot;
      ahb4_hwrite        = ahb4_target_hwrite;
      ahb4_htrans        = ahb4_target_htrans;
      ahb4_hburst        = ahb4_target_hburst;
      ahb4_target_hready = ahb4_hready;
      ahb4_target_hrdata = ahb4_hrdata;
      ahb4_target_hresp  = ahb4_hresp;
      ahb4_req_hready    = 1'b0;
      ahb4_req_hrdata    = {DATA_WIDTH{1'b0}};
      ahb4_req_hresp     = HRESP_OKAY;
      ahb4_res_hready    = 1'b0;
      ahb4_res_hrdata    = {DATA_WIDTH{1'b0}};
      ahb4_res_hresp     = HRESP_OKAY;
    end else if (ahb4_arb == STATE_AHB4_ARB_RES) begin
      ahb4_haddr         = ahb4_res_haddr;
      ahb4_hwdata        = ahb4_res_hwdata;
      ahb4_hmastlock     = ahb4_res_hmastlock;
      ahb4_hsel          = ahb4_res_hsel;
      ahb4_hsize         = ahb4_res_hsize;
      ahb4_hprot         = ahb4_res_hprot;
      ahb4_hwrite        = ahb4_res_hwrite;
      ahb4_htrans        = ahb4_res_htrans;
      ahb4_hburst        = ahb4_res_hburst;
      ahb4_res_hready    = ahb4_hready;
      ahb4_res_hrdata    = ahb4_hrdata;
      ahb4_res_hresp     = ahb4_hresp;
      ahb4_req_hready    = 1'b0;
      ahb4_req_hrdata    = {DATA_WIDTH{1'b0}};
      ahb4_req_hresp     = HRESP_OKAY;
      ahb4_target_hready = 1'b0;
      ahb4_target_hrdata = {DATA_WIDTH{1'b0}};
      ahb4_target_hresp  = HRESP_OKAY;
    end else if (ahb4_arb == STATE_AHB4_ARB_REQ) begin
      ahb4_haddr         = ahb4_req_haddr;
      ahb4_hwdata        = ahb4_req_hwdata;
      ahb4_hmastlock     = ahb4_req_hmastlock;
      ahb4_hsel          = ahb4_req_hsel;
      ahb4_hsize         = ahb4_req_hsize;
      ahb4_hprot         = ahb4_req_hprot;
      ahb4_hwrite        = ahb4_req_hwrite;
      ahb4_htrans        = ahb4_req_htrans;
      ahb4_hburst        = ahb4_req_hburst;
      ahb4_req_hready    = ahb4_hready;
      ahb4_req_hrdata    = ahb4_hrdata;
      ahb4_req_hresp     = ahb4_hresp;
      ahb4_res_hready    = 1'b0;
      ahb4_res_hrdata    = {DATA_WIDTH{1'b0}};
      ahb4_res_hresp     = HRESP_OKAY;
      ahb4_target_hready = 1'b0;
      ahb4_target_hrdata = {DATA_WIDTH{1'b0}};
      ahb4_target_hresp  = HRESP_OKAY;
    end else begin
      ahb4_haddr         = {ADDR_WIDTH{1'b0}};
      ahb4_hwdata        = {DATA_WIDTH{1'b0}};
      ahb4_hmastlock     = 1'b0;
      ahb4_hsel          = 1'b0;
      ahb4_hsize         = HSIZE_WORD;
      ahb4_hprot         = 4'h0;
      ahb4_hwrite        = 1'b0;
      ahb4_htrans        = HTRANS_IDLE;
      ahb4_hburst        = HBURST_SINGLE;
      ahb4_req_hready    = 1'b0;
      ahb4_req_hrdata    = {DATA_WIDTH{1'b0}};
      ahb4_req_hresp     = HRESP_OKAY;
      ahb4_res_hready    = 1'b0;
      ahb4_res_hrdata    = {DATA_WIDTH{1'b0}};
      ahb4_res_hresp     = HRESP_OKAY;
      ahb4_target_hready = 1'b0;
      ahb4_target_hrdata = {DATA_WIDTH{1'b0}};
      ahb4_target_hresp  = HRESP_OKAY;
    end
  end
endmodule
