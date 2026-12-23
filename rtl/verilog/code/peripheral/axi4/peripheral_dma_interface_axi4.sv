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
//   Stefan Wallentowitz <stefan@wallentowitz.de>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_dma_pkg::*;
import peripheral_axi4_pkg::*;

// Translate configuration bus accesses into masked request writes and status reads.
module peripheral_dma_interface_axi4 #(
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

  // AXI4-Lite Write Address Channel
  input  [ADDR_WIDTH-1:0] axi4_if_awaddr,
  input  [           2:0] axi4_if_awprot,
  input                   axi4_if_awvalid,
  output                  axi4_if_awready,

  // AXI4-Lite Write Data Channel
  input  [DATA_WIDTH-1:0] axi4_if_wdata,
  input  [           3:0] axi4_if_wstrb,
  input                   axi4_if_wvalid,
  output                  axi4_if_wready,

  // AXI4-Lite Write Response Channel
  output [1:0] axi4_if_bresp,
  output       axi4_if_bvalid,
  input        axi4_if_bready,

  // AXI4-Lite Read Address Channel
  input  [ADDR_WIDTH-1:0] axi4_if_araddr,
  input  [           2:0] axi4_if_arprot,
  input                   axi4_if_arvalid,
  output                  axi4_if_arready,

  // AXI4-Lite Read Data Channel
  output [DATA_WIDTH-1:0] axi4_if_rdata,
  output [           1:0] axi4_if_rresp,
  output                  axi4_if_rvalid,
  input                   axi4_if_rready,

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

  // Buffered AXI write address, data and response state.
  reg                  aw_latched;
  reg [ADDR_WIDTH-1:0] awaddr_r;
  reg                  w_latched;
  reg [DATA_WIDTH-1:0] wdata_r;
  reg                  bvalid_r;

  // Registered read response held until accepted.
  reg                  rvalid_r;
  reg [DATA_WIDTH-1:0] rdata_r;

  // AXI channel acceptance conditions and captured write data.
  wire                  aw_accept;
  wire                  w_accept;
  wire                  wr_fire;
  wire                  rd_fire;
  wire [ADDR_WIDTH-1:0] wr_addr;
  wire [DATA_WIDTH-1:0] wr_data;

  // Elaboration index for the replicated logic.
  genvar i;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // AXI4-Lite handshakes
  assign axi4_if_awready = ~aw_latched & ~bvalid_r;
  assign axi4_if_wready  = ~w_latched & ~bvalid_r;

  assign aw_accept = axi4_if_awvalid & axi4_if_awready;
  assign w_accept  = axi4_if_wvalid & axi4_if_wready;
  assign wr_fire   = (aw_latched | aw_accept) & (w_latched | w_accept);

  assign wr_addr = aw_latched ? awaddr_r : axi4_if_awaddr;
  assign wr_data = w_latched ? wdata_r : axi4_if_wdata;

  assign axi4_if_arready = ~rvalid_r & ~wr_fire;
  assign rd_fire         = axi4_if_arvalid & axi4_if_arready;

  // Register write / status interface
  assign if_write_req = {
    wr_data[DMA_REQFIELD_LADDR_WIDTH-1:0],
    wr_data[DMA_REQFIELD_SIZE_WIDTH-1:0],
    wr_data[DMA_REQFIELD_RTILE_WIDTH-1:0],
    wr_data[DMA_REQFIELD_RADDR_WIDTH-1:0],
    wr_data[0]
  };

  assign if_write_pos = wr_addr[TABLE_ENTRIES_PTRWIDTH+4:5];  // ptrwidth MUST be <= 7 (=128 entries)
  assign if_write_en  = wr_fire;

  assign if_valid_pos  = wr_fire ? wr_addr[TABLE_ENTRIES_PTRWIDTH+4:5] : axi4_if_araddr[TABLE_ENTRIES_PTRWIDTH+4:5];
  assign if_valid_en   = wr_fire & (wr_addr[4:0] == 5'h14);
  assign if_validrd_en = rd_fire & (axi4_if_araddr[4:0] == 5'h14);
  assign if_valid_set  = wr_fire | (~wr_fire & ~done[if_valid_pos]);

  assign axi4_if_bvalid = bvalid_r;
  assign axi4_if_bresp  = AXI_RESPONSE_OKAY;
  assign axi4_if_rvalid = rvalid_r;
  assign axi4_if_rdata  = rdata_r;
  assign axi4_if_rresp  = AXI_RESPONSE_OKAY;

  // Capture bus access information for the configuration interface.
  always @(posedge clk) begin : p_capture_access
    if (rst) begin
      aw_latched <= 1'b0;
      awaddr_r   <= {ADDR_WIDTH{1'b0}};
      w_latched  <= 1'b0;
      wdata_r    <= {DATA_WIDTH{1'b0}};
      bvalid_r   <= 1'b0;
      rvalid_r   <= 1'b0;
      rdata_r    <= {DATA_WIDTH{1'b0}};
    end else begin
      // Write channels
      if (wr_fire) begin
        aw_latched <= 1'b0;
        w_latched  <= 1'b0;
        bvalid_r   <= 1'b1;
      end else begin
        if (aw_accept) begin
          aw_latched <= 1'b1;
          awaddr_r   <= axi4_if_awaddr;
        end
        if (w_accept) begin
          w_latched <= 1'b1;
          wdata_r   <= axi4_if_wdata;
        end
        if (bvalid_r & axi4_if_bready) begin
          bvalid_r <= 1'b0;
        end
      end

      // Read channels
      if (rd_fire) begin
        rvalid_r <= 1'b1;
        if (axi4_if_araddr[4:0] == 5'h14) begin
          rdata_r <= {31'h0, done[axi4_if_araddr[TABLE_ENTRIES_PTRWIDTH+4:5]]};
        end else begin
          rdata_r <= {DATA_WIDTH{1'b0}};
        end
      end else if (rvalid_r & axi4_if_rready) begin
        rvalid_r <= 1'b0;
      end
    end
  end

  // This assumes, that mask and address match
  generate
    // Decode the write mask one descriptor field at a time.
    for (i = 0; i < DMA_REQMASK_WIDTH; i = i + 1) begin : gen_write_select
      assign if_write_select[i] = (wr_addr[4:2] == i[2:0]);
    end
  endgenerate
endmodule
