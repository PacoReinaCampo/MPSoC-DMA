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

module peripheral_dma_interface_ahb4 #(
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32,

  parameter TABLE_ENTRIES          = 4,
  parameter TABLE_ENTRIES_PTRWIDTH = 2,

  parameter TILEID = 0
) (
  input clk,
  input rst,

  input                  ahb4_if_hsel,
  input [ADDR_WIDTH-1:0] ahb4_if_haddr,
  input [DATA_WIDTH-1:0] ahb4_if_hwdata,
  input                  ahb4_if_hwrite,
  input [           2:0] ahb4_if_hsize,
  input [           2:0] ahb4_if_hburst,
  input [           3:0] ahb4_if_hprot,
  input [           1:0] ahb4_if_htrans,
  input                  ahb4_if_hmastlock,

  output reg [DATA_WIDTH-1:0] ahb4_if_hrdata,
  output                      ahb4_if_hready,
  output                      ahb4_if_hresp,

  output [DMA_REQUEST_WIDTH     -1:0] if_write_req,
  output [TABLE_ENTRIES_PTRWIDTH-1:0] if_write_pos,
  output [DMA_REQMASK_WIDTH     -1:0] if_write_select,
  output                              if_write_en,

  // Interface read (status) interface
  output [TABLE_ENTRIES_PTRWIDTH-1:0] if_valid_pos,
  output                              if_valid_set,
  output                              if_valid_en,
  output                              if_validrd_en,

  input [TABLE_ENTRIES-1:0] done
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // AHB-Lite pipelined address-phase registers
  reg                  hvalid_r;
  reg [ADDR_WIDTH-1:0] haddr_r;
  reg                  hwrite_r;

  genvar i;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Capture AHB-Lite address phase when HSEL & HTRANS is NONSEQ/SEQ
  always @(posedge clk) begin
    if (rst) begin
      hvalid_r <= 1'b0;
      haddr_r  <= {ADDR_WIDTH{1'b0}};
      hwrite_r <= 1'b0;
    end else begin
      hvalid_r <= ahb4_if_hsel & ahb4_if_htrans[1];
      haddr_r  <= ahb4_if_haddr;
      hwrite_r <= ahb4_if_hwrite;
    end
  end

  assign ahb4_if_hready = 1'b1;
  assign ahb4_if_hresp  = HRESP_OKAY;

  // Data phase execution
  assign if_write_req   = {ahb4_if_hwdata[DMA_REQFIELD_LADDR_WIDTH-1:0], ahb4_if_hwdata[DMA_REQFIELD_SIZE_WIDTH-1:0], ahb4_if_hwdata[DMA_REQFIELD_RTILE_WIDTH-1:0], ahb4_if_hwdata[DMA_REQFIELD_RADDR_WIDTH-1:0], ahb4_if_hwdata[0]};

  assign if_write_pos   = haddr_r[TABLE_ENTRIES_PTRWIDTH+4:5];  // ptrwidth MUST be <= 7 (=128 entries)
  assign if_write_en    = hvalid_r & hwrite_r;

  assign if_valid_pos   = haddr_r[TABLE_ENTRIES_PTRWIDTH+4:5];  // ptrwidth MUST be <= 7 (=128 entries)
  assign if_valid_en    = hvalid_r & (haddr_r[4:0] == 5'h14) & hwrite_r;
  assign if_validrd_en  = hvalid_r & (haddr_r[4:0] == 5'h14) & ~hwrite_r;
  assign if_valid_set   = hwrite_r | (~hwrite_r & ~done[if_valid_pos]);

  always @(*) begin
    ahb4_if_hrdata = {DATA_WIDTH{1'b0}};
    if (hvalid_r && !hwrite_r && (haddr_r[4:0] == 5'h14)) begin
      ahb4_if_hrdata = {{(DATA_WIDTH - 1) {1'b0}}, done[if_valid_pos]};
    end
  end

  // This assumes, that mask and address match
  generate
    for (i = 0; i < DMA_REQMASK_WIDTH; i = i + 1) begin : gen_write_select
      assign if_write_select[i] = (haddr_r[4:2] == i);
    end
  endgenerate
endmodule
