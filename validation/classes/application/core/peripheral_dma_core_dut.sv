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
//              Core Verification DUT Wrapper                                 //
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
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_dma_pkg::*;

module peripheral_dma_vector_design (
  input  wire        clk,
  input  wire        rst,
  input  wire [ 2:0] unit_id,
  input  wire [95:0] stimulus,
  output wire [95:0] response
);
  wire [95:0] answers [0:3];
  assign response = answers[unit_id[1:0]];

  if (1) begin : unit_0
    wire [3:0] nxt_gnt;
    assign answers[0] = {92'b0, nxt_gnt};
    peripheral_arbiter_rr #(.N(4)) dut (
      .req    (stimulus[3:0]),
      .en     (stimulus[4]),
      .gnt    (stimulus[11:8]),
      .nxt_gnt(nxt_gnt)
    );
  end

  if (1) begin : unit_1
    wire [33:0] out_flit;
    wire        out_valid;
    wire        in_ready;
    wire [ 4:0] out_size;
    assign answers[1] = {55'b0, out_size, in_ready, out_valid, out_flit};
    peripheral_dma_packet_buffer #(
      .DATA_WIDTH(32),
      .FLIT_WIDTH(34),
      .FIFO_DEPTH(16),
      .SIZE_WIDTH(5)
    ) dut (
      .clk      (clk),
      .rst      (rst),
      .in_flit  (stimulus[33:0]),
      .in_valid (stimulus[34]),
      .in_ready (in_ready),
      .out_flit (out_flit),
      .out_valid(out_valid),
      .out_ready(stimulus[35]),
      .out_size (out_size)
    );
  end

  if (1) begin : unit_2
    wire [DMA_REQUEST_WIDTH-1:0] if_write_req;
    wire [DMA_REQUEST_WIDTH-1:0] ctrl_read_req;
    wire [3:0] valid;
    wire [3:0] done;
    wire [3:0] irq;

    assign if_write_req = {1'b0, stimulus[31:0], stimulus[31:0], stimulus[4:0], stimulus[31:0], stimulus[0]};
    assign answers[2] = {
      14'b0,
      irq,
      done,
      valid,
      ctrl_read_req[DMA_REQFIELD_DIR],
      ctrl_read_req[DMA_REQFIELD_RTILE_MSB:DMA_REQFIELD_RTILE_LSB],
      ctrl_read_req[DMA_REQFIELD_SIZE_MSB:DMA_REQFIELD_SIZE_LSB],
      ctrl_read_req[DMA_REQFIELD_RADDR_MSB:DMA_REQFIELD_RADDR_LSB]
    };
    peripheral_dma_request_table #(
      .TABLE_ENTRIES         (4),
      .TABLE_ENTRIES_PTRWIDTH(2),
      .GENERATE_INTERRUPT    (1)
    ) dut (
      .clk            (clk),
      .rst            (rst),
      .if_write_req   (if_write_req),
      .if_write_pos   (stimulus[33:32]),
      .if_write_select(stimulus[38:34]),
      .if_write_en    (stimulus[39]),
      .if_valid_pos   (stimulus[41:40]),
      .if_valid_set   (stimulus[42]),
      .if_valid_en    (stimulus[43]),
      .if_validrd_en  (stimulus[44]),
      .ctrl_read_req  (ctrl_read_req),
      .ctrl_read_pos  (stimulus[46:45]),
      .ctrl_done_pos  (stimulus[48:47]),
      .ctrl_done_en   (stimulus[49]),
      .valid          (valid),
      .done           (done),
      .irq            (irq)
    );
  end

  if (1) begin : unit_3
    wire [FLIT_WIDTH-1:0]             noc_out_flit;
    wire                              noc_out_valid;
    wire [1:0]                        ctrl_read_pos;
    wire                              req_start;
    wire [31:0]                       req_laddr;
    wire                              req_data_ready;
    wire                              req_is_l2r;
    wire [DMA_REQFIELD_SIZE_WIDTH-3:0] req_size;
    wire [DMA_REQUEST_WIDTH-1:0]      ctrl_read_req;

    assign ctrl_read_req = {1'b0, 32'h0000_0100, 32'h0000_0002, 5'd1, 32'h0000_0200, stimulus[41]};
    assign answers[3] = {
      26'b0,
      req_size,
      req_data_ready,
      req_is_l2r,
      req_start,
      ctrl_read_pos,
      noc_out_valid,
      noc_out_flit
    };
    peripheral_dma_initiator_nocreq #(
      .ADDR_WIDTH            (32),
      .DATA_WIDTH            (32),
      .TABLE_ENTRIES         (4),
      .TABLE_ENTRIES_PTRWIDTH(2),
      .TILEID                (0),
      .NOC_PACKET_SIZE       (16)
    ) dut (
      .clk           (clk),
      .rst           (rst),
      .noc_out_flit  (noc_out_flit),
      .noc_out_valid (noc_out_valid),
      .noc_out_ready (stimulus[33]),
      .ctrl_read_pos (ctrl_read_pos),
      .ctrl_read_req (ctrl_read_req),
      .valid         (stimulus[37:34]),
      .ctrl_done_pos (stimulus[39:38]),
      .ctrl_done_en  (stimulus[40]),
      .req_start     (req_start),
      .req_laddr     (req_laddr),
      .req_data_valid(stimulus[32]),
      .req_data_ready(req_data_ready),
      .req_data      (stimulus[31:0]),
      .req_is_l2r    (req_is_l2r),
      .req_size      (req_size)
    );
  end
endmodule
