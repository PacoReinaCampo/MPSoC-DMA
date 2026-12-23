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

// Consume response packets and track completion of local DMA requests.
module peripheral_dma_initiator_nocres_axi4 #(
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
  parameter STATE_WIDTH     = 3,
  parameter STATE_IDLE      = 3'b000,
  parameter STATE_GET_ADDR  = 3'b001,
  parameter STATE_DATA_AW_W = 3'b010,
  parameter STATE_GET_SIZE  = 3'b011,
  parameter STATE_DATA_B    = 3'b100
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // Incoming NoC flit and ready/valid handshake.
  input  [FLIT_WIDTH-1:0] noc_in_flit,
  input                   noc_in_valid,
  output                  noc_in_ready,

  // AXI4-Lite Write Address Channel
  output     [ADDR_WIDTH-1:0] axi4_awaddr,
  output     [           2:0] axi4_awprot,
  output reg                  axi4_awvalid,
  input                       axi4_awready,

  // AXI4-Lite Write Data Channel
  output     [DATA_WIDTH-1:0] axi4_wdata,
  output     [           3:0] axi4_wstrb,
  output reg                  axi4_wvalid,
  input                       axi4_wready,

  // AXI4-Lite Write Response Channel
  input      [1:0] axi4_bresp,
  input            axi4_bvalid,
  output reg       axi4_bready,

  // AXI4-Lite Read Address Channel (unused, write-only master)
  output [ADDR_WIDTH-1:0] axi4_araddr,
  output [           2:0] axi4_arprot,
  output                  axi4_arvalid,
  input                   axi4_arready,

  // AXI4-Lite Read Data Channel
  input  [DATA_WIDTH-1:0] axi4_rdata,
  input  [           1:0] axi4_rresp,
  input                   axi4_rvalid,
  output                  axi4_rready,

  // Completion feedback for the selected request table slot.
  output reg [TABLE_ENTRIES_PTRWIDTH-1:0] ctrl_done_pos,
  output reg                              ctrl_done_en
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // State registers and next state logic
  reg [           STATE_WIDTH-1:0] state;
  reg [           STATE_WIDTH-1:0] nxt_state;
  reg [            ADDR_WIDTH-1:0] resp_address;
  reg [            ADDR_WIDTH-1:0] nxt_resp_address;
  reg                              last_packet_of_response;
  reg                              nxt_last_packet_of_response;
  reg [TABLE_ENTRIES_PTRWIDTH-1:0] resp_id;
  reg [TABLE_ENTRIES_PTRWIDTH-1:0] nxt_resp_id;
  reg                              aw_done;
  reg                              nxt_aw_done;
  reg                              w_done;
  reg                              nxt_w_done;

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

  // AXI4-Lite signal generation
  assign axi4_awaddr = resp_address;
  assign axi4_awprot = AXI_PROTECTION_NORMAL;
  assign axi4_wdata  = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
  assign axi4_wstrb  = 4'b1111;

  // Unused AXI4-Lite read channels
  assign axi4_araddr  = {ADDR_WIDTH{1'b0}};
  assign axi4_arprot  = AXI_PROTECTION_NORMAL;
  assign axi4_arvalid = 1'b0;
  assign axi4_rready  = 1'b0;

  // Next state, counting, control signals
  always @(*) begin : p_decode_response
    // Default values are old values
    nxt_resp_id                 = resp_id;
    nxt_resp_address            = resp_address;
    nxt_last_packet_of_response = last_packet_of_response;
    nxt_aw_done                 = aw_done;
    nxt_w_done                  = w_done;
    // Default control signals
    axi4_awvalid                = 1'b0;
    axi4_wvalid                 = 1'b0;
    axi4_bready                 = 1'b0;
    ctrl_done_en                = 1'b0;
    ctrl_done_pos               = 0;
    buf_ready                   = 1'b0;

    case (state)
      STATE_IDLE: begin
        buf_ready                   = 1'b1;
        nxt_resp_id                 = buf_flit[PACKET_ID_MSB:PACKET_ID_LSB];
        nxt_last_packet_of_response = buf_flit[PACKET_RESP_LAST];
        nxt_aw_done                 = 1'b0;
        nxt_w_done                  = 1'b0;
        if (buf_valid) begin
          if (buf_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB] == PACKET_TYPE_L2R_RESP) begin
            ctrl_done_en  = 1'b1;
            ctrl_done_pos = nxt_resp_id;
            nxt_state     = STATE_IDLE;
          end else if (buf_flit[PACKET_TYPE_MSB:PACKET_TYPE_LSB] == PACKET_TYPE_R2L_RESP) begin
            // The response header already contains the packet size.
            nxt_state = STATE_GET_ADDR;
          end else begin
            nxt_state = STATE_IDLE;
          end
        end else begin
          nxt_state = STATE_IDLE;
        end
      end
      STATE_GET_ADDR: begin
        buf_ready        = 1'b1;
        nxt_resp_address = buf_flit[FLIT_CONTENT_MSB:FLIT_CONTENT_LSB];
        nxt_aw_done      = 1'b0;
        nxt_w_done       = 1'b0;
        if (buf_valid) begin
          nxt_state = STATE_DATA_AW_W;
        end else begin
          nxt_state = STATE_GET_ADDR;
        end
      end
      STATE_DATA_AW_W: begin
        // AXI4-Lite Write Address and Write Data channels
        axi4_awvalid = ~aw_done;
        axi4_wvalid  = ~w_done;
        if ((aw_done | axi4_awready) & (w_done | axi4_wready)) begin
          nxt_aw_done = 1'b0;
          nxt_w_done  = 1'b0;
          nxt_state   = STATE_DATA_B;
        end else begin
          nxt_aw_done = aw_done | axi4_awready;
          nxt_w_done  = w_done | axi4_wready;
          nxt_state   = STATE_DATA_AW_W;
        end
      end
      STATE_DATA_B: begin
        // AXI4-Lite Write Response channel
        axi4_bready = 1'b1;
        if (axi4_bvalid) begin
          nxt_resp_address = resp_address + 4;
          buf_ready        = 1'b1;
          if (buf_last_flit) begin
            nxt_state = STATE_IDLE;
            if (last_packet_of_response) begin
              ctrl_done_en  = 1'b1;
              ctrl_done_pos = resp_id;
            end
          end else begin
            nxt_state = STATE_DATA_AW_W;
          end
        end else begin
          buf_ready = 1'b0;
          nxt_state = STATE_DATA_B;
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
      aw_done                 <= 1'b0;
      w_done                  <= 1'b0;
    end else begin
      state                   <= nxt_state;
      resp_address            <= nxt_resp_address;
      last_packet_of_response <= nxt_last_packet_of_response;
      resp_id                 <= nxt_resp_id;
      aw_done                 <= nxt_aw_done;
      w_done                  <= nxt_w_done;
    end
  end
endmodule
