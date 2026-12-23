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
//              Classes Peripheral Interface                  //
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

  // Poll transfer status until completion or the polling limit.
  task automatic poll_done(input logic [31:0] addr,  // Address of the transfer.
                           output logic [31:0] data,  // Transfer payload.
                           output bit err  // Error status returned by the bus.
                             );
    // Count of status reads while waiting for completion.
    int poll;
    data = 32'h0;
    err  = 1'b0;
    for (poll = 0; poll < 256; poll++) begin
      bus_read(addr, data, err);
      if (data[0] === 1'b1) return;
    end
    $fatal(1, "AXI4 DMA poll timeout at %h", addr);
  endtask
endinterface
