// Copyright (c) 2022-2023 by the author(s)
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
// Author(s):
// Paco Reina Campo <pacoreinacampo@queenfield.tech>

package lifecycle.dma.apb4

import chisel3._
import chiseltest._
import org.scalatest.flatspec.AnyFlatSpec

// Bus transactions advance the DUT only at the protocol's handshake edges.
final class BusTransactions(dut: PeripheralDesign, port: Int = 0) {
  private val bus = dut.io.bus(port)
  private val base = BigInt(0)

  def initialize(): Unit = {
    bus.psel.poke(false.B)
    bus.penable.poke(false.B)
    bus.paddr.poke(0.U)
    bus.pwrite.poke(false.B)
    bus.pwdata.poke(0.U)
    bus.pstrb.poke(0.U)
    bus.pprot.poke(0.U)
  }

  def read(offset: Int): BigInt = transfer(base + offset, 0, false, 0)

  def write(offset: Int, value: BigInt, lanes: Int = 15): Unit = {
    transfer(base + offset, value, true, lanes)
    ()
  }

  private def await(signal: Bool): Unit = {
    var elapsed = 0
    while (!signal.peek().litToBoolean && elapsed < 64) {
      dut.clock.step()
      elapsed += 1
    }
    signal.expect(true.B)
  }

  private def transfer(address: BigInt, value: BigInt, writing: Boolean, lanes: Int): BigInt = {
    bus.psel.poke(true.B)
    bus.penable.poke(false.B)
    bus.paddr.poke(address.U)
    bus.pwrite.poke(writing.B)
    bus.pwdata.poke(value.U)
    bus.pstrb.poke(lanes.U)
    dut.clock.step()
    bus.penable.poke(true.B)
    await(bus.pready)
    bus.pslverr.expect(false.B)
    val result = bus.prdata.peek().litValue
    dut.clock.step()
    bus.psel.poke(false.B)
    bus.penable.poke(false.B)
    result
  }

}

object PeripheralChecks {
  def design(): PeripheralDesign = new PeripheralDesign()

  def run(dut: PeripheralDesign): Unit = {
    val host = new BusTransactions(dut)
    (0 until 1).foreach(port => new BusTransactions(dut, port).initialize())
    dut.io.memoryRequest.ready.poke(false.B)
    dut.io.memoryResponse.valid.poke(false.B)
    dut.io.memoryResponse.bits.data.poke(0.U)
    dut.io.memoryResponse.bits.error.poke(false.B)
    dut.io.busReset.poke(true.B)
    dut.clock.step(2)
    dut.io.busReset.poke(false.B)

    host.write(0, 0x100)
    host.write(4, 0x200)
    host.write(8, 4)
    host.write(12, 1)
    dut.io.memoryRequest.valid.expect(true.B)
    dut.io.memoryRequest.bits.address.expect(0x100.U)
    dut.io.memoryRequest.ready.poke(true.B)
    dut.clock.step()
    dut.io.memoryRequest.ready.poke(false.B)
    dut.io.memoryResponse.bits.data.poke("h12345678".U)
    dut.io.memoryResponse.valid.poke(true.B)
    dut.clock.step()
    dut.io.memoryResponse.valid.poke(false.B)
    dut.io.memoryRequest.valid.expect(true.B)
    dut.io.memoryRequest.bits.address.expect(0x200.U)
    dut.io.memoryRequest.bits.data.expect("h12345678".U)
    dut.io.memoryRequest.bits.lanes.expect(15.U)
    dut.io.memoryRequest.ready.poke(true.B)
    dut.clock.step()
    dut.io.memoryResponse.valid.poke(true.B)
    dut.clock.step()
    dut.io.memoryResponse.valid.poke(false.B)
    assert(host.read(16) == 2)
    assert(host.read(24) == 0)
  }
}

class PeripheralTest extends AnyFlatSpec with ChiselScalatestTester {
  "The DMA APB4 peripheral" should "complete its reference transactions" in {
    test(PeripheralChecks.design())(PeripheralChecks.run)
  }
}
