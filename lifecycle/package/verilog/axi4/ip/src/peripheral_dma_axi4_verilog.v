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
//              Peripheral-DMA for MPSoC                                      //
//              Network on Chip for MPSoC                                     //
//              AMBA4 AXI4 Bus Interface                                      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2026 by the author(s)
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
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

// Expose the DMA tile through the packaged AXI interface.
module peripheral_dma_axi4_verilog #(
  // Tile identifier used for packet routing.
  parameter TILEID = 0
) (
  // Common signals
  input  wire       aclk,
  input  wire       aresetn,
  output wire [3:0] irq,

  // Network on Chip
  input  wire [33:0] noc_in_req_flit,
  input  wire        noc_in_req_valid,
  output wire        noc_in_req_ready,
  input  wire [33:0] noc_in_res_flit,
  input  wire        noc_in_res_valid,
  output wire        noc_in_res_ready,
  output wire [33:0] noc_out_req_flit,
  output wire        noc_out_req_valid,
  input  wire        noc_out_req_ready,
  output wire [33:0] noc_out_res_flit,
  output wire        noc_out_res_valid,
  input  wire        noc_out_res_ready,

  // AXI4 Slave Interface (DMA Configuration)
  input  wire [ 3:0] s_axi_awid,
  input  wire [11:0] s_axi_awaddr,
  input  wire [ 7:0] s_axi_awlen,
  input  wire [ 2:0] s_axi_awsize,
  input  wire [ 1:0] s_axi_awburst,
  input  wire        s_axi_awlock,
  input  wire [ 3:0] s_axi_awcache,
  input  wire [ 2:0] s_axi_awprot,
  input  wire [ 3:0] s_axi_awqos,
  input  wire [ 3:0] s_axi_awregion,
  input  wire        s_axi_awvalid,
  output wire        s_axi_awready,
  input  wire [31:0] s_axi_wdata,
  input  wire [ 3:0] s_axi_wstrb,
  input  wire        s_axi_wlast,
  input  wire        s_axi_wvalid,
  output wire        s_axi_wready,
  output wire [ 3:0] s_axi_bid,
  output wire [ 1:0] s_axi_bresp,
  output wire        s_axi_bvalid,
  input  wire        s_axi_bready,
  input  wire [ 3:0] s_axi_arid,
  input  wire [11:0] s_axi_araddr,
  input  wire [ 7:0] s_axi_arlen,
  input  wire [ 2:0] s_axi_arsize,
  input  wire [ 1:0] s_axi_arburst,
  input  wire        s_axi_arlock,
  input  wire [ 3:0] s_axi_arcache,
  input  wire [ 2:0] s_axi_arprot,
  input  wire [ 3:0] s_axi_arqos,
  input  wire [ 3:0] s_axi_arregion,
  input  wire        s_axi_arvalid,
  output wire        s_axi_arready,
  output wire [ 3:0] s_axi_rid,
  output wire [31:0] s_axi_rdata,
  output wire [ 1:0] s_axi_rresp,
  output wire        s_axi_rlast,
  output wire        s_axi_rvalid,
  input  wire        s_axi_rready,

  // AXI4 Master Interface (Local Memory)
  output wire [ 3:0] m_axi_awid,
  output wire [31:0] m_axi_awaddr,
  output wire [ 7:0] m_axi_awlen,
  output wire [ 2:0] m_axi_awsize,
  output wire [ 1:0] m_axi_awburst,
  output wire        m_axi_awlock,
  output wire [ 3:0] m_axi_awcache,
  output wire [ 2:0] m_axi_awprot,
  output wire [ 3:0] m_axi_awqos,
  output wire [ 3:0] m_axi_awregion,
  output wire        m_axi_awvalid,
  input  wire        m_axi_awready,
  output wire [31:0] m_axi_wdata,
  output wire [ 3:0] m_axi_wstrb,
  output wire        m_axi_wlast,
  output wire        m_axi_wvalid,
  input  wire        m_axi_wready,
  input  wire [ 3:0] m_axi_bid,
  input  wire [ 1:0] m_axi_bresp,
  input  wire        m_axi_bvalid,
  output wire        m_axi_bready,
  output wire [ 3:0] m_axi_arid,
  output wire [31:0] m_axi_araddr,
  output wire [ 7:0] m_axi_arlen,
  output wire [ 2:0] m_axi_arsize,
  output wire [ 1:0] m_axi_arburst,
  output wire        m_axi_arlock,
  output wire [ 3:0] m_axi_arcache,
  output wire [ 2:0] m_axi_arprot,
  output wire [ 3:0] m_axi_arqos,
  output wire [ 3:0] m_axi_arregion,
  output wire        m_axi_arvalid,
  input  wire        m_axi_arready,
  input  wire [ 3:0] m_axi_rid,
  input  wire [31:0] m_axi_rdata,
  input  wire [ 1:0] m_axi_rresp,
  input  wire        m_axi_rlast,
  input  wire        m_axi_rvalid,
  output wire        m_axi_rready
);

  // Convert aligned word bursts to individual DMA register accesses.
  localparam STATE_WR_IDLE = 0;
  localparam STATE_WR_DATA = 1;
  localparam STATE_WR_SEND = 2;
  localparam STATE_WR_WAIT = 3;
  localparam STATE_WR_NEXT = 4;
  localparam STATE_WR_RESP = 5;
  localparam STATE_RD_IDLE = 0;
  localparam STATE_RD_SEND = 1;
  localparam STATE_RD_WAIT = 2;
  localparam STATE_RD_RESP = 3;

  // Burst progress and configuration bridge state for both channels.
  reg [ 2:0] wr_state;
  reg [ 1:0] rd_state;
  reg [11:0] wr_addr;
  reg [11:0] rd_addr;
  reg [ 7:0] wr_left;
  reg [ 7:0] rd_left;
  reg [ 7:0] wr_len;
  reg [ 7:0] rd_len;
  reg [ 1:0] wr_burst;
  reg [ 1:0] rd_burst;
  reg [ 1:0] wr_resp;
  reg [ 1:0] rd_resp;
  reg [ 3:0] wr_id;
  reg [ 3:0] rd_id;
  reg [ 2:0] cfg_awprot;
  reg [ 2:0] cfg_arprot;
  reg [31:0] cfg_wdata;
  reg [31:0] rd_data;
  reg        cfg_awvalid;
  reg        cfg_wvalid;
  reg        wr_bad;
  reg        rd_bad;

  // Reset and local bus connections.
  wire        rst = ~aresetn;
  wire [31:0] cfg_awaddr = {20'b0, wr_addr};
  wire [31:0] cfg_araddr = {20'b0, rd_addr};
  wire [ 3:0] cfg_wstrb = 4'hf;
  wire        cfg_bready = wr_state == STATE_WR_WAIT;
  wire        cfg_arvalid = rd_state == STATE_RD_SEND && !rd_bad && rd_addr < 128;
  wire        cfg_rready = rd_state == STATE_RD_WAIT;
  wire        cfg_awready;
  wire        cfg_wready;
  wire        cfg_bvalid;
  wire        cfg_arready;
  wire        cfg_rvalid;
  wire [ 1:0] cfg_bresp;
  wire [ 1:0] cfg_rresp;
  wire [31:0] cfg_rdata;

  // Calculate the next burst address within the configuration window.
  function [11:0] next_addr;
    // Current address, burst mode and length.
    input [11:0] addr;
    input [1:0] burst;
    input [7:0] len;
    // Mask used to select the applicable bits.
    reg [11:0] mask;
    begin
      mask = {2'b0, len, 2'b11};
      case (burst)
        2'b00:   next_addr = addr;
        2'b10:   next_addr = (addr & ~mask) | ((addr + 12'd4) & mask);
        default: next_addr = addr + 12'd4;
      endcase
    end
  endfunction

  assign s_axi_awready = wr_state == STATE_WR_IDLE && aresetn;
  assign s_axi_wready  = wr_state == STATE_WR_DATA;
  assign s_axi_bvalid  = wr_state == STATE_WR_RESP;
  assign s_axi_bid     = wr_id;
  assign s_axi_bresp   = wr_resp;

  // Sequence write beats through the configuration port and return the burst response.
  always @(posedge aclk) begin : p_write_bridge
    if (rst) begin
      wr_state    <= STATE_WR_IDLE;
      cfg_awvalid <= 1'b0;
      cfg_wvalid  <= 1'b0;
    end else begin
      case (wr_state)
        STATE_WR_IDLE:
        if (s_axi_awvalid) begin
          wr_id      <= s_axi_awid;
          wr_addr    <= s_axi_awaddr;
          wr_left    <= s_axi_awlen;
          wr_len     <= s_axi_awlen;
          wr_burst   <= s_axi_awburst;
          cfg_awprot <= s_axi_awprot;
          wr_bad     <= s_axi_awsize != 2 || s_axi_awaddr[1:0] != 0 || s_axi_awburst == 3;
          wr_resp    <= 2'b00;
          wr_state   <= STATE_WR_DATA;
        end
        STATE_WR_DATA:
        if (s_axi_wvalid) begin
          // Invalid accesses must not start a transfer or change the table.
          if (wr_bad || s_axi_wlast != (wr_left == 0) || (s_axi_wstrb != 0 && s_axi_wstrb != 15)) begin
            wr_resp  <= 2'b10;
            wr_state <= STATE_WR_NEXT;
          end else if (wr_addr >= 128) begin
            wr_resp  <= 2'b11;
            wr_state <= STATE_WR_NEXT;
          end else if (s_axi_wstrb == 0) begin
            wr_state <= STATE_WR_NEXT;
          end else begin
            cfg_wdata   <= s_axi_wdata;
            cfg_awvalid <= 1'b1;
            cfg_wvalid  <= 1'b1;
            wr_state    <= STATE_WR_SEND;
          end
        end
        STATE_WR_SEND: begin
          if (cfg_awready) cfg_awvalid <= 1'b0;
          if (cfg_wready) cfg_wvalid <= 1'b0;
          if ((!cfg_awvalid || cfg_awready) && (!cfg_wvalid || cfg_wready)) wr_state <= STATE_WR_WAIT;
        end
        STATE_WR_WAIT:
        if (cfg_bvalid) begin
          if (cfg_bresp != 0) wr_resp <= cfg_bresp;
          wr_state <= STATE_WR_NEXT;
        end
        STATE_WR_NEXT:
        if (wr_left == 0) begin
          wr_state <= STATE_WR_RESP;
        end else begin
          wr_addr  <= next_addr(wr_addr, wr_burst, wr_len);
          wr_left  <= wr_left - 1'b1;
          wr_state <= STATE_WR_DATA;
        end
        STATE_WR_RESP: if (s_axi_bready) wr_state <= STATE_WR_IDLE;
        default:       wr_state <= STATE_WR_IDLE;
      endcase
    end
  end

  assign s_axi_arready = rd_state == STATE_RD_IDLE && aresetn;
  assign s_axi_rvalid  = rd_state == STATE_RD_RESP;
  assign s_axi_rid     = rd_id;
  assign s_axi_rresp   = rd_resp;
  assign s_axi_rdata   = rd_data;
  assign s_axi_rlast   = rd_left == 0;

  // Fetch each read beat through the configuration port and track burst completion.
  always @(posedge aclk) begin : p_read_bridge
    if (rst) begin
      rd_state <= STATE_RD_IDLE;
    end else begin
      case (rd_state)
        STATE_RD_IDLE:
        if (s_axi_arvalid) begin
          rd_id      <= s_axi_arid;
          rd_addr    <= s_axi_araddr;
          rd_left    <= s_axi_arlen;
          rd_len     <= s_axi_arlen;
          rd_burst   <= s_axi_arburst;
          cfg_arprot <= s_axi_arprot;
          rd_bad     <= s_axi_arsize != 2 || s_axi_araddr[1:0] != 0 || s_axi_arburst == 3;
          rd_state   <= STATE_RD_SEND;
        end
        STATE_RD_SEND:
        if (rd_bad || rd_addr >= 128) begin
          rd_resp  <= rd_bad ? 2'b10 : 2'b11;
          rd_data  <= 0;
          rd_state <= STATE_RD_RESP;
        end else if (cfg_arready) begin
          rd_state <= STATE_RD_WAIT;
        end
        STATE_RD_WAIT:
        if (cfg_rvalid) begin
          rd_resp  <= cfg_rresp;
          rd_data  <= cfg_rdata;
          rd_state <= STATE_RD_RESP;
        end
        STATE_RD_RESP:
        if (s_axi_rready) begin
          if (rd_left == 0) begin
            rd_state <= STATE_RD_IDLE;
          end else begin
            rd_addr  <= next_addr(rd_addr, rd_burst, rd_len);
            rd_left  <= rd_left - 1'b1;
            rd_state <= STATE_RD_SEND;
          end
        end
        default: rd_state <= STATE_RD_IDLE;
      endcase
    end
  end

  // Local memory accesses are single 32-bit AXI4 transfers.
  assign m_axi_awid     = 4'd0;
  assign m_axi_awlen    = 8'd0;
  assign m_axi_awsize   = 3'd2;
  assign m_axi_awburst  = 2'd1;
  assign m_axi_awlock   = 1'd0;
  assign m_axi_awcache  = 4'd0;
  assign m_axi_awqos    = 4'd0;
  assign m_axi_awregion = 4'd0;
  assign m_axi_wlast    = 1'd1;
  assign m_axi_arid     = 4'd0;
  assign m_axi_arlen    = 8'd0;
  assign m_axi_arsize   = 3'd2;
  assign m_axi_arburst  = 2'd1;
  assign m_axi_arlock   = 1'd0;
  assign m_axi_arcache  = 4'd0;
  assign m_axi_arqos    = 4'd0;
  assign m_axi_arregion = 4'd0;

  // Connect the dma top axi4 interface.
  peripheral_dma_top_axi4 #(
    .TILEID(TILEID)
  ) u_dma_top_axi4 (
    .clk              (aclk),
    .rst              (rst),
    .noc_in_req_flit  (noc_in_req_flit),
    .noc_in_req_valid (noc_in_req_valid),
    .noc_in_req_ready (noc_in_req_ready),
    .noc_in_res_flit  (noc_in_res_flit),
    .noc_in_res_valid (noc_in_res_valid),
    .noc_in_res_ready (noc_in_res_ready),
    .noc_out_req_flit (noc_out_req_flit),
    .noc_out_req_valid(noc_out_req_valid),
    .noc_out_req_ready(noc_out_req_ready),
    .noc_out_res_flit (noc_out_res_flit),
    .noc_out_res_valid(noc_out_res_valid),
    .noc_out_res_ready(noc_out_res_ready),
    .axi4_if_awaddr   (cfg_awaddr),
    .axi4_if_awprot   (cfg_awprot),
    .axi4_if_awvalid  (cfg_awvalid),
    .axi4_if_awready  (cfg_awready),
    .axi4_if_wdata    (cfg_wdata),
    .axi4_if_wstrb    (cfg_wstrb),
    .axi4_if_wvalid   (cfg_wvalid),
    .axi4_if_wready   (cfg_wready),
    .axi4_if_bresp    (cfg_bresp),
    .axi4_if_bvalid   (cfg_bvalid),
    .axi4_if_bready   (cfg_bready),
    .axi4_if_araddr   (cfg_araddr),
    .axi4_if_arprot   (cfg_arprot),
    .axi4_if_arvalid  (cfg_arvalid),
    .axi4_if_arready  (cfg_arready),
    .axi4_if_rdata    (cfg_rdata),
    .axi4_if_rresp    (cfg_rresp),
    .axi4_if_rvalid   (cfg_rvalid),
    .axi4_if_rready   (cfg_rready),
    .axi4_awaddr      (m_axi_awaddr),
    .axi4_awprot      (m_axi_awprot),
    .axi4_awvalid     (m_axi_awvalid),
    .axi4_awready     (m_axi_awready),
    .axi4_wdata       (m_axi_wdata),
    .axi4_wstrb       (m_axi_wstrb),
    .axi4_wvalid      (m_axi_wvalid),
    .axi4_wready      (m_axi_wready),
    .axi4_bresp       (m_axi_bresp),
    .axi4_bvalid      (m_axi_bvalid),
    .axi4_bready      (m_axi_bready),
    .axi4_araddr      (m_axi_araddr),
    .axi4_arprot      (m_axi_arprot),
    .axi4_arvalid     (m_axi_arvalid),
    .axi4_arready     (m_axi_arready),
    .axi4_rdata       (m_axi_rdata),
    .axi4_rresp       (m_axi_rresp),
    .axi4_rvalid      (m_axi_rvalid),
    .axi4_rready      (m_axi_rready),
    .irq              (irq)
  );
endmodule
