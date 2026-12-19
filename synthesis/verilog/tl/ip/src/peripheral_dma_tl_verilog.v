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
//              TileLink Bus Interface                                        //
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

module peripheral_dma_tl_verilog (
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

  // TileLink master interface
  output wire [  2:0] m_tl_a_opcode,
  output wire [  2:0] m_tl_a_param,
  output wire [  1:0] m_tl_a_size,
  output wire [  7:0] m_tl_a_source,
  output wire [ 31:0] m_tl_a_address,
  output wire [  3:0] m_tl_a_mask,
  output wire [ 31:0] m_tl_a_data,
  output wire         m_tl_a_corrupt,
  output wire         m_tl_a_valid,
  input  wire         m_tl_a_ready,
  input  wire [  2:0] m_tl_d_opcode,
  input  wire [  2:0] m_tl_d_param,
  input  wire [  1:0] m_tl_d_size,
  input  wire [  7:0] m_tl_d_source,
  input  wire         m_tl_d_sink,
  input  wire         m_tl_d_denied,
  input  wire [ 31:0] m_tl_d_data,
  input  wire         m_tl_d_corrupt,
  input  wire         m_tl_d_valid,
  output wire         m_tl_d_ready,

  // TileLink slave interface
  input  wire [  2:0] s_tl_a_opcode,
  input  wire [  2:0] s_tl_a_param,
  input  wire [  1:0] s_tl_a_size,
  input  wire [  7:0] s_tl_a_source,
  input  wire [ 31:0] s_tl_a_address,
  input  wire [  3:0] s_tl_a_mask,
  input  wire [ 31:0] s_tl_a_data,
  input  wire         s_tl_a_corrupt,
  input  wire         s_tl_a_valid,
  output wire         s_tl_a_ready,
  output wire [  2:0] s_tl_d_opcode,
  output wire [  2:0] s_tl_d_param,
  output wire [  1:0] s_tl_d_size,
  output wire [  7:0] s_tl_d_source,
  output wire         s_tl_d_sink,
  output wire         s_tl_d_denied,
  output wire [ 31:0] s_tl_d_data,
  output wire         s_tl_d_corrupt,
  output wire         s_tl_d_valid,
  input  wire         s_tl_d_ready
);

  peripheral_dma_top_tl u_peripheral (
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
    .tl_if_a_opcode         (s_tl_a_opcode),
    .tl_if_a_param          (s_tl_a_param),
    .tl_if_a_size           (s_tl_a_size),
    .tl_if_a_source         (s_tl_a_source),
    .tl_if_a_address        (s_tl_a_address),
    .tl_if_a_mask           (s_tl_a_mask),
    .tl_if_a_data           (s_tl_a_data),
    .tl_if_a_corrupt        (s_tl_a_corrupt),
    .tl_if_a_valid          (s_tl_a_valid),
    .tl_if_a_ready          (s_tl_a_ready),
    .tl_if_d_opcode         (s_tl_d_opcode),
    .tl_if_d_param          (s_tl_d_param),
    .tl_if_d_size           (s_tl_d_size),
    .tl_if_d_source         (s_tl_d_source),
    .tl_if_d_sink           (s_tl_d_sink),
    .tl_if_d_denied         (s_tl_d_denied),
    .tl_if_d_data           (s_tl_d_data),
    .tl_if_d_corrupt        (s_tl_d_corrupt),
    .tl_if_d_valid          (s_tl_d_valid),
    .tl_if_d_ready          (s_tl_d_ready),
    .tl_a_opcode            (m_tl_a_opcode),
    .tl_a_param             (m_tl_a_param),
    .tl_a_size              (m_tl_a_size),
    .tl_a_source            (m_tl_a_source),
    .tl_a_address           (m_tl_a_address),
    .tl_a_mask              (m_tl_a_mask),
    .tl_a_data              (m_tl_a_data),
    .tl_a_corrupt           (m_tl_a_corrupt),
    .tl_a_valid             (m_tl_a_valid),
    .tl_a_ready             (m_tl_a_ready),
    .tl_d_opcode            (m_tl_d_opcode),
    .tl_d_param             (m_tl_d_param),
    .tl_d_size              (m_tl_d_size),
    .tl_d_source            (m_tl_d_source),
    .tl_d_sink              (m_tl_d_sink),
    .tl_d_denied            (m_tl_d_denied),
    .tl_d_data              (m_tl_d_data),
    .tl_d_corrupt           (m_tl_d_corrupt),
    .tl_d_valid             (m_tl_d_valid),
    .tl_d_ready             (m_tl_d_ready),
    .irq                    (irq)
  );

endmodule
