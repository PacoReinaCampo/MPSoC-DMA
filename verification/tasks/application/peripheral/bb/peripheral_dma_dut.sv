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
//              MPSoC-DMA Verification                                        //
//              Peripheral DMA DUT Wrapper                    //
//              BackBone Bus Interface                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2025 by the author(s)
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
import peripheral_bb_pkg::*;

module peripheral_dma_dut (
  input  logic        clk,
  input  logic        rst,
  input  logic [31:0] bb_addr_i,
  input  logic [31:0] bb_din_i,
  input  logic        bb_en_i,
  input  logic        bb_we_i,
  output logic [31:0] bb_dout_o
);
  logic [31:0] mem0 [0:63];
  logic [31:0] mem1 [0:63];

  wire [FLIT_WIDTH-1:0] req_flit_01, res_flit_10;
  wire req_valid_01, req_ready_01, res_valid_10, res_ready_10;
  wire [FLIT_WIDTH-1:0] unused_flit_0, unused_flit_1;
  wire unused_v0, unused_v1, unused_r0, unused_r1;
  wire [3:0] irq0, irq1;

  wire sel_dma  = (bb_addr_i[11:8] == 4'h0);
  wire sel_mem0 = (bb_addr_i[11:8] == 4'h1);
  wire sel_mem1 = (bb_addr_i[11:8] == 4'h2);

  wire [31:0] dma0_if_dout_o;
  wire [31:0] m0_addr, m0_din, m1_addr, m1_din;
  wire m0_en, m0_we, m1_en, m1_we;

  wire [31:0] m0_dout = mem0[m0_addr[7:2]];
  wire [31:0] m1_dout = mem1[m1_addr[7:2]];

  integer i;
  always @(posedge clk) begin
    if (rst) begin
      for (i = 0; i < 64; i = i + 1) begin
        mem0[i] <= 32'h0;
        mem1[i] <= 32'h0;
      end
    end else begin
      if (bb_en_i && bb_we_i && sel_mem0)
        mem0[bb_addr_i[7:2]] <= bb_din_i;
      else if (m0_en && m0_we)
        mem0[m0_addr[7:2]] <= m0_din;

      if (bb_en_i && bb_we_i && sel_mem1)
        mem1[bb_addr_i[7:2]] <= bb_din_i;
      else if (m1_en && m1_we)
        mem1[m1_addr[7:2]] <= m1_din;
    end
  end

  assign bb_dout_o = sel_dma  ? dma0_if_dout_o :
                     sel_mem0 ? mem0[bb_addr_i[7:2]] :
                     sel_mem1 ? mem1[bb_addr_i[7:2]] : 32'h0;

  peripheral_dma_top_bb #(.TILEID(0)) u_dma_tile0 (
    .clk             (clk),
    .rst             (rst),
    .noc_in_req_flit (34'h0),
    .noc_in_req_valid(1'b0),
    .noc_in_req_ready(unused_r0),
    .noc_in_res_flit (res_flit_10),
    .noc_in_res_valid(res_valid_10),
    .noc_in_res_ready(res_ready_10),
    .noc_out_req_flit (req_flit_01),
    .noc_out_req_valid(req_valid_01),
    .noc_out_req_ready(req_ready_01),
    .noc_out_res_flit (unused_flit_0),
    .noc_out_res_valid(unused_v0),
    .noc_out_res_ready(1'b1),
    .bb_if_addr_i    (bb_addr_i),
    .bb_if_din_i     (bb_din_i),
    .bb_if_en_i      (bb_en_i & sel_dma),
    .bb_if_we_i      (bb_we_i),
    .bb_if_dout_o    (dma0_if_dout_o),
    .bb_addr_o       (m0_addr),
    .bb_din_o        (m0_din),
    .bb_en_o         (m0_en),
    .bb_we_o         (m0_we),
    .bb_dout_i       (m0_dout),
    .irq             (irq0)
  );

  peripheral_dma_top_bb #(.TILEID(1)) u_dma_tile1 (
    .clk             (clk),
    .rst             (rst),
    .noc_in_req_flit (req_flit_01),
    .noc_in_req_valid(req_valid_01),
    .noc_in_req_ready(req_ready_01),
    .noc_in_res_flit (34'h0),
    .noc_in_res_valid(1'b0),
    .noc_in_res_ready(unused_r1),
    .noc_out_req_flit (unused_flit_1),
    .noc_out_req_valid(unused_v1),
    .noc_out_req_ready(1'b1),
    .noc_out_res_flit (res_flit_10),
    .noc_out_res_valid(res_valid_10),
    .noc_out_res_ready(res_ready_10),
    .bb_if_addr_i    (32'h0),
    .bb_if_din_i     (32'h0),
    .bb_if_en_i      (1'b0),
    .bb_if_we_i      (1'b0),
    .bb_if_dout_o    (),
    .bb_addr_o       (m1_addr),
    .bb_din_o        (m1_din),
    .bb_en_o         (m1_en),
    .bb_we_o         (m1_we),
    .bb_dout_i       (m1_dout),
    .irq             (irq1)
  );
endmodule
