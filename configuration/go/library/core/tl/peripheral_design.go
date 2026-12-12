// Copyright (c) 2020-2024 by the author(s)                                      //
//                                                                               //
// Permission is hereby granted, free of charge, to any person obtaining a copy  //
// of this software and associated documentation files (the "Software"), to deal //
// in the Software without restriction, including without limitation the rights  //
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     //
// copies of the Software, and to permit persons to whom the Software is         //
// furnished to do so, subject to the following conditions:                      //
//                                                                               //
// The above copyright notice and this permission notice shall be included in    //
// all copies or substantial portions of the Software.                           //
//                                                                               //
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    //
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      //
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   //
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        //
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, //
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     //
// THE SOFTWARE.                                                                 //
//                                                                               //
// ============================================================================= //
// Author(s):                                                                    //
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           //
//                                                                               //
///////////////////////////////////////////////////////////////////////////////////

// Package peripheral_design models the DMA peripheral on TL.
package peripheral_design

import "fmt"

// Status is the result of an MMIO or blocking bus transaction.
type Status uint32

const (
	StatusOK          = 0
	StatusAccessError = 2
	StatusDecodeError = 3
	StatusTimeout     = 4
)

// Config controls the address window, bus timing, and peripheral capacity.
type Config struct {
	BaseAddr      uint32
	WaitStates    uint32
	IDWidth       uint32
	Timeout       uint32
	WordAddressed bool
}

// DMA descriptor, progress and interrupt registers.

const (
	DMASrc       = 0
	DMADst       = 4
	DMALength    = 8
	DMACommand   = 12
	DMAStatus    = 16
	DMAIRQEn     = 20
	DMARemaining = 24
	DMAFault     = 28
)

// Input models tileLink UL A opcodes are 0 (PutFullData), 1 (PutPartialData) and 4 (Get).
type Input struct {
	Reset       bool
	AValid      bool
	ACorrupt    bool
	DReady      bool
	AAddress    uint32
	AData       uint32
	AOpcode     uint32
	AParam      uint32
	ASize       uint32
	ASource     uint32
	AMask       uint32
	MemReqReady bool
	MemRspValid bool
	MemRspError bool
	MemRspRdata uint32
}

// Output contains the observed signals for a bus cycle.
type Output struct {
	AReady      bool
	DValid      bool
	DDenied     bool
	DCorrupt    bool
	DData       uint32
	DOpcode     uint32
	DParam      uint32
	DSize       uint32
	DSource     uint32
	DSink       uint32
	IRQ         bool
	MemReqValid bool
	MemReqWrite bool
	MemRspReady bool
	MemReqAddr  uint32
	MemReqWdata uint32
	MemReqWstrb uint32
}

type busState struct {
	valid  bool
	denied bool
	get    bool
	data   uint32
	size   uint32
	source uint32
}

type dmaPhase int

const (
	DMAIdle       = 0
	readRequest   = 1
	readResponse  = 2
	writeRequest  = 3
	writeResponse = 4
)

type coreState struct {
	src       uint32
	dst       uint32
	length    uint32
	remaining uint32
	fault     uint32
	srcCursor uint32
	dstCursor uint32
	wdata     uint32
	irqEnable uint32
	reverse   bool
	done      bool
	failed    bool
	phase     dmaPhase
}

// Model holds the peripheral and bus state.
type Model struct {
	config Config
	core   coreState
	ports  []busState
	cycle  uint64
	window uint64
}

// Expand four byte enables to the corresponding little-endian data lanes.
func byteMask(strobe uint32) uint32 {
	var mask uint32
	for lane := uint32(0); lane < 4; lane++ {
		if strobe&(1<<lane) != 0 {
			mask |= 0xff << (8 * lane)
		}
	}
	return mask
}

// Convert a naturally aligned size code into a nonzero byte-lane mask.
func lanes(address uint64, size uint32) uint32 {
	if size > 2 || address > 0xffffffff {
		return 0
	}
	var bytes uint32 = 1 << size
	if address&uint64(bytes-1) != 0 {
		return 0
	}
	return (1<<bytes - 1) << (address & 3)
}

func coreInit(m *Model) bool {
	m.window = 32
	return true
}

func coreReset(m *Model) {
	m.core = coreState{}
}

func coreRead(m *Model, offset uint32, strobe uint32, commit bool, value *uint32) Status {

	c := &m.core
	switch offset {
	case DMASrc:
		*value = c.src
	case DMADst:
		*value = c.dst
	case DMALength:
		*value = c.length
	case DMACommand:
		*value = 0
	case DMAStatus:
		*value = uint32(int(bit(c.phase != DMAIdle)) | int(bit(c.done))<<1 | int(bit(c.failed))<<2)
	case DMAIRQEn:
		*value = c.irqEnable
	case DMARemaining:
		*value = c.remaining
	case DMAFault:
		*value = c.fault
	}
	return StatusOK
}

func dmaFail(c *coreState, address uint32) {
	c.fault = address
	c.failed = true
	c.phase = DMAIdle
}

// Reject wrapping descriptors and copy backward when the destination overlaps the source.
func dmaStart(c *coreState) {
	c.done, c.failed = false, false
	c.fault = 0
	c.remaining = c.length
	if c.length == 0 {
		c.done = true
	} else if uint64(c.src)+uint64(c.length) > 0x100000000 {
		dmaFail(c, c.src)
	} else if uint64(c.dst)+uint64(c.length) > 0x100000000 {
		dmaFail(c, c.dst)
	} else {
		c.reverse = c.dst > c.src && c.dst-c.src < c.length
		var tail uint32
		if c.reverse {
			tail = c.length - 1
		} else {
			tail = 0
		}
		c.srcCursor = c.src + tail
		c.dstCursor = c.dst + tail
		c.phase = readRequest
	}
}

func coreWrite(m *Model, offset uint32, strobe uint32, data uint32) Status {
	if strobe == 0 {
		return StatusOK
	}
	c := &m.core
	mask := byteMask(strobe)
	var old uint32
	coreRead(m, offset, 15, false, &old)
	value := old&^mask | data&mask
	if offset <= DMALength && c.phase != DMAIdle {
		return StatusAccessError
	}
	switch offset {
	case DMASrc:
		c.src = value
	case DMADst:
		c.dst = value
	case DMALength:
		c.length = value
	case DMACommand:
		if value&1 != 0 {
			if c.phase != DMAIdle {
				return StatusAccessError
			}
			dmaStart(c)
		}
	case DMAStatus:
		c.done = c.done && data&mask&2 == 0
		c.failed = c.failed && data&mask&4 == 0
	case DMAIRQEn:
		c.irqEnable = value & 3
	default:
		return StatusAccessError
	}
	return StatusOK
}

// Use a whole word only when both cursors align in the current copy direction.
func fullWord(c *coreState) bool {
	var lane uint32
	if c.reverse {
		lane = 3
	} else {
		lane = 0
	}
	return c.remaining >= 4 && c.srcCursor&3 == lane && c.dstCursor&3 == lane
}

func coreBefore(m *Model, i *Input, o *Output) {
	c := &m.core
	write := c.phase == writeRequest
	var cursor uint32
	if write {
		cursor = c.dstCursor
	} else {
		cursor = c.srcCursor
	}
	o.IRQ = c.irqEnable&uint32(int(bit(c.done))|int(bit(c.failed))<<1) != 0
	o.MemReqValid = c.phase == readRequest || write
	o.MemReqWrite = write
	o.MemRspReady = c.phase == readResponse || c.phase == writeResponse
	if o.MemReqValid {
		o.MemReqAddr = cursor &^ uint32(0x3)
	}
	if write {
		o.MemReqWdata = c.wdata
		if fullWord(c) {
			o.MemReqWstrb = 15
		} else {
			o.MemReqWstrb = 1 << (cursor & 3)
		}
	}
}

// Advance progress only after the memory peer acknowledges a write.
func coreAfter(m *Model, i *Input, o *Output) {
	c := &m.core
	if o.MemReqValid && i.MemReqReady {
		if o.MemReqWrite {
			c.phase = writeResponse
		} else {
			c.phase = readResponse
		}
	} else if o.MemRspReady && i.MemRspValid {
		if i.MemRspError {
			address := c.dstCursor
			if c.phase == readResponse {
				address = c.srcCursor
			}
			dmaFail(c, address)
		} else if c.phase == readResponse {
			if fullWord(c) {
				c.wdata = i.MemRspRdata
			} else {
				c.wdata = i.MemRspRdata >> (8 * (c.srcCursor & 3)) & 255 << (8 * (c.dstCursor & 3))
			}
			c.phase = writeRequest
		} else {
			var amount uint32
			if fullWord(c) {
				amount = 4
			} else {
				amount = 1
			}
			c.remaining -= amount
			if c.remaining == 0 {
				c.done = true
				c.phase = DMAIdle
			} else {
				if c.reverse {
					c.srcCursor -= amount
					c.dstCursor -= amount
				} else {
					c.srcCursor += amount
					c.dstCursor += amount
				}
				c.phase = readRequest
			}
		}
	}
}

// Keep the D response stable until the initiator accepts it.
func busTick(m *Model, s *busState, i *Input, o *Output) {
	if i.Reset {
		return
	}
	o.AReady = !s.valid
	if s.valid {
		o.DValid = true
		if s.get {
			o.DOpcode = 1
		} else {
			o.DOpcode = 0
		}
		o.DSize = s.size
		o.DSource = s.source
		o.DDenied = s.denied
		o.DCorrupt = s.denied && s.get
		o.DData = s.data
		if i.DReady {
			s.valid = false
		}
	}
	if i.AValid && o.AReady {
		laneMask := lanes(uint64(i.AAddress), i.ASize)
		get := i.AOpcode == 4
		full := i.AOpcode == 0
		partial := i.AOpcode == 1
		var status Status = StatusAccessError
		s.data = 0
		if laneMask != 0 && i.AParam == 0 && !i.ACorrupt && i.AMask <= 15 && i.ASource < 1<<m.config.IDWidth && ((get || full) && i.AMask == laneMask || partial && i.AMask&^laneMask == 0) {
			if get {
				status = readWord(m, i.AAddress, laneMask, true, &s.data)
			} else {
				status = writeWord(m, i.AAddress, i.AMask, i.AData)
			}
		}
		s.valid = true
		s.denied = status != StatusOK
		s.get = get
		s.size = i.ASize
		s.source = i.ASource
	}
}

// DefaultConfig returns the reference configuration for this model.
func DefaultConfig() Config {
	var options Config
	options.BaseAddr = 0
	options.IDWidth = 4
	options.Timeout = 32
	return options
}

// Keep unmapped addresses distinct from access errors for protocols with both codes.
func inWindow(m *Model, address uint32) bool {
	return address >= m.config.BaseAddr && uint64(address-m.config.BaseAddr) < m.window
}

func readWord(m *Model, address uint32, strobe uint32, commit bool, value *uint32) Status {
	*value = 0
	if !inWindow(m, address) {
		return StatusDecodeError
	}
	if strobe > 15 {
		return StatusAccessError
	}
	offset := (address - m.config.BaseAddr) &^ uint32(0x3)
	status := coreRead(m, offset, strobe, commit, value)
	*value &= byteMask(strobe)
	return status
}

func writeWord(m *Model, address uint32, strobe uint32, data uint32) Status {
	if !inWindow(m, address) {
		return StatusDecodeError
	}
	if strobe > 15 {
		return StatusAccessError
	}
	offset := (address - m.config.BaseAddr) &^ uint32(0x3)
	return coreWrite(m, offset, strobe, data)
}

// Cycle returns the number of completed model clocks.
func (m *Model) Cycle() uint64 {
	return m.cycle
}

// Tick samples the outputs for the current bus cycle and then advances one clock.
func (m *Model) Tick(i Input) Output {
	reset := i.Reset
	s := &m.ports[0]
	if reset {
		for k := range m.ports {
			m.ports[k] = busState{}
		}
		coreReset(m)
	}
	var o Output
	coreBefore(m, &i, &o)
	busTick(m, s, &i, &o)
	if !reset {
		coreAfter(m, &i, &o)
	}
	m.cycle++
	return o
}

func (m *Model) transfer(write bool, offset uint32, bytes uint32, value *uint32) Status {
	if m == nil || value == nil || bytes != 1 && bytes != 2 && bytes != 4 {
		return StatusAccessError
	}
	address := uint64(m.config.BaseAddr) + uint64(offset)
	var size uint32
	if bytes == 4 {
		size = 2
	} else {
		size = bytes - 1
	}
	mask := lanes(address, size)
	if mask == 0 || write && bytes < 4 && *value > 1<<(8*bytes)-1 {
		return StatusAccessError
	}
	shift := uint32(8 * (address & 3))
	var data uint32
	if write {
		data = *value << shift
	} else {
		data = 0
	}
	status := driveTransfer(m, write, uint32(address), size, mask, &data)
	if status == StatusOK && !write {
		*value = data & byteMask(mask) >> shift
	}
	return status
}

func driveTransfer(m *Model, write bool, address uint32, size uint32, mask uint32, value *uint32) Status {
	var i Input
	i.AValid = true
	i.AAddress = address
	if write {
		i.AOpcode = 0
	} else {
		i.AOpcode = 4
	}
	i.ASize = size
	i.AMask = mask
	i.AData = *value
	i.DReady = true
	accepted := false
	for cycle := uint32(0); cycle < m.config.Timeout; cycle++ {
		o := m.Tick(i)
		if accepted && o.DValid {
			if !write {
				*value = o.DData
			}
			if o.DDenied {
				return StatusAccessError
			}
			return StatusOK
		}
		if o.AReady {
			accepted = true
			i.AValid = false
		}
	}
	return StatusTimeout
}

const addressLimit = 1 << 32

// New validates the configuration and creates an independent model.
func New(c Config) (*Model, error) {
	m := &Model{config: c}
	if c.BaseAddr%4 != 0 || c.IDWidth < 1 || c.IDWidth > 16 || c.Timeout == 0 ||
		!coreInit(m) || uint64(c.BaseAddr)+m.window > addressLimit {
		return nil, fmt.Errorf("invalid DMA/TL configuration")
	}
	m.ports = make([]busState, 1)
	coreReset(m)
	return m, nil
}

// Read performs a blocking bus transfer at a byte offset from the base address.
// Drive the bus with Tick for cycle-level control. Read assumes an idle bus.
func (m *Model) Read(offset uint32, bytes uint32) (uint32, Status) {
	var value uint32
	status := m.transfer(false, offset, bytes, &value)
	return value, status
}

// Write performs a blocking bus transfer with right-justified data.
func (m *Model) Write(offset uint32, bytes uint32, value uint32) Status {
	return m.transfer(true, offset, bytes, &value)
}

// Peek inspects a full MMIO word without side effects or advancing the clock.
func (m *Model) Peek(address uint32) (uint32, Status) {
	var value uint32
	status := readWord(m, address, 15, false, &value)
	return value, status
}

// bit encodes a hardware flag in a register or signal word.
func bit(value bool) uint32 {
	if value {
		return 1
	}
	return 0
}
