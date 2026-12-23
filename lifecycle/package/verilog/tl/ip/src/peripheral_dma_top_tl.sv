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
//              TileLink UL Bus Interface                                     //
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
import peripheral_tl_pkg::*;

// Connect request tracking, initiator and target logic to the shared local bus.
module peripheral_dma_top_tl #(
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

  // TileLink UL Slave Interface (DMA Configuration)
  input  [           2:0] tl_if_a_opcode,
  input  [           2:0] tl_if_a_param,
  input  [    TL_SZW-1:0] tl_if_a_size,
  input  [   TL_SRCW-1:0] tl_if_a_source,
  input  [ADDR_WIDTH-1:0] tl_if_a_address,
  input  [    TL_DBW-1:0] tl_if_a_mask,
  input  [DATA_WIDTH-1:0] tl_if_a_data,
  input                   tl_if_a_corrupt,
  input                   tl_if_a_valid,
  output                  tl_if_a_ready,

  // TileLink response channel for the configuration port.
  output [           2:0] tl_if_d_opcode,
  output [           2:0] tl_if_d_param,
  output [    TL_SZW-1:0] tl_if_d_size,
  output [   TL_SRCW-1:0] tl_if_d_source,
  output                  tl_if_d_sink,
  output                  tl_if_d_denied,
  output [DATA_WIDTH-1:0] tl_if_d_data,
  output                  tl_if_d_corrupt,
  output                  tl_if_d_valid,
  input                   tl_if_d_ready,

  // TileLink UL Master Interface (Local Memory)
  output reg [           2:0] tl_a_opcode,
  output reg [           2:0] tl_a_param,
  output reg [    TL_SZW-1:0] tl_a_size,
  output reg [   TL_SRCW-1:0] tl_a_source,
  output reg [ADDR_WIDTH-1:0] tl_a_address,
  output reg [    TL_DBW-1:0] tl_a_mask,
  output reg [DATA_WIDTH-1:0] tl_a_data,
  output reg                  tl_a_corrupt,
  output reg                  tl_a_valid,
  input                       tl_a_ready,

  // TileLink response channel for the bus.
  input      [           2:0] tl_d_opcode,
  input      [           2:0] tl_d_param,
  input      [    TL_SZW-1:0] tl_d_size,
  input      [   TL_SRCW-1:0] tl_d_source,
  input                       tl_d_sink,
  input                       tl_d_denied,
  input      [DATA_WIDTH-1:0] tl_d_data,
  input                       tl_d_corrupt,
  input                       tl_d_valid,
  output reg                  tl_d_ready,

  // Completion interrupt outputs.
  output [TABLE_ENTRIES-1:0] irq
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // State encodings for shared bus arbitration.
  localparam STATE_TL_ARB_REQ = 2'b00;
  localparam STATE_TL_ARB_RES = 2'b01;
  localparam STATE_TL_ARB_TARGET = 2'b10;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // TileLink request channel for the request engine.
  wire [           2:0] tl_req_a_opcode;
  wire [           2:0] tl_req_a_param;
  wire [    TL_SZW-1:0] tl_req_a_size;
  wire [   TL_SRCW-1:0] tl_req_a_source;
  wire [ADDR_WIDTH-1:0] tl_req_a_address;
  wire [    TL_DBW-1:0] tl_req_a_mask;
  wire [DATA_WIDTH-1:0] tl_req_a_data;
  wire                  tl_req_a_corrupt;
  wire                  tl_req_a_valid;
  // TileLink request channel for the request engine.
  reg                   tl_req_a_ready;

  // TileLink response channel for the request engine.
  reg  [           2:0] tl_req_d_opcode;
  reg  [           2:0] tl_req_d_param;
  reg  [    TL_SZW-1:0] tl_req_d_size;
  reg  [   TL_SRCW-1:0] tl_req_d_source;
  reg                   tl_req_d_sink;
  reg                   tl_req_d_denied;
  reg  [DATA_WIDTH-1:0] tl_req_d_data;
  reg                   tl_req_d_corrupt;
  reg                   tl_req_d_valid;
  // TileLink response channel for the request engine.
  wire                  tl_req_d_ready;

  // TileLink request channel for the response engine.
  wire [           2:0] tl_res_a_opcode;
  wire [           2:0] tl_res_a_param;
  wire [    TL_SZW-1:0] tl_res_a_size;
  wire [   TL_SRCW-1:0] tl_res_a_source;
  wire [ADDR_WIDTH-1:0] tl_res_a_address;
  wire [    TL_DBW-1:0] tl_res_a_mask;
  wire [DATA_WIDTH-1:0] tl_res_a_data;
  wire                  tl_res_a_corrupt;
  wire                  tl_res_a_valid;
  // TileLink request channel for the response engine.
  reg                   tl_res_a_ready;

  // TileLink response channel for the response engine.
  reg  [           2:0] tl_res_d_opcode;
  reg  [           2:0] tl_res_d_param;
  reg  [    TL_SZW-1:0] tl_res_d_size;
  reg  [   TL_SRCW-1:0] tl_res_d_source;
  reg                   tl_res_d_sink;
  reg                   tl_res_d_denied;
  reg  [DATA_WIDTH-1:0] tl_res_d_data;
  reg                   tl_res_d_corrupt;
  reg                   tl_res_d_valid;
  // TileLink response channel for the response engine.
  wire                  tl_res_d_ready;

  // TileLink request channel for the target engine.
  wire [           2:0] tl_target_a_opcode;
  wire [           2:0] tl_target_a_param;
  wire [    TL_SZW-1:0] tl_target_a_size;
  wire [   TL_SRCW-1:0] tl_target_a_source;
  wire [ADDR_WIDTH-1:0] tl_target_a_address;
  wire [    TL_DBW-1:0] tl_target_a_mask;
  wire [DATA_WIDTH-1:0] tl_target_a_data;
  wire                  tl_target_a_corrupt;
  wire                  tl_target_a_valid;
  // TileLink request channel for the target engine.
  reg                   tl_target_a_ready;

  // TileLink response channel for the target engine.
  reg  [           2:0] tl_target_d_opcode;
  reg  [           2:0] tl_target_d_param;
  reg  [    TL_SZW-1:0] tl_target_d_size;
  reg  [   TL_SRCW-1:0] tl_target_d_source;
  reg                   tl_target_d_sink;
  reg                   tl_target_d_denied;
  reg  [DATA_WIDTH-1:0] tl_target_d_data;
  reg                   tl_target_d_corrupt;
  reg                   tl_target_d_valid;
  // TileLink response channel for the target engine.
  wire                  tl_target_d_ready;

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
  reg [1:0] tl_arb;
  reg [1:0] nxt_tl_arb;

  // Active engines participating in bus arbitration.
  wire tl_req_active;
  wire tl_res_active;
  wire tl_target_active;
  wire tl_arb_active;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign ctrl_out_read_pos = 0;
  assign ctrl_in_read_pos  = 0;
  assign ctrl_write_pos    = 0;

  // Connect the dma interface tl interface.
  peripheral_dma_interface_tl #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID)
  ) u_dma_interface_tl (
    .clk(clk),
    .rst(rst),

    .tl_if_a_opcode (tl_if_a_opcode[2:0]),
    .tl_if_a_param  (tl_if_a_param[2:0]),
    .tl_if_a_size   (tl_if_a_size[TL_SZW-1:0]),
    .tl_if_a_source (tl_if_a_source[TL_SRCW-1:0]),
    .tl_if_a_address(tl_if_a_address[ADDR_WIDTH-1:0]),
    .tl_if_a_mask   (tl_if_a_mask[TL_DBW-1:0]),
    .tl_if_a_data   (tl_if_a_data[DATA_WIDTH-1:0]),
    .tl_if_a_corrupt(tl_if_a_corrupt),
    .tl_if_a_valid  (tl_if_a_valid),
    .tl_if_a_ready  (tl_if_a_ready),

    .tl_if_d_opcode (tl_if_d_opcode[2:0]),
    .tl_if_d_param  (tl_if_d_param[2:0]),
    .tl_if_d_size   (tl_if_d_size[TL_SZW-1:0]),
    .tl_if_d_source (tl_if_d_source[TL_SRCW-1:0]),
    .tl_if_d_sink   (tl_if_d_sink),
    .tl_if_d_denied (tl_if_d_denied),
    .tl_if_d_data   (tl_if_d_data[DATA_WIDTH-1:0]),
    .tl_if_d_corrupt(tl_if_d_corrupt),
    .tl_if_d_valid  (tl_if_d_valid),
    .tl_if_d_ready  (tl_if_d_ready),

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

  // Connect the dma initiator tl interface.
  peripheral_dma_initiator_tl #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_tl (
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

    .tl_req_a_opcode (tl_req_a_opcode[2:0]),
    .tl_req_a_param  (tl_req_a_param[2:0]),
    .tl_req_a_size   (tl_req_a_size[TL_SZW-1:0]),
    .tl_req_a_source (tl_req_a_source[TL_SRCW-1:0]),
    .tl_req_a_address(tl_req_a_address[ADDR_WIDTH-1:0]),
    .tl_req_a_mask   (tl_req_a_mask[TL_DBW-1:0]),
    .tl_req_a_data   (tl_req_a_data[DATA_WIDTH-1:0]),
    .tl_req_a_corrupt(tl_req_a_corrupt),
    .tl_req_a_valid  (tl_req_a_valid),
    .tl_req_a_ready  (tl_req_a_ready),

    .tl_req_d_opcode (tl_req_d_opcode[2:0]),
    .tl_req_d_param  (tl_req_d_param[2:0]),
    .tl_req_d_size   (tl_req_d_size[TL_SZW-1:0]),
    .tl_req_d_source (tl_req_d_source[TL_SRCW-1:0]),
    .tl_req_d_sink   (tl_req_d_sink),
    .tl_req_d_denied (tl_req_d_denied),
    .tl_req_d_data   (tl_req_d_data[DATA_WIDTH-1:0]),
    .tl_req_d_corrupt(tl_req_d_corrupt),
    .tl_req_d_valid  (tl_req_d_valid),
    .tl_req_d_ready  (tl_req_d_ready),

    .tl_res_a_opcode (tl_res_a_opcode[2:0]),
    .tl_res_a_param  (tl_res_a_param[2:0]),
    .tl_res_a_size   (tl_res_a_size[TL_SZW-1:0]),
    .tl_res_a_source (tl_res_a_source[TL_SRCW-1:0]),
    .tl_res_a_address(tl_res_a_address[ADDR_WIDTH-1:0]),
    .tl_res_a_mask   (tl_res_a_mask[TL_DBW-1:0]),
    .tl_res_a_data   (tl_res_a_data[DATA_WIDTH-1:0]),
    .tl_res_a_corrupt(tl_res_a_corrupt),
    .tl_res_a_valid  (tl_res_a_valid),
    .tl_res_a_ready  (tl_res_a_ready),

    .tl_res_d_opcode (tl_res_d_opcode[2:0]),
    .tl_res_d_param  (tl_res_d_param[2:0]),
    .tl_res_d_size   (tl_res_d_size[TL_SZW-1:0]),
    .tl_res_d_source (tl_res_d_source[TL_SRCW-1:0]),
    .tl_res_d_sink   (tl_res_d_sink),
    .tl_res_d_denied (tl_res_d_denied),
    .tl_res_d_data   (tl_res_d_data[DATA_WIDTH-1:0]),
    .tl_res_d_corrupt(tl_res_d_corrupt),
    .tl_res_d_valid  (tl_res_d_valid),
    .tl_res_d_ready  (tl_res_d_ready)
  );

  // Connect the dma target tl interface.
  peripheral_dma_target_tl #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_target_tl (
    .clk(clk),
    .rst(rst),

    .noc_out_flit (noc_out_res_flit[FLIT_WIDTH-1:0]),
    .noc_out_valid(noc_out_res_valid),
    .noc_out_ready(noc_out_res_ready),

    .noc_in_flit (noc_in_req_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_req_valid),
    .noc_in_ready(noc_in_req_ready),

    .tl_a_opcode (tl_target_a_opcode[2:0]),
    .tl_a_param  (tl_target_a_param[2:0]),
    .tl_a_size   (tl_target_a_size[TL_SZW-1:0]),
    .tl_a_source (tl_target_a_source[TL_SRCW-1:0]),
    .tl_a_address(tl_target_a_address[ADDR_WIDTH-1:0]),
    .tl_a_mask   (tl_target_a_mask[TL_DBW-1:0]),
    .tl_a_data   (tl_target_a_data[DATA_WIDTH-1:0]),
    .tl_a_corrupt(tl_target_a_corrupt),
    .tl_a_valid  (tl_target_a_valid),
    .tl_a_ready  (tl_target_a_ready),

    .tl_d_opcode (tl_target_d_opcode[2:0]),
    .tl_d_param  (tl_target_d_param[2:0]),
    .tl_d_size   (tl_target_d_size[TL_SZW-1:0]),
    .tl_d_source (tl_target_d_source[TL_SRCW-1:0]),
    .tl_d_sink   (tl_target_d_sink),
    .tl_d_denied (tl_target_d_denied),
    .tl_d_data   (tl_target_d_data[DATA_WIDTH-1:0]),
    .tl_d_corrupt(tl_target_d_corrupt),
    .tl_d_valid  (tl_target_d_valid),
    .tl_d_ready  (tl_target_d_ready)
  );

  // Register ownership of the shared bus.
  always @(posedge clk) begin : p_register_owner
    if (rst) begin
      tl_arb <= STATE_TL_ARB_TARGET;
    end else begin
      tl_arb <= nxt_tl_arb;
    end
  end

  assign tl_req_active    = tl_req_a_valid | tl_req_d_ready;
  assign tl_res_active    = tl_res_a_valid | tl_res_d_ready;
  assign tl_target_active = tl_target_a_valid | tl_target_d_ready;

  assign tl_arb_active = ((tl_arb == STATE_TL_ARB_REQ) & tl_req_active) |
    ((tl_arb == STATE_TL_ARB_RES) & tl_res_active) | ((tl_arb == STATE_TL_ARB_TARGET) & tl_target_active);

  // Select the next owner among request, response and target traffic.
  always @(*) begin : p_arbitrate_bus
    if (tl_arb_active) begin
      nxt_tl_arb = tl_arb;
    end else begin
      if (tl_target_active) begin
        nxt_tl_arb = STATE_TL_ARB_TARGET;
      end else if (tl_res_active) begin
        nxt_tl_arb = STATE_TL_ARB_RES;
      end else if (tl_req_active) begin
        nxt_tl_arb = STATE_TL_ARB_REQ;
      end else begin
        nxt_tl_arb = STATE_TL_ARB_TARGET;
      end
    end
  end

  // Route outputs from the selected engine to the shared bus.
  always @(*) begin : p_route_bus
    tl_a_opcode  = OPCODE_TL_A_GET;
    tl_a_param   = 3'b000;
    tl_a_size    = TL_SIZE_WORD;
    tl_a_source  = {TL_SRCW{1'b0}};
    tl_a_address = {ADDR_WIDTH{1'b0}};
    tl_a_mask    = 4'b0000;
    tl_a_data    = {DATA_WIDTH{1'b0}};
    tl_a_corrupt = 1'b0;
    tl_a_valid   = 1'b0;
    tl_d_ready   = 1'b0;

    tl_req_a_ready   = 1'b0;
    tl_req_d_opcode  = OPCODE_TL_D_ACCESS_ACK;
    tl_req_d_param   = 3'b000;
    tl_req_d_size    = TL_SIZE_WORD;
    tl_req_d_source  = {TL_SRCW{1'b0}};
    tl_req_d_sink    = 1'b0;
    tl_req_d_denied  = 1'b0;
    tl_req_d_data    = {DATA_WIDTH{1'b0}};
    tl_req_d_corrupt = 1'b0;
    tl_req_d_valid   = 1'b0;

    tl_res_a_ready   = 1'b0;
    tl_res_d_opcode  = OPCODE_TL_D_ACCESS_ACK;
    tl_res_d_param   = 3'b000;
    tl_res_d_size    = TL_SIZE_WORD;
    tl_res_d_source  = {TL_SRCW{1'b0}};
    tl_res_d_sink    = 1'b0;
    tl_res_d_denied  = 1'b0;
    tl_res_d_data    = {DATA_WIDTH{1'b0}};
    tl_res_d_corrupt = 1'b0;
    tl_res_d_valid   = 1'b0;

    tl_target_a_ready   = 1'b0;
    tl_target_d_opcode  = OPCODE_TL_D_ACCESS_ACK;
    tl_target_d_param   = 3'b000;
    tl_target_d_size    = TL_SIZE_WORD;
    tl_target_d_source  = {TL_SRCW{1'b0}};
    tl_target_d_sink    = 1'b0;
    tl_target_d_denied  = 1'b0;
    tl_target_d_data    = {DATA_WIDTH{1'b0}};
    tl_target_d_corrupt = 1'b0;
    tl_target_d_valid   = 1'b0;

    if (tl_arb == STATE_TL_ARB_TARGET) begin
      tl_a_opcode         = tl_target_a_opcode;
      tl_a_param          = tl_target_a_param;
      tl_a_size           = tl_target_a_size;
      tl_a_source         = tl_target_a_source;
      tl_a_address        = tl_target_a_address;
      tl_a_mask           = tl_target_a_mask;
      tl_a_data           = tl_target_a_data;
      tl_a_corrupt        = tl_target_a_corrupt;
      tl_a_valid          = tl_target_a_valid;
      tl_d_ready          = tl_target_d_ready;
      tl_target_a_ready   = tl_a_ready;
      tl_target_d_opcode  = tl_d_opcode;
      tl_target_d_param   = tl_d_param;
      tl_target_d_size    = tl_d_size;
      tl_target_d_source  = tl_d_source;
      tl_target_d_sink    = tl_d_sink;
      tl_target_d_denied  = tl_d_denied;
      tl_target_d_data    = tl_d_data;
      tl_target_d_corrupt = tl_d_corrupt;
      tl_target_d_valid   = tl_d_valid;
    end else if (tl_arb == STATE_TL_ARB_RES) begin
      tl_a_opcode      = tl_res_a_opcode;
      tl_a_param       = tl_res_a_param;
      tl_a_size        = tl_res_a_size;
      tl_a_source      = tl_res_a_source;
      tl_a_address     = tl_res_a_address;
      tl_a_mask        = tl_res_a_mask;
      tl_a_data        = tl_res_a_data;
      tl_a_corrupt     = tl_res_a_corrupt;
      tl_a_valid       = tl_res_a_valid;
      tl_d_ready       = tl_res_d_ready;
      tl_res_a_ready   = tl_a_ready;
      tl_res_d_opcode  = tl_d_opcode;
      tl_res_d_param   = tl_d_param;
      tl_res_d_size    = tl_d_size;
      tl_res_d_source  = tl_d_source;
      tl_res_d_sink    = tl_d_sink;
      tl_res_d_denied  = tl_d_denied;
      tl_res_d_data    = tl_d_data;
      tl_res_d_corrupt = tl_d_corrupt;
      tl_res_d_valid   = tl_d_valid;
    end else if (tl_arb == STATE_TL_ARB_REQ) begin
      tl_a_opcode      = tl_req_a_opcode;
      tl_a_param       = tl_req_a_param;
      tl_a_size        = tl_req_a_size;
      tl_a_source      = tl_req_a_source;
      tl_a_address     = tl_req_a_address;
      tl_a_mask        = tl_req_a_mask;
      tl_a_data        = tl_req_a_data;
      tl_a_corrupt     = tl_req_a_corrupt;
      tl_a_valid       = tl_req_a_valid;
      tl_d_ready       = tl_req_d_ready;
      tl_req_a_ready   = tl_a_ready;
      tl_req_d_opcode  = tl_d_opcode;
      tl_req_d_param   = tl_d_param;
      tl_req_d_size    = tl_d_size;
      tl_req_d_source  = tl_d_source;
      tl_req_d_sink    = tl_d_sink;
      tl_req_d_denied  = tl_d_denied;
      tl_req_d_data    = tl_d_data;
      tl_req_d_corrupt = tl_d_corrupt;
      tl_req_d_valid   = tl_d_valid;
    end
  end
endmodule
