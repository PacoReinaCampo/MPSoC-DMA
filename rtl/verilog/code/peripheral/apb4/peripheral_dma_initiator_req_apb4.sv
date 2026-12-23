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
//              AMBA4 APB4 Bus Interface                                      //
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

// Read local memory for outgoing transfers and queue the returned data.
module peripheral_dma_initiator_req_apb4 #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // APB4 read interface
  output reg                  apb4_req_psel,
  output reg                  apb4_req_penable,
  output     [ADDR_WIDTH-1:0] apb4_req_paddr,
  output                      apb4_req_pwrite,
  output     [DATA_WIDTH-1:0] apb4_req_pwdata,
  output     [           3:0] apb4_req_pstrb,
  output     [           2:0] apb4_req_pprot,

  // APB read data, completion and error signals for the request engine.
  input [DATA_WIDTH-1:0] apb4_req_prdata,
  input                  apb4_req_pready,
  input                  apb4_req_pslverr,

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
  localparam STATE_APB_REQ_IDLE = 2'b00;
  localparam STATE_APB_REQ_SETUP = 2'b01;
  localparam STATE_APB_REQ_ACCESS = 2'b10;
  localparam STATE_APB_REQ_WAIT = 2'b11;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // State logic
  reg [1:0] apb4_req_state;
  reg [1:0] nxt_apb4_req_state;

  // Counter for the state machine for loaded words
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] apb4_req_count;
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] nxt_apb4_req_count;

  // The fifo between APB4 and NoC
  reg  [DATA_WIDTH-1:0] data_fifo                      [0:2];  // data storage
  wire                  data_fifo_pop;  // NoC pops
  reg                   data_fifo_push;  // APB4 pushes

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
  assign data_fifo_in    = apb4_req_prdata;
  assign data_fifo_ready = ~|data_fifo_pos[3:2];

  // FIFO position pointer logic
  always @(posedge clk) begin : p_update_fifo_position
    if (rst) begin
      data_fifo_pos <= 4'b0001;
    end else begin
      if (data_fifo_push & ~data_fifo_pop) begin
        // push and no pop
        data_fifo_pos <= data_fifo_pos << 1;
      end else if (~data_fifo_push & data_fifo_pop) begin
        // pop and no push
        data_fifo_pos <= data_fifo_pos >> 1;
      end else begin
        // * no push or pop or
        // * both push and pop
        data_fifo_pos <= data_fifo_pos;
      end
    end
  end

  // FIFO data shifting logic
  always @(posedge clk) begin : p_data_fifo_shift
    // Iterate all fifo elements, starting from lowest
    for (i = 0; i < 3; i = i + 1) begin
      if (data_fifo_pop) begin
        // when popping data..
        if (data_fifo_push & data_fifo_pos[i+1]) begin
          // .. and we also push this cycle, we need to check
          // whether the pointer was on the next one
          data_fifo[i] <= data_fifo_in;
        end else if (i < 2) begin
          // .. otherwise shift if not last
          data_fifo[i] <= data_fifo[i+1];
        end else begin
          // the last stays static
          data_fifo[i] <= data_fifo[i];
        end
      end else if (data_fifo_push & data_fifo_pos[i]) begin
        // when pushing only and this is the current write
        // position
        data_fifo[i] <= data_fifo_in;
      end else begin
        // else just keep
        data_fifo[i] <= data_fifo[i];
      end
    end
  end

  // APB4 interface logic (read-only master)
  assign apb4_req_pwrite = 1'b0;
  assign apb4_req_pwdata = {DATA_WIDTH{1'b0}};
  assign apb4_req_pstrb  = 4'b0000;
  assign apb4_req_pprot  = 3'b000;

  // We calculate the address offset
  assign apb4_req_paddr = req_laddr + (apb4_req_count << 2);

  // Next state, wishbone combinatorial signals and counting
  always @(*) begin : p_decode_transfer
    // Signal defaults
    apb4_req_psel      = 1'b0;
    apb4_req_penable   = 1'b0;
    nxt_apb4_req_count = apb4_req_count;
    data_fifo_push     = 1'b0;

    case (apb4_req_state)
      STATE_APB_REQ_IDLE: begin
        // We are idle'ing
        if (req_start & req_is_l2r) begin
          // start when new request is handled and values are saved
          nxt_apb4_req_state = STATE_APB_REQ_SETUP;
        end else begin
          // otherwise keep idle'ing
          nxt_apb4_req_state = STATE_APB_REQ_IDLE;
        end
        // reset word counter
        nxt_apb4_req_count = 0;
      end
      STATE_APB_REQ_SETUP: begin
        // APB4 Setup phase
        apb4_req_psel      = 1'b1;
        apb4_req_penable   = 1'b0;
        nxt_apb4_req_state = STATE_APB_REQ_ACCESS;
      end
      STATE_APB_REQ_ACCESS: begin
        // APB4 Access phase
        apb4_req_psel    = 1'b1;
        apb4_req_penable = 1'b1;
        if (apb4_req_pready) begin
          data_fifo_push     = 1'b1;
          nxt_apb4_req_count = apb4_req_count + 1;
          if (apb4_req_count == req_size - 1) begin
            // This was the last word
            nxt_apb4_req_state = STATE_APB_REQ_IDLE;
          end else if (data_fifo_ready) begin
            // Start next APB4 transfer
            nxt_apb4_req_state = STATE_APB_REQ_SETUP;
          end else begin
            // Wait for FIFO space
            nxt_apb4_req_state = STATE_APB_REQ_WAIT;
          end
        end else begin
          nxt_apb4_req_state = STATE_APB_REQ_ACCESS;
        end
      end
      STATE_APB_REQ_WAIT: begin
        // Waiting for FIFO to accept new data
        if (data_fifo_ready) begin
          nxt_apb4_req_state = STATE_APB_REQ_SETUP;
        end else begin
          nxt_apb4_req_state = STATE_APB_REQ_WAIT;
        end
      end
      default: begin
        nxt_apb4_req_state = STATE_APB_REQ_IDLE;
      end
    endcase
  end

  // Sequential part of the state machine
  always @(posedge clk) begin : p_register_transfer
    if (rst) begin
      apb4_req_state <= STATE_APB_REQ_IDLE;
      apb4_req_count <= 0;
    end else begin
      apb4_req_state <= nxt_apb4_req_state;
      apb4_req_count <= nxt_apb4_req_count;
    end
  end
endmodule
