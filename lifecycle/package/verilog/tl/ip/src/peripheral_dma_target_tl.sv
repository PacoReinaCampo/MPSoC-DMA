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
//   Stefan Wallentowitz <stefan@wallentowitz.de>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_dma_pkg::*;
import peripheral_tl_pkg::*;

// Execute incoming DMA requests on the local bus and assemble response flits.
module peripheral_dma_target_tl #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32,

  // Total bits per flit, including its type.
  parameter FLIT_WIDTH         = 34,
  parameter STATE_WIDTH        = 4,
  parameter STATE_IDLE         = 4'b0000,
  parameter STATE_L2R_GETADDR  = 4'b0001,
  parameter STATE_L2R_A        = 4'b0010,
  parameter STATE_L2R_D        = 4'b0011,
  parameter STATE_L2R_SENDRESP = 4'b0100,
  parameter STATE_R2L_GETLADDR = 4'b0101,
  parameter STATE_R2L_GETRADDR = 4'b0110,
  parameter STATE_R2L_GENHDR   = 4'b0111,
  parameter STATE_R2L_GENADDR  = 4'b1000,
  parameter STATE_R2L_DATA     = 4'b1001,

  // Number of request slots and associated table configuration.
  parameter TABLE_ENTRIES          = 4,
  parameter TABLE_ENTRIES_PTRWIDTH = $clog2(4),
  parameter TILEID                 = 0,
  parameter NOC_PACKET_SIZE        = 16
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // NOC-Interface
  // Outgoing NoC flit and ready/valid handshake.
  output reg [FLIT_WIDTH-1:0] noc_out_flit,
  output reg                  noc_out_valid,
  input                       noc_out_ready,

  // Incoming NoC flit and ready/valid handshake.
  input  [FLIT_WIDTH-1:0] noc_in_flit,
  input                   noc_in_valid,
  output                  noc_in_ready,

  // TileLink UL Channel A (Master Request)
  output reg [           2:0] tl_a_opcode,
  output     [           2:0] tl_a_param,
  output     [    TL_SZW-1:0] tl_a_size,
  output     [   TL_SRCW-1:0] tl_a_source,
  output     [ADDR_WIDTH-1:0] tl_a_address,
  output     [    TL_DBW-1:0] tl_a_mask,
  output     [DATA_WIDTH-1:0] tl_a_data,
  output                      tl_a_corrupt,
  output reg                  tl_a_valid,
  input                       tl_a_ready,

  // TileLink UL Channel D (Master Response)
  input      [           2:0] tl_d_opcode,
  input      [           2:0] tl_d_param,
  input      [    TL_SZW-1:0] tl_d_size,
  input      [   TL_SRCW-1:0] tl_d_source,
  input                       tl_d_sink,
  input                       tl_d_denied,
  input      [DATA_WIDTH-1:0] tl_d_data,
  input                       tl_d_corrupt,
  input                       tl_d_valid,
  output reg                  tl_d_ready
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Buffer between NoC input and TileLink FSM
  wire [FLIT_WIDTH-1:0] buf_flit;
  wire                  buf_valid;
  // Backpressure from the consumer of the buffered packet.
  reg                   buf_ready;

  // FSM state
  reg [STATE_WIDTH-1:0] state;
  reg [STATE_WIDTH-1:0] nxt_state;

  // FSM hidden states
  reg tl_waiting;
  reg nxt_tl_waiting;
  reg tl_d_phase;
  reg nxt_tl_d_phase;

  // Store request parameters
  reg [     ADDR_WIDTH-1:0] src_address;
  reg [     ADDR_WIDTH-1:0] nxt_src_address;
  reg [     ADDR_WIDTH-1:0] address;
  reg [     ADDR_WIDTH-1:0] nxt_address;
  reg                       end_of_request;
  reg                       nxt_end_of_request;
  reg [SOURCE_WIDTH   -1:0] src_tile;
  reg [SOURCE_WIDTH   -1:0] nxt_src_tile;
  reg [PACKET_ID_WIDTH-1:0] packet_id;
  reg [PACKET_ID_WIDTH-1:0] nxt_packet_id;

  // Counter for flits/words in request
  reg [SIZE_WIDTH-1:0] noc_resp_wcounter;
  reg [SIZE_WIDTH-1:0] nxt_noc_resp_wcounter;

  // Current packet flit/word counter
  reg [4:0] noc_resp_packet_wcount;
  reg [4:0] nxt_noc_resp_packet_wcount;

  // Current packet total number of flits/words
  reg [4:0] noc_resp_packet_wsize;
  reg [4:0] nxt_noc_resp_packet_wsize;

  // Response size and transfer counter state.
  reg [DMA_REQFIELD_SIZE_WIDTH -3:0] resp_wsize;
  reg [DMA_REQFIELD_SIZE_WIDTH -3:0] nxt_resp_wsize;
  reg [DMA_RESPFIELD_SIZE_WIDTH-3:0] tl_resp_count;
  reg [DMA_RESPFIELD_SIZE_WIDTH-3:0] nxt_tl_resp_count;

  // FIFO-Stuff
  // Word buffer state for the bus and packet paths.
  wire                  data_fifo_valid;
  reg  [DATA_WIDTH-1:0] data_fifo                          [0:2];  // data storage
  reg                   data_fifo_pop;  // NoC pops
  reg                   data_fifo_push;  // TileLink pushes

  wire [DATA_WIDTH-1:0] data_fifo_out;  // Current first element
  wire [DATA_WIDTH-1:0] data_fifo_in;  // Push element
  // Word buffer state for the bus and packet paths.
  reg  [           3:0] data_fifo_pos;

  // Word buffer state for the bus and packet paths.
  wire data_fifo_empty;
  wire data_fifo_ready;

  // End-of-packet indication for the current buffered flit.
  wire buf_last_flit;

  // Loop indices for the local data path.
  integer i;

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

  // Connect the fifo signals
  assign data_fifo_valid = ~data_fifo_empty;
  assign data_fifo_empty = data_fifo_pos[0];
  assign data_fifo_ready = ~|data_fifo_pos[3:2];
  assign data_fifo_in    = tl_d_data;
  assign data_fifo_out   = data_fifo[0];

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

  // TileLink UL Channel A static fields
  assign tl_a_param   = 3'b000;
  assign tl_a_size    = TL_SIZE_WORD;
  assign tl_a_source  = 8'h02;
  assign tl_a_address = address;
  assign tl_a_mask    = 4'b1111;
  assign tl_a_data    = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
  assign tl_a_corrupt = 1'b0;

  // Next state, counting, control signals
  always @(*) begin : p_decode_transfer
    // Default values are old values
    nxt_address                = address;
    nxt_resp_wsize             = resp_wsize;
    nxt_end_of_request         = end_of_request;
    nxt_src_address            = src_address;
    nxt_src_tile               = src_tile;
    nxt_packet_id              = packet_id;
    nxt_tl_resp_count          = tl_resp_count;
    nxt_noc_resp_packet_wcount = noc_resp_packet_wcount;
    nxt_noc_resp_packet_wsize  = noc_resp_packet_wsize;
    nxt_tl_waiting             = tl_waiting;
    nxt_tl_d_phase             = tl_d_phase;
    nxt_noc_resp_wcounter      = noc_resp_wcounter;
    // Default control signals
    tl_a_opcode                = OPCODE_TL_A_GET;
    tl_a_valid                 = 1'b0;
    tl_d_ready                 = 1'b0;
    noc_out_valid              = 1'b0;
    noc_out_flit               = 34'h0;
    data_fifo_push             = 1'b0;
    data_fifo_pop              = 1'b0;
    buf_ready                  = 1'b0;

    case (state)
      STATE_IDLE: begin
        buf_ready             = 1'b1;
        nxt_end_of_request    = buf_flit[PACKET_REQ_LAST];
        nxt_src_tile          = buf_flit[SOURCE_MSB:SOURCE_LSB];
        nxt_resp_wsize        = buf_flit[SIZE_MSB-2:SIZE_LSB];
        nxt_packet_id         = buf_flit[PACKET_ID_MSB:PACKET_ID_LSB];
        nxt_noc_resp_wcounter = 0;
        nxt_tl_resp_count     = 1;
        nxt_tl_waiting        = 1'b0;
        nxt_tl_d_phase        = 1'b0;
        if (buf_valid) begin
          if (buf_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB] == PACKET_TYPE_L2R_REQ) begin
            nxt_state = STATE_L2R_GETADDR;
          end else if (buf_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB] == PACKET_TYPE_R2L_REQ) begin
            nxt_state = STATE_R2L_GETLADDR;
          end else begin
            nxt_state = STATE_IDLE;
          end
        end else begin
          nxt_state = STATE_IDLE;
        end
      end
      // L2R-handling
      STATE_L2R_GETADDR: begin
        buf_ready   = 1'b1;
        nxt_address = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
        if (buf_valid) begin
          nxt_state = STATE_L2R_A;
        end else begin
          nxt_state = STATE_L2R_GETADDR;
        end
      end
      STATE_L2R_A: begin
        // TileLink Channel A PutFullData request
        tl_a_opcode = OPCODE_TL_A_PUT_FULL_DATA;
        tl_a_valid  = 1'b1;
        if (tl_a_ready) begin
          nxt_state = STATE_L2R_D;
        end else begin
          nxt_state = STATE_L2R_A;
        end
      end
      STATE_L2R_D: begin
        // TileLink Channel D AccessAck response
        tl_d_ready = 1'b1;
        if (tl_d_valid) begin
          nxt_address = address + 4;
          buf_ready   = 1'b1;
          if (buf_last_flit) begin
            if (end_of_request) begin
              nxt_state = STATE_L2R_SENDRESP;
            end else begin
              nxt_state = STATE_IDLE;
            end
          end else begin
            nxt_state = STATE_L2R_A;
          end
        end else begin
          buf_ready = 1'b0;
          nxt_state = STATE_L2R_D;
        end
      end
      STATE_L2R_SENDRESP: begin
        noc_out_valid                                   = 1'b1;
        noc_out_flit[FLIT_TYPE_MSB:FLIT_TYPE_LSB]       = FLIT_TYPE_SINGLE;
        noc_out_flit[FLIT_DEST_MSB:FLIT_DEST_LSB]       = src_tile;
        noc_out_flit[PACKET_CLASS_MSB:PACKET_CLASS_LSB] = PACKET_CLASS_DMA;
        noc_out_flit[PACKET_ID_MSB:PACKET_ID_LSB]       = packet_id;
        noc_out_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB]   = PACKET_TYPE_L2R_RESP;
        if (noc_out_ready) begin
          nxt_state = STATE_IDLE;
        end else begin
          nxt_state = STATE_L2R_SENDRESP;
        end
      end
      // R2L handling
      STATE_R2L_GETLADDR: begin
        buf_ready   = 1'b1;
        nxt_address = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
        if (buf_valid) begin
          nxt_state = STATE_R2L_GETRADDR;
        end else begin
          nxt_state = STATE_R2L_GETLADDR;
        end
      end
      STATE_R2L_GETRADDR: begin
        buf_ready       = 1'b1;
        nxt_src_address = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
        if (buf_valid) begin
          nxt_state = STATE_R2L_GENHDR;
        end else begin
          nxt_state = STATE_R2L_GETRADDR;
        end
      end
      STATE_R2L_GENHDR: begin
        noc_out_valid                                   = 1'b1;
        noc_out_flit[FLIT_TYPE_MSB:FLIT_TYPE_LSB]       = FLIT_TYPE_HEADER;
        noc_out_flit[FLIT_DEST_MSB:FLIT_DEST_LSB]       = src_tile;
        noc_out_flit[PACKET_CLASS_MSB:PACKET_CLASS_LSB] = PACKET_CLASS_DMA;
        noc_out_flit[PACKET_ID_MSB:PACKET_ID_LSB]       = packet_id;
        noc_out_flit[SOURCE_MSB:SOURCE_LSB]             = TILEID;
        noc_out_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB]   = PACKET_TYPE_R2L_RESP;

        if ((noc_resp_wcounter + (NOC_PACKET_SIZE - 2)) < resp_wsize) begin
          noc_out_flit[SIZE_MSB:SIZE_LSB] = 7'd120;
          noc_out_flit[PACKET_RESP_LAST]  = 1'b0;
          nxt_noc_resp_packet_wsize       = NOC_PACKET_SIZE - 2;
          nxt_noc_resp_packet_wcount      = 5'd1;
        end else begin
          noc_out_flit[SIZE_MSB:SIZE_LSB] = resp_wsize - noc_resp_wcounter;
          noc_out_flit[PACKET_RESP_LAST]  = 1'b1;
          nxt_noc_resp_packet_wsize       = resp_wsize - noc_resp_wcounter;
          nxt_noc_resp_packet_wcount      = 5'd1;
        end
        if (noc_out_ready) begin
          nxt_state = STATE_R2L_GENADDR;
        end else begin
          nxt_state = STATE_R2L_GENHDR;
        end
      end
      STATE_R2L_GENADDR: begin
        noc_out_valid                                   = 1'b1;
        noc_out_flit[FLIT_TYPE_MSB:FLIT_TYPE_LSB]       = FLIT_TYPE_PAYLOAD;
        noc_out_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB] = src_address + (noc_resp_wcounter << 2);
        if (noc_out_ready) begin
          nxt_state = STATE_R2L_DATA;
        end else begin
          nxt_state = STATE_R2L_GENADDR;
        end
      end
      STATE_R2L_DATA: begin
        // NOC-handling: hold last flit until any in-flight TileLink response completes
        noc_out_valid = data_fifo_valid & ~((noc_resp_packet_wcount == noc_resp_packet_wsize) & tl_d_phase);
        noc_out_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB] = data_fifo_out;
        if (noc_resp_packet_wcount == noc_resp_packet_wsize) begin
          noc_out_flit[FLIT_TYPE_MSB:FLIT_TYPE_LSB] = FLIT_TYPE_LAST;
          if (noc_out_valid & noc_out_ready) begin
            data_fifo_pop = 1'b1;
            if ((noc_resp_wcounter + (NOC_PACKET_SIZE - 2)) < resp_wsize) begin
              nxt_state             = STATE_R2L_GENHDR;
              nxt_noc_resp_wcounter = noc_resp_wcounter + noc_resp_packet_wcount;
            end else begin
              nxt_state = STATE_IDLE;
            end
          end else begin
            nxt_state = STATE_R2L_DATA;
          end
        end else begin
          noc_out_flit[FLIT_TYPE_MSB:FLIT_TYPE_LSB] = FLIT_TYPE_PAYLOAD;
          if (noc_out_valid & noc_out_ready) begin
            data_fifo_pop              = 1'b1;
            nxt_noc_resp_packet_wcount = noc_resp_packet_wcount + 1;
          end
          nxt_state = STATE_R2L_DATA;
        end

        // TileLink UL R2L read FIFO-handling (Channel A Get -> Channel D AccessAckData)
        if (tl_waiting) begin
          tl_a_valid     = 1'b0;
          tl_d_ready     = 1'b0;
          data_fifo_push = 1'b0;
          if (data_fifo_ready & (tl_resp_count <= resp_wsize)) begin
            nxt_tl_waiting = 1'b0;
          end else begin
            nxt_tl_waiting = 1'b1;
          end
        end else if (tl_d_phase) begin
          // Channel D response phase
          tl_d_ready = 1'b1;
          if (tl_d_valid) begin
            nxt_tl_d_phase = 1'b0;
            if (~data_fifo_ready | (tl_resp_count == resp_wsize)) begin
              nxt_tl_waiting = 1'b1;
            end else begin
              nxt_tl_waiting = 1'b0;
            end
            nxt_tl_resp_count = tl_resp_count + 1;
            nxt_address       = address + 4;
            data_fifo_push    = 1'b1;
          end
        end else begin
          // Channel A request phase
          if (((noc_resp_packet_wcount == noc_resp_packet_wsize) & noc_out_valid & noc_out_ready) |
              (tl_resp_count > resp_wsize)) begin
            tl_a_valid = 1'b0;
          end else begin
            tl_a_opcode = OPCODE_TL_A_GET;
            tl_a_valid  = 1'b1;
            if (tl_a_ready) begin
              nxt_tl_d_phase = 1'b1;
            end
          end
        end
      end
      default: begin
        nxt_state = STATE_IDLE;
      end
    endcase
  end

  // Capture the transfer state and progress counters on the clock edge.
  always @(posedge clk) begin : p_register_transfer
    if (rst) begin
      state                  <= STATE_IDLE;
      address                <= 32'h0;
      end_of_request         <= 1'b0;
      src_tile               <= 0;
      resp_wsize             <= 0;
      packet_id              <= 0;
      src_address            <= 0;
      noc_resp_wcounter      <= 0;
      noc_resp_packet_wsize  <= 5'h0;
      noc_resp_packet_wcount <= 5'h0;
      tl_resp_count          <= 0;
      tl_waiting             <= 1'b0;
      tl_d_phase             <= 1'b0;
    end else begin
      state                  <= nxt_state;
      address                <= nxt_address;
      end_of_request         <= nxt_end_of_request;
      src_tile               <= nxt_src_tile;
      resp_wsize             <= nxt_resp_wsize;
      packet_id              <= nxt_packet_id;
      src_address            <= nxt_src_address;
      noc_resp_wcounter      <= nxt_noc_resp_wcounter;
      noc_resp_packet_wsize  <= nxt_noc_resp_packet_wsize;
      noc_resp_packet_wcount <= nxt_noc_resp_packet_wcount;
      tl_resp_count          <= nxt_tl_resp_count;
      tl_waiting             <= nxt_tl_waiting;
      tl_d_phase             <= nxt_tl_d_phase;
    end
  end
endmodule
