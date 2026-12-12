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

package lifecycle.dma.axi4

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

class BusPort(val idWidth: Int = 4) extends Bundle {
  val awvalid = Input(Bool())
  val awaddr = Input(UInt(32.W))
  val awlen = Input(UInt(8.W))
  val awsize = Input(UInt(3.W))
  val awburst = Input(UInt(2.W))
  val awid = Input(UInt(idWidth.W))
  val awlock = Input(Bool())
  val wvalid = Input(Bool())
  val wdata = Input(UInt(32.W))
  val wstrb = Input(UInt(4.W))
  val wlast = Input(Bool())
  val bready = Input(Bool())
  val arvalid = Input(Bool())
  val araddr = Input(UInt(32.W))
  val arlen = Input(UInt(8.W))
  val arsize = Input(UInt(3.W))
  val arburst = Input(UInt(2.W))
  val arid = Input(UInt(idWidth.W))
  val arlock = Input(Bool())
  val rready = Input(Bool())
  val awready = Output(Bool())
  val wready = Output(Bool())
  val bvalid = Output(Bool())
  val bresp = Output(UInt(2.W))
  val bid = Output(UInt(idWidth.W))
  val arready = Output(Bool())
  val rvalid = Output(Bool())
  val rdata = Output(UInt(32.W))
  val rresp = Output(UInt(2.W))
  val rid = Output(UInt(idWidth.W))
  val rlast = Output(Bool())
}

// A single protocol endpoint. Chisel reset clears pending bus transactions.
class BusAdapter(idWidth: Int = 4) extends Module {
  require(idWidth >= 1 && idWidth <= 16)
  val io = IO(new Bundle {
    val bus = new BusPort(idWidth)
    val register = new RegisterAccess
  })
  // Store one descriptor per direction and an independent W beat.
  class Descriptor extends Bundle {
    val address = UInt(32.W)
    val remaining = UInt(8.W)
    val size = UInt(3.W)
    val burst = UInt(2.W)
    val id = UInt(idWidth.W)
    val wrapMask = UInt(32.W)
    val invalid = Bool()
  }

  def initialize(desc: Descriptor, address: UInt, length: UInt, size: UInt,
      burst: UInt, id: UInt, locked: Bool): Unit = {
    val count = length +& 1.U
    val span = (count << size)
    val wrapLength = length === 1.U || length === 3.U || length === 7.U || length === 15.U
    val extent = Mux(burst === 0.U, 1.U << size, span)
    val end = address +& extent - 1.U

    desc.address := address
    desc.remaining := length
    desc.size := size
    desc.burst := burst
    desc.id := id
    desc.wrapMask := span - 1.U
    desc.invalid := !ByteLanes.aligned(address, size) || locked || burst === 3.U ||
      (burst === 0.U && length > 15.U) || (burst === 2.U && !wrapLength) ||
      (burst =/= 2.U && end(end.getWidth - 1, 12) =/= address(31, 12))
  }

  def advance(desc: Descriptor): Unit = {
    val incremented = desc.address + (1.U << desc.size)
    val wrapped = (desc.address & ~desc.wrapMask) | (incremented & desc.wrapMask)
    desc.address := MuxLookup(desc.burst, incremented)(Seq(0.U -> desc.address, 2.U -> wrapped))
    desc.remaining := desc.remaining - 1.U
  }

  val aw = Reg(new Descriptor)
  val ar = Reg(new Descriptor)
  val hasAw = RegInit(false.B)
  val hasAr = RegInit(false.B)
  val hasW = RegInit(false.B)
  val wData = Reg(UInt(32.W))
  val wMask = Reg(UInt(4.W))
  val wLast = Reg(Bool())
  val hasB = RegInit(false.B)
  val bCode = RegInit(0.U(2.W))
  val hasR = RegInit(false.B)
  val rCode = Reg(UInt(2.W))
  val rData = Reg(UInt(32.W))
  val rLast = Reg(Bool())
  val enabled = !reset.asBool

  io.bus.awready := enabled && !hasAw && !hasB
  io.bus.arready := enabled && !hasAr && !hasR
  io.bus.wready := enabled && !hasW && !hasB
  io.bus.bvalid := enabled && hasB
  io.bus.bid := Mux(hasB, aw.id, 0.U)
  io.bus.bresp := Mux(hasB, bCode, 0.U)
  io.bus.rvalid := enabled && hasR
  io.bus.rid := Mux(hasR, ar.id, 0.U)
  io.bus.rresp := Mux(hasR, rCode, 0.U)
  io.bus.rdata := Mux(hasR, rData, 0.U)
  io.bus.rlast := hasR && rLast

  when(io.bus.awvalid && io.bus.awready) {
    initialize(aw, io.bus.awaddr, io.bus.awlen, io.bus.awsize, io.bus.awburst, io.bus.awid, io.bus.awlock)
    hasAw := true.B
    bCode := 0.U
  }
  when(io.bus.arvalid && io.bus.arready) {
    initialize(ar, io.bus.araddr, io.bus.arlen, io.bus.arsize, io.bus.arburst, io.bus.arid, io.bus.arlock)
    hasAr := true.B
  }
  when(io.bus.wvalid && io.bus.wready) {
    hasW := true.B
    wData := io.bus.wdata
    wMask := io.bus.wstrb
    wLast := io.bus.wlast
  }
  when(io.bus.bvalid && io.bus.bready) { hasB := false.B }
  when(io.bus.rvalid && io.bus.rready) {
    hasR := false.B
    when(rLast) { hasAr := false.B }
  }

  // Share the peripheral port. A write beat wins when both directions are ready.
  val writeBeat = enabled && hasAw && hasW
  val readBeat = enabled && hasAr && !hasR && !writeBeat
  val address = Mux(writeBeat, aw.address, ar.address)
  val size = Mux(writeBeat, aw.size, ar.size)
  val lanes = ByteLanes.select(address, size)
  val badWrite = aw.invalid || (wMask & ~lanes) =/= 0.U || wLast =/= (aw.remaining === 0.U)
  val malformed = Mux(writeBeat, badWrite, ar.invalid)

  io.register.active := (writeBeat || readBeat) && !malformed
  io.register.commit := io.register.active && io.register.response === 0.U
  io.register.address := address
  io.register.write := writeBeat
  io.register.data := wData
  io.register.lanes := Mux(writeBeat, wMask, lanes)
  val code = Mux(malformed, 2.U, io.register.response)

  when(writeBeat) {
    hasW := false.B
    bCode := Mux(code > bCode, code, bCode)
    when(aw.remaining === 0.U || wLast) {
      hasAw := false.B
      hasB := true.B
    }.otherwise {
      advance(aw)
    }
  }
  when(readBeat) {
    hasR := true.B
    rCode := code
    rData := Mux(code === 0.U, io.register.readData, 0.U)
    rLast := ar.remaining === 0.U
    when(ar.remaining =/= 0.U) { advance(ar) }
  }
}

// Bus reset clears protocol and peripheral state. RAM contents survive bus reset.
class PeripheralDesign(baseAddress: BigInt = 0, idWidth: Int = 4) extends Module {
  require(baseAddress >= 0 && baseAddress % 4 == 0 && baseAddress < BigInt("4294967296"))
  val io = IO(new Bundle {
    val busReset = Input(Bool())
    val bus = Vec(1, new BusPort(idWidth))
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
  val adapters = Seq.fill(1)(withReset(activeReset) { Module(new BusAdapter(idWidth)) })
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
