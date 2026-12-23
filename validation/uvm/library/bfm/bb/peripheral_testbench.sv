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
//              MPSoC-NoC Verification Template                               //
//              UVM BFM Testbench                                             //
//              openMSP430 BackBone Bus Interface                             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2022-2025 by the author(s)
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

`include "uvm_macros.svh"
import uvm_pkg::*;

`include "peripheral_model.sv"

// Publish the virtual interface and start the UVM test with a free-running clock.
module peripheral_uvm_testbench;
  // Clock for the transfer interface.
  bit mclk;

  // Toggle the bus clock every five time units.
  always #5 begin : p_clock
    mclk = ~mclk;
  end

  // Share the clocked bus interface with the test components.
  peripheral_design_if u_bus (mclk);

  // Connect the design under test to the stimulus and response paths.
  peripheral_design #(
    .BASE_ADDR(BB_BASE_ADDR)
  ) u_dut (
    .per_dout(u_bus.per_dout),
    .mclk    (u_bus.mclk),
    .per_addr(u_bus.per_addr),
    .per_din (u_bus.per_din),
    .per_en  (u_bus.per_en),
    .per_we  (u_bus.per_we),
    .puc_rst (u_bus.puc_rst)
  );

  // Start the test once the simulation begins.
  initial begin : p_run_test
    uvm_config_db#(virtual peripheral_design_if)::set(uvm_root::get(), "*", "vif", u_bus);
    $dumpfile("dump.vcd");
    $dumpvars(0, peripheral_uvm_testbench);
    run_test("peripheral_uvm_test");
  end
endmodule
