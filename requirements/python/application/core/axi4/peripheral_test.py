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

from pathlib import Path
import sys

# Load the model paired with this bus test whether or not the current directory matches.
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'library' / 'core' / 'axi4'))

from peripheral_design import PeripheralDesign, Register


def access(bus, offset, data=None):
    """Drive one register transfer and check its protocol response."""
    address = bus.base_addr + offset
    if data is not None:
        assert bus.tick(wvalid=True, wdata=data)['wready']
        assert bus.tick(awvalid=True, awaddr=address)['awready']
        out = bus.tick(bready=True)
        assert out['bvalid'] and out['bresp'] == 0
        return 0
    assert bus.tick(arvalid=True, araddr=address)['arready']
    out = bus.tick(rready=True)
    assert out['rvalid'] and out['rresp'] == 0
    return out['rdata']


def check_transfer(bus, source, destination, length, failure):
    # Use a byte-addressed memory peer and keep a separate reference image.
    memory = bytearray((37 + 29 * i) & 255 for i in range(256))
    reference = memory.copy()
    if not failure:
        reference[destination:destination + length] = memory[source:source + length]

    access(bus, Register.SRC, source)
    access(bus, Register.DST, destination)
    access(bus, Register.LENGTH, length)
    access(bus, Register.COMMAND, 1)
    assert access(bus, Register.STATUS) == (1 if length else 2)
    fault = 0
    beats = 0
    left = length

    while left:
        # Keep the request stalled for a cycle, then accept the same payload.
        req = bus.tick()
        assert req['mem_req_valid'] and not req['mem_rsp_ready']
        assert bus.tick(mem_req_ready=True) == req
        ack = bus.tick()
        assert ack['mem_rsp_ready'] and not ack['mem_req_valid']
        addr = req['mem_req_addr']
        assert addr % 4 == 0
        if failure == 1:
            fault = source
            bus.tick(mem_rsp_valid=True, mem_rsp_error=True)
            break
        assert not req['mem_req_write']
        bus.tick(mem_rsp_valid=True, mem_rsp_rdata=int.from_bytes(memory[addr:addr + 4], 'little'))

        req = bus.tick(mem_req_ready=True)
        assert req['mem_req_valid'] and req['mem_req_write']
        addr = req['mem_req_addr']
        assert addr % 4 == 0
        mask = req['mem_req_wstrb']
        assert mask in (1, 2, 4, 8, 15)
        ack = bus.tick()
        assert ack['mem_rsp_ready'] and not ack['mem_req_valid']
        if failure == 2:
            fault = destination
            bus.tick(mem_rsp_valid=True, mem_rsp_error=True)
            break
        data = req['mem_req_wdata'].to_bytes(4, 'little')
        for lane in range(4):
            if mask & (1 << lane):
                memory[addr + lane] = data[lane]
        bus.tick(mem_rsp_valid=True)
        left -= 4 if mask == 15 else 1
        beats += 1

    assert not bus.tick()['mem_req_valid'] and not bus.busy
    assert memory == reference
    assert access(bus, Register.STATUS) == (4 if failure else 2)
    assert access(bus, Register.REMAINING) == left
    assert access(bus, Register.FAULT) == fault
    assert bus.irq
    access(bus, Register.STATUS, 6)
    assert not bus.irq and access(bus, Register.STATUS) == 0
    return beats


def self_test():
    bus = PeripheralDesign()
    access(bus, Register.IRQ_EN, 3)
    assert check_transfer(bus, 16, 96, 9, 0) == 3
    assert check_transfer(bus, 17, 98, 5, 0) == 5
    assert check_transfer(bus, 16, 20, 10, 0) == 4
    assert check_transfer(bus, 16, 96, 0, 0) == 0
    check_transfer(bus, 17, 98, 5, 1)
    check_transfer(bus, 17, 98, 5, 2)

    # An overflowing range fails before any memory request is emitted.
    access(bus, Register.SRC, 0xFFFFFFFE)
    access(bus, Register.LENGTH, 3)
    access(bus, Register.COMMAND, 1)
    assert access(bus, Register.STATUS) == 4
    assert access(bus, Register.REMAINING) == 3
    assert access(bus, Register.FAULT) == 0xFFFFFFFE
    assert not bus.tick()['mem_req_valid']
    # Reset clears registers and interrupts.
    bus.tick(aresetn=False)
    assert access(bus, Register.STATUS) == access(bus, Register.IRQ_EN) == 0
    assert not bus.irq
    print('AXI4 DMA tests passed')


if __name__ == '__main__':
    self_test()
