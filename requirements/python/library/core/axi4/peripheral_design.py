###################################################################################
##                                            __ _      _     _                  ##
##                                           / _(_)    | |   | |                 ##
##                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |                 ##
##               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |                 ##
##              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |                 ##
##               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|                 ##
##                  | |                                                          ##
##                  |_|                                                          ##
##                                                                               ##
##                                                                               ##
##              Peripheral-DMA for MPSoC                                         ##
##              Direct Memory Access for MPSoC                                   ##
##                                                                               ##
###################################################################################

###################################################################################
##                                                                               ##
## Copyright (c) 2022-2023 by the author(s)                                      ##
##                                                                               ##
## Permission is hereby granted, free of charge, to any person obtaining a copy  ##
## of this software and associated documentation files (the "Software"), to deal ##
## in the Software without restriction, including without limitation the rights  ##
## to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ##
## copies of the Software, and to permit persons to whom the Software is         ##
## furnished to do so, subject to the following conditions:                      ##
##                                                                               ##
## The above copyright notice and this permission notice shall be included in    ##
## all copies or substantial portions of the Software.                           ##
##                                                                               ##
## THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ##
## IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ##
## FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ##
## AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ##
## LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ##
## OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ##
## THE SOFTWARE.                                                                 ##
##                                                                               ##
## ============================================================================= ##
## Author(s):                                                                    ##
##   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           ##
##                                                                               ##
###################################################################################

"""Cycle-based, single-channel memory-to-memory DMA.

Each bus tick returns the bus and memory outputs before advancing one clock.
The DMA uses aligned little-endian memory requests with byte write enables.
The memory peer returns one response per request and holds it until ready.
Reset both peers together to discard any outstanding transaction.
"""

from enum import IntEnum


class Register(IntEnum):
    """Byte offsets from the bus base address."""

    SRC = 0
    DST = 4
    LENGTH = 8
    COMMAND = 12
    STATUS = 16
    IRQ_EN = 20
    REMAINING = 24
    FAULT = 28


class Phase(IntEnum):
    IDLE = 0
    READ_REQUEST = 1
    READ_RESPONSE = 2
    WRITE_REQUEST = 3
    WRITE_RESPONSE = 4


class BusAccessError(Exception):
    """Distinguish an unmapped address from a rejected register access."""

    def __init__(self, message, decode=False):
        super().__init__(message)
        self.decode = decode


class DMA:
    """Register state and a single outstanding memory transaction."""

    def __init__(self):
        self.reset()

    def reset(self):
        # Clear the descriptor, progress, memory handshakes, and interrupt flags.
        self.source = self.destination = self.length = 0
        self.remaining = self.fault = 0
        self.source_cursor = self.dest_cursor = self.write_data = 0
        self.reverse = self.done = self.failed = False
        self.irq_enable = 0
        self.phase = Phase.IDLE

    @property
    def busy(self):
        return self.phase != Phase.IDLE

    @property
    def irq(self):
        return bool(self.irq_enable & (int(self.done) | (int(self.failed) << 1)))

    def read_reg(self, reg):
        # STATUS holds BUSY, DONE, and ERROR in bits 0, 1, and 2.
        return {
            Register.SRC: self.source,
            Register.DST: self.destination,
            Register.LENGTH: self.length,
            Register.COMMAND: 0,
            Register.STATUS: int(self.busy) | (int(self.done) << 1) | (int(self.failed) << 2),
            Register.IRQ_EN: self.irq_enable,
            Register.REMAINING: self.remaining,
            Register.FAULT: self.fault,
        }[reg]

    def write_reg(self, reg, data, mask):
        # Merge enabled lanes. STATUS uses write-one-to-clear rather than a merge.
        value = (self.read_reg(reg) & ~mask) | (data & mask)
        if reg in (Register.SRC, Register.DST, Register.LENGTH):
            if self.busy:
                raise BusAccessError('The descriptor is locked while busy')
            if reg == Register.SRC:
                self.source = value
            elif reg == Register.DST:
                self.destination = value
            else:
                self.length = value
        elif reg == Register.COMMAND:
            if value & 1:
                if self.busy:
                    raise BusAccessError('Cannot start while busy')
                self._start()
        elif reg == Register.STATUS:
            self.done = self.done and not bool(data & mask & 2)
            self.failed = self.failed and not bool(data & mask & 4)
        elif reg == Register.IRQ_EN:
            self.irq_enable = value & 3
        else:
            raise BusAccessError('Read-only register')

    def _start(self):
        # Reject wrapping ranges. Copy backward if DST overlaps a higher part of SRC.
        self.done = self.failed = False
        self.fault = 0
        self.remaining = self.length
        if not self.length:
            self.done = True
        elif self.source + self.length > 1 << 32:
            self._fail(self.source)
        elif self.destination + self.length > 1 << 32:
            self._fail(self.destination)
        else:
            self.reverse = 0 < self.destination - self.source < self.length
            tail = self.length - 1 if self.reverse else 0
            self.source_cursor = self.source + tail
            self.dest_cursor = self.destination + tail
            self.phase = Phase.READ_REQUEST

    def _fail(self, address):
        self.fault = address
        self.failed = True
        self.phase = Phase.IDLE

    def _full_word(self):
        lane = 3 if self.reverse else 0
        return self.remaining >= 4 and (self.source_cursor & 3) == (self.dest_cursor & 3) == lane

    def outputs(self):
        # Drive the memory port from the current phase. A stalled request stays stable.
        request = self.phase in (Phase.READ_REQUEST, Phase.WRITE_REQUEST)
        write = self.phase == Phase.WRITE_REQUEST
        cursor = self.dest_cursor if write else self.source_cursor
        return dict(
            irq=self.irq,
            mem_req_valid=request,
            mem_req_write=write,
            mem_req_addr=(cursor & ~3) if request else 0,
            mem_req_wdata=self.write_data if write else 0,
            mem_req_wstrb=(15 if self._full_word() else 1 << (cursor & 3)) if write else 0,
            mem_rsp_ready=self.phase in (Phase.READ_RESPONSE, Phase.WRITE_RESPONSE),
        )

    def advance(self, out, ready, valid, data, error):
        # Use the pre-edge handshakes. A new START cannot consume a request on this edge.
        if out['mem_req_valid'] and ready:
            self.phase = Phase.WRITE_RESPONSE if out['mem_req_write'] else Phase.READ_RESPONSE
        elif out['mem_rsp_ready'] and valid:
            if self.phase == Phase.READ_RESPONSE:
                if error:
                    self._fail(self.source_cursor)
                else:
                    if not isinstance(data, int) or not 0 <= data <= 0xFFFFFFFF:
                        raise ValueError('Invalid memory response data')
                    self.write_data = data if self._full_word() else (
                        ((data >> (8 * (self.source_cursor & 3))) & 255)
                        << (8 * (self.dest_cursor & 3))
                    )
                    self.phase = Phase.WRITE_REQUEST
            elif error:
                self._fail(self.dest_cursor)
            else:
                # Count bytes only after the memory acknowledges the write.
                amount = 4 if self._full_word() else 1
                self.remaining -= amount
                if not self.remaining:
                    self.done = True
                    self.phase = Phase.IDLE
                else:
                    increment = -amount if self.reverse else amount
                    self.source_cursor += increment
                    self.dest_cursor += increment
                    self.phase = Phase.READ_REQUEST


class DMABus:
    """Shared little-endian MMIO operations for the protocol adapters."""

    def __init__(self, base_addr=0):
        if not isinstance(base_addr, int) or not 0 <= base_addr <= 0xFFFFFFE0 or base_addr % 4:
            raise ValueError('The 32-byte DMA window must be aligned and fit in the address space')
        self.base_addr = base_addr
        self.dma = DMA()

    @property
    def irq(self):
        return self.dma.irq

    @property
    def busy(self):
        return self.dma.busy

    def reset_core(self):
        self.dma.reset()

    def decode(self, address):
        if not isinstance(address, int) or not self.base_addr <= address < self.base_addr + 32:
            raise BusAccessError('Unmapped register address', decode=True)
        return Register((address - self.base_addr) & ~3)

    @staticmethod
    def lanes(address, size):
        """Return byte lanes for a naturally aligned 1-, 2-, or 4-byte transfer."""
        if (size not in (0, 1, 2) or not isinstance(address, int)
                or not 0 <= address <= 0xFFFFFFFF or address % (1 << size)):
            raise BusAccessError('Unsupported transfer size or alignment')
        return ((1 << (1 << size)) - 1) << (address & 3)

    @staticmethod
    def byte_mask(strobe):
        if not isinstance(strobe, int) or not 0 <= strobe <= 15:
            raise BusAccessError('Invalid byte enable')
        return sum(0xFF << (8 * lane) for lane in range(4) if strobe & (1 << lane))

    def read_word(self, address, lanes=15):
        return self.dma.read_reg(self.decode(address)) & self.byte_mask(lanes)

    def write_word(self, address, data, strobe=15):
        reg = self.decode(address)
        if not isinstance(data, int) or not 0 <= data <= 0xFFFFFFFF:
            raise BusAccessError('Invalid write data')
        mask = self.byte_mask(strobe)
        if mask:
            self.dma.write_reg(reg, data, mask)


OKAY, SLVERR, DECERR = 0, 2, 3
FIXED, INCR, WRAP = 0, 1, 2


class DMAAXI4(DMABus):
    # Initialize the DMA and the AXI4 interface state.
    def __init__(self, base_addr=0, id_width=4):
        super().__init__(base_addr)
        if not isinstance(id_width, int) or not 1 <= id_width <= 16:
            raise ValueError('AXI ID width must be between 1 and 16')
        self.id_width = id_width
        self._clear()

    # Discard outstanding AXI4 channel state on reset.
    def _clear(self):
        self.aw = self.ar = self.w = self.b = self.r = None

    # Validate the burst and compute beat addresses without crossing a 4 KiB boundary.
    def _burst(self, address, length, size, burst, ident, lock):
        count = length + 1
        valid = (0 <= length <= 255 and size in (0, 1, 2) and 0 <= address <= 0xFFFFFFFF
                 and not address % (1 << size) and burst in (FIXED, INCR, WRAP)
                 and not lock and 0 <= ident < 1 << self.id_width
                 and (burst != FIXED or count <= 16)
                 and (burst != WRAP or count in (2, 4, 8, 16)))
        addresses = []
        if valid:
            step = 1 << size
            boundary = address // (count * step) * (count * step)
            for i in range(count):
                a = address if burst == FIXED else address + i * step
                if burst == WRAP:
                    a = boundary + (a - boundary) % (count * step)
                addresses.append(a)
            valid = all(a // 4096 == address // 4096 and
                        (a + step - 1) // 4096 == address // 4096 for a in addresses)
        return dict(addresses=addresses if valid else [], count=max(1, min(count, 256)), index=0,
                    size=size, ident=ident, resp=OKAY if valid else SLVERR)

    # Translate an address decode or register access failure to an AXI4 response.
    @staticmethod
    def _error(exc):
        return DECERR if exc.decode else SLVERR

    # Buffer independent address and data handshakes and hold B and R responses under backpressure.
    def tick(
        self,
        *,
        awvalid=False,
        awaddr=0,
        awlen=0,
        awsize=2,
        awburst=INCR,
        awid=0,
        awlock=0,
        wvalid=False,
        wdata=0,
        wstrb=15,
        wlast=True,
        bready=False,
        arvalid=False,
        araddr=0,
        arlen=0,
        arsize=2,
        arburst=INCR,
        arid=0,
        arlock=0,
        rready=False,
        aresetn=True,
        mem_req_ready=False,
        mem_rsp_valid=False,
        mem_rsp_rdata=0,
        mem_rsp_error=False,
    ):
        if not aresetn:
            self._clear()
            self.reset_core()
        out = dict(awready=bool(aresetn and self.aw is None and self.b is None),
                   wready=bool(aresetn and self.w is None and self.b is None),
                   arready=bool(aresetn and self.ar is None and self.r is None),
                   bvalid=self.b is not None, bid=self.b[0] if self.b else 0,
                   bresp=self.b[1] if self.b else OKAY,
                   rvalid=self.r is not None, rid=self.r[0] if self.r else 0,
                   rdata=self.r[1] if self.r else 0, rresp=self.r[2] if self.r else OKAY,
                   rlast=self.r[3] if self.r else False)
        out.update(self.dma.outputs())
        if not aresetn:
            return out
        if out['bvalid'] and bready:
            self.b = None
        if out['rvalid'] and rready:
            if self.r[3]:
                self.ar = None
            self.r = None
        if awvalid and out['awready']:
            self.aw = self._burst(awaddr, awlen, awsize, awburst, awid, awlock)
        if wvalid and out['wready']:
            self.w = (wdata, wstrb, bool(wlast))
        if arvalid and out['arready']:
            self.ar = self._burst(araddr, arlen, arsize, arburst, arid, arlock)
        # An elastic W buffer permits data to arrive before its address.
        if self.aw is not None and self.w is not None:
            t = self.aw
            data, strobe, last = self.w
            expected = t['index'] == t['count'] - 1
            if last != expected:
                t['resp'] = max(t['resp'], SLVERR)
            elif t['addresses']:
                a = t['addresses'][t['index']]
                try:
                    if strobe & ~self.lanes(a, t['size']):
                        raise BusAccessError('Strobe outside transfer lanes')
                    self.write_word(a, data, strobe)
                except BusAccessError as exc:
                    t['resp'] = max(t['resp'], self._error(exc))
            self.w = None
            t['index'] += 1
            # Early WLAST is a malformed master transaction; terminate defensively.
            if expected or last:
                self.b = (t['ident'], t['resp'])
                self.aw = None
        elif self.ar is not None and self.r is None:
            t = self.ar
            data, resp = 0, t['resp']
            if t['addresses']:
                a = t['addresses'][t['index']]
                try:
                    data = self.read_word(a, self.lanes(a, t['size']))
                except BusAccessError as exc:
                    resp = self._error(exc)
            t['index'] += 1
            self.r = (t['ident'], data, resp, t['index'] == t['count'])
        self.dma.advance(out, mem_req_ready, mem_rsp_valid, mem_rsp_rdata, mem_rsp_error)
        return out


PeripheralDesign = DMAAXI4
