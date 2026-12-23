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
//              AMBA4 AXI4-Lite Bus Interface                 //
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
  input logic aclk
);
  // Active-low reset and bus control signals.
  logic        aresetn;
  logic [31:0] awaddr;
  logic [ 2:0] awprot;
  logic        awvalid;
  logic        awready;
  logic [31:0] wdata;
  logic [ 3:0] wstrb;
  logic        wvalid;
  logic        wready;
  logic [ 1:0] bresp;
  logic        bvalid;
  logic        bready;
  logic [31:0] araddr;
  logic [ 2:0] arprot;
  logic        arvalid;
  logic        arready;
  logic [31:0] rdata;
  logic [ 1:0] rresp;
  logic        rvalid;
  logic        rready;

  // Assert reset and initialize the bus controls before the first transaction.
  task automatic reset_bus;
    aresetn = 1'b0;
    awaddr  = 32'h0;
    awprot  = 3'b000;
    awvalid = 1'b0;
    wdata   = 32'h0;
    wstrb   = 4'hF;
    wvalid  = 1'b0;
    bready  = 1'b0;
    araddr  = 32'h0;
    arprot  = 3'b000;
    arvalid = 1'b0;
    rready  = 1'b0;
    repeat (3) @(negedge aclk);
    aresetn = 1'b1;
    @(negedge aclk);
  endtask

  // Drive a write transfer and capture its completion status.
  task automatic bus_write(input logic [31:0] addr,  // Address of the transfer.
                           input logic [31:0] data,  // Transfer payload.
                           output bit err  // Error status returned by the bus.
                             );
    // Cycle count while waiting for the bus response.
    int cyc;
    @(negedge aclk);
    awaddr  = addr;
    awvalid = 1'b1;
    wdata   = data;
    wstrb   = 4'hF;
    wvalid  = 1'b1;
    bready  = 1'b1;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge aclk);
      #1;
      if (awready && wready) break;
    end
    @(negedge aclk);
    awvalid = 1'b0;
    wvalid  = 1'b0;
    err     = 1'b0;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge aclk);
      #1;
      if (bvalid) begin
        err = (bresp != 2'b00);
        break;
      end
    end
    @(negedge aclk);
    bready = 1'b0;
  endtask

  // Drive a read transfer and capture its returned data and status.
  task automatic bus_read(input logic [31:0] addr,  // Address of the transfer.
                          output logic [31:0] data,  // Transfer payload.
                          output bit err  // Error status returned by the bus.
                            );
    // Cycle count while waiting for the bus response.
    int cyc;
    @(negedge aclk);
    araddr  = addr;
    arvalid = 1'b1;
    rready  = 1'b1;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge aclk);
      #1;
      if (arready) break;
    end
    @(negedge aclk);
    arvalid = 1'b0;
    data    = 32'h0;
    err     = 1'b0;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge aclk);
      #1;
      if (rvalid) begin
        data = rdata;
        err  = (rresp != 2'b00);
        break;
      end
    end
    @(negedge aclk);
    rready = 1'b0;
  endtask

  // Run the bus transaction scenario and check the returned results.
  task automatic run;
    // AXI read data and handshake signals for the bus.
    logic [31:0] rdata;
    bit          err;
    int          poll;
    bit          done;

    reset_bus();

    // 1. Initialize Tile 0 local RAM (0x100..0x10C)
    bus_write(32'h0000_0100, 32'h1111_0001, err);
    if (err) $fatal(1, "AXI4 DMA mem0 write 0 error");
    bus_write(32'h0000_0104, 32'h2222_0002, err);
    if (err) $fatal(1, "AXI4 DMA mem0 write 1 error");
    bus_write(32'h0000_0108, 32'h3333_0003, err);
    if (err) $fatal(1, "AXI4 DMA mem0 write 2 error");
    bus_write(32'h0000_010C, 32'h4444_0004, err);
    if (err) $fatal(1, "AXI4 DMA mem0 write 3 error");

    bus_read(32'h0000_0100, rdata, err);
    if (err || rdata !== 32'h1111_0001) $fatal(1, "AXI4 DMA mem0 readback mismatch: got %h", rdata);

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
    if (!done) $fatal(1, "AXI4 DMA transfer timeout");

    // 4. Verify Tile 1 local RAM (0x220..0x22C)
    bus_read(32'h0000_0220, rdata, err);
    if (err || rdata !== 32'h1111_0001) $fatal(1, "AXI4 DMA mem1[0] mismatch: %h", rdata);
    bus_read(32'h0000_0224, rdata, err);
    if (err || rdata !== 32'h2222_0002) $fatal(1, "AXI4 DMA mem1[1] mismatch: %h", rdata);
    bus_read(32'h0000_0228, rdata, err);
    if (err || rdata !== 32'h3333_0003) $fatal(1, "AXI4 DMA mem1[2] mismatch: %h", rdata);
    bus_read(32'h0000_022C, rdata, err);
    if (err || rdata !== 32'h4444_0004) $fatal(1, "AXI4 DMA mem1[3] mismatch: %h", rdata);

    $display("AXI4 DMA tasks verification PASS");
  endtask
endinterface
