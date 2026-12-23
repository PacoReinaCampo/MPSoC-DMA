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

`timescale 1ns / 1ps

`include "uvm_macros.svh"
import uvm_pkg::*;
import peripheral_wb_pkg::*;
`include "peripheral_model.sv"

// Publish the virtual interface and start the UVM test with a free-running clock.
module peripheral_uvm_testbench;
  // Clock for the transfer interface.
  bit wb_clk_i;
  // Toggle the bus clock every five time units.
  always #5 begin : p_clock
    wb_clk_i = ~wb_clk_i;
  end

  // Share the clocked bus interface with the test components.
  peripheral_design_if u_bus (wb_clk_i);
  // Connect the design under test to the stimulus and response paths.
  peripheral_design u_dut (
    .wb_clk_i(u_bus.wb_clk_i),
    .wb_rst_i(u_bus.wb_rst_i),
    .wb_adr_i(u_bus.wb_adr_i),
    .wb_dat_i(u_bus.wb_dat_i),
    .wb_sel_i(u_bus.wb_sel_i),
    .wb_we_i (u_bus.wb_we_i),
    .wb_cyc_i(u_bus.wb_cyc_i),
    .wb_stb_i(u_bus.wb_stb_i),
    .wb_cti_i(u_bus.wb_cti_i),
    .wb_bte_i(u_bus.wb_bte_i),
    .wb_dat_o(u_bus.wb_dat_o),
    .wb_ack_o(u_bus.wb_ack_o),
    .wb_err_o(u_bus.wb_err_o),
    .wb_rty_o(u_bus.wb_rty_o)
  );

  // Start the test once the simulation begins.
  initial begin : p_run_test
    uvm_config_db#(virtual peripheral_design_if)::set(uvm_root::get(), "*", "vif", u_bus);
    $dumpfile("dump.vcd");
    $dumpvars(0, peripheral_uvm_testbench);
    run_test("peripheral_uvm_test");
  end
endmodule
