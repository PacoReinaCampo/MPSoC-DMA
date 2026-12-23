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

// Consume response packets and track completion of local DMA requests.
module peripheral_dma_initiator_nocres_tl #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32,

  // Total bits per flit, including its type.
  parameter FLIT_WIDTH = 34,

  // Number of request slots and associated table configuration.
  parameter TABLE_ENTRIES          = 4,
  parameter TABLE_ENTRIES_PTRWIDTH = $clog2(4),

  // Interface widths and sizing parameters.
  parameter NOC_PACKET_SIZE = 16,

  // State encodings for the transfer sequence.
  parameter STATE_WIDTH    = 3,
  parameter STATE_IDLE     = 3'b000,
  parameter STATE_GET_ADDR = 3'b001,
  parameter STATE_DATA_A   = 3'b010,
  parameter STATE_GET_SIZE = 3'b011,
  parameter STATE_DATA_D   = 3'b100
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // Incoming NoC flit and ready/valid handshake.
  input  [FLIT_WIDTH-1:0] noc_in_flit,
  input                   noc_in_valid,
  output                  noc_in_ready,

  // TileLink UL Channel A (Write Master Request)
  output     [           2:0] tl_a_opcode,
  output     [           2:0] tl_a_param,
  output     [    TL_SZW-1:0] tl_a_size,
  output     [   TL_SRCW-1:0] tl_a_source,
  output     [ADDR_WIDTH-1:0] tl_a_address,
  output     [    TL_DBW-1:0] tl_a_mask,
  output     [DATA_WIDTH-1:0] tl_a_data,
  output                      tl_a_corrupt,
  output reg                  tl_a_valid,
  input                       tl_a_ready,

  // TileLink UL Channel D (Write Master Response)
  input      [           2:0] tl_d_opcode,
  input      [           2:0] tl_d_param,
  input      [    TL_SZW-1:0] tl_d_size,
  input      [   TL_SRCW-1:0] tl_d_source,
  input                       tl_d_sink,
  input                       tl_d_denied,
  input      [DATA_WIDTH-1:0] tl_d_data,
  input                       tl_d_corrupt,
  input                       tl_d_valid,
  output reg                  tl_d_ready,

  // Completion feedback for the selected request table slot.
  output reg [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_done_pos,
  output reg                              ctrl_done_en
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Current state and transfer context.
  reg [           STATE_WIDTH-1:0] state;
  reg [           STATE_WIDTH-1:0] nxt_state;
  reg [            ADDR_WIDTH-1:0] resp_address;
  reg [            ADDR_WIDTH-1:0] nxt_resp_address;
  reg                              last_packet_of_response;
  reg                              nxt_last_packet_of_response;
  reg [TABLE_ENTRIES_PTRWIDTH-1:0] resp_id;
  reg [TABLE_ENTRIES_PTRWIDTH-1:0] nxt_resp_id;

  // Payload and valid flag from the packet buffer.
  wire [FLIT_WIDTH-1:0] buf_flit;
  wire                  buf_valid;
  // Backpressure from the consumer of the buffered packet.
  reg                   buf_ready;

  // End-of-packet indication for the current buffered flit.
  wire buf_last_flit;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Input buffer that stores flits until we have one complete packet
  peripheral_dma_packet_buffer #(
    .FIFO_DEPTH(NOC_PACKET_SIZE)
  ) u_dma_packet_buffer (
    .clk(clk),
    .rst(rst),

    // Out
    .out_flit (buf_flit[FLIT_WIDTH-1:0]),
    .out_valid(buf_valid),
    .out_ready(buf_ready),

    // In
    .in_flit (noc_in_flit[FLIT_WIDTH-1:0]),
    .in_valid(noc_in_valid),
    .in_ready(noc_in_ready),

    .out_size()
  );

  // Is this the last flit of a packet?
  assign buf_last_flit = (buf_flit[FLIT_TYPE_MSB:FLIT_TYPE_LSB] == FLIT_TYPE_LAST) |
    (buf_flit[FLIT_TYPE_MSB:FLIT_TYPE_LSB] == FLIT_TYPE_SINGLE);

  // TileLink UL Channel A static fields (PutFullData request)
  assign tl_a_opcode  = OPCODE_TL_A_PUT_FULL_DATA;
  assign tl_a_param   = 3'b000;
  assign tl_a_size    = TL_SIZE_WORD;
  assign tl_a_source  = 8'h01;
  assign tl_a_address = resp_address;
  assign tl_a_mask    = 4'b1111;
  assign tl_a_data    = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
  assign tl_a_corrupt = 1'b0;

  // Next state, counting, control signals
  always @(*) begin : p_decode_response
    nxt_resp_id                 = resp_id;
    nxt_resp_address            = resp_address;
    nxt_last_packet_of_response = last_packet_of_response;
    tl_a_valid                  = 1'b0;
    tl_d_ready                  = 1'b0;
    ctrl_done_en                = 1'b0;
    ctrl_done_pos               = 0;
    buf_ready                   = 1'b0;

    case (state)
      STATE_IDLE: begin
        buf_ready                   = 1'b1;
        nxt_resp_id                 = buf_flit[PACKET_ID_MSB:PACKET_ID_LSB];
        nxt_last_packet_of_response = buf_flit[PACKET_RESP_LAST];
        if (buf_valid) begin
          if (buf_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB] == PACKET_TYPE_L2R_RESP) begin
            ctrl_done_en  = 1'b1;
            ctrl_done_pos = nxt_resp_id;
            nxt_state     = STATE_IDLE;
          end else if (buf_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB] == PACKET_TYPE_R2L_RESP) begin
            nxt_state = STATE_GET_SIZE;
          end else begin
            nxt_state = STATE_IDLE;
          end
        end else begin
          nxt_state = STATE_IDLE;
        end
      end
      STATE_GET_SIZE: begin
        buf_ready = 1'b1;
        nxt_state = STATE_GET_ADDR;
      end
      STATE_GET_ADDR: begin
        buf_ready        = 1'b1;
        nxt_resp_address = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
        if (buf_valid) begin
          nxt_state = STATE_DATA_A;
        end else begin
          nxt_state = STATE_GET_ADDR;
        end
      end
      STATE_DATA_A: begin
        // TileLink Channel A PutFullData request
        tl_a_valid = 1'b1;
        if (tl_a_ready) begin
          nxt_state = STATE_DATA_D;
        end else begin
          nxt_state = STATE_DATA_A;
        end
      end
      STATE_DATA_D: begin
        // TileLink Channel D AccessAck response
        tl_d_ready = 1'b1;
        if (tl_d_valid) begin
          nxt_resp_address = resp_address + 4;
          buf_ready        = 1'b1;
          if (buf_last_flit) begin
            nxt_state = STATE_IDLE;
            if (last_packet_of_response) begin
              ctrl_done_en  = 1'b1;
              ctrl_done_pos = resp_id;
            end
          end else begin
            nxt_state = STATE_DATA_A;
          end
        end else begin
          buf_ready = 1'b0;
          nxt_state = STATE_DATA_D;
        end
      end
      default: begin
        nxt_state = STATE_IDLE;
      end
    endcase
  end

  // Register the response state and transfer address.
  always @(posedge clk) begin : p_register_response
    if (rst) begin
      state                   <= STATE_IDLE;
      resp_address            <= 32'h0;
      last_packet_of_response <= 1'b0;
      resp_id                 <= 0;
    end else begin
      state                   <= nxt_state;
      resp_address            <= nxt_resp_address;
      last_packet_of_response <= nxt_last_packet_of_response;
      resp_id                 <= nxt_resp_id;
    end
  end
endmodule
