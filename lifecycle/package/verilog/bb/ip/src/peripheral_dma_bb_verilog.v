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
//              Peripheral-DMA for MPSoC                                      //
//              Network on Chip for MPSoC                                     //
//              BB Bus Interface                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2026 by the author(s)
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

module peripheral_dma_bb_verilog (
  // Common and peripheral signals
  input  wire         clk,
  input  wire         rst,
  input  wire [ 33:0] noc_in_req_flit,
  input  wire         noc_in_req_valid,
  output wire         noc_in_req_ready,
  input  wire [ 33:0] noc_in_res_flit,
  input  wire         noc_in_res_valid,
  output wire         noc_in_res_ready,
  output wire [ 33:0] noc_out_req_flit,
  output wire         noc_out_req_valid,
  input  wire         noc_out_req_ready,
  output wire [ 33:0] noc_out_res_flit,
  output wire         noc_out_res_valid,
  input  wire         noc_out_res_ready,
  output wire [  3:0] irq,

  // BB master interface
  output wire [ 31:0] m_bb_addr,
  output wire [ 31:0] m_bb_din,
  output wire         m_bb_en,
  output wire         m_bb_we,
  input  wire [ 31:0] m_bb_dout,

  // BB slave interface
  input  wire [ 31:0] s_bb_addr,
  input  wire [ 31:0] s_bb_din,
  input  wire         s_bb_en,
  input  wire         s_bb_we,
  output wire [ 31:0] s_bb_dout
);

  peripheral_dma_top_bb u_peripheral (
    .clk                    (clk),
    .rst                    (rst),
    .noc_in_req_flit        (noc_in_req_flit),
    .noc_in_req_valid       (noc_in_req_valid),
    .noc_in_req_ready       (noc_in_req_ready),
    .noc_in_res_flit        (noc_in_res_flit),
    .noc_in_res_valid       (noc_in_res_valid),
    .noc_in_res_ready       (noc_in_res_ready),
    .noc_out_req_flit       (noc_out_req_flit),
    .noc_out_req_valid      (noc_out_req_valid),
    .noc_out_req_ready      (noc_out_req_ready),
    .noc_out_res_flit       (noc_out_res_flit),
    .noc_out_res_valid      (noc_out_res_valid),
    .noc_out_res_ready      (noc_out_res_ready),
    .bb_if_addr_i           (s_bb_addr),
    .bb_if_din_i            (s_bb_din),
    .bb_if_en_i             (s_bb_en),
    .bb_if_we_i             (s_bb_we),
    .bb_if_dout_o           (s_bb_dout),
    .bb_addr_o              (m_bb_addr),
    .bb_din_o               (m_bb_din),
    .bb_en_o                (m_bb_en),
    .bb_we_o                (m_bb_we),
    .bb_dout_i              (m_bb_dout),
    .irq                    (irq)
  );

endmodule
