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
//              Classes Peripheral Scoreboard                 //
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

// Check completed transactions against expected results.
class peripheral_scoreboard;
  // Mailbox connections between transaction processing stages.
  mailbox #(peripheral_transaction) monitor_to_scoreboard;
  int checked;
  int expected_total;

  // Initialize the scoreboard instance.
  function new(mailbox#(peripheral_transaction) monitor_to_scoreboard,  // Samples delivered for checking.
               int expected_total = 16  // Required transaction count.
                 );
    this.monitor_to_scoreboard = monitor_to_scoreboard;
    this.expected_total        = expected_total;
    this.checked               = 0;
  endfunction

  // Check the transactions delivered to the scoreboard.
  task run();
    // Transaction used for this step of the test.
    peripheral_transaction tr;
    while (checked < expected_total) begin
      monitor_to_scoreboard.get(tr);
      if (tr.err) $fatal(1, "AHB4 DMA unexpected bus error at %h", tr.addr);
      if (tr.check_data && tr.rdata !== tr.expected)
        $fatal(1, "AHB4 DMA mismatch at %h: got %h, expected %h", tr.addr, tr.rdata, tr.expected);
      checked++;
    end
    $display("AHB4 DMA classes verification PASS (%0d transactions)", checked);
  endtask
endclass
