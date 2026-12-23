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
//              MPSoC-DMA Verification                                        //
//              Tasks Peripheral Model                        //
//              WishBone B4 Bus Interface                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2025 by the author(s)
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

// Share bus signals between the driver, test and design under test.
interface peripheral_design_if (
  // Clock for the transfer interface.
  input logic wb_clk_i
);
  // Wishbone reset, cycle control, payload and termination signals.
  logic        wb_rst_i;
  logic [31:0] wb_adr_i;
  logic [31:0] wb_dat_i;
  logic [ 3:0] wb_sel_i;
  logic        wb_we_i;
  logic        wb_cyc_i;
  logic        wb_stb_i;
  logic [ 2:0] wb_cti_i;
  logic [ 1:0] wb_bte_i;
  logic [31:0] wb_dat_o;
  logic        wb_ack_o;
  logic        wb_err_o;
  logic        wb_rty_o;

  // Assert reset and initialize the bus controls before the first transaction.
  task automatic reset_bus;
    wb_rst_i = 1'b1;
    wb_adr_i = 32'h0;
    wb_dat_i = 32'h0;
    wb_sel_i = 4'hF;
    wb_we_i  = 1'b0;
    wb_cyc_i = 1'b0;
    wb_stb_i = 1'b0;
    wb_cti_i = 3'b000;
    wb_bte_i = 2'b00;
    repeat (3) @(negedge wb_clk_i);
    wb_rst_i = 1'b0;
    @(negedge wb_clk_i);
  endtask

  // Drive a write transfer and capture its completion status.
  task automatic bus_write(input logic [31:0] addr,  // Address of the transfer.
                           input logic [31:0] data,  // Transfer payload.
                           output bit err  // Error status returned by the bus.
                             );
    // Cycle count while waiting for the bus response.
    int cyc;
    @(negedge wb_clk_i);
    wb_adr_i = addr;
    wb_dat_i = data;
    wb_sel_i = 4'hF;
    wb_we_i  = 1'b1;
    wb_cyc_i = 1'b1;
    wb_stb_i = 1'b1;
    err      = 1'b0;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge wb_clk_i);
      #1;
      if (wb_ack_o === 1'b1 || wb_err_o === 1'b1) begin
        err = wb_err_o;
        break;
      end
    end
    @(negedge wb_clk_i);
    wb_cyc_i = 1'b0;
    wb_stb_i = 1'b0;
    wb_we_i  = 1'b0;
  endtask

  // Drive a read transfer and capture its returned data and status.
  task automatic bus_read(input logic [31:0] addr,  // Address of the transfer.
                          output logic [31:0] data,  // Transfer payload.
                          output bit err  // Error status returned by the bus.
                            );
    // Cycle count while waiting for the bus response.
    int cyc;
    @(negedge wb_clk_i);
    wb_adr_i = addr;
    wb_dat_i = 32'h0;
    wb_sel_i = 4'hF;
    wb_we_i  = 1'b0;
    wb_cyc_i = 1'b1;
    wb_stb_i = 1'b1;
    data     = 32'h0;
    err      = 1'b0;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge wb_clk_i);
      #1;
      if (wb_ack_o === 1'b1 || wb_err_o === 1'b1) begin
        data = wb_dat_o;
        err  = wb_err_o;
        break;
      end
    end
    @(negedge wb_clk_i);
    wb_cyc_i = 1'b0;
    wb_stb_i = 1'b0;
  endtask

  // Run the bus transaction scenario and check the returned results.
  task automatic run;
    // Wishbone read data and handshake signals for the bus.
    logic [31:0] rdata;
    bit          err;
    int          poll;
    bit          done;

    reset_bus();

    // 1. Initialize Tile 0 local RAM (0x100..0x10C)
    bus_write(32'h0000_0100, 32'h1111_0001, err);
    if (err) $fatal(1, "WB DMA mem0 write 0 error");
    bus_write(32'h0000_0104, 32'h2222_0002, err);
    if (err) $fatal(1, "WB DMA mem0 write 1 error");
    bus_write(32'h0000_0108, 32'h3333_0003, err);
    if (err) $fatal(1, "WB DMA mem0 write 2 error");
    bus_write(32'h0000_010C, 32'h4444_0004, err);
    if (err) $fatal(1, "WB DMA mem0 write 3 error");

    bus_read(32'h0000_0100, rdata, err);
    if (err || rdata !== 32'h1111_0001) $fatal(1, "WB DMA mem0 readback mismatch: got %h", rdata);

    // 2. Program DMA Entry 0 for L2R transfer (4 words: Tile 0 0x00 -> Tile 1 0x20)
    bus_write(32'h0000_0000, 32'h0000_0000, err);  // LADDR
    bus_write(32'h0000_0004, 32'h0000_0004, err);  // SIZE = 4 words
    bus_write(32'h0000_0008, 32'h0000_0001, err);  // RTILE = 1
    bus_write(32'h0000_000C, 32'h0000_0020, err);  // RADDR = 0x20
    bus_write(32'h0000_0010, 32'h0000_0000, err);  // DIR = L2R
    bus_write(32'h0000_0014, 32'h0000_0001, err);  // ENABLE = 1

    // 3. Poll DMA status until done
    done = 1'b0;
    for (poll = 0; poll < 256 && !done; poll++) begin
      bus_read(32'h0000_0014, rdata, err);
      if (rdata[0] === 1'b1) done = 1'b1;
    end
    if (!done) $fatal(1, "WB DMA transfer timeout");

    // 4. Verify Tile 1 local RAM (0x220..0x22C)
    bus_read(32'h0000_0220, rdata, err);
    if (err || rdata !== 32'h1111_0001) $fatal(1, "WB DMA mem1[0] mismatch: %h", rdata);
    bus_read(32'h0000_0224, rdata, err);
    if (err || rdata !== 32'h2222_0002) $fatal(1, "WB DMA mem1[1] mismatch: %h", rdata);
    bus_read(32'h0000_0228, rdata, err);
    if (err || rdata !== 32'h3333_0003) $fatal(1, "WB DMA mem1[2] mismatch: %h", rdata);
    bus_read(32'h0000_022C, rdata, err);
    if (err || rdata !== 32'h4444_0004) $fatal(1, "WB DMA mem1[3] mismatch: %h", rdata);

    $display("WB DMA tasks verification PASS");
  endtask
endinterface
