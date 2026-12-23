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
//              AMBA4 APB4 Bus Interface                      //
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
import peripheral_apb4_pkg::*;

// Connect two DMA tiles through request and response channels with local test memories.
module peripheral_dma_dut (
  // Bus clock and active-low reset.
  input  logic        pclk,
  input  logic        presetn,
  input  logic        psel,
  input  logic        penable,
  input  logic [31:0] paddr,
  input  logic        pwrite,
  input  logic [31:0] pwdata,
  input  logic [ 3:0] pstrb,
  input  logic [ 2:0] pprot,
  output logic [31:0] prdata,
  output logic        pready,
  output logic        pslverr
);
  // Reset and local bus connections.
  wire         rst = ~presetn;
  // Storage used to service read and write requests.
  logic [31:0] mem0           [0:63];
  logic [31:0] mem1           [0:63];

  // Request path from tile 0 to tile 1 and reverse response path.
  wire [FLIT_WIDTH-1:0] req_flit_01;
  wire [FLIT_WIDTH-1:0] res_flit_10;
  wire                  req_valid_01;
  wire                  req_ready_01;
  wire                  res_valid_10;
  wire                  res_ready_10;
  wire [FLIT_WIDTH-1:0] unused_flit_0;
  wire [FLIT_WIDTH-1:0] unused_flit_1;
  wire                  unused_v0;
  wire                  unused_v1;
  wire                  unused_r0;
  wire                  unused_r1;
  wire [           3:0] irq0;
  wire [           3:0] irq1;

  // Address decode for configuration and test memory accesses.
  wire sel_dma = (paddr[11:8] == 4'h0);
  wire sel_mem0 = (paddr[11:8] == 4'h1);
  wire sel_mem1 = (paddr[11:8] == 4'h2);
  wire sel_err = ~(sel_dma | sel_mem0 | sel_mem1);

  // APB read data, completion and error signals for the configuration port.
  wire [31:0] dma0_if_prdata;
  wire        dma0_if_pready;
  wire        dma0_if_pslverr;

  // APB peripheral address and access controls for the bus.
  wire        m0_psel;
  wire        m0_penable;
  wire        m0_pwrite;
  wire        m1_psel;
  wire        m1_penable;
  wire        m1_pwrite;
  wire [31:0] m0_paddr;
  wire [31:0] m0_pwdata;
  wire [31:0] m1_paddr;
  wire [31:0] m1_pwdata;
  wire [ 3:0] m0_pstrb;
  wire [ 3:0] m1_pstrb;
  wire [ 2:0] m0_pprot;
  wire [ 2:0] m1_pprot;

  // APB read data, completion and error signals for the bus.
  wire [31:0] m0_prdata = mem0[m0_paddr[7:2]];
  wire        m0_pready = m0_psel & m0_penable;
  wire [31:0] m1_prdata = mem1[m1_paddr[7:2]];
  wire        m1_pready = m1_psel & m1_penable;

  // Loop indices for the local data path.
  integer i;
  // Model the registered behavior of the two test memories.
  always @(posedge pclk) begin : p_model_memory
    if (rst) begin
      for (i = 0; i < 64; i = i + 1) begin
        mem0[i] <= 32'h0;
        mem1[i] <= 32'h0;
      end
    end else begin
      if (psel && penable && pwrite && sel_mem0) mem0[paddr[7:2]] <= pwdata;
      else if (m0_psel && m0_penable && m0_pwrite) mem0[m0_paddr[7:2]] <= m0_pwdata;

      if (psel && penable && pwrite && sel_mem1) mem1[paddr[7:2]] <= pwdata;
      else if (m1_psel && m1_penable && m1_pwrite) mem1[m1_paddr[7:2]] <= m1_pwdata;
    end
  end

  assign prdata  = sel_dma ? dma0_if_prdata : sel_mem0 ? mem0[paddr[7:2]] : sel_mem1 ? mem1[paddr[7:2]] : 32'h0;
  assign pready  = sel_dma ? dma0_if_pready : (psel & penable);
  assign pslverr = sel_dma ? dma0_if_pslverr : (psel & penable & sel_err);

  // Connect tile 0 to its local memory and the outbound request channel.
  peripheral_dma_top_apb4 #(
    .TILEID(0)
  ) u_dma_tile0 (
    .clk              (pclk),
    .rst              (rst),
    .noc_in_req_flit  (34'h0),
    .noc_in_req_valid (1'b0),
    .noc_in_req_ready (unused_r0),
    .noc_in_res_flit  (res_flit_10),
    .noc_in_res_valid (res_valid_10),
    .noc_in_res_ready (res_ready_10),
    .noc_out_req_flit (req_flit_01),
    .noc_out_req_valid(req_valid_01),
    .noc_out_req_ready(req_ready_01),
    .noc_out_res_flit (unused_flit_0),
    .noc_out_res_valid(unused_v0),
    .noc_out_res_ready(1'b1),
    .apb4_if_psel     (psel & sel_dma),
    .apb4_if_penable  (penable & sel_dma),
    .apb4_if_paddr    (paddr),
    .apb4_if_pwrite   (pwrite),
    .apb4_if_pwdata   (pwdata),
    .apb4_if_pstrb    (pstrb),
    .apb4_if_pprot    (pprot),
    .apb4_if_prdata   (dma0_if_prdata),
    .apb4_if_pready   (dma0_if_pready),
    .apb4_if_pslverr  (dma0_if_pslverr),
    .apb4_psel        (m0_psel),
    .apb4_penable     (m0_penable),
    .apb4_paddr       (m0_paddr),
    .apb4_pwrite      (m0_pwrite),
    .apb4_pwdata      (m0_pwdata),
    .apb4_pstrb       (m0_pstrb),
    .apb4_pprot       (m0_pprot),
    .apb4_prdata      (m0_prdata),
    .apb4_pready      (m0_pready),
    .apb4_pslverr     (1'b0),
    .irq              (irq0)
  );

  // Connect tile 1 to its local memory and the return channel.
  peripheral_dma_top_apb4 #(
    .TILEID(1)
  ) u_dma_tile1 (
    .clk              (pclk),
    .rst              (rst),
    .noc_in_req_flit  (req_flit_01),
    .noc_in_req_valid (req_valid_01),
    .noc_in_req_ready (req_ready_01),
    .noc_in_res_flit  (34'h0),
    .noc_in_res_valid (1'b0),
    .noc_in_res_ready (unused_r1),
    .noc_out_req_flit (unused_flit_1),
    .noc_out_req_valid(unused_v1),
    .noc_out_req_ready(1'b1),
    .noc_out_res_flit (res_flit_10),
    .noc_out_res_valid(res_valid_10),
    .noc_out_res_ready(res_ready_10),
    .apb4_if_psel     (1'b0),
    .apb4_if_penable  (1'b0),
    .apb4_if_paddr    (32'h0),
    .apb4_if_pwrite   (1'b0),
    .apb4_if_pwdata   (32'h0),
    .apb4_if_pstrb    (4'h0),
    .apb4_if_pprot    (3'h0),
    .apb4_if_prdata   (),
    .apb4_if_pready   (),
    .apb4_if_pslverr  (),
    .apb4_psel        (m1_psel),
    .apb4_penable     (m1_penable),
    .apb4_paddr       (m1_paddr),
    .apb4_pwrite      (m1_pwrite),
    .apb4_pwdata      (m1_pwdata),
    .apb4_pstrb       (m1_pstrb),
    .apb4_pprot       (m1_pprot),
    .apb4_prdata      (m1_prdata),
    .apb4_pready      (m1_pready),
    .apb4_pslverr     (1'b0),
    .irq              (irq1)
  );
endmodule
