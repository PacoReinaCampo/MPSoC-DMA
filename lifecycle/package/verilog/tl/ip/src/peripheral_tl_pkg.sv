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
//              Package                                                       //
//              Bus Functional Model                                          //
//              TileLink UL Bus Interface                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2019 by the author(s)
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

// Define constants and encodings shared by TileLink bus components.
package peripheral_tl_pkg;

  // Interface widths and sizing parameters.
  localparam TL_AW = 32;
  localparam TL_DW = 32;
  localparam TL_SRCW = 8;
  localparam TL_SINKW = 1;
  localparam TL_DBW = 4;
  localparam TL_SZW = 2;

  // Interface widths and sizing parameters.
  localparam TL_ADDR_WIDTH = 32;
  localparam TL_DATA_WIDTH = 32;
  localparam TL_MASK_WIDTH = TL_DATA_WIDTH / 8;
  localparam TL_SIZE_WIDTH = 2;
  localparam TL_SOURCE_WIDTH = 4;

  // Channel A Opcodes
  localparam [2:0] OPCODE_TL_A_PUT_FULL_DATA = 3'd0;
  localparam [2:0] OPCODE_TL_A_PUT_PARTIAL_DATA = 3'd1;
  localparam [2:0] OPCODE_TL_A_ARITHMETIC_DATA = 3'd2;
  localparam [2:0] OPCODE_TL_A_LOGICAL_DATA = 3'd3;
  localparam [2:0] OPCODE_TL_A_GET = 3'd4;
  localparam [2:0] OPCODE_TL_A_INTENT = 3'd5;
  localparam [2:0] OPCODE_TL_A_ACQUIRE_BLOCK = 3'd6;
  localparam [2:0] OPCODE_TL_A_ACQUIRE_PERM = 3'd7;

  // Channel D Opcodes
  localparam [2:0] OPCODE_TL_D_ACCESS_ACK = 3'd0;
  localparam [2:0] OPCODE_TL_D_ACCESS_ACK_DATA = 3'd1;
  localparam [2:0] OPCODE_TL_D_HINT_ACK = 3'd2;
  localparam [2:0] OPCODE_TL_D_GRANT = 3'd4;
  localparam [2:0] OPCODE_TL_D_GRANT_DATA = 3'd5;
  localparam [2:0] OPCODE_TL_D_RELEASE_ACK = 3'd6;

  // Transfer Size (2^size bytes)
  localparam [1:0] TL_SIZE_BYTE = 2'd0;
  localparam [1:0] TL_SIZE_HWORD = 2'd1;
  localparam [1:0] TL_SIZE_WORD = 2'd2;

endpackage
