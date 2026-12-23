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
//   Stefan Wallentowitz <stefan@wallentowitz.de>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_dma_pkg::*;

// Translate configuration bus accesses into masked request writes and status reads.
module peripheral_dma_interface_apb4 #(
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

  // APB peripheral address and access controls for the configuration port.
  input                  apb4_if_psel,
  input                  apb4_if_penable,
  input [ADDR_WIDTH-1:0] apb4_if_paddr,
  input                  apb4_if_pwrite,
  input [DATA_WIDTH-1:0] apb4_if_pwdata,
  input [           3:0] apb4_if_pstrb,
  input [           2:0] apb4_if_pprot,

  // APB read data, completion and error signals for the configuration port.
  output reg [DATA_WIDTH-1:0] apb4_if_prdata,
  output                      apb4_if_pready,
  output                      apb4_if_pslverr,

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

  // Elaboration index for the replicated logic.
  genvar i;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign if_write_req = {
    apb4_if_pwdata[DMA_REQFIELD_LADDR_WIDTH-1:0],
    apb4_if_pwdata[DMA_REQFIELD_SIZE_WIDTH-1:0],
    apb4_if_pwdata[DMA_REQFIELD_RTILE_WIDTH-1:0],
    apb4_if_pwdata[DMA_REQFIELD_RADDR_WIDTH-1:0],
    apb4_if_pwdata[0]
  };

  assign if_write_pos = apb4_if_paddr[TABLE_ENTRIES_PTRWIDTH+4:5];  // ptrwidth MUST be <= 7 (=128 entries)
  assign if_write_en  = apb4_if_psel & apb4_if_penable & apb4_if_pwrite;

  assign if_valid_pos  = apb4_if_paddr[TABLE_ENTRIES_PTRWIDTH+4:5];  // ptrwidth MUST be <= 7 (=128 entries)
  assign if_valid_en   = apb4_if_psel & apb4_if_penable & (apb4_if_paddr[4:0] == 5'h14) & apb4_if_pwrite;
  assign if_validrd_en = apb4_if_psel & apb4_if_penable & (apb4_if_paddr[4:0] == 5'h14) & ~apb4_if_pwrite;
  assign if_valid_set  = apb4_if_pwrite | (~apb4_if_pwrite & ~done[if_valid_pos]);

  assign apb4_if_pready  = 1'b1;
  assign apb4_if_pslverr = 1'b0;

  // Select the status returned by a configuration read.
  always @(*) begin : p_read_status
    apb4_if_prdata = {DATA_WIDTH{1'b0}};
    if (apb4_if_paddr[4:0] == 5'h14) begin
      apb4_if_prdata = {31'h0, done[if_valid_pos]};
    end
  end

  // This assumes, that mask and address match
  generate
    // Decode the write mask one descriptor field at a time.
    for (i = 0; i < DMA_REQMASK_WIDTH; i = i + 1) begin : gen_write_select
      assign if_write_select[i] = (apb4_if_paddr[4:2] == i[2:0]);
    end
  endgenerate
endmodule
