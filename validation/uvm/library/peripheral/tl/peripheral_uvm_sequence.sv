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
//              UVM Peripheral Sequence                       //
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

// Supply the ordered transactions for the test scenario.
class peripheral_uvm_sequence extends uvm_sequence #(peripheral_uvm_sequence_item);
  `uvm_object_utils(peripheral_uvm_sequence)

  // Initialize the UVM sequence instance.
  function new(
  // Object name passed to the UVM base class.
               string name = "peripheral_uvm_sequence");
    super.new(name);
  endfunction

  // Send one transaction through the sequencer with its expected result.
  task automatic issue(peripheral_uvm_sequence_item::operation_t op,  // Selected transaction operation.
                       bit [31:0] addr,  // Address of the transfer.
                       bit [31:0] data,  // Transfer payload.
                       bit check = 1'b0,  // Enable read data checking.
                       bit [31:0] exp = 32'h0  // Expected read value.
                         );
    // Request data for the current transaction.
    peripheral_uvm_sequence_item req;
    req = peripheral_uvm_sequence_item::type_id::create("req");
    start_item(req);
    req.op         = op;
    req.addr       = addr;
    req.wdata      = data;
    req.check_data = check;
    req.expected   = exp;
    finish_item(req);
  endtask

  // Issue the ordered stimulus items for this sequence.
  task body();
    // 1. Initialize Tile 0 local RAM
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0100, 32'h1111_0001);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0104, 32'h2222_0002);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0108, 32'h3333_0003);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_010C, 32'h4444_0004);
    issue(peripheral_uvm_sequence_item::OPCODE_READ, 32'h0000_0100, 32'h0, 1'b1, 32'h1111_0001);

    // 2. Program DMA Entry 0 for L2R transfer
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0000, 32'h0000_0000);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0004, 32'h0000_0004);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0008, 32'h0000_0001);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_000C, 32'h0000_0020);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0010, 32'h0000_0000);
    issue(peripheral_uvm_sequence_item::OPCODE_WRITE, 32'h0000_0014, 32'h0000_0001);

    // 3. Poll DMA done
    issue(peripheral_uvm_sequence_item::OPCODE_POLL, 32'h0000_0014, 32'h0, 1'b1, 32'h0000_0001);

    // 4. Verify Tile 1 local RAM
    issue(peripheral_uvm_sequence_item::OPCODE_READ, 32'h0000_0220, 32'h0, 1'b1, 32'h1111_0001);
    issue(peripheral_uvm_sequence_item::OPCODE_READ, 32'h0000_0224, 32'h0, 1'b1, 32'h2222_0002);
    issue(peripheral_uvm_sequence_item::OPCODE_READ, 32'h0000_0228, 32'h0, 1'b1, 32'h3333_0003);
    issue(peripheral_uvm_sequence_item::OPCODE_READ, 32'h0000_022C, 32'h0, 1'b1, 32'h4444_0004);
  endtask
endclass
