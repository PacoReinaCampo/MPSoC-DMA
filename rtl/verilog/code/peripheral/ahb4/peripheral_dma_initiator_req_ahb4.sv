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
//              AMBA4 AHB-Lite Bus Interface                                  //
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
//   Stefan Wallentowitz <stefan@wallentowitz.de>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_dma_pkg::*;
import peripheral_ahb4_pkg::*;

// Read local memory for outgoing transfers and queue the returned data.
module peripheral_dma_initiator_req_ahb4 #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // AHB address, write data and transfer controls for the request engine.
  output reg                  ahb4_req_hsel,
  output reg [ADDR_WIDTH-1:0] ahb4_req_haddr,
  output     [DATA_WIDTH-1:0] ahb4_req_hwdata,
  output                      ahb4_req_hwrite,
  output     [           2:0] ahb4_req_hsize,
  output     [           2:0] ahb4_req_hburst,
  output     [           3:0] ahb4_req_hprot,
  output reg [           1:0] ahb4_req_htrans,
  output                      ahb4_req_hmastlock,

  // AHB read data, completion and response status for the request engine.
  input [DATA_WIDTH-1:0] ahb4_req_hrdata,
  input                  ahb4_req_hready,
  input                  ahb4_req_hresp,

  // Request payload and transfer controls.
  input                                req_start,
  input                                req_is_l2r,
  input  [DMA_REQFIELD_SIZE_WIDTH-3:0] req_size,
  input  [ADDR_WIDTH             -1:0] req_laddr,
  output                               req_data_valid,
  output [DATA_WIDTH             -1:0] req_data,
  input                                req_data_ready
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // AHB-Lite state machine
  localparam AHB_REQ_WIDTH = 2;
  localparam STATE_AHB_REQ_IDLE = 2'b00;
  localparam STATE_AHB_REQ_ADDR = 2'b01;
  localparam STATE_AHB_REQ_DATA = 2'b10;
  localparam STATE_AHB_REQ_WAIT = 2'b11;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // State logic
  reg [AHB_REQ_WIDTH-1:0] ahb4_req_state;
  reg [AHB_REQ_WIDTH-1:0] nxt_ahb4_req_state;

  // Counter for the state machine for loaded words
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] ahb4_req_count;
  reg [DMA_REQFIELD_SIZE_WIDTH-3:0] nxt_ahb4_req_count;

  // Intermediate store: a FIFO of three elements
  reg  [DATA_WIDTH-1:0] data_fifo                     [0:2];  // data storage
  wire                  data_fifo_pop;  // NoC pops
  reg                   data_fifo_push;  // AHB pushes

  wire [DATA_WIDTH-1:0] data_fifo_out;  // Current first element
  wire [DATA_WIDTH-1:0] data_fifo_in;  // Push element
  // Shift register for current position (4th bit is full mark)
  reg  [           3:0] data_fifo_pos;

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

  assign data_fifo_empty = data_fifo_pos[0];  // Empty when pushing to first one
  assign data_fifo_out   = data_fifo[0];  // First element is out

  // FIFO is not ready when back-pressure would result in discarded data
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

  // AHB-Lite static read control signals
  assign ahb4_req_hwdata    = {DATA_WIDTH{1'b0}};
  assign ahb4_req_hwrite    = 1'b0;
  assign ahb4_req_hsize     = HSIZE_WORD;
  assign ahb4_req_hburst    = HBURST_SINGLE;
  assign ahb4_req_hprot     = HPROT_DATA | HPROT_PRIVILEGED;
  assign ahb4_req_hmastlock = 1'b0;

  // The input to the fifo is the read data from the bus
  assign data_fifo_in = ahb4_req_hrdata;

  // Next state, AHB-Lite combinatorial signals and counting
  always @(*) begin : p_decode_transfer
    nxt_ahb4_req_count = ahb4_req_count;
    ahb4_req_hsel      = 1'b0;
    ahb4_req_htrans    = HTRANS_IDLE;
    ahb4_req_haddr     = {ADDR_WIDTH{1'b0}};
    data_fifo_push     = 1'b0;

    case (ahb4_req_state)
      STATE_AHB_REQ_IDLE: begin
        nxt_ahb4_req_count = 0;
        if (req_start & req_is_l2r) begin
          nxt_ahb4_req_state = STATE_AHB_REQ_ADDR;
        end else begin
          nxt_ahb4_req_state = STATE_AHB_REQ_IDLE;
        end
      end
      STATE_AHB_REQ_ADDR: begin
        // AHB-Lite Address Phase
        ahb4_req_hsel   = 1'b1;
        ahb4_req_htrans = HTRANS_NONSEQ;
        ahb4_req_haddr  = req_laddr + (ahb4_req_count << 2);

        if (ahb4_req_hready) begin
          nxt_ahb4_req_state = STATE_AHB_REQ_DATA;
        end else begin
          nxt_ahb4_req_state = STATE_AHB_REQ_ADDR;
        end
      end
      STATE_AHB_REQ_DATA: begin
        // AHB-Lite Data Phase
        ahb4_req_hsel   = 1'b1;
        ahb4_req_htrans = HTRANS_IDLE;
        ahb4_req_haddr  = req_laddr + (ahb4_req_count << 2);

        if (ahb4_req_hready) begin
          nxt_ahb4_req_count = ahb4_req_count + 1;
          data_fifo_push     = 1'b1;

          if (ahb4_req_count == req_size - 1) begin
            nxt_ahb4_req_state = STATE_AHB_REQ_IDLE;
          end else if (data_fifo_ready) begin
            nxt_ahb4_req_state = STATE_AHB_REQ_ADDR;
          end else begin
            nxt_ahb4_req_state = STATE_AHB_REQ_WAIT;
          end
        end else begin
          nxt_ahb4_req_state = STATE_AHB_REQ_DATA;
        end
      end
      STATE_AHB_REQ_WAIT: begin
        if (data_fifo_ready) begin
          nxt_ahb4_req_state = STATE_AHB_REQ_ADDR;
        end else begin
          nxt_ahb4_req_state = STATE_AHB_REQ_WAIT;
        end
      end
      default: begin
        nxt_ahb4_req_state = STATE_AHB_REQ_IDLE;
      end
    endcase
  end

  // Sequential part of the state machine
  always @(posedge clk) begin : p_register_transfer
    if (rst) begin
      ahb4_req_state <= STATE_AHB_REQ_IDLE;
      ahb4_req_count <= 0;
    end else begin
      ahb4_req_state <= nxt_ahb4_req_state;
      ahb4_req_count <= nxt_ahb4_req_count;
    end
  end
endmodule
