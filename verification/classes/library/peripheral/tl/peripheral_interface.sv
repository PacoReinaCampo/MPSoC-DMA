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
//              TileLink Bus Interface                        //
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

interface peripheral_design_if (
  input logic clk
);
  logic               rst;
  logic [        2:0] a_opcode;
  logic [        2:0] a_param;
  logic [ TL_SZW-1:0] a_size;
  logic [TL_SRCW-1:0] a_source;
  logic [       31:0] a_address;
  logic [ TL_DBW-1:0] a_mask;
  logic [       31:0] a_data;
  logic               a_corrupt;
  logic               a_valid;
  logic               a_ready;
  logic [        2:0] d_opcode;
  logic [        2:0] d_param;
  logic [ TL_SZW-1:0] d_size;
  logic [TL_SRCW-1:0] d_source;
  logic               d_sink;
  logic               d_denied;
  logic [       31:0] d_data;
  logic               d_corrupt;
  logic               d_valid;
  logic               d_ready;

  task automatic reset_bus;
    rst       = 1'b1;
    a_opcode  = 3'd0;
    a_param   = 3'd0;
    a_size    = TL_SIZE_WORD;
    a_source  = {TL_SRCW{1'b0}};
    a_address = 32'h0;
    a_mask    = 4'hF;
    a_data    = 32'h0;
    a_corrupt = 1'b0;
    a_valid   = 1'b0;
    d_ready   = 1'b0;
    repeat (3) @(negedge clk);
    rst = 1'b0;
    @(negedge clk);
  endtask

  task automatic bus_write(input logic [31:0] addr, input logic [31:0] data, output bit err);
    int cyc;
    @(negedge clk);
    a_opcode  = TL_A_PUT_FULL_DATA;
    a_param   = 3'd0;
    a_size    = TL_SIZE_WORD;
    a_source  = {TL_SRCW{1'b0}};
    a_address = addr;
    a_mask    = 4'hF;
    a_data    = data;
    a_corrupt = 1'b0;
    a_valid   = 1'b1;
    d_ready   = 1'b1;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge clk);
      #1;
      if (a_ready) break;
    end
    @(negedge clk);
    a_valid = 1'b0;
    err = 1'b0;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge clk);
      #1;
      if (d_valid) begin
        err = d_denied;
        break;
      end
    end
    @(negedge clk);
    d_ready = 1'b0;
  endtask

  task automatic bus_read(input logic [31:0] addr, output logic [31:0] data, output bit err);
    int cyc;
    @(negedge clk);
    a_opcode  = TL_A_GET;
    a_param   = 3'd0;
    a_size    = TL_SIZE_WORD;
    a_source  = {TL_SRCW{1'b0}};
    a_address = addr;
    a_mask    = 4'hF;
    a_data    = 32'h0;
    a_corrupt = 1'b0;
    a_valid   = 1'b1;
    d_ready   = 1'b1;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge clk);
      #1;
      if (a_ready) break;
    end
    @(negedge clk);
    a_valid = 1'b0;
    data = 32'h0;
    err  = 1'b0;
    for (cyc = 0; cyc < 32; cyc++) begin
      @(posedge clk);
      #1;
      if (d_valid) begin
        data = d_data;
        err  = d_denied;
        break;
      end
    end
    @(negedge clk);
    d_ready = 1'b0;
  endtask

  task automatic poll_done(input logic [31:0] addr, output logic [31:0] data, output bit err);
    int poll;
    data = 32'h0;
    err  = 1'b0;
    for (poll = 0; poll < 256; poll++) begin
      bus_read(addr, data, err);
      if (data[0] === 1'b1) return;
    end
    $fatal(1, "TL DMA poll timeout at %h", addr);
  endtask
endinterface
