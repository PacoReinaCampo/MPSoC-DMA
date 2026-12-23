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
//              Classes Peripheral Generator                  //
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

// Construct transactions for the driver mailbox.
class peripheral_generator;
  // Mailbox connections between transaction processing stages.
  mailbox #(peripheral_transaction) generator_to_driver;

  // Initialize the generator instance.
  function new(
  // Mailbox carrying generated transactions.
               mailbox#(peripheral_transaction) generator_to_driver);
    this.generator_to_driver = generator_to_driver;
  endfunction

  // Queue an operation with its payload and optional expected result.
  task automatic push(peripheral_transaction::operation_t op,  // Selected transaction operation.
                      bit [31:0] addr,  // Address of the transfer.
                      bit [31:0] data,  // Transfer payload.
                      bit check = 1'b0,  // Enable read data checking.
                      bit [31:0] exp = 32'h0  // Expected read value.
                        );
    // Transaction used for this step of the test.
    peripheral_transaction tr = new();
    tr.op         = op;
    tr.addr       = addr;
    tr.wdata      = data;
    tr.check_data = check;
    tr.expected   = exp;
    generator_to_driver.put(tr);
  endtask

  // Send the stimulus sequence to the driver.
  task run();
    // 1. Initialize Tile 0 local RAM
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0100, 32'h1111_0001);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0104, 32'h2222_0002);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0108, 32'h3333_0003);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_010C, 32'h4444_0004);
    push(peripheral_transaction::OPCODE_READ, 32'h0000_0100, 32'h0, 1'b1, 32'h1111_0001);

    // 2. Program DMA Entry 0 for L2R transfer
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0000, 32'h0000_0000);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0004, 32'h0000_0004);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0008, 32'h0000_0001);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_000C, 32'h0000_0020);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0010, 32'h0000_0000);
    push(peripheral_transaction::OPCODE_WRITE, 32'h0000_0014, 32'h0000_0001);

    // 3. Poll DMA done
    push(peripheral_transaction::OPCODE_POLL, 32'h0000_0014, 32'h0, 1'b1, 32'h0000_0001);

    // 4. Verify Tile 1 local RAM
    push(peripheral_transaction::OPCODE_READ, 32'h0000_0220, 32'h0, 1'b1, 32'h1111_0001);
    push(peripheral_transaction::OPCODE_READ, 32'h0000_0224, 32'h0, 1'b1, 32'h2222_0002);
    push(peripheral_transaction::OPCODE_READ, 32'h0000_0228, 32'h0, 1'b1, 32'h3333_0003);
    push(peripheral_transaction::OPCODE_READ, 32'h0000_022C, 32'h0, 1'b1, 32'h4444_0004);
  endtask
endclass
