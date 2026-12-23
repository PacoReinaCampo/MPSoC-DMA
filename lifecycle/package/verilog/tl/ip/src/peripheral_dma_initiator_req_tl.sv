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
//              TileLink UL Bus Interface                                     //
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
import peripheral_tl_pkg::*;

// Read local memory for outgoing transfers and queue the returned data.
module peripheral_dma_initiator_req_tl #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // TileLink UL Channel A (Read Master Request)
  output     [           2:0] tl_req_a_opcode,
  output     [           2:0] tl_req_a_param,
  output     [    TL_SZW-1:0] tl_req_a_size,
  output     [   TL_SRCW-1:0] tl_req_a_source,
  output     [ADDR_WIDTH-1:0] tl_req_a_address,
  output     [    TL_DBW-1:0] tl_req_a_mask,
  output     [DATA_WIDTH-1:0] tl_req_a_data,
  output                      tl_req_a_corrupt,
  output reg                  tl_req_a_valid,
  input                       tl_req_a_ready,

  // TileLink UL Channel D (Read Master Response)
  input      [           2:0] tl_req_d_opcode,
  input      [           2:0] tl_req_d_param,
  input      [    TL_SZW-1:0] tl_req_d_size,
  input      [   TL_SRCW-1:0] tl_req_d_source,
  input                       tl_req_d_sink,
  input                       tl_req_d_denied,
  input      [DATA_WIDTH-1:0] tl_req_d_data,
  input                       tl_req_d_corrupt,
  input                       tl_req_d_valid,
  output reg                  tl_req_d_ready,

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
  localparam STATE_TL_REQ_IDLE = 2'b00;
  localparam STATE_TL_REQ_A = 2'b01;
  localparam STATE_TL_REQ_D = 2'b10;
  localparam STATE_TL_REQ_WAIT = 2'b11;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // State logic
  reg [1:0] tl_req_state;
  reg [1:0] nxt_tl_req_state;

  // Counter for the state machine for loaded words
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] tl_req_count;
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] nxt_tl_req_count;

  // The fifo between TileLink and NoC
  reg  [DATA_WIDTH-1:0] data_fifo                          [0:2];  // data storage
  wire                  data_fifo_pop;  // NoC pops
  reg                   data_fifo_push;  // TileLink pushes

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
  assign data_fifo_in    = tl_req_d_data;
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

  // TileLink UL Channel A static fields (Get request)
  assign tl_req_a_opcode  = OPCODE_TL_A_GET;
  assign tl_req_a_param   = 3'b000;
  assign tl_req_a_size    = TL_SIZE_WORD;
  assign tl_req_a_source  = 8'h00;
  assign tl_req_a_address = req_laddr + (tl_req_count << 2);
  assign tl_req_a_mask    = 4'b1111;
  assign tl_req_a_data    = {DATA_WIDTH{1'b0}};
  assign tl_req_a_corrupt = 1'b0;

  // Next state, combinatorial signals and counting
  always @(*) begin : p_decode_transfer
    tl_req_a_valid   = 1'b0;
    tl_req_d_ready   = 1'b0;
    nxt_tl_req_count = tl_req_count;
    data_fifo_push   = 1'b0;

    case (tl_req_state)
      STATE_TL_REQ_IDLE: begin
        if (req_start & req_is_l2r) begin
          nxt_tl_req_state = STATE_TL_REQ_A;
        end else begin
          nxt_tl_req_state = STATE_TL_REQ_IDLE;
        end
        nxt_tl_req_count = 0;
      end
      STATE_TL_REQ_A: begin
        // TileLink Channel A Get request
        tl_req_a_valid = 1'b1;
        if (tl_req_a_ready) begin
          nxt_tl_req_state = STATE_TL_REQ_D;
        end else begin
          nxt_tl_req_state = STATE_TL_REQ_A;
        end
      end
      STATE_TL_REQ_D: begin
        // TileLink Channel D AccessAckData response
        tl_req_d_ready = 1'b1;
        if (tl_req_d_valid) begin
          data_fifo_push   = 1'b1;
          nxt_tl_req_count = tl_req_count + 1;
          if (tl_req_count == req_size - 1) begin
            nxt_tl_req_state = STATE_TL_REQ_IDLE;
          end else if (data_fifo_ready) begin
            nxt_tl_req_state = STATE_TL_REQ_A;
          end else begin
            nxt_tl_req_state = STATE_TL_REQ_WAIT;
          end
        end else begin
          nxt_tl_req_state = STATE_TL_REQ_D;
        end
      end
      STATE_TL_REQ_WAIT: begin
        if (data_fifo_ready) begin
          nxt_tl_req_state = STATE_TL_REQ_A;
        end else begin
          nxt_tl_req_state = STATE_TL_REQ_WAIT;
        end
      end
      default: begin
        nxt_tl_req_state = STATE_TL_REQ_IDLE;
      end
    endcase
  end

  // Sequential part of the state machine
  always @(posedge clk) begin : p_register_transfer
    if (rst) begin
      tl_req_state <= STATE_TL_REQ_IDLE;
      tl_req_count <= 0;
    end else begin
      tl_req_state <= nxt_tl_req_state;
      tl_req_count <= nxt_tl_req_count;
    end
  end
endmodule
