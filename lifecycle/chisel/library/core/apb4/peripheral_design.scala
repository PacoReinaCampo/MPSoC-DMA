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
import chisel3.util._

// Normalize each bus beat into a byte-masked access to the peripheral.
class RegisterAccess extends Bundle {
  val active = Output(Bool())
  val commit = Output(Bool())
  val write = Output(Bool())
  val address = Output(UInt(32.W))
  val data = Output(UInt(32.W))
  val lanes = Output(UInt(4.W))
  val readData = Input(UInt(32.W))
  val response = Input(UInt(2.W))
}

object ByteLanes {
  def mask(lanes: UInt): UInt = Cat((3 to 0 by -1).map(lane => Fill(8, lanes(lane))))

  def aligned(address: UInt, size: UInt): Bool =
    size === 0.U || (size === 1.U && !address(0)) ||
      (size === 2.U && address(1, 0) === 0.U)

  def select(address: UInt, size: UInt): UInt = {
    val lanes = MuxLookup(size, 0.U(4.W))(Seq(0.U -> 1.U, 1.U -> 3.U, 2.U -> 15.U))
    (lanes << address(1, 0))(3, 0)
  }
}

class BusPort() extends Bundle {
  val psel = Input(Bool())
  val penable = Input(Bool())
  val paddr = Input(UInt(32.W))
  val pwrite = Input(Bool())
  val pwdata = Input(UInt(32.W))
  val pstrb = Input(UInt(4.W))
  val pprot = Input(UInt(3.W))
  val pready = Output(Bool())
  val prdata = Output(UInt(32.W))
  val pslverr = Output(Bool())
}

// A single protocol endpoint. Chisel reset clears pending bus transactions.
class BusAdapter(waitStates: Int = 0) extends Module {
  require(waitStates >= 0)
  val io = IO(new Bundle {
    val bus = new BusPort()
    val register = new RegisterAccess
  })
  // Capture SETUP and require controls to remain stable through ACCESS.
  val setup = RegInit(false.B)
  val saved = Reg(UInt(72.W))
  val waitCount = RegInit(0.U(math.max(1, log2Ceil(waitStates + 1)).W))
  val controls = Cat(io.bus.paddr, io.bus.pwrite, io.bus.pwdata, io.bus.pstrb, io.bus.pprot)
  val selected = io.bus.psel && !reset.asBool
  val access = selected && io.bus.penable && waitCount === 0.U
  val valid = setup && saved === controls && ByteLanes.aligned(io.bus.paddr, 2.U) &&
    (io.bus.pwrite || io.bus.pstrb === 0.U)

  when(!selected) {
    setup := false.B
    waitCount := 0.U
  }.elsewhen(!io.bus.penable) {
    setup := true.B
    saved := controls
    waitCount := waitStates.U
  }.elsewhen(waitCount =/= 0.U) {
    waitCount := waitCount - 1.U
  }.otherwise {
    setup := false.B
  }

  io.register.active := access && valid
  io.register.commit := io.register.active && io.register.response === 0.U
  io.register.write := io.bus.pwrite
  io.register.address := io.bus.paddr
  io.register.data := io.bus.pwdata
  io.register.lanes := Mux(io.bus.pwrite, io.bus.pstrb, 15.U)
  io.bus.pready := access
  io.bus.pslverr := access && (!valid || io.register.response =/= 0.U)
  io.bus.prdata := Mux(access && valid && !io.bus.pwrite && !io.bus.pslverr, io.register.readData, 0.U)
}

// Bus reset clears protocol and peripheral state. RAM contents survive bus reset.
class PeripheralDesign(baseAddress: BigInt = 0, waitStates: Int = 0) extends Module {
  require(baseAddress >= 0 && baseAddress % 4 == 0 && baseAddress < BigInt("4294967296"))
  val io = IO(new Bundle {
    val busReset = Input(Bool())
    val bus = Vec(1, new BusPort())
    val memoryRequest = Decoupled(new Bundle {
      val write = Bool()
      val address = UInt(32.W)
      val data = UInt(32.W)
      val lanes = UInt(4.W)
    })
    val memoryResponse = Flipped(Decoupled(new Bundle {
      val data = UInt(32.W)
      val error = Bool()
    }))
    val irq = Output(Bool())
  })

  val activeReset = reset.asBool || io.busReset
  val adapters = Seq.fill(1)(withReset(activeReset) { Module(new BusAdapter(waitStates)) })
  for (port <- 0 until 1) {
    adapters(port).io.bus <> io.bus(port)
  }

  withReset(activeReset) {
    val idle :: readRequest :: readResponse :: writeRequest :: writeResponse :: Nil = Enum(5)
    val phase = RegInit(idle)
    val source = RegInit(0.U(32.W))
    val destination = RegInit(0.U(32.W))
    val length = RegInit(0.U(32.W))
    val remaining = RegInit(0.U(32.W))
    val fault = RegInit(0.U(32.W))
    val sourceCursor = RegInit(0.U(32.W))
    val destinationCursor = RegInit(0.U(32.W))
    val writeData = RegInit(0.U(32.W))
    val done = RegInit(false.B)
    val failed = RegInit(false.B)
    val reverse = RegInit(false.B)
    val irqEnable = RegInit(0.U(2.W))

    val busy = phase =/= idle
    val writing = phase === writeRequest
    val cursor = Mux(writing, destinationCursor, sourceCursor)
    val wordLane = Mux(reverse, 3.U, 0.U)
    val wholeWord = remaining >= 4.U && sourceCursor(1, 0) === wordLane &&
      destinationCursor(1, 0) === wordLane
    val amount = Mux(wholeWord, 4.U, 1.U)
    def fail(address: UInt): Unit = {
      failed := true.B
      fault := address
      phase := idle
    }

    io.irq := (irqEnable & Cat(failed, done)).orR
    io.memoryRequest.valid := phase === readRequest || writing
    io.memoryRequest.bits.write := writing
    io.memoryRequest.bits.address := Mux(io.memoryRequest.valid, Cat(cursor(31, 2), 0.U(2.W)), 0.U)
    io.memoryRequest.bits.data := Mux(writing, writeData, 0.U)
    io.memoryRequest.bits.lanes := Mux(writing, Mux(wholeWord, 15.U, (1.U << cursor(1, 0))(3, 0)), 0.U)
    io.memoryResponse.ready := phase === readResponse || phase === writeResponse

    when(io.memoryRequest.fire) {
      phase := Mux(writing, writeResponse, readResponse)
    }
    when(io.memoryResponse.fire) {
      when(phase === readResponse) {
        when(io.memoryResponse.bits.error) {
          fail(sourceCursor)
        }.otherwise {
          val byte = (io.memoryResponse.bits.data >> Cat(sourceCursor(1, 0), 0.U(3.W)))(7, 0)
          writeData := Mux(wholeWord, io.memoryResponse.bits.data,
            byte << Cat(destinationCursor(1, 0), 0.U(3.W)))
          phase := writeRequest
        }
      }.elsewhen(io.memoryResponse.bits.error) {
        fail(destinationCursor)
      }.otherwise {
        remaining := remaining - amount
        when(remaining === amount) {
          done := true.B
          phase := idle
        }.otherwise {
          sourceCursor := Mux(reverse, sourceCursor - amount, sourceCursor + amount)
          destinationCursor := Mux(reverse, destinationCursor - amount, destinationCursor + amount)
          phase := readRequest
        }
      }
    }

    for (port <- (0 until 1).reverse) {
      val access = adapters(port).io.register
      val address = access.address
      val offset = (address - baseAddress.U(32.W)) & "hfffffffc".U
      val mask = ByteLanes.mask(access.lanes)
      val maskedData = access.data & mask
      val write = access.commit && access.write && mask.orR
      def merge(value: UInt): UInt = (value.pad(32) & ~mask) | maskedData
      def outside(window: BigInt): Bool = {
        require(baseAddress + window <= BigInt("4294967296"))
        address < baseAddress.U || offset >= window.U
      }

      val start = offset === 12.U && maskedData(0)
      val blocked = busy && (offset < 12.U || start)
      val readonly = offset === 24.U || offset === 28.U
      val value = MuxLookup(offset, 0.U(32.W))(Seq(
        0.U -> source, 4.U -> destination, 8.U -> length, 16.U -> Cat(failed, done, busy),
        20.U -> irqEnable, 24.U -> remaining, 28.U -> fault
      ))
      access.readData := value & mask
      access.response := Mux(outside(32), 3.U,
        Mux(access.write && mask.orR && (blocked || readonly), 2.U, 0.U))

      when(write) {
        switch(offset) {
          is(0.U) { source := merge(source) }
          is(4.U) { destination := merge(destination) }
          is(8.U) { length := merge(length) }
          is(12.U) {
            when(start) {
              val sourceEnd = source +& length
              val destinationEnd = destination +& length
              val backwards = destination > source && destination < sourceEnd
              val tail = Mux(backwards, length - 1.U, 0.U)
              remaining := length
              fault := 0.U
              done := false.B
              failed := false.B
              when(length === 0.U) {
                done := true.B
              }.elsewhen(sourceEnd > (BigInt(1) << 32).U) {
                fail(source)
              }.elsewhen(destinationEnd > (BigInt(1) << 32).U) {
                fail(destination)
              }.otherwise {
                reverse := backwards
                sourceCursor := source + tail
                destinationCursor := destination + tail
                phase := readRequest
              }
            }
          }
          is(16.U) {
            when(maskedData(1)) { done := false.B }
            when(maskedData(2)) { failed := false.B }
          }
          is(20.U) { irqEnable := merge(irqEnable)(1, 0) }
        }
      }
    }
  }
}
