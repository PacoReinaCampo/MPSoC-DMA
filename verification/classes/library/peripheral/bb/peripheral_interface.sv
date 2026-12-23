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
//              BackBone Bus Interface                        //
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
  input logic clk
);
  // Reset control for the transfer interface.
  logic        rst;
  logic [31:0] bb_addr_i;
  logic [31:0] bb_din_i;
  logic        bb_en_i;
  logic        bb_we_i;
  logic [31:0] bb_dout_o;

  // Assert reset and initialize the bus controls before the first transaction.
  task automatic reset_bus;
    rst       = 1'b1;
    bb_addr_i = 32'h0;
    bb_din_i  = 32'h0;
    bb_en_i   = 1'b0;
    bb_we_i   = 1'b0;
    repeat (3) @(negedge clk);
    rst = 1'b0;
    @(negedge clk);
  endtask

  // Drive a write transfer and capture its completion status.
  task automatic bus_write(input logic [31:0] addr,  // Address of the transfer.
                           input logic [31:0] data,  // Transfer payload.
                           output bit err  // Error status returned by the bus.
                             );
    @(negedge clk);
    bb_addr_i = addr;
    bb_din_i  = data;
    bb_en_i   = 1'b1;
    bb_we_i   = 1'b1;
    @(posedge clk);
    #1;
    err = 1'b0;
    @(negedge clk);
    bb_en_i = 1'b0;
    bb_we_i = 1'b0;
  endtask

  // Drive a read transfer and capture its returned data and status.
  task automatic bus_read(input logic [31:0] addr,  // Address of the transfer.
                          output logic [31:0] data,  // Transfer payload.
                          output bit err  // Error status returned by the bus.
                            );
    @(negedge clk);
    bb_addr_i = addr;
    bb_din_i  = 32'h0;
    bb_en_i   = 1'b1;
    bb_we_i   = 1'b0;
    @(posedge clk);
    #1;
    data = bb_dout_o;
    err  = 1'b0;
    @(negedge clk);
    bb_en_i = 1'b0;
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
    $fatal(1, "BB DMA poll timeout at %h", addr);
  endtask
endinterface
