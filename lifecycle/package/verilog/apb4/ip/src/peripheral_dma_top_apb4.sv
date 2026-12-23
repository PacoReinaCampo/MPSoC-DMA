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
//              AMBA4 APB4 Bus Interface                                      //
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

// Connect request tracking, initiator and target logic to the shared local bus.
module peripheral_dma_top_apb4 #(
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

  // APB peripheral address and access controls for the configuration port.
  input                  apb4_if_psel,
  input                  apb4_if_penable,
  input [ADDR_WIDTH-1:0] apb4_if_paddr,
  input                  apb4_if_pwrite,
  input [DATA_WIDTH-1:0] apb4_if_pwdata,
  input [           3:0] apb4_if_pstrb,
  input [           2:0] apb4_if_pprot,

  // APB read data, completion and error signals for the configuration port.
  output [DATA_WIDTH-1:0] apb4_if_prdata,
  output                  apb4_if_pready,
  output                  apb4_if_pslverr,

  // APB peripheral address and access controls for the bus.
  output reg                  apb4_psel,
  output reg                  apb4_penable,
  output reg [ADDR_WIDTH-1:0] apb4_paddr,
  output reg                  apb4_pwrite,
  output reg [DATA_WIDTH-1:0] apb4_pwdata,
  output reg [           3:0] apb4_pstrb,
  output reg [           2:0] apb4_pprot,

  // APB read data, completion and error signals for the bus.
  input [DATA_WIDTH-1:0] apb4_prdata,
  input                  apb4_pready,
  input                  apb4_pslverr,

  // Completion interrupt outputs.
  output [TABLE_ENTRIES-1:0] irq
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // State encodings for shared bus arbitration.
  localparam STATE_APB4_ARB_REQ = 2'b00;
  localparam STATE_APB4_ARB_RES = 2'b01;
  localparam STATE_APB4_ARB_TARGET = 2'b10;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // APB peripheral address and access controls for the request engine.
  wire                  apb4_req_psel;
  wire                  apb4_req_penable;
  wire [ADDR_WIDTH-1:0] apb4_req_paddr;
  wire                  apb4_req_pwrite;
  wire [DATA_WIDTH-1:0] apb4_req_pwdata;
  wire [           3:0] apb4_req_pstrb;
  wire [           2:0] apb4_req_pprot;

  // APB read data, completion and error signals for the request engine.
  reg [DATA_WIDTH-1:0] apb4_req_prdata;
  reg                  apb4_req_pready;
  reg                  apb4_req_pslverr;

  // APB peripheral address and access controls for the response engine.
  wire                  apb4_res_psel;
  wire                  apb4_res_penable;
  wire [ADDR_WIDTH-1:0] apb4_res_paddr;
  wire                  apb4_res_pwrite;
  wire [DATA_WIDTH-1:0] apb4_res_pwdata;
  wire [           3:0] apb4_res_pstrb;
  wire [           2:0] apb4_res_pprot;

  // APB read data, completion and error signals for the response engine.
  reg [DATA_WIDTH-1:0] apb4_res_prdata;
  reg                  apb4_res_pready;
  reg                  apb4_res_pslverr;

  // APB peripheral address and access controls for the target engine.
  wire                  apb4_target_psel;
  wire                  apb4_target_penable;
  wire [ADDR_WIDTH-1:0] apb4_target_paddr;
  wire                  apb4_target_pwrite;
  wire [DATA_WIDTH-1:0] apb4_target_pwdata;
  wire [           3:0] apb4_target_pstrb;
  wire [           2:0] apb4_target_pprot;

  // APB read data, completion and error signals for the target engine.
  reg [DATA_WIDTH-1:0] apb4_target_prdata;
  reg                  apb4_target_pready;
  reg                  apb4_target_pslverr;

  // Beginning of automatic wires (for undeclared instantiated-module outputs)
  wire                              ctrl_done_en;  // From ctrl_initiator
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_done_pos;  // From ctrl_initiator
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_read_pos;  // From ctrl_initiator
  wire [DMA_REQUEST_WIDTH     -1:0] ctrl_read_req;  // From request_table
  wire [TABLE_ENTRIES         -1:0] done;  // From request_table
  wire                              if_valid_en;  // From apb4 interface
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] if_valid_pos;  // From apb4 interface
  wire                              if_valid_set;  // From apb4 interface
  wire                              if_validrd_en;  // From apb4 interface
  wire                              if_write_en;  // From apb4 interface
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] if_write_pos;  // From apb4 interface
  wire [DMA_REQUEST_WIDTH     -1:0] if_write_req;  // From apb4 interface
  wire [DMA_REQMASK_WIDTH     -1:0] if_write_select;  // From apb4 interface
  wire [TABLE_ENTRIES         -1:0] valid;  // From request_table
  // End of automatics

  // Request table read and update addresses.
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_out_read_pos;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_in_read_pos;
  wire [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_write_pos;

  // Arbitration ownership and transfer activity for the shared bus.
  reg [1:0] apb4_arb;
  reg [1:0] nxt_apb4_arb;
  reg       apb4_bus_setup_done;

  // Arbitration ownership and transfer activity for the shared bus.
  wire apb4_arb_active;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign ctrl_out_read_pos = 0;
  assign ctrl_in_read_pos  = 0;
  assign ctrl_write_pos    = 0;

  // Connect the dma interface apb4 interface.
  peripheral_dma_interface_apb4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID)
  ) u_dma_interface_apb4 (
    .clk(clk),
    .rst(rst),

    .apb4_if_psel   (apb4_if_psel),
    .apb4_if_penable(apb4_if_penable),
    .apb4_if_paddr  (apb4_if_paddr[ADDR_WIDTH-1:0]),
    .apb4_if_pwrite (apb4_if_pwrite),
    .apb4_if_pwdata (apb4_if_pwdata[DATA_WIDTH-1:0]),
    .apb4_if_pstrb  (apb4_if_pstrb[3:0]),
    .apb4_if_pprot  (apb4_if_pprot[2:0]),

    .apb4_if_prdata (apb4_if_prdata[DATA_WIDTH-1:0]),
    .apb4_if_pready (apb4_if_pready),
    .apb4_if_pslverr(apb4_if_pslverr),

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

  // Connect the dma initiator apb4 interface.
  peripheral_dma_initiator_apb4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_apb4 (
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

    .apb4_req_psel   (apb4_req_psel),
    .apb4_req_penable(apb4_req_penable),
    .apb4_req_paddr  (apb4_req_paddr[ADDR_WIDTH-1:0]),
    .apb4_req_pwrite (apb4_req_pwrite),
    .apb4_req_pwdata (apb4_req_pwdata[DATA_WIDTH-1:0]),
    .apb4_req_pstrb  (apb4_req_pstrb[3:0]),
    .apb4_req_pprot  (apb4_req_pprot[2:0]),

    .apb4_req_prdata (apb4_req_prdata[DATA_WIDTH-1:0]),
    .apb4_req_pready (apb4_req_pready),
    .apb4_req_pslverr(apb4_req_pslverr),

    .apb4_res_psel   (apb4_res_psel),
    .apb4_res_penable(apb4_res_penable),
    .apb4_res_paddr  (apb4_res_paddr[ADDR_WIDTH-1:0]),
    .apb4_res_pwrite (apb4_res_pwrite),
    .apb4_res_pwdata (apb4_res_pwdata[DATA_WIDTH-1:0]),
    .apb4_res_pstrb  (apb4_res_pstrb[3:0]),
    .apb4_res_pprot  (apb4_res_pprot[2:0]),

    .apb4_res_prdata (apb4_res_prdata[DATA_WIDTH-1:0]),
    .apb4_res_pready (apb4_res_pready),
    .apb4_res_pslverr(apb4_res_pslverr)
  );

  // Connect the dma target apb4 interface.
  peripheral_dma_target_apb4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_target_apb4 (
    .clk(clk),
    .rst(rst),

    .noc_out_flit (noc_out_res_flit[FLIT_WIDTH-1:0]),
    .noc_out_valid(noc_out_res_valid),
    .noc_out_ready(noc_out_res_ready),

    .noc_in_flit (noc_in_req_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_req_valid),
    .noc_in_ready(noc_in_req_ready),

    .apb4_psel   (apb4_target_psel),
    .apb4_penable(apb4_target_penable),
    .apb4_paddr  (apb4_target_paddr[ADDR_WIDTH-1:0]),
    .apb4_pwrite (apb4_target_pwrite),
    .apb4_pwdata (apb4_target_pwdata[DATA_WIDTH-1:0]),
    .apb4_pstrb  (apb4_target_pstrb[3:0]),
    .apb4_pprot  (apb4_target_pprot[2:0]),

    .apb4_prdata (apb4_target_prdata[DATA_WIDTH-1:0]),
    .apb4_pready (apb4_target_pready),
    .apb4_pslverr(apb4_target_pslverr)
  );

  // Register ownership of the shared bus.
  always @(posedge clk) begin : p_register_owner
    if (rst) begin
      apb4_arb            <= STATE_APB4_ARB_TARGET;
      apb4_bus_setup_done <= 1'b0;
    end else begin
      apb4_arb <= nxt_apb4_arb;
      if (~apb4_psel | (apb4_penable & apb4_pready)) begin
        apb4_bus_setup_done <= 1'b0;
      end else begin
        apb4_bus_setup_done <= 1'b1;
      end
    end
  end

  assign apb4_arb_active = ((apb4_arb == STATE_APB4_ARB_REQ) & apb4_req_psel) |
    ((apb4_arb == STATE_APB4_ARB_RES) & apb4_res_psel) | ((apb4_arb == STATE_APB4_ARB_TARGET) & apb4_target_psel);

  // Select the next owner among request, response and target traffic.
  always @(*) begin : p_arbitrate_bus
    if (apb4_arb_active) begin
      nxt_apb4_arb = apb4_arb;
    end else begin
      if (apb4_target_psel) begin
        nxt_apb4_arb = STATE_APB4_ARB_TARGET;
      end else if (apb4_res_psel) begin
        nxt_apb4_arb = STATE_APB4_ARB_RES;
      end else if (apb4_req_psel) begin
        nxt_apb4_arb = STATE_APB4_ARB_REQ;
      end else begin
        nxt_apb4_arb = STATE_APB4_ARB_TARGET;
      end
    end
  end

  // Route outputs from the selected engine to the shared bus.
  always @(*) begin : p_route_bus
    apb4_psel           = 1'b0;
    apb4_penable        = 1'b0;
    apb4_paddr          = {ADDR_WIDTH{1'b0}};
    apb4_pwrite         = 1'b0;
    apb4_pwdata         = {DATA_WIDTH{1'b0}};
    apb4_pstrb          = 4'b0000;
    apb4_pprot          = 3'b000;
    apb4_req_pready     = 1'b0;
    apb4_req_pslverr    = 1'b0;
    apb4_req_prdata     = {DATA_WIDTH{1'b0}};
    apb4_res_pready     = 1'b0;
    apb4_res_pslverr    = 1'b0;
    apb4_res_prdata     = {DATA_WIDTH{1'b0}};
    apb4_target_pready  = 1'b0;
    apb4_target_pslverr = 1'b0;
    apb4_target_prdata  = {DATA_WIDTH{1'b0}};

    if (apb4_arb == STATE_APB4_ARB_TARGET) begin
      apb4_psel           = apb4_target_psel;
      apb4_penable        = apb4_target_penable & apb4_bus_setup_done;
      apb4_paddr          = apb4_target_paddr;
      apb4_pwrite         = apb4_target_pwrite;
      apb4_pwdata         = apb4_target_pwdata;
      apb4_pstrb          = apb4_target_pstrb;
      apb4_pprot          = apb4_target_pprot;
      apb4_target_pready  = apb4_bus_setup_done ? apb4_pready : 1'b0;
      apb4_target_pslverr = apb4_pslverr;
      apb4_target_prdata  = apb4_prdata;
    end else if (apb4_arb == STATE_APB4_ARB_RES) begin
      apb4_psel        = apb4_res_psel;
      apb4_penable     = apb4_res_penable & apb4_bus_setup_done;
      apb4_paddr       = apb4_res_paddr;
      apb4_pwrite      = apb4_res_pwrite;
      apb4_pwdata      = apb4_res_pwdata;
      apb4_pstrb       = apb4_res_pstrb;
      apb4_pprot       = apb4_res_pprot;
      apb4_res_pready  = apb4_bus_setup_done ? apb4_pready : 1'b0;
      apb4_res_pslverr = apb4_pslverr;
      apb4_res_prdata  = apb4_prdata;
    end else if (apb4_arb == STATE_APB4_ARB_REQ) begin
      apb4_psel        = apb4_req_psel;
      apb4_penable     = apb4_req_penable & apb4_bus_setup_done;
      apb4_paddr       = apb4_req_paddr;
      apb4_pwrite      = apb4_req_pwrite;
      apb4_pwdata      = apb4_req_pwdata;
      apb4_pstrb       = apb4_req_pstrb;
      apb4_pprot       = apb4_req_pprot;
      apb4_req_pready  = apb4_bus_setup_done ? apb4_pready : 1'b0;
      apb4_req_pslverr = apb4_pslverr;
      apb4_req_prdata  = apb4_prdata;
    end
  end
endmodule
