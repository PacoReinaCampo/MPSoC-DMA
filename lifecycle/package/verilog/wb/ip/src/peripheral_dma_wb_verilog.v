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
//              Wishbone Bus Interface                                        //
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

module peripheral_dma_wb_verilog (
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

  // Wishbone master interface
  output wire [ 31:0] m_wb_adr,
  output wire [ 31:0] m_wb_dat_mosi,
  output wire         m_wb_cyc,
  output wire         m_wb_stb,
  output wire [  3:0] m_wb_sel,
  output wire         m_wb_we,
  output wire         m_wb_cab,
  output wire [  2:0] m_wb_cti,
  output wire [  1:0] m_wb_bte,
  input  wire [ 31:0] m_wb_dat_miso,
  input  wire         m_wb_ack,

  // Wishbone slave interface
  input  wire [ 31:0] s_wb_adr,
  input  wire [ 31:0] s_wb_dat_mosi,
  input  wire         s_wb_cyc,
  input  wire         s_wb_stb,
  input  wire         s_wb_we,
  output wire [ 31:0] s_wb_dat_miso,
  output wire         s_wb_ack,
  output wire         s_wb_err,
  output wire         s_wb_rty
);

  peripheral_dma_top_wb u_peripheral (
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
    .wb_if_addr_i           (s_wb_adr),
    .wb_if_dat_i            (s_wb_dat_mosi),
    .wb_if_cyc_i            (s_wb_cyc),
    .wb_if_stb_i            (s_wb_stb),
    .wb_if_we_i             (s_wb_we),
    .wb_if_dat_o            (s_wb_dat_miso),
    .wb_if_ack_o            (s_wb_ack),
    .wb_if_err_o            (s_wb_err),
    .wb_if_rty_o            (s_wb_rty),
    .wb_adr_o               (m_wb_adr),
    .wb_dat_o               (m_wb_dat_mosi),
    .wb_cyc_o               (m_wb_cyc),
    .wb_stb_o               (m_wb_stb),
    .wb_sel_o               (m_wb_sel),
    .wb_we_o                (m_wb_we),
    .wb_cab_o               (m_wb_cab),
    .wb_cti_o               (m_wb_cti),
    .wb_bte_o               (m_wb_bte),
    .wb_dat_i               (m_wb_dat_miso),
    .wb_ack_i               (m_wb_ack),
    .irq                    (irq)
  );

endmodule
