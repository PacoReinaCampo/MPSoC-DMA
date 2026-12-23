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
//              AMBA4 AHB-Lite Bus Interface                  //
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
import peripheral_ahb4_pkg::*;

// Connect two DMA tiles through request and response channels with local test memories.
module peripheral_dma_dut (
  // Bus clock and active-low reset.
  input  logic        hclk,
  input  logic        hresetn,
  input  logic        hsel,
  input  logic [31:0] haddr,
  input  logic [31:0] hwdata,
  input  logic        hwrite,
  input  logic [ 2:0] hsize,
  input  logic [ 2:0] hburst,
  input  logic [ 3:0] hprot,
  input  logic [ 1:0] htrans,
  input  logic        hmastlock,
  output logic [31:0] hrdata,
  output logic        hready,
  output logic        hresp
);
  // Reset and local bus connections.
  wire         rst = ~hresetn;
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

  // AHB read data, completion and response status for the configuration port.
  wire [31:0] dma0_if_hrdata;
  wire        dma0_if_hready;
  wire        dma0_if_hresp;

  // AHB address, write data and transfer controls for the bus.
  wire        m0_hsel;
  wire        m0_hwrite;
  wire        m0_hmastlock;
  wire        m1_hsel;
  wire        m1_hwrite;
  wire        m1_hmastlock;
  wire [31:0] m0_haddr;
  wire [31:0] m0_hwdata;
  wire [31:0] m1_haddr;
  wire [31:0] m1_hwdata;
  wire [ 2:0] m0_hsize;
  wire [ 2:0] m0_hburst;
  wire [ 2:0] m1_hsize;
  wire [ 2:0] m1_hburst;
  wire [ 3:0] m0_hprot;
  wire [ 3:0] m1_hprot;
  wire [ 1:0] m0_htrans;
  wire [ 1:0] m1_htrans;

  // Registered external access information.
  logic        ext_active_r;
  logic        ext_write_r;
  logic [31:0] ext_addr_r;
  logic [31:0] ext_rdata_r;

  // Bus signals for the two DMA masters.
  logic        m0_active_r;
  logic        m0_write_r;
  logic        m1_active_r;
  logic        m1_write_r;
  logic [31:0] m0_addr_r;
  logic [31:0] m1_addr_r;
  logic [31:0] m0_hrdata_r;
  logic [31:0] m1_hrdata_r;

  // Select the DMA configuration region for the address phase.
  wire sel_dma_a = (haddr[11:8] == 4'h0);

  // Loop indices for the local data path.
  integer i;
  // Model the registered behavior of the two test memories.
  always @(posedge hclk) begin : p_model_memory
    if (rst) begin
      for (i = 0; i < 64; i = i + 1) begin
        mem0[i] <= 32'h0;
        mem1[i] <= 32'h0;
      end
      ext_active_r <= 1'b0;
      ext_write_r  <= 1'b0;
      ext_addr_r   <= 32'h0;
      ext_rdata_r  <= 32'h0;
      m0_active_r  <= 1'b0;
      m0_write_r   <= 1'b0;
      m0_addr_r    <= 32'h0;
      m0_hrdata_r  <= 32'h0;
      m1_active_r  <= 1'b0;
      m1_write_r   <= 1'b0;
      m1_addr_r    <= 32'h0;
      m1_hrdata_r  <= 32'h0;
    end else begin
      // Data phase writes
      if (ext_active_r && ext_write_r && (ext_addr_r[11:8] == 4'h1)) mem0[ext_addr_r[7:2]] <= hwdata;
      else if (m0_active_r && m0_write_r) mem0[m0_addr_r[7:2]] <= m0_hwdata;

      if (ext_active_r && ext_write_r && (ext_addr_r[11:8] == 4'h2)) mem1[ext_addr_r[7:2]] <= hwdata;
      else if (m1_active_r && m1_write_r) mem1[m1_addr_r[7:2]] <= m1_hwdata;

      // Address phase capture
      ext_active_r <= hsel & htrans[1];
      ext_write_r  <= hwrite;
      ext_addr_r   <= haddr;
      if (hsel && htrans[1] && !hwrite) begin
        if (haddr[11:8] == 4'h1) ext_rdata_r <= mem0[haddr[7:2]];
        else if (haddr[11:8] == 4'h2) ext_rdata_r <= mem1[haddr[7:2]];
        else ext_rdata_r <= 32'h0;
      end

      m0_active_r <= m0_hsel & m0_htrans[1];
      m0_write_r  <= m0_hwrite;
      m0_addr_r   <= m0_haddr;
      if (m0_hsel && m0_htrans[1] && !m0_hwrite) m0_hrdata_r <= mem0[m0_haddr[7:2]];

      m1_active_r <= m1_hsel & m1_htrans[1];
      m1_write_r  <= m1_hwrite;
      m1_addr_r   <= m1_haddr;
      if (m1_hsel && m1_htrans[1] && !m1_hwrite) m1_hrdata_r <= mem1[m1_haddr[7:2]];
    end
  end

  assign hrdata = (ext_addr_r[11:8] == 4'h0) ? dma0_if_hrdata : ext_rdata_r;
  assign hready = (ext_addr_r[11:8] == 4'h0) ? dma0_if_hready : 1'b1;
  assign hresp = (ext_addr_r[11:8] == 4'h0) ? dma0_if_hresp : (ext_active_r && (ext_addr_r[11:8] > 4'h2)) ? 1'b1 : 1'b0;

  // Connect tile 0 to its local memory and the outbound request channel.
  peripheral_dma_top_ahb4 #(
    .TILEID(0)
  ) u_dma_tile0 (
    .clk              (hclk),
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
    .ahb4_if_hsel     (hsel & sel_dma_a),
    .ahb4_if_haddr    (haddr),
    .ahb4_if_hwdata   (hwdata),
    .ahb4_if_hwrite   (hwrite),
    .ahb4_if_hsize    (hsize),
    .ahb4_if_hburst   (hburst),
    .ahb4_if_hprot    (hprot),
    .ahb4_if_htrans   (htrans),
    .ahb4_if_hmastlock(hmastlock),
    .ahb4_if_hrdata   (dma0_if_hrdata),
    .ahb4_if_hready   (dma0_if_hready),
    .ahb4_if_hresp    (dma0_if_hresp),
    .ahb4_hsel        (m0_hsel),
    .ahb4_haddr       (m0_haddr),
    .ahb4_hwdata      (m0_hwdata),
    .ahb4_hwrite      (m0_hwrite),
    .ahb4_hsize       (m0_hsize),
    .ahb4_hburst      (m0_hburst),
    .ahb4_hprot       (m0_hprot),
    .ahb4_htrans      (m0_htrans),
    .ahb4_hmastlock   (m0_hmastlock),
    .ahb4_hrdata      (m0_hrdata_r),
    .ahb4_hready      (1'b1),
    .ahb4_hresp       (1'b0),
    .irq              (irq0)
  );

  // Connect tile 1 to its local memory and the return channel.
  peripheral_dma_top_ahb4 #(
    .TILEID(1)
  ) u_dma_tile1 (
    .clk              (hclk),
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
    .ahb4_if_hsel     (1'b0),
    .ahb4_if_haddr    (32'h0),
    .ahb4_if_hwdata   (32'h0),
    .ahb4_if_hwrite   (1'b0),
    .ahb4_if_hsize    (3'b010),
    .ahb4_if_hburst   (3'b000),
    .ahb4_if_hprot    (4'b0000),
    .ahb4_if_htrans   (2'b00),
    .ahb4_if_hmastlock(1'b0),
    .ahb4_if_hrdata   (),
    .ahb4_if_hready   (),
    .ahb4_if_hresp    (),
    .ahb4_hsel        (m1_hsel),
    .ahb4_haddr       (m1_haddr),
    .ahb4_hwdata      (m1_hwdata),
    .ahb4_hwrite      (m1_hwrite),
    .ahb4_hsize       (m1_hsize),
    .ahb4_hburst      (m1_hburst),
    .ahb4_hprot       (m1_hprot),
    .ahb4_htrans      (m1_htrans),
    .ahb4_hmastlock   (m1_hmastlock),
    .ahb4_hrdata      (m1_hrdata_r),
    .ahb4_hready      (1'b1),
    .ahb4_hresp       (1'b0),
    .irq              (irq1)
  );
endmodule
