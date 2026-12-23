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

// Translate configuration bus accesses into masked request writes and status reads.
module peripheral_dma_interface_tl #(
  // Interface widths and sizing parameters.
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32,

  // Number of request slots and associated table configuration.
  parameter TABLE_ENTRIES          = 4,
  parameter TABLE_ENTRIES_PTRWIDTH = 2,

  // Tile identifier used for packet routing.
  parameter TILEID = 0
) (
  // Clock and reset for synchronous transfers.
  input clk,
  input rst,

  // TileLink UL Channel A (Slave Request)
  input  [           2:0] tl_if_a_opcode,
  input  [           2:0] tl_if_a_param,
  input  [    TL_SZW-1:0] tl_if_a_size,
  input  [   TL_SRCW-1:0] tl_if_a_source,
  input  [ADDR_WIDTH-1:0] tl_if_a_address,
  input  [    TL_DBW-1:0] tl_if_a_mask,
  input  [DATA_WIDTH-1:0] tl_if_a_data,
  input                   tl_if_a_corrupt,
  input                   tl_if_a_valid,
  output                  tl_if_a_ready,

  // TileLink UL Channel D (Slave Response)
  output [           2:0] tl_if_d_opcode,
  output [           2:0] tl_if_d_param,
  output [    TL_SZW-1:0] tl_if_d_size,
  output [   TL_SRCW-1:0] tl_if_d_source,
  output                  tl_if_d_sink,
  output                  tl_if_d_denied,
  output [DATA_WIDTH-1:0] tl_if_d_data,
  output                  tl_if_d_corrupt,
  output                  tl_if_d_valid,
  input                   tl_if_d_ready,

  // Request table update fields and write controls.
  output [DMA_REQUEST_WIDTH     -1:0] if_write_req,
  output [TABLE_ENTRIES_PTRWIDTH-1:0] if_write_pos,
  output [DMA_REQMASK_WIDTH     -1:0] if_write_select,
  output                              if_write_en,

  // Interface read (status) interface
  output [TABLE_ENTRIES_PTRWIDTH-1:0] if_valid_pos,
  output                              if_valid_set,
  output                              if_valid_en,
  output                              if_validrd_en,

  // Flags for completed requests.
  input [TABLE_ENTRIES-1:0] done
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // TileLink request acceptance and operation decode.
  wire a_fire;
  wire is_write;
  wire is_read;

  // Registered TileLink response held until accepted.
  reg                  d_valid_r;
  reg [           2:0] d_opcode_r;
  reg [    TL_SZW-1:0] d_size_r;
  reg [   TL_SRCW-1:0] d_source_r;
  reg [DATA_WIDTH-1:0] d_data_r;

  // Elaboration index for the replicated logic.
  genvar i;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign tl_if_a_ready = ~d_valid_r;
  assign a_fire = tl_if_a_valid & tl_if_a_ready;
  assign is_write = (tl_if_a_opcode == OPCODE_TL_A_PUT_FULL_DATA) | (tl_if_a_opcode == OPCODE_TL_A_PUT_PARTIAL_DATA);
  assign is_read = (tl_if_a_opcode == OPCODE_TL_A_GET);

  assign if_write_req = {
    tl_if_a_data[DMA_REQFIELD_LADDR_WIDTH-1:0],
    tl_if_a_data[DMA_REQFIELD_SIZE_WIDTH-1:0],
    tl_if_a_data[DMA_REQFIELD_RTILE_WIDTH-1:0],
    tl_if_a_data[DMA_REQFIELD_RADDR_WIDTH-1:0],
    tl_if_a_data[0]
  };

  assign if_write_pos = tl_if_a_address[TABLE_ENTRIES_PTRWIDTH+4:5];  // ptrwidth MUST be <= 7 (=128 entries)
  assign if_write_en  = a_fire & is_write;

  assign if_valid_pos  = tl_if_a_address[TABLE_ENTRIES_PTRWIDTH+4:5];  // ptrwidth MUST be <= 7 (=128 entries)
  assign if_valid_en   = a_fire & is_write & (tl_if_a_address[4:0] == 5'h14);
  assign if_validrd_en = a_fire & is_read & (tl_if_a_address[4:0] == 5'h14);
  assign if_valid_set  = is_write | (~is_write & ~done[if_valid_pos]);

  assign tl_if_d_opcode  = d_opcode_r;
  assign tl_if_d_param   = 3'b000;
  assign tl_if_d_size    = d_size_r;
  assign tl_if_d_source  = d_source_r;
  assign tl_if_d_sink    = 1'b0;
  assign tl_if_d_denied  = 1'b0;
  assign tl_if_d_data    = d_data_r;
  assign tl_if_d_corrupt = 1'b0;
  assign tl_if_d_valid   = d_valid_r;

  // Capture bus access information for the configuration interface.
  always @(posedge clk) begin : p_capture_access
    if (rst) begin
      d_valid_r  <= 1'b0;
      d_opcode_r <= OPCODE_TL_D_ACCESS_ACK;
      d_size_r   <= TL_SIZE_WORD;
      d_source_r <= {TL_SRCW{1'b0}};
      d_data_r   <= {DATA_WIDTH{1'b0}};
    end else begin
      if (a_fire) begin
        d_valid_r  <= 1'b1;
        d_opcode_r <= is_write ? OPCODE_TL_D_ACCESS_ACK : OPCODE_TL_D_ACCESS_ACK_DATA;
        d_size_r   <= tl_if_a_size;
        d_source_r <= tl_if_a_source;
        if (is_read & (tl_if_a_address[4:0] == 5'h14)) begin
          d_data_r <= {31'h0, done[if_valid_pos]};
        end else begin
          d_data_r <= {DATA_WIDTH{1'b0}};
        end
      end else if (d_valid_r & tl_if_d_ready) begin
        d_valid_r <= 1'b0;
      end
    end
  end

  // This assumes, that mask and address match
  generate
    // Decode the write mask one descriptor field at a time.
    for (i = 0; i < DMA_REQMASK_WIDTH; i = i + 1) begin : gen_write_select
      assign if_write_select[i] = (tl_if_a_address[4:2] == i[2:0]);
    end
  endgenerate
endmodule
