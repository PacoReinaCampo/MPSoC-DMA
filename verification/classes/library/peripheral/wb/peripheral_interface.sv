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

interface peripheral_design_if (
  input logic wb_clk_i
);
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

  task automatic bus_write(input logic [31:0] addr, input logic [31:0] data, output bit err);
    int cyc;
    @(negedge wb_clk_i);
    wb_adr_i = addr;
    wb_dat_i = data;
    wb_sel_i = 4'hF;
    wb_we_i  = 1'b1;
    wb_cyc_i = 1'b1;
    wb_stb_i = 1'b1;
    err = 1'b0;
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

  task automatic bus_read(input logic [31:0] addr, output logic [31:0] data, output bit err);
    int cyc;
    @(negedge wb_clk_i);
    wb_adr_i = addr;
    wb_dat_i = 32'h0;
    wb_sel_i = 4'hF;
    wb_we_i  = 1'b0;
    wb_cyc_i = 1'b1;
    wb_stb_i = 1'b1;
    data = 32'h0;
    err = 1'b0;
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

  task automatic poll_done(input logic [31:0] addr, output logic [31:0] data, output bit err);
    int poll;
    data = 32'h0;
    err  = 1'b0;
    for (poll = 0; poll < 256; poll++) begin
      bus_read(addr, data, err);
      if (data[0] === 1'b1) return;
    end
    $fatal(1, "WB DMA poll timeout at %h", addr);
  endtask
endinterface
