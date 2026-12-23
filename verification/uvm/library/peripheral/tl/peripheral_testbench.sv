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
//              UVM Peripheral Testbench                      //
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

`timescale 1ns / 1ps

`include "uvm_macros.svh"
import uvm_pkg::*;
import peripheral_tl_pkg::*;
`include "peripheral_model.sv"

// Publish the virtual interface and start the UVM test with a free-running clock.
module peripheral_uvm_testbench;
  // Clock for the transfer interface.
  bit clk;
  // Toggle the bus clock every five time units.
  always #5 begin : p_clock
    clk = ~clk;
  end

  // Share the clocked bus interface with the test components.
  peripheral_design_if u_bus (clk);
  // Connect the design under test to the stimulus and response paths.
  peripheral_design u_dut (
    .clk      (u_bus.clk),
    .rst      (u_bus.rst),
    .a_opcode (u_bus.a_opcode),
    .a_param  (u_bus.a_param),
    .a_size   (u_bus.a_size),
    .a_source (u_bus.a_source),
    .a_address(u_bus.a_address),
    .a_mask   (u_bus.a_mask),
    .a_data   (u_bus.a_data),
    .a_corrupt(u_bus.a_corrupt),
    .a_valid  (u_bus.a_valid),
    .a_ready  (u_bus.a_ready),
    .d_opcode (u_bus.d_opcode),
    .d_param  (u_bus.d_param),
    .d_size   (u_bus.d_size),
    .d_source (u_bus.d_source),
    .d_sink   (u_bus.d_sink),
    .d_denied (u_bus.d_denied),
    .d_data   (u_bus.d_data),
    .d_corrupt(u_bus.d_corrupt),
    .d_valid  (u_bus.d_valid),
    .d_ready  (u_bus.d_ready)
  );

  // Start the test once the simulation begins.
  initial begin : p_run_test
    uvm_config_db#(virtual peripheral_design_if)::set(uvm_root::get(), "*", "vif", u_bus);
    $dumpfile("dump.vcd");
    $dumpvars(0, peripheral_uvm_testbench);
    run_test("peripheral_uvm_test");
  end
endmodule
