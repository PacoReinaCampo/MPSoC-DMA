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

// Connect the bus request engine to the NoC request and response paths.
module peripheral_dma_initiator_tl #(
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

  // TileLink UL interface for L2R data fetch
  output [           2:0] tl_req_a_opcode,
  output [           2:0] tl_req_a_param,
  output [    TL_SZW-1:0] tl_req_a_size,
  output [   TL_SRCW-1:0] tl_req_a_source,
  output [ADDR_WIDTH-1:0] tl_req_a_address,
  output [    TL_DBW-1:0] tl_req_a_mask,
  output [DATA_WIDTH-1:0] tl_req_a_data,
  output                  tl_req_a_corrupt,
  output                  tl_req_a_valid,
  input                   tl_req_a_ready,

  // TileLink response channel for the request engine.
  input  [           2:0] tl_req_d_opcode,
  input  [           2:0] tl_req_d_param,
  input  [    TL_SZW-1:0] tl_req_d_size,
  input  [   TL_SRCW-1:0] tl_req_d_source,
  input                   tl_req_d_sink,
  input                   tl_req_d_denied,
  input  [DATA_WIDTH-1:0] tl_req_d_data,
  input                   tl_req_d_corrupt,
  input                   tl_req_d_valid,
  output                  tl_req_d_ready,

  // TileLink UL interface for R2L data store
  output [           2:0] tl_res_a_opcode,
  output [           2:0] tl_res_a_param,
  output [    TL_SZW-1:0] tl_res_a_size,
  output [   TL_SRCW-1:0] tl_res_a_source,
  output [ADDR_WIDTH-1:0] tl_res_a_address,
  output [    TL_DBW-1:0] tl_res_a_mask,
  output [DATA_WIDTH-1:0] tl_res_a_data,
  output                  tl_res_a_corrupt,
  output                  tl_res_a_valid,
  input                   tl_res_a_ready,

  // TileLink response channel for the response engine.
  input  [           2:0] tl_res_d_opcode,
  input  [           2:0] tl_res_d_param,
  input  [    TL_SZW-1:0] tl_res_d_size,
  input  [   TL_SRCW-1:0] tl_res_d_source,
  input                   tl_res_d_sink,
  input                   tl_res_d_denied,
  input  [DATA_WIDTH-1:0] tl_res_d_data,
  input                   tl_res_d_corrupt,
  input                   tl_res_d_valid,
  output                  tl_res_d_ready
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

  // Connect the dma initiator req tl interface.
  peripheral_dma_initiator_req_tl #(
    .ADDR_WIDTH(ADDR_WIDTH),
    .DATA_WIDTH(DATA_WIDTH)
  ) u_dma_initiator_req_tl (
    .clk(clk),
    .rst(rst),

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

  // Connect the dma initiator nocres tl interface.
  peripheral_dma_initiator_nocres_tl #(
    .ADDR_WIDTH            (ADDR_WIDTH),
    .DATA_WIDTH            (DATA_WIDTH),
    .TABLE_ENTRIES         (TABLE_ENTRIES),
    .TABLE_ENTRIES_PTRWIDTH(TABLE_ENTRIES_PTRWIDTH),
    .NOC_PACKET_SIZE       (NOC_PACKET_SIZE)
  ) u_dma_initiator_nocres_tl (
    .clk(clk),
    .rst(rst),

    .noc_in_flit (noc_in_flit[FLIT_WIDTH-1:0]),
    .noc_in_valid(noc_in_valid),
    .noc_in_ready(noc_in_ready),

    .tl_a_opcode (tl_res_a_opcode[2:0]),
    .tl_a_param  (tl_res_a_param[2:0]),
    .tl_a_size   (tl_res_a_size[TL_SZW-1:0]),
    .tl_a_source (tl_res_a_source[TL_SRCW-1:0]),
    .tl_a_address(tl_res_a_address[ADDR_WIDTH-1:0]),
    .tl_a_mask   (tl_res_a_mask[TL_DBW-1:0]),
    .tl_a_data   (tl_res_a_data[DATA_WIDTH-1:0]),
    .tl_a_corrupt(tl_res_a_corrupt),
    .tl_a_valid  (tl_res_a_valid),
    .tl_a_ready  (tl_res_a_ready),

    .tl_d_opcode (tl_res_d_opcode[2:0]),
    .tl_d_param  (tl_res_d_param[2:0]),
    .tl_d_size   (tl_res_d_size[TL_SZW-1:0]),
    .tl_d_source (tl_res_d_source[TL_SRCW-1:0]),
    .tl_d_sink   (tl_res_d_sink),
    .tl_d_denied (tl_res_d_denied),
    .tl_d_data   (tl_res_d_data[DATA_WIDTH-1:0]),
    .tl_d_corrupt(tl_res_d_corrupt),
    .tl_d_valid  (tl_res_d_valid),
    .tl_d_ready  (tl_res_d_ready),

    .ctrl_done_pos(ctrl_done_pos[TABLE_ENTRIES_PTRWIDTH-1:0]),
    .ctrl_done_en (ctrl_done_en)
  );
endmodule
