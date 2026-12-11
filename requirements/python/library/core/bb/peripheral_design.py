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


class DMABackBone(DMABus):
    # Initialize the DMA and the BackBone interface state.
    def __init__(self, base_addr=0x180):
        super().__init__(base_addr)
        if base_addr + int(Register.FAULT) + 3 >= 0x8000:
            raise ValueError('BackBone register window exceeds 15-bit byte address')
        self.read_snapshot = None
        self.last_error = None

    # Decode the word address to a register and select its low or high half.
    def _address(self, per_addr):
        if not 0 <= per_addr < (1 << 14):
            raise BusAccessError('Invalid 14-bit word address', decode=True)
        address = per_addr << 1
        return address, self.decode(address), (address - self.base_addr) & 2

    # Preview the selected read halfword without changing model state.
    def evaluate(self, *, per_en=False, per_addr=0, per_we=0, puc_rst=False):
        """Evaluate combinational PER_DOUT without changing model state."""
        if puc_rst or not per_en or per_we:
            return 0
        try:
            address, reg, high = self._address(per_addr)
        except BusAccessError:
            return 0
        if high and self.read_snapshot is not None and self.read_snapshot[0] == reg:
            return self.read_snapshot[1]
        return (self.dma.read_reg(reg) >> (8 * high)) & 0xFFFF

    # Service the selected halfword and snapshot the high half on a low-half read.
    def tick(
        self,
        *,
        per_en=False,
        per_addr=0,
        per_din=0,
        per_we=0,
        puc_rst=False,
        mem_req_ready=False,
        mem_rsp_valid=False,
        mem_rsp_rdata=0,
        mem_rsp_error=False,
    ):
        if puc_rst:
            self.reset_core()
            self.read_snapshot = None
            self.last_error = None
        out = dict(per_dout=self.evaluate(per_en=per_en, per_addr=per_addr,
                                         per_we=per_we, puc_rst=puc_rst))
        out.update(self.dma.outputs())
        if puc_rst:
            return out
        self.last_error = None
        if per_en:
            try:
                address, reg, high = self._address(per_addr)
                if not 0 <= per_we <= 3 or not 0 <= per_din <= 0xFFFF:
                    raise BusAccessError('Invalid BackBone data or byte enable')
                if per_we:
                    self.read_snapshot = None
                    self.write_word(address, per_din << (8 * high), per_we << high)
                elif not high:
                    self.read_snapshot = (reg, self.dma.read_reg(reg) >> 16)
                else:
                    self.read_snapshot = None
            except BusAccessError as exc:
                # Unmapped accesses belong to another peripheral, not this one.
                if not exc.decode:
                    self.last_error = str(exc)
        self.dma.advance(out, mem_req_ready, mem_rsp_valid, mem_rsp_rdata, mem_rsp_error)
        return out


PeripheralDesign = DMABackBone
