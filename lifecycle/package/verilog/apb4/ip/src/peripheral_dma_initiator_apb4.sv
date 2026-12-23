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

// Connect the bus request engine to the NoC request and response paths.
module peripheral_dma_initiator_apb4 #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32,

  // parameters
  // Number of request slots and associated table configuration.
  parameter TABLE_ENTRIES          = 4,
  parameter TABLE_ENTRIES_PTRWIDTH = $clog2(4),
  parameter TILEID                 = 0,
  parameter NOC_PACKET_SIZE        = 16
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // Control read (request) interface
  output [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_read_pos,
  input  [DMA_REQUEST_WIDTH     -1:0] ctrl_read_req,

  // Request validity and completion indicators.
  input [TABLE_ENTRIES-1:0] valid,

  // Control write (status) interface
  output [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_done_pos,
  output                              ctrl_done_en,

  // NOC-Interface
  // Outgoing NoC flit and ready/valid handshake.
  output [FLIT_WIDTH-1:0] noc_out_flit,
  output                  noc_out_valid,
  input                   noc_out_ready,

  // Incoming NoC flit and ready/valid handshake.
  input  [FLIT_WIDTH-1:0] noc_in_flit,
  input                   noc_in_valid,
  output                  noc_in_ready,

  // APB4 interface for L2R data fetch
  output                  apb4_req_psel,
  output                  apb4_req_penable,
  output [ADDR_WIDTH-1:0] apb4_req_paddr,
  output                  apb4_req_pwrite,
  output [DATA_WIDTH-1:0] apb4_req_pwdata,
  output [           3:0] apb4_req_pstrb,
  output [           2:0] apb4_req_pprot,

  // APB read data, completion and error signals for the request engine.
  input [DATA_WIDTH-1:0] apb4_req_prdata,
  input                  apb4_req_pready,
  input                  apb4_req_pslverr,

  // APB4 interface for R2L data store
  output                  apb4_res_psel,
  output                  apb4_res_penable,
  output [ADDR_WIDTH-1:0] apb4_res_paddr,
  output                  apb4_res_pwrite,
  output [DATA_WIDTH-1:0] apb4_res_pwdata,
  output [           3:0] apb4_res_pstrb,
  output [           2:0] apb4_res_pprot,

  // APB read data, completion and error signals for the response engine.
  input [DATA_WIDTH-1:0] apb4_res_prdata,
  input                  apb4_res_pready,
  input                  apb4_res_pslverr
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Beginning of automatic wires (for undeclared instantiated-module outputs)
  wire [             DATA_WIDTH-1:0] req_data;  // From req_apb4 of peripheral_dma_initiator_req_apb4.v
  wire                               req_data_ready;  // From req_noc of peripheral_dma_initiator_nocreq.v
  wire                               req_data_valid;  // From req_apb4 of peripheral_dma_initiator_req_apb4.v
  wire                               req_is_l2r;  // From req_noc of peripheral_dma_initiator_nocreq.v
  wire [             ADDR_WIDTH-1:0] req_laddr;  // From req_noc of peripheral_dma_initiator_nocreq.v
  wire [DMA_REQFIELD_SIZE_WIDTH-3:0] req_size;  // From req_noc of peripheral_dma_initiator_nocreq.v
  wire                               req_start;  // From req_noc of peripheral_dma_initiator_nocreq.v
  // End of automatics

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Connect the dma initiator req apb4 interface.
  peripheral_dma_initiator_req_apb4 #(
    .ADDR_WIDTH(ADDR_WIDTH),
    .DATA_WIDTH(DATA_WIDTH)
  ) u_dma_initiator_req_apb4 (
    .clk(clk),
    .rst(rst),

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

    .req_start     (req_start),
    .req_is_l2r    (req_is_l2r),
    .req_size      (req_size[DMA_REQFIELD_SIZE_WIDTH-3:0]),
    .req_laddr     (req_laddr[ADDR_WIDTH-1:0]),
    .req_data_valid(req_data_valid),
    .req_data      (req_data[DATA_WIDTH-1:0]),
    .req_data_ready(req_data_ready)
  );

  // Connect the dma initiator nocreq interface.
  peripheral_dma_initiator_nocreq #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .TILEID                (TILEID),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_nocreq (
    .clk(clk),
    .rst(rst),

    .noc_out_flit (noc_out_flit[FLIT_WIDTH-1:0]),
    .noc_out_valid(noc_out_valid),
    .noc_out_ready(noc_out_ready),

    .ctrl_read_pos(ctrl_read_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_read_req(ctrl_read_req[DMA_REQUEST_WIDTH-1:0]),

    .valid(valid[TABLE_ENTRIES-1:0]),

    .ctrl_done_pos(ctrl_done_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_done_en (ctrl_done_en),

    .req_start     (req_start),
    .req_is_l2r    (req_is_l2r),
    .req_laddr     (req_laddr[ADDR_WIDTH-1:0]),
    .req_size      (req_size[DMA_REQFIELD_SIZE_WIDTH-3:0]),
    .req_data_valid(req_data_valid),
    .req_data_ready(req_data_ready),
    .req_data      (req_data[DATA_WIDTH-1:0])
  );

  // Connect the dma initiator nocres apb4 interface.
  peripheral_dma_initiator_nocres_apb4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_nocres_apb4 (
    .clk(clk),
    .rst(rst),

    .noc_in_flit (noc_in_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_valid),
    .noc_in_ready(noc_in_ready),

    .apb4_psel   (apb4_res_psel),
    .apb4_penable(apb4_res_penable),
    .apb4_paddr  (apb4_res_paddr[ADDR_WIDTH-1:0]),
    .apb4_pwrite (apb4_res_pwrite),
    .apb4_pwdata (apb4_res_pwdata[DATA_WIDTH-1:0]),
    .apb4_pstrb  (apb4_res_pstrb[3:0]),
    .apb4_pprot  (apb4_res_pprot[2:0]),

    .apb4_prdata (apb4_res_prdata[DATA_WIDTH-1:0]),
    .apb4_pready (apb4_res_pready),
    .apb4_pslverr(apb4_res_pslverr),

    .ctrl_done_pos(ctrl_done_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_done_en (ctrl_done_en)
  );
endmodule
