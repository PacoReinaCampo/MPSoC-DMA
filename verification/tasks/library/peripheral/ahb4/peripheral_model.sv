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
//              AMBA4 AHB-Lite Bus Interface                  //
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
  // Clock for bus transactions.
  input logic hclk
);
  // Active-low reset and bus control signals.
  logic        hresetn;
  logic        hsel;
  logic [31:0] haddr;
  logic [31:0] hwdata;
  logic        hwrite;
  logic [ 2:0] hsize;
  logic [ 2:0] hburst;
  logic [ 3:0] hprot;
  logic [ 1:0] htrans;
  logic        hmastlock;
  logic [31:0] hrdata;
  logic        hready;
  logic        hresp;

  // Assert reset and initialize the bus controls before the first transaction.
  task automatic reset_bus;
    hresetn   = 1'b0;
    hsel      = 1'b0;
    haddr     = 32'h0;
    hwdata    = 32'h0;
    hwrite    = 1'b0;
    hsize     = 3'b010;
    hburst    = 3'b000;
    hprot     = 4'b0011;
    htrans    = 2'b00;
    hmastlock = 1'b0;
    repeat (3) @(negedge hclk);
    hresetn = 1'b1;
    @(negedge hclk);
  endtask

  // Drive a write transfer and capture its completion status.
  task automatic bus_write(input logic [31:0] addr,  // Address of the transfer.
                           input logic [31:0] data,  // Transfer payload.
                           output bit err  // Error status returned by the bus.
                             );
    @(negedge hclk);
    hsel   = 1'b1;
    haddr  = addr;
    hwrite = 1'b1;
    htrans = 2'b10;
    @(posedge hclk);
    @(negedge hclk);
    hsel   = 1'b0;
    htrans = 2'b00;
    hwdata = data;
    @(posedge hclk);
    #1;
    err = hresp;
    @(negedge hclk);
    hwrite = 1'b0;
  endtask

  // Drive a read transfer and capture its returned data and status.
  task automatic bus_read(input logic [31:0] addr,  // Address of the transfer.
                          output logic [31:0] data,  // Transfer payload.
                          output bit err  // Error status returned by the bus.
                            );
    @(negedge hclk);
    hsel   = 1'b1;
    haddr  = addr;
    hwrite = 1'b0;
    htrans = 2'b10;
    @(posedge hclk);
    @(negedge hclk);
    hsel   = 1'b0;
    htrans = 2'b00;
    @(posedge hclk);
    #1;
    data = hrdata;
    err  = hresp;
  endtask

  // Run the bus transaction scenario and check the returned results.
  task automatic run;
    // AHB read data and handshake signals for the bus.
    logic [31:0] rdata;
    bit          err;
    int          poll;
    bit          done;

    reset_bus();

    // 1. Initialize Tile 0 local RAM (0x100..0x10C)
    bus_write(32'h0000_0100, 32'h1111_0001, err);
    if (err) $fatal(1, "AHB4 DMA mem0 write 0 error");
    bus_write(32'h0000_0104, 32'h2222_0002, err);
    if (err) $fatal(1, "AHB4 DMA mem0 write 1 error");
    bus_write(32'h0000_0108, 32'h3333_0003, err);
    if (err) $fatal(1, "AHB4 DMA mem0 write 2 error");
    bus_write(32'h0000_010C, 32'h4444_0004, err);
    if (err) $fatal(1, "AHB4 DMA mem0 write 3 error");

    bus_read(32'h0000_0100, rdata, err);
    if (err || rdata !== 32'h1111_0001) $fatal(1, "AHB4 DMA mem0 readback mismatch: got %h", rdata);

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
    if (!done) $fatal(1, "AHB4 DMA transfer timeout");

    // 4. Verify Tile 1 local RAM (0x220..0x22C)
    bus_read(32'h0000_0220, rdata, err);
    if (err || rdata !== 32'h1111_0001) $fatal(1, "AHB4 DMA mem1[0] mismatch: %h", rdata);
    bus_read(32'h0000_0224, rdata, err);
    if (err || rdata !== 32'h2222_0002) $fatal(1, "AHB4 DMA mem1[1] mismatch: %h", rdata);
    bus_read(32'h0000_0228, rdata, err);
    if (err || rdata !== 32'h3333_0003) $fatal(1, "AHB4 DMA mem1[2] mismatch: %h", rdata);
    bus_read(32'h0000_022C, rdata, err);
    if (err || rdata !== 32'h4444_0004) $fatal(1, "AHB4 DMA mem1[3] mismatch: %h", rdata);

    $display("AHB4 DMA tasks verification PASS");
  endtask
endinterface
