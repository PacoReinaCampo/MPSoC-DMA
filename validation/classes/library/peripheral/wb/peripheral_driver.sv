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
//              Classes Peripheral Driver                     //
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

// Apply transactions to the test interface and collect the resulting responses.
class peripheral_driver;
  // Virtual interface used to access the test signals.
  virtual peripheral_design_if vif;
  mailbox #(peripheral_transaction) generator_to_driver;
  mailbox #(peripheral_transaction) driver_to_monitor;

  // Initialize the driver instance.
  function new(mailbox#(peripheral_transaction) generator_to_driver,  // Stimulus mailbox for the driver.
               mailbox#(peripheral_transaction) driver_to_monitor,  // Completed transactions from the driver.
               virtual peripheral_design_if vif  // Virtual interface to the design under test.
                 );
    this.generator_to_driver = generator_to_driver;
    this.driver_to_monitor   = driver_to_monitor;
    this.vif                 = vif;
  endfunction

  // Drive each transaction on the bus interface.
  task run();
    // Transaction used for this step of the test.
    peripheral_transaction        tr;
    logic                  [31:0] rdata;
    bit                           err;
    forever begin
      generator_to_driver.get(tr);
      if (tr.op == peripheral_transaction::OPCODE_WRITE) begin
        vif.bus_write(tr.addr, tr.wdata, err);
        tr.err = err;
      end else if (tr.op == peripheral_transaction::OPCODE_READ) begin
        vif.bus_read(tr.addr, rdata, err);
        tr.rdata = rdata;
        tr.err   = err;
      end else begin
        vif.poll_done(tr.addr, rdata, err);
        tr.rdata = rdata;
        tr.err   = err;
      end
      driver_to_monitor.put(tr);
    end
  endtask
endclass
