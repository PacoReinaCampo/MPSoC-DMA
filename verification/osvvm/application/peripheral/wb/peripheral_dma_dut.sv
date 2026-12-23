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
//              WishBone B4 Bus Interface                     //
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
import peripheral_wb_pkg::*;

// Connect two DMA tiles through request and response channels with local test memories.
module peripheral_dma_dut (
  // Clock and reset for synchronous transfers.
  input  logic        wb_clk_i,
  input  logic        wb_rst_i,
  input  logic [31:0] wb_adr_i,
  input  logic [31:0] wb_dat_i,
  input  logic [ 3:0] wb_sel_i,
  input  logic        wb_we_i,
  input  logic        wb_cyc_i,
  input  logic        wb_stb_i,
  input  logic [ 2:0] wb_cti_i,
  input  logic [ 1:0] wb_bte_i,
  output logic [31:0] wb_dat_o,
  output logic        wb_ack_o,
  output logic        wb_err_o,
  output logic        wb_rty_o
);
  // Storage used to service read and write requests.
  logic [31:0] mem0[0:63];
  logic [31:0] mem1[0:63];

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
  wire sel_dma = (wb_adr_i[11:8] == 4'h0);
  wire sel_mem0 = (wb_adr_i[11:8] == 4'h1);
  wire sel_mem1 = (wb_adr_i[11:8] == 4'h2);
  wire sel_err = ~(sel_dma | sel_mem0 | sel_mem1);

  // Wishbone return data and completion signals for the configuration port.
  wire [31:0] dma0_if_dat_o;
  wire        dma0_if_ack_o;
  wire        dma0_if_err_o;
  wire        dma0_if_rty_o;

  // Bus signals for the two DMA masters.
  wire [31:0] m0_adr;
  wire [31:0] m0_dat_o;
  wire [31:0] m1_adr;
  wire [31:0] m1_dat_o;
  wire        m0_cyc;
  wire        m0_stb;
  wire        m0_we;
  wire        m0_cab;
  wire        m1_cyc;
  wire        m1_stb;
  wire        m1_we;
  wire        m1_cab;
  wire [ 3:0] m0_sel;
  wire [ 3:0] m1_sel;
  wire [ 2:0] m0_cti;
  wire [ 2:0] m1_cti;
  wire [ 1:0] m0_bte;
  wire [ 1:0] m1_bte;

  // Wishbone return data and completion signals for the bus.
  wire [31:0] m0_dat_i = mem0[m0_adr[7:2]];
  wire        m0_ack_i = m0_cyc & m0_stb;
  wire [31:0] m1_dat_i = mem1[m1_adr[7:2]];
  wire        m1_ack_i = m1_cyc & m1_stb;

  // Loop indices for the local data path.
  integer i;
  // Model the registered behavior of the two test memories.
  always @(posedge wb_clk_i) begin : p_model_memory
    if (wb_rst_i) begin
      for (i = 0; i < 64; i = i + 1) begin
        mem0[i] <= 32'h0;
        mem1[i] <= 32'h0;
      end
    end else begin
      if (wb_cyc_i && wb_stb_i && wb_we_i && sel_mem0) mem0[wb_adr_i[7:2]] <= wb_dat_i;
      else if (m0_cyc && m0_stb && m0_we) mem0[m0_adr[7:2]] <= m0_dat_o;

      if (wb_cyc_i && wb_stb_i && wb_we_i && sel_mem1) mem1[wb_adr_i[7:2]] <= wb_dat_i;
      else if (m1_cyc && m1_stb && m1_we) mem1[m1_adr[7:2]] <= m1_dat_o;
    end
  end

  assign wb_dat_o = sel_dma ? dma0_if_dat_o : sel_mem0 ? mem0[wb_adr_i[7:2]] : sel_mem1 ? mem1[wb_adr_i[7:2]] : 32'h0;
  assign wb_ack_o = sel_dma ? dma0_if_ack_o : (sel_mem0 | sel_mem1) ? (wb_cyc_i & wb_stb_i) : 1'b0;
  assign wb_err_o = sel_dma ? dma0_if_err_o : sel_err ? (wb_cyc_i & wb_stb_i) : 1'b0;
  assign wb_rty_o = sel_dma ? dma0_if_rty_o : 1'b0;

  // Connect tile 0 to its local memory and the outbound request channel.
  peripheral_dma_top_wb #(
    .TILEID(0)
  ) u_dma_tile0 (
    .clk              (wb_clk_i),
    .rst              (wb_rst_i),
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
    .wb_if_addr_i     (wb_adr_i),
    .wb_if_dat_i      (wb_dat_i),
    .wb_if_cyc_i      (wb_cyc_i & sel_dma),
    .wb_if_stb_i      (wb_stb_i & sel_dma),
    .wb_if_we_i       (wb_we_i),
    .wb_if_dat_o      (dma0_if_dat_o),
    .wb_if_ack_o      (dma0_if_ack_o),
    .wb_if_err_o      (dma0_if_err_o),
    .wb_if_rty_o      (dma0_if_rty_o),
    .wb_adr_o         (m0_adr),
    .wb_dat_o         (m0_dat_o),
    .wb_cyc_o         (m0_cyc),
    .wb_stb_o         (m0_stb),
    .wb_sel_o         (m0_sel),
    .wb_we_o          (m0_we),
    .wb_cab_o         (m0_cab),
    .wb_cti_o         (m0_cti),
    .wb_bte_o         (m0_bte),
    .wb_dat_i         (m0_dat_i),
    .wb_ack_i         (m0_ack_i),
    .irq              (irq0)
  );

  // Connect tile 1 to its local memory and the return channel.
  peripheral_dma_top_wb #(
    .TILEID(1)
  ) u_dma_tile1 (
    .clk              (wb_clk_i),
    .rst              (wb_rst_i),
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
    .wb_if_addr_i     (32'h0),
    .wb_if_dat_i      (32'h0),
    .wb_if_cyc_i      (1'b0),
    .wb_if_stb_i      (1'b0),
    .wb_if_we_i       (1'b0),
    .wb_if_dat_o      (),
    .wb_if_ack_o      (),
    .wb_if_err_o      (),
    .wb_if_rty_o      (),
    .wb_adr_o         (m1_adr),
    .wb_dat_o         (m1_dat_o),
    .wb_cyc_o         (m1_cyc),
    .wb_stb_o         (m1_stb),
    .wb_sel_o         (m1_sel),
    .wb_we_o          (m1_we),
    .wb_cab_o         (m1_cab),
    .wb_cti_o         (m1_cti),
    .wb_bte_o         (m1_bte),
    .wb_dat_i         (m1_dat_i),
    .wb_ack_i         (m1_ack_i),
    .irq              (irq1)
  );
endmodule
