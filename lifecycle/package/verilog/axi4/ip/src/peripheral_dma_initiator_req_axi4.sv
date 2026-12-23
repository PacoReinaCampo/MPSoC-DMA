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
//              MPSoC-RISCV CPU                                               //
//              Direct Access Memory Interface                                //
//              AMBA4 AXI-Lite Bus Interface                                  //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2019 by the author(s)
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
//   Michael Tempelmeier <michael.tempelmeier@tum.de>
//   Stefan Wallentowitz <stefan@wallentowitz.de>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_dma_pkg::*;
import peripheral_axi4_pkg::*;

// Read local memory for outgoing transfers and queue the returned data.
module peripheral_dma_initiator_req_axi4 #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // AXI4-Lite Write Address Channel (unused, read-only master)
  output [ADDR_WIDTH-1:0] axi4_req_awaddr,
  output [           2:0] axi4_req_awprot,
  output                  axi4_req_awvalid,
  input                   axi4_req_awready,

  // AXI4-Lite Write Data Channel
  output [DATA_WIDTH-1:0] axi4_req_wdata,
  output [           3:0] axi4_req_wstrb,
  output                  axi4_req_wvalid,
  input                   axi4_req_wready,

  // AXI4-Lite Write Response Channel
  input  [1:0] axi4_req_bresp,
  input        axi4_req_bvalid,
  output       axi4_req_bready,

  // AXI4-Lite Read Address Channel
  output     [ADDR_WIDTH-1:0] axi4_req_araddr,
  output     [           2:0] axi4_req_arprot,
  output reg                  axi4_req_arvalid,
  input                       axi4_req_arready,

  // AXI4-Lite Read Data Channel
  input      [DATA_WIDTH-1:0] axi4_req_rdata,
  input      [           1:0] axi4_req_rresp,
  input                       axi4_req_rvalid,
  output reg                  axi4_req_rready,

  // Request payload and transfer controls.
  input                                req_start,
  input                                req_is_l2r,
  input  [DMA_REQFIELD_SIZE_WIDTH-3:0] req_size,
  input  [             ADDR_WIDTH-1:0] req_laddr,
  output                               req_data_valid,
  output [             DATA_WIDTH-1:0] req_data,
  input                                req_data_ready
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // State encodings for the transfer sequence.
  localparam STATE_AXI_REQ_IDLE = 2'b00;
  localparam STATE_AXI_REQ_AR = 2'b01;
  localparam STATE_AXI_REQ_R = 2'b10;
  localparam STATE_AXI_REQ_WAIT = 2'b11;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // State logic
  reg [1:0] axi4_req_state;
  reg [1:0] nxt_axi4_req_state;

  // Counter for the state machine for loaded words
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] axi4_req_count;
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] nxt_axi4_req_count;

  // The fifo between AXI4-Lite and NoC
  reg  [DATA_WIDTH-1:0] data_fifo                           [0:2];  // data storage
  wire                  data_fifo_pop;  // NoC pops
  reg                   data_fifo_push;  // AXI4-Lite pushes

  wire [DATA_WIDTH-1:0] data_fifo_out;  // Current first element
  wire [DATA_WIDTH-1:0] data_fifo_in;  // Push element

  // Shift register for current position (4th bit is full mark)
  reg [3:0] data_fifo_pos;

  wire data_fifo_empty;  // FIFO empty
  wire data_fifo_ready;  // FIFO accepts new elements

  // Loop indices for the local data path.
  integer i;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Connect the fifo signals to the ports
  assign data_fifo_pop  = req_data_ready;
  assign req_data_valid = ~data_fifo_empty;
  assign req_data       = data_fifo_out;

  assign data_fifo_empty = data_fifo_pos[0];
  assign data_fifo_out   = data_fifo[0];
  assign data_fifo_in    = axi4_req_rdata;
  assign data_fifo_ready = ~|data_fifo_pos[3:2];

  // FIFO position pointer logic
  always @(posedge clk) begin : p_update_fifo_position
    if (rst) begin
      data_fifo_pos <= 4'b0001;
    end else begin
      if (data_fifo_push & ~data_fifo_pop) begin
        data_fifo_pos <= data_fifo_pos << 1;
      end else if (~data_fifo_push & data_fifo_pop) begin
        data_fifo_pos <= data_fifo_pos >> 1;
      end else begin
        data_fifo_pos <= data_fifo_pos;
      end
    end
  end

  // FIFO data shifting logic
  always @(posedge clk) begin : p_data_fifo_shift
    for (i = 0; i < 3; i = i + 1) begin
      if (data_fifo_pop) begin
        if (data_fifo_push & data_fifo_pos[i+1]) begin
          data_fifo[i] <= data_fifo_in;
        end else if (i < 2) begin
          data_fifo[i] <= data_fifo[i+1];
        end else begin
          data_fifo[i] <= data_fifo[i];
        end
      end else if (data_fifo_push & data_fifo_pos[i]) begin
        data_fifo[i] <= data_fifo_in;
      end else begin
        data_fifo[i] <= data_fifo[i];
      end
    end
  end

  // Unused AXI4-Lite write channels
  assign axi4_req_awaddr  = {ADDR_WIDTH{1'b0}};
  assign axi4_req_awprot  = AXI_PROTECTION_NORMAL;
  assign axi4_req_awvalid = 1'b0;
  assign axi4_req_wdata   = {DATA_WIDTH{1'b0}};
  assign axi4_req_wstrb   = 4'b0000;
  assign axi4_req_wvalid  = 1'b0;
  assign axi4_req_bready  = 1'b0;

  // AXI4-Lite read address channel
  assign axi4_req_arprot = AXI_PROTECTION_NORMAL;
  assign axi4_req_araddr = req_laddr + (axi4_req_count << 2);

  // Next state, combinatorial signals and counting
  always @(*) begin : p_decode_transfer
    axi4_req_arvalid   = 1'b0;
    axi4_req_rready    = 1'b0;
    nxt_axi4_req_count = axi4_req_count;
    data_fifo_push     = 1'b0;

    case (axi4_req_state)
      STATE_AXI_REQ_IDLE: begin
        if (req_start & req_is_l2r) begin
          nxt_axi4_req_state = STATE_AXI_REQ_AR;
        end else begin
          nxt_axi4_req_state = STATE_AXI_REQ_IDLE;
        end
        nxt_axi4_req_count = 0;
      end
      STATE_AXI_REQ_AR: begin
        // AXI4-Lite Read Address phase
        axi4_req_arvalid = 1'b1;
        if (axi4_req_arready) begin
          nxt_axi4_req_state = STATE_AXI_REQ_R;
        end else begin
          nxt_axi4_req_state = STATE_AXI_REQ_AR;
        end
      end
      STATE_AXI_REQ_R: begin
        // AXI4-Lite Read Data phase
        axi4_req_rready = 1'b1;
        if (axi4_req_rvalid) begin
          data_fifo_push     = 1'b1;
          nxt_axi4_req_count = axi4_req_count + 1;
          if (axi4_req_count == req_size - 1) begin
            nxt_axi4_req_state = STATE_AXI_REQ_IDLE;
          end else if (data_fifo_ready) begin
            nxt_axi4_req_state = STATE_AXI_REQ_AR;
          end else begin
            nxt_axi4_req_state = STATE_AXI_REQ_WAIT;
          end
        end else begin
          nxt_axi4_req_state = STATE_AXI_REQ_R;
        end
      end
      STATE_AXI_REQ_WAIT: begin
        if (data_fifo_ready) begin
          nxt_axi4_req_state = STATE_AXI_REQ_AR;
        end else begin
          nxt_axi4_req_state = STATE_AXI_REQ_WAIT;
        end
      end
      default: begin
        nxt_axi4_req_state = STATE_AXI_REQ_IDLE;
      end
    endcase
  end

  // Sequential part of the state machine
  always @(posedge clk) begin : p_register_transfer
    if (rst) begin
      axi4_req_state <= STATE_AXI_REQ_IDLE;
      axi4_req_count <= 0;
    end else begin
      axi4_req_state <= nxt_axi4_req_state;
      axi4_req_count <= nxt_axi4_req_count;
    end
  end
endmodule
