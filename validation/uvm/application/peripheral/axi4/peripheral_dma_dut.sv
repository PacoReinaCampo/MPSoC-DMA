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
//              AMBA4 AXI4-Lite Bus Interface                 //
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
import peripheral_axi4_pkg::*;

// Connect two DMA tiles through request and response channels with local test memories.
module peripheral_dma_dut (
  // Bus clock and active-low reset.
  input  logic        aclk,
  input  logic        aresetn,
  input  logic [31:0] awaddr,
  input  logic [ 2:0] awprot,
  input  logic        awvalid,
  output logic        awready,
  input  logic [31:0] wdata,
  input  logic [ 3:0] wstrb,
  input  logic        wvalid,
  output logic        wready,
  output logic [ 1:0] bresp,
  output logic        bvalid,
  input  logic        bready,
  input  logic [31:0] araddr,
  input  logic [ 2:0] arprot,
  input  logic        arvalid,
  output logic        arready,
  output logic [31:0] rdata,
  output logic [ 1:0] rresp,
  output logic        rvalid,
  input  logic        rready
);
  // Reset and local bus connections.
  wire         rst = ~aresetn;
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

  // Independent read and write decodes for configuration and memory accesses.
  wire w_sel_dma = (awaddr[11:8] == 4'h0);
  wire w_sel_mem0 = (awaddr[11:8] == 4'h1);
  wire w_sel_mem1 = (awaddr[11:8] == 4'h2);
  wire r_sel_dma = (araddr[11:8] == 4'h0);
  wire r_sel_mem0 = (araddr[11:8] == 4'h1);
  wire r_sel_mem1 = (araddr[11:8] == 4'h2);

  // AXI write address channel for the bus.
  wire        dma0_awready;
  wire        dma0_wready;
  wire        dma0_bvalid;
  wire        dma0_arready;
  wire        dma0_rvalid;
  wire [ 1:0] dma0_bresp;
  wire [ 1:0] dma0_rresp;
  wire [31:0] dma0_rdata;

  // Write and read responses from the modeled memory.
  logic        mem_bvalid;
  logic        mem_rvalid;
  logic [ 1:0] mem_bresp;
  logic [ 1:0] mem_rresp;
  logic [31:0] mem_rdata;

  // AXI write address channel for the bus.
  wire [31:0] m0_awaddr;
  wire [31:0] m0_wdata;
  wire [31:0] m0_araddr;
  wire [31:0] m1_awaddr;
  wire [31:0] m1_wdata;
  wire [31:0] m1_araddr;
  wire [ 2:0] m0_awprot;
  wire [ 2:0] m0_arprot;
  wire [ 2:0] m1_awprot;
  wire [ 2:0] m1_arprot;
  wire [ 3:0] m0_wstrb;
  wire [ 3:0] m1_wstrb;
  wire        m0_awvalid;
  wire        m0_wvalid;
  wire        m0_bready;
  wire        m0_arvalid;
  wire        m0_rready;
  wire        m1_awvalid;
  wire        m1_wvalid;
  wire        m1_bready;
  wire        m1_arvalid;
  wire        m1_rready;

  // Bus signals for the two DMA masters.
  logic        m0_bvalid;
  logic        m0_rvalid;
  logic        m1_bvalid;
  logic        m1_rvalid;
  logic [31:0] m0_rdata;
  logic [31:0] m1_rdata;

  // Loop indices for the local data path.
  integer i;
  // Model the registered behavior of the two test memories.
  always @(posedge aclk) begin : p_model_memory
    if (rst) begin
      for (i = 0; i < 64; i = i + 1) begin
        mem0[i] <= 32'h0;
        mem1[i] <= 32'h0;
      end
      mem_bvalid <= 1'b0;
      mem_bresp  <= 2'b00;
      mem_rvalid <= 1'b0;
      mem_rresp  <= 2'b00;
      mem_rdata  <= 32'h0;
      m0_bvalid  <= 1'b0;
      m0_rvalid  <= 1'b0;
      m0_rdata   <= 32'h0;
      m1_bvalid  <= 1'b0;
      m1_rvalid  <= 1'b0;
      m1_rdata   <= 32'h0;
    end else begin
      // External memory writes
      if (mem_bvalid && bready) mem_bvalid <= 1'b0;
      if (awvalid && wvalid && !w_sel_dma && !mem_bvalid) begin
        mem_bvalid <= 1'b1;
        if (w_sel_mem0) begin
          mem0[awaddr[7:2]] <= wdata;
          mem_bresp         <= 2'b00;
        end else if (w_sel_mem1) begin
          mem1[awaddr[7:2]] <= wdata;
          mem_bresp         <= 2'b00;
        end else begin
          mem_bresp <= 2'b10;
        end
      end

      // External memory reads
      if (mem_rvalid && rready) mem_rvalid <= 1'b0;
      if (arvalid && !r_sel_dma && !mem_rvalid) begin
        mem_rvalid <= 1'b1;
        if (r_sel_mem0) begin
          mem_rdata <= mem0[araddr[7:2]];
          mem_rresp <= 2'b00;
        end else if (r_sel_mem1) begin
          mem_rdata <= mem1[araddr[7:2]];
          mem_rresp <= 2'b00;
        end else begin
          mem_rdata <= 32'h0;
          mem_rresp <= 2'b10;
        end
      end

      // DMA Tile 0 master slave RAM (mem0)
      if (m0_bvalid && m0_bready) m0_bvalid <= 1'b0;
      if (m0_awvalid && m0_wvalid && !m0_bvalid) begin
        mem0[m0_awaddr[7:2]] <= m0_wdata;
        m0_bvalid            <= 1'b1;
      end
      if (m0_rvalid && m0_rready) m0_rvalid <= 1'b0;
      if (m0_arvalid && !m0_rvalid) begin
        m0_rdata  <= mem0[m0_araddr[7:2]];
        m0_rvalid <= 1'b1;
      end

      // DMA Tile 1 master slave RAM (mem1)
      if (m1_bvalid && m1_bready) m1_bvalid <= 1'b0;
      if (m1_awvalid && m1_wvalid && !m1_bvalid) begin
        mem1[m1_awaddr[7:2]] <= m1_wdata;
        m1_bvalid            <= 1'b1;
      end
      if (m1_rvalid && m1_rready) m1_rvalid <= 1'b0;
      if (m1_arvalid && !m1_rvalid) begin
        m1_rdata  <= mem1[m1_araddr[7:2]];
        m1_rvalid <= 1'b1;
      end
    end
  end

  assign awready = w_sel_dma ? dma0_awready : (~mem_bvalid);
  assign wready  = w_sel_dma ? dma0_wready : (~mem_bvalid);
  assign bvalid  = dma0_bvalid | mem_bvalid;
  assign bresp   = dma0_bvalid ? dma0_bresp : mem_bresp;
  assign arready = r_sel_dma ? dma0_arready : (~mem_rvalid);
  assign rvalid  = dma0_rvalid | mem_rvalid;
  assign rdata   = dma0_rvalid ? dma0_rdata : mem_rdata;
  assign rresp   = dma0_rvalid ? dma0_rresp : mem_rresp;

  // Connect tile 0 to its local memory and the outbound request channel.
  peripheral_dma_top_axi4 #(
    .TILEID(0)
  ) u_dma_tile0 (
    .clk              (aclk),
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
    .axi4_if_awaddr   (awaddr),
    .axi4_if_awprot   (awprot),
    .axi4_if_awvalid  (awvalid & w_sel_dma),
    .axi4_if_awready  (dma0_awready),
    .axi4_if_wdata    (wdata),
    .axi4_if_wstrb    (wstrb),
    .axi4_if_wvalid   (wvalid & w_sel_dma),
    .axi4_if_wready   (dma0_wready),
    .axi4_if_bresp    (dma0_bresp),
    .axi4_if_bvalid   (dma0_bvalid),
    .axi4_if_bready   (bready),
    .axi4_if_araddr   (araddr),
    .axi4_if_arprot   (arprot),
    .axi4_if_arvalid  (arvalid & r_sel_dma),
    .axi4_if_arready  (dma0_arready),
    .axi4_if_rdata    (dma0_rdata),
    .axi4_if_rresp    (dma0_rresp),
    .axi4_if_rvalid   (dma0_rvalid),
    .axi4_if_rready   (rready),
    .axi4_awaddr      (m0_awaddr),
    .axi4_awprot      (m0_awprot),
    .axi4_awvalid     (m0_awvalid),
    .axi4_awready     (~m0_bvalid),
    .axi4_wdata       (m0_wdata),
    .axi4_wstrb       (m0_wstrb),
    .axi4_wvalid      (m0_wvalid),
    .axi4_wready      (~m0_bvalid),
    .axi4_bresp       (2'b00),
    .axi4_bvalid      (m0_bvalid),
    .axi4_bready      (m0_bready),
    .axi4_araddr      (m0_araddr),
    .axi4_arprot      (m0_arprot),
    .axi4_arvalid     (m0_arvalid),
    .axi4_arready     (~m0_rvalid),
    .axi4_rdata       (m0_rdata),
    .axi4_rresp       (2'b00),
    .axi4_rvalid      (m0_rvalid),
    .axi4_rready      (m0_rready),
    .irq              (irq0)
  );

  // Connect tile 1 to its local memory and the return channel.
  peripheral_dma_top_axi4 #(
    .TILEID(1)
  ) u_dma_tile1 (
    .clk              (aclk),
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
    .axi4_if_awaddr   (32'h0),
    .axi4_if_awprot   (3'h0),
    .axi4_if_awvalid  (1'b0),
    .axi4_if_awready  (),
    .axi4_if_wdata    (32'h0),
    .axi4_if_wstrb    (4'h0),
    .axi4_if_wvalid   (1'b0),
    .axi4_if_wready   (),
    .axi4_if_bresp    (),
    .axi4_if_bvalid   (),
    .axi4_if_bready   (1'b1),
    .axi4_if_araddr   (32'h0),
    .axi4_if_arprot   (3'h0),
    .axi4_if_arvalid  (1'b0),
    .axi4_if_arready  (),
    .axi4_if_rdata    (),
    .axi4_if_rresp    (),
    .axi4_if_rvalid   (),
    .axi4_if_rready   (1'b1),
    .axi4_awaddr      (m1_awaddr),
    .axi4_awprot      (m1_awprot),
    .axi4_awvalid     (m1_awvalid),
    .axi4_awready     (~m1_bvalid),
    .axi4_wdata       (m1_wdata),
    .axi4_wstrb       (m1_wstrb),
    .axi4_wvalid      (m1_wvalid),
    .axi4_wready      (~m1_bvalid),
    .axi4_bresp       (2'b00),
    .axi4_bvalid      (m1_bvalid),
    .axi4_bready      (m1_bready),
    .axi4_araddr      (m1_araddr),
    .axi4_arprot      (m1_arprot),
    .axi4_arvalid     (m1_arvalid),
    .axi4_arready     (~m1_rvalid),
    .axi4_rdata       (m1_rdata),
    .axi4_rresp       (2'b00),
    .axi4_rvalid      (m1_rvalid),
    .axi4_rready      (m1_rready),
    .irq              (irq1)
  );
endmodule
