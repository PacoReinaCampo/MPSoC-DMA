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
//              TileLink Bus Interface                        //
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
import peripheral_tl_pkg::*;

// Connect two DMA tiles through request and response channels with local test memories.
module peripheral_dma_dut (
  // Clock and reset for synchronous transfers.
  input  logic               clk,
  input  logic               rst,
  input  logic [        2:0] a_opcode,
  input  logic [        2:0] a_param,
  input  logic [ TL_SZW-1:0] a_size,
  input  logic [TL_SRCW-1:0] a_source,
  input  logic [       31:0] a_address,
  input  logic [ TL_DBW-1:0] a_mask,
  input  logic [       31:0] a_data,
  input  logic               a_corrupt,
  input  logic               a_valid,
  output logic               a_ready,
  output logic [        2:0] d_opcode,
  output logic [        2:0] d_param,
  output logic [ TL_SZW-1:0] d_size,
  output logic [TL_SRCW-1:0] d_source,
  output logic               d_sink,
  output logic               d_denied,
  output logic [       31:0] d_data,
  output logic               d_corrupt,
  output logic               d_valid,
  input  logic               d_ready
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
  wire sel_dma = (a_address[11:8] == 4'h0);
  wire sel_mem0 = (a_address[11:8] == 4'h1);
  wire sel_mem1 = (a_address[11:8] == 4'h2);

  // TileLink request channel for the bus.
  wire               dma0_a_ready;
  wire               dma0_d_sink;
  wire               dma0_d_denied;
  wire               dma0_d_corrupt;
  wire               dma0_d_valid;
  wire [        2:0] dma0_d_opcode;
  wire [        2:0] dma0_d_param;
  wire [ TL_SZW-1:0] dma0_d_size;
  wire [TL_SRCW-1:0] dma0_d_source;
  wire [       31:0] dma0_d_data;

  // TileLink response state for the modeled memory.
  logic               mem_d_valid;
  logic               mem_d_denied;
  logic [        2:0] mem_d_opcode;
  logic [ TL_SZW-1:0] mem_d_size;
  logic [TL_SRCW-1:0] mem_d_source;
  logic [       31:0] mem_d_data;

  // TileLink request channel for the bus.
  wire [        2:0] m0_a_opcode;
  wire [        2:0] m0_a_param;
  wire [        2:0] m1_a_opcode;
  wire [        2:0] m1_a_param;
  wire [ TL_SZW-1:0] m0_a_size;
  wire [ TL_SZW-1:0] m1_a_size;
  wire [TL_SRCW-1:0] m0_a_source;
  wire [TL_SRCW-1:0] m1_a_source;
  wire [       31:0] m0_a_addr;
  wire [       31:0] m0_a_data;
  wire [       31:0] m1_a_addr;
  wire [       31:0] m1_a_data;
  wire [ TL_DBW-1:0] m0_a_mask;
  wire [ TL_DBW-1:0] m1_a_mask;
  wire               m0_a_corrupt;
  wire               m0_a_valid;
  wire               m0_d_ready;
  wire               m1_a_corrupt;
  wire               m1_a_valid;
  wire               m1_d_ready;

  // TileLink response channel for the bus.
  logic               m0_d_valid;
  logic               m1_d_valid;
  logic [        2:0] m0_d_opcode;
  logic [        2:0] m1_d_opcode;
  logic [ TL_SZW-1:0] m0_d_size;
  logic [ TL_SZW-1:0] m1_d_size;
  logic [TL_SRCW-1:0] m0_d_source;
  logic [TL_SRCW-1:0] m1_d_source;
  logic [       31:0] m0_d_data;
  logic [       31:0] m1_d_data;

  // Loop indices for the local data path.
  integer i;
  // Model the registered behavior of the two test memories.
  always @(posedge clk) begin : p_model_memory
    if (rst) begin
      for (i = 0; i < 64; i = i + 1) begin
        mem0[i] <= 32'h0;
        mem1[i] <= 32'h0;
      end
      mem_d_valid  <= 1'b0;
      mem_d_denied <= 1'b0;
      mem_d_opcode <= 3'd0;
      mem_d_size   <= {TL_SZW{1'b0}};
      mem_d_source <= {TL_SRCW{1'b0}};
      mem_d_data   <= 32'h0;
      m0_d_valid   <= 1'b0;
      m0_d_opcode  <= 3'd0;
      m0_d_size    <= {TL_SZW{1'b0}};
      m0_d_source  <= {TL_SRCW{1'b0}};
      m0_d_data    <= 32'h0;
      m1_d_valid   <= 1'b0;
      m1_d_opcode  <= 3'd0;
      m1_d_size    <= {TL_SZW{1'b0}};
      m1_d_source  <= {TL_SRCW{1'b0}};
      m1_d_data    <= 32'h0;
    end else begin
      if (mem_d_valid && d_ready) mem_d_valid <= 1'b0;
      if (a_valid && !sel_dma && !mem_d_valid) begin
        mem_d_valid  <= 1'b1;
        mem_d_size   <= a_size;
        mem_d_source <= a_source;
        if (sel_mem0) begin
          mem_d_denied <= 1'b0;
          if (a_opcode == OPCODE_TL_A_PUT_FULL_DATA || a_opcode == OPCODE_TL_A_PUT_PARTIAL_DATA) begin
            mem0[a_address[7:2]] <= a_data;
            mem_d_opcode         <= OPCODE_TL_D_ACCESS_ACK;
            mem_d_data           <= 32'h0;
          end else begin
            mem_d_opcode <= OPCODE_TL_D_ACCESS_ACK_DATA;
            mem_d_data   <= mem0[a_address[7:2]];
          end
        end else if (sel_mem1) begin
          mem_d_denied <= 1'b0;
          if (a_opcode == OPCODE_TL_A_PUT_FULL_DATA || a_opcode == OPCODE_TL_A_PUT_PARTIAL_DATA) begin
            mem1[a_address[7:2]] <= a_data;
            mem_d_opcode         <= OPCODE_TL_D_ACCESS_ACK;
            mem_d_data           <= 32'h0;
          end else begin
            mem_d_opcode <= OPCODE_TL_D_ACCESS_ACK_DATA;
            mem_d_data   <= mem1[a_address[7:2]];
          end
        end else begin
          mem_d_denied <= 1'b1;
          mem_d_opcode <= (a_opcode == OPCODE_TL_A_GET) ? OPCODE_TL_D_ACCESS_ACK_DATA : OPCODE_TL_D_ACCESS_ACK;
          mem_d_data   <= 32'h0;
        end
      end

      if (m0_d_valid && m0_d_ready) m0_d_valid <= 1'b0;
      if (m0_a_valid && !m0_d_valid) begin
        m0_d_valid  <= 1'b1;
        m0_d_size   <= m0_a_size;
        m0_d_source <= m0_a_source;
        if (m0_a_opcode == OPCODE_TL_A_PUT_FULL_DATA || m0_a_opcode == OPCODE_TL_A_PUT_PARTIAL_DATA) begin
          mem0[m0_a_addr[7:2]] <= m0_a_data;
          m0_d_opcode          <= OPCODE_TL_D_ACCESS_ACK;
          m0_d_data            <= 32'h0;
        end else begin
          m0_d_opcode <= OPCODE_TL_D_ACCESS_ACK_DATA;
          m0_d_data   <= mem0[m0_a_addr[7:2]];
        end
      end

      if (m1_d_valid && m1_d_ready) m1_d_valid <= 1'b0;
      if (m1_a_valid && !m1_d_valid) begin
        m1_d_valid  <= 1'b1;
        m1_d_size   <= m1_a_size;
        m1_d_source <= m1_a_source;
        if (m1_a_opcode == OPCODE_TL_A_PUT_FULL_DATA || m1_a_opcode == OPCODE_TL_A_PUT_PARTIAL_DATA) begin
          mem1[m1_a_addr[7:2]] <= m1_a_data;
          m1_d_opcode          <= OPCODE_TL_D_ACCESS_ACK;
          m1_d_data            <= 32'h0;
        end else begin
          m1_d_opcode <= OPCODE_TL_D_ACCESS_ACK_DATA;
          m1_d_data   <= mem1[m1_a_addr[7:2]];
        end
      end
    end
  end

  assign a_ready   = sel_dma ? dma0_a_ready : (~mem_d_valid);
  assign d_valid   = dma0_d_valid | mem_d_valid;
  assign d_opcode  = dma0_d_valid ? dma0_d_opcode : mem_d_opcode;
  assign d_param   = dma0_d_valid ? dma0_d_param : 3'd0;
  assign d_size    = dma0_d_valid ? dma0_d_size : mem_d_size;
  assign d_source  = dma0_d_valid ? dma0_d_source : mem_d_source;
  assign d_sink    = dma0_d_valid ? dma0_d_sink : 1'b0;
  assign d_denied  = dma0_d_valid ? dma0_d_denied : mem_d_denied;
  assign d_data    = dma0_d_valid ? dma0_d_data : mem_d_data;
  assign d_corrupt = dma0_d_valid ? dma0_d_corrupt : 1'b0;

  // Connect tile 0 to its local memory and the outbound request channel.
  peripheral_dma_top_tl #(
    .TILEID(0)
  ) u_dma_tile0 (
    .clk              (clk),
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
    .tl_if_a_opcode   (a_opcode),
    .tl_if_a_param    (a_param),
    .tl_if_a_size     (a_size),
    .tl_if_a_source   (a_source),
    .tl_if_a_address  (a_address),
    .tl_if_a_mask     (a_mask),
    .tl_if_a_data     (a_data),
    .tl_if_a_corrupt  (a_corrupt),
    .tl_if_a_valid    (a_valid & sel_dma),
    .tl_if_a_ready    (dma0_a_ready),
    .tl_if_d_opcode   (dma0_d_opcode),
    .tl_if_d_param    (dma0_d_param),
    .tl_if_d_size     (dma0_d_size),
    .tl_if_d_source   (dma0_d_source),
    .tl_if_d_sink     (dma0_d_sink),
    .tl_if_d_denied   (dma0_d_denied),
    .tl_if_d_data     (dma0_d_data),
    .tl_if_d_corrupt  (dma0_d_corrupt),
    .tl_if_d_valid    (dma0_d_valid),
    .tl_if_d_ready    (d_ready),
    .tl_a_opcode      (m0_a_opcode),
    .tl_a_param       (m0_a_param),
    .tl_a_size        (m0_a_size),
    .tl_a_source      (m0_a_source),
    .tl_a_address     (m0_a_addr),
    .tl_a_mask        (m0_a_mask),
    .tl_a_data        (m0_a_data),
    .tl_a_corrupt     (m0_a_corrupt),
    .tl_a_valid       (m0_a_valid),
    .tl_a_ready       (~m0_d_valid),
    .tl_d_opcode      (m0_d_opcode),
    .tl_d_param       (3'd0),
    .tl_d_size        (m0_d_size),
    .tl_d_source      (m0_d_source),
    .tl_d_sink        (1'b0),
    .tl_d_denied      (1'b0),
    .tl_d_data        (m0_d_data),
    .tl_d_corrupt     (1'b0),
    .tl_d_valid       (m0_d_valid),
    .tl_d_ready       (m0_d_ready),
    .irq              (irq0)
  );

  // Connect tile 1 to its local memory and the return channel.
  peripheral_dma_top_tl #(
    .TILEID(1)
  ) u_dma_tile1 (
    .clk              (clk),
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
    .tl_if_a_opcode   (3'd0),
    .tl_if_a_param    (3'd0),
    .tl_if_a_size     ({TL_SZW{1'b0}}),
    .tl_if_a_source   ({TL_SRCW{1'b0}}),
    .tl_if_a_address  (32'h0),
    .tl_if_a_mask     ({TL_DBW{1'b0}}),
    .tl_if_a_data     (32'h0),
    .tl_if_a_corrupt  (1'b0),
    .tl_if_a_valid    (1'b0),
    .tl_if_a_ready    (),
    .tl_if_d_opcode   (),
    .tl_if_d_param    (),
    .tl_if_d_size     (),
    .tl_if_d_source   (),
    .tl_if_d_sink     (),
    .tl_if_d_denied   (),
    .tl_if_d_data     (),
    .tl_if_d_corrupt  (),
    .tl_if_d_valid    (),
    .tl_if_d_ready    (1'b1),
    .tl_a_opcode      (m1_a_opcode),
    .tl_a_param       (m1_a_param),
    .tl_a_size        (m1_a_size),
    .tl_a_source      (m1_a_source),
    .tl_a_address     (m1_a_addr),
    .tl_a_mask        (m1_a_mask),
    .tl_a_data        (m1_a_data),
    .tl_a_corrupt     (m1_a_corrupt),
    .tl_a_valid       (m1_a_valid),
    .tl_a_ready       (~m1_d_valid),
    .tl_d_opcode      (m1_d_opcode),
    .tl_d_param       (3'd0),
    .tl_d_size        (m1_d_size),
    .tl_d_source      (m1_d_source),
    .tl_d_sink        (1'b0),
    .tl_d_denied      (1'b0),
    .tl_d_data        (m1_d_data),
    .tl_d_corrupt     (1'b0),
    .tl_d_valid       (m1_d_valid),
    .tl_d_ready       (m1_d_ready),
    .irq              (irq1)
  );
endmodule
