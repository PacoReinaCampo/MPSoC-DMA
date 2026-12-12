// Copyright (c) 2020-2024 by the author(s)
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
// Author(s):
// Paco Reina Campo <pacoreinacampo@queenfield.tech>

import tl.peripheral_design;

public final class peripheral_tl_test {
  private static final long BASE = 0;
  private final peripheral_design core = new peripheral_design();
  private final peripheral_design.Bus bus = new peripheral_design.Bus(core, 4);

  private static void check(boolean outcome, String description) {
    if (!outcome) {
      throw new AssertionError(description);
    }
  }

  private long transfer(long address, boolean write, long value, int strobe) {
    return transfer(bus, address, write, value, strobe);
  }

  private static long transfer(peripheral_design.Bus bus, long address, boolean write, long value, int strobe) {
    peripheral_design.Bus.Request request = new peripheral_design.Bus.Request();
    request.valid = true;
    request.opcode = write ? (strobe == 15 ? 0 : 1) : 4;
    request.mask = strobe;
    request.address = address;
    request.data = value;
    request.source = 3;
    check(bus.tick(request, false).ready, "TileLink A handshake");
    request.valid = false;
    peripheral_design.Bus.Output stalled = bus.tick(request, false);
    request.responseReady = true;
    peripheral_design.Bus.Output reply = bus.tick(request, false);
    check(reply.valid && !reply.denied && reply.source == 3 && reply.opcode == (write ? 0 : 1),
        "TileLink D metadata");
    check(stalled.valid && stalled.data == reply.data, "TileLink D backpressure");
    return reply.data;
  }

  private long read(long offset) {
    return transfer(BASE + offset, false, 0, 15);
  }

  private void write(long offset, long data) {
    transfer(BASE + offset, true, data, 15);
  }

  private void idle(int cycles) {
    for (int i = 0; i < cycles; i++) {
      bus.tick(new peripheral_design.Bus.Request(), false);
    }
  }

  private void certify() {
    write(0, 0x100);
    write(4, 0x200);
    write(8, 4);
    write(12, 1);
    check(core.requestValid() && core.requestAddress() == 0x100, "DMA source request");
    core.memory(true, false, 0, false);
    idle(1);
    core.memory(false, true, 0x12345678L, false);
    idle(1);
    check(core.requestWrite() && core.requestAddress() == 0x200 &&
        core.requestData() == 0x12345678L && core.requestStrobe() == 15, "DMA destination request");
    core.memory(true, false, 0, false);
    idle(1);
    core.memory(false, true, 0, false);
    idle(1);
    core.memory(false, false, 0, false);
    check(read(16) == 2 && read(24) == 0, "DMA completion and byte count");
  }

  public static void main(String[] args) {
    new peripheral_tl_test().certify();
    System.out.println("DMA TL certification passed");
  }
}
