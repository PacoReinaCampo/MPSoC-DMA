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
//              Classes Peripheral Agent                      //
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

// Combine the driver, monitor and stimulus source for one verification interface.
class peripheral_agent;
  // Transaction generator, driver and monitor handles.
  peripheral_generator generator;
  peripheral_driver    driver;
  peripheral_monitor   monitor;

  // Mailbox connections between transaction processing stages.
  mailbox #(peripheral_transaction) gen2drv;
  mailbox #(peripheral_transaction) drv2mon;

  // Initialize the agent instance.
  function new(virtual peripheral_design_if vif,  // Virtual interface to the design under test.
               mailbox#(peripheral_transaction) mon2sb  // Samples delivered to the scoreboard.
                 );
    gen2drv   = new();
    drv2mon   = new();
    generator = new(gen2drv);
    driver    = new(gen2drv, drv2mon, vif);
    monitor   = new(drv2mon, mon2sb);
  endfunction

  // Start the transaction processing components concurrently.
  task run();
    // Run the verification workers concurrently.
    fork : blk_run_components
      generator.run();
      driver.run();
      monitor.run();
    join_none
  endtask
endclass
