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

// Connect the bus request engine to the NoC request and response paths.
module peripheral_dma_initiator_axi4 #(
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

  // AXI4-Lite interface for L2R data fetch
  output [ADDR_WIDTH-1:0] axi4_req_awaddr,
  output [           2:0] axi4_req_awprot,
  output                  axi4_req_awvalid,
  input                   axi4_req_awready,

  // AXI write data channel for the request engine.
  output [DATA_WIDTH-1:0] axi4_req_wdata,
  output [           3:0] axi4_req_wstrb,
  output                  axi4_req_wvalid,
  input                   axi4_req_wready,

  // AXI write response channel for the request engine.
  input  [1:0] axi4_req_bresp,
  input        axi4_req_bvalid,
  output       axi4_req_bready,

  // AXI read address channel for the request engine.
  output [ADDR_WIDTH-1:0] axi4_req_araddr,
  output [           2:0] axi4_req_arprot,
  output                  axi4_req_arvalid,
  input                   axi4_req_arready,

  // AXI read data and handshake signals for the request engine.
  input  [DATA_WIDTH-1:0] axi4_req_rdata,
  input  [           1:0] axi4_req_rresp,
  input                   axi4_req_rvalid,
  output                  axi4_req_rready,

  // AXI4-Lite interface for R2L data store
  output [ADDR_WIDTH-1:0] axi4_res_awaddr,
  output [           2:0] axi4_res_awprot,
  output                  axi4_res_awvalid,
  input                   axi4_res_awready,

  // AXI write data channel for the response engine.
  output [DATA_WIDTH-1:0] axi4_res_wdata,
  output [           3:0] axi4_res_wstrb,
  output                  axi4_res_wvalid,
  input                   axi4_res_wready,

  // AXI write response channel for the response engine.
  input  [1:0] axi4_res_bresp,
  input        axi4_res_bvalid,
  output       axi4_res_bready,

  // AXI read address channel for the response engine.
  output [ADDR_WIDTH-1:0] axi4_res_araddr,
  output [           2:0] axi4_res_arprot,
  output                  axi4_res_arvalid,
  input                   axi4_res_arready,

  // AXI read data and handshake signals for the response engine.
  input  [DATA_WIDTH-1:0] axi4_res_rdata,
  input  [           1:0] axi4_res_rresp,
  input                   axi4_res_rvalid,
  output                  axi4_res_rready
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Local read data and transfer controls for the packet generator.
  wire [             DATA_WIDTH-1:0] req_data;
  wire                               req_data_ready;
  wire                               req_data_valid;
  wire                               req_is_l2r;
  wire [             ADDR_WIDTH-1:0] req_laddr;
  wire [DMA_REQFIELD_SIZE_WIDTH-3:0] req_size;
  wire                               req_start;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Connect the dma initiator req axi4 interface.
  peripheral_dma_initiator_req_axi4 #(
    .ADDR_WIDTH(ADDR_WIDTH),
    .DATA_WIDTH(DATA_WIDTH)
  ) u_dma_initiator_req_axi4 (
    .clk(clk),
    .rst(rst),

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

  // Connect the dma initiator nocres axi4 interface.
  peripheral_dma_initiator_nocres_axi4 #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_nocres_axi4 (
    .clk(clk),
    .rst(rst),

    .noc_in_flit (noc_in_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_valid),
    .noc_in_ready(noc_in_ready),

    .axi4_awaddr (axi4_res_awaddr[ADDR_WIDTH-1:0]),
    .axi4_awprot (axi4_res_awprot[2:0]),
    .axi4_awvalid(axi4_res_awvalid),
    .axi4_awready(axi4_res_awready),

    .axi4_wdata (axi4_res_wdata[DATA_WIDTH-1:0]),
    .axi4_wstrb (axi4_res_wstrb[3:0]),
    .axi4_wvalid(axi4_res_wvalid),
    .axi4_wready(axi4_res_wready),

    .axi4_bresp (axi4_res_bresp[1:0]),
    .axi4_bvalid(axi4_res_bvalid),
    .axi4_bready(axi4_res_bready),

    .axi4_araddr (axi4_res_araddr[ADDR_WIDTH-1:0]),
    .axi4_arprot (axi4_res_arprot[2:0]),
    .axi4_arvalid(axi4_res_arvalid),
    .axi4_arready(axi4_res_arready),

    .axi4_rdata (axi4_res_rdata[DATA_WIDTH-1:0]),
    .axi4_rresp (axi4_res_rresp[1:0]),
    .axi4_rvalid(axi4_res_rvalid),
    .axi4_rready(axi4_res_rready),

    .ctrl_done_pos(ctrl_done_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_done_en (ctrl_done_en)
  );
endmodule
