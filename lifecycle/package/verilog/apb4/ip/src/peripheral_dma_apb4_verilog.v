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
//              APB4 Bus Interface                                            //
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

module peripheral_dma_apb4_verilog (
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

  // APB4 master interface
  output wire         m_apb4_psel,
  output wire         m_apb4_penable,
  output wire [ 31:0] m_apb4_paddr,
  output wire         m_apb4_pwrite,
  output wire [ 31:0] m_apb4_pwdata,
  output wire [  3:0] m_apb4_pstrb,
  output wire [  2:0] m_apb4_pprot,
  input  wire [ 31:0] m_apb4_prdata,
  input  wire         m_apb4_pready,
  input  wire         m_apb4_pslverr,

  // APB4 slave interface
  input  wire         s_apb4_psel,
  input  wire         s_apb4_penable,
  input  wire [ 31:0] s_apb4_paddr,
  input  wire         s_apb4_pwrite,
  input  wire [ 31:0] s_apb4_pwdata,
  input  wire [  3:0] s_apb4_pstrb,
  input  wire [  2:0] s_apb4_pprot,
  output wire [ 31:0] s_apb4_prdata,
  output wire         s_apb4_pready,
  output wire         s_apb4_pslverr
);

  peripheral_dma_top_apb4 u_peripheral (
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
    .apb4_if_psel           (s_apb4_psel),
    .apb4_if_penable        (s_apb4_penable),
    .apb4_if_paddr          (s_apb4_paddr),
    .apb4_if_pwrite         (s_apb4_pwrite),
    .apb4_if_pwdata         (s_apb4_pwdata),
    .apb4_if_pstrb          (s_apb4_pstrb),
    .apb4_if_pprot          (s_apb4_pprot),
    .apb4_if_prdata         (s_apb4_prdata),
    .apb4_if_pready         (s_apb4_pready),
    .apb4_if_pslverr        (s_apb4_pslverr),
    .apb4_psel              (m_apb4_psel),
    .apb4_penable           (m_apb4_penable),
    .apb4_paddr             (m_apb4_paddr),
    .apb4_pwrite            (m_apb4_pwrite),
    .apb4_pwdata            (m_apb4_pwdata),
    .apb4_pstrb             (m_apb4_pstrb),
    .apb4_pprot             (m_apb4_pprot),
    .apb4_prdata            (m_apb4_prdata),
    .apb4_pready            (m_apb4_pready),
    .apb4_pslverr           (m_apb4_pslverr),
    .irq                    (irq)
  );

endmodule
