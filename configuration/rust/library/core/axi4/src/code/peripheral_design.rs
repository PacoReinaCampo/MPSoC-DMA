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

// Status is the result of an MMIO or blocking bus transaction.
pub type Status = u32;

pub const STATUS_OK: Status = 0;
pub const STATUS_ACCESS_ERROR: Status = 2;
pub const STATUS_DECODE_ERROR: Status = 3;
pub const STATUS_TIMEOUT: Status = 4;

// Config controls the address window, bus timing, and peripheral capacity.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Config {
    pub base_addr: u32,
    pub wait_states: u32,
    pub id_width: u32,
    pub timeout: u32,
    pub word_addressed: bool,
}

pub const DMA_SRC: u32 = 0;
pub const DMA_DST: u32 = 4;
pub const DMA_LENGTH: u32 = 8;
pub const DMA_COMMAND: u32 = 12;
pub const DMA_STATUS: u32 = 16;
pub const DMAIRQ_EN: u32 = 20;
pub const DMA_REMAINING: u32 = 24;
pub const DMA_FAULT: u32 = 28;

// Input models aXI4 accepts independent AW, W and AR handshakes and retains stalled responses.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Input {
    pub reset: bool,
    pub aw_valid: bool,
    pub aw_lock: bool,
    pub w_valid: bool,
    pub w_last: bool,
    pub b_ready: bool,
    pub ar_valid: bool,
    pub ar_lock: bool,
    pub r_ready: bool,
    pub aw_addr: u32,
    pub ar_addr: u32,
    pub w_data: u32,
    pub awid: u32,
    pub aw_len: u32,
    pub aw_size: u32,
    pub aw_burst: u32,
    pub w_strb: u32,
    pub arid: u32,
    pub ar_len: u32,
    pub ar_size: u32,
    pub ar_burst: u32,
    pub mem_req_ready: bool,
    pub mem_rsp_valid: bool,
    pub mem_rsp_error: bool,
    pub mem_rsp_rdata: u32,
}

// Output contains the observed signals for a bus cycle.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Output {
    pub aw_ready: bool,
    pub w_ready: bool,
    pub b_valid: bool,
    pub ar_ready: bool,
    pub r_valid: bool,
    pub r_last: bool,
    pub r_data: u32,
    pub bid: u32,
    pub b_resp: u32,
    pub rid: u32,
    pub r_resp: u32,
    pub irq: bool,
    pub mem_req_valid: bool,
    pub mem_req_write: bool,
    pub mem_rsp_ready: bool,
    pub mem_req_addr: u32,
    pub mem_req_wdata: u32,
    pub mem_req_wstrb: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
struct AxiBurst {
    active: bool,
    valid: bool,
    address: u32,
    count: u32,
    index: u32,
    size: u32,
    kind: u32,
    id: u32,
    error: Status,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
struct BusState {
    aw: AxiBurst,
    ar: AxiBurst,
    wbuf: bool,
    last: bool,
    bvalid: bool,
    rvalid: bool,
    rlast: bool,
    strobe: u32,
    bid: u32,
    rid: u32,
    bresp: Status,
    rresp: Status,
    wdata: u32,
    rdata: u32,
}

type DmaPhase = u32;

pub const DMA_IDLE: u32 = 0;
const READ_REQUEST: u32 = 1;
const READ_RESPONSE: u32 = 2;
const WRITE_REQUEST: u32 = 3;
const WRITE_RESPONSE: u32 = 4;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
struct CoreState {
    src: u32,
    dst: u32,
    length: u32,
    remaining: u32,
    fault: u32,
    src_cursor: u32,
    dst_cursor: u32,
    wdata: u32,
    irq_enable: u32,
    reverse: bool,
    done: bool,
    failed: bool,
    phase: DmaPhase,
}

// Model holds the peripheral and bus state.
#[derive(Debug)]
pub struct Model {
    config: Config,
    core: CoreState,
    ports: Vec<BusState>,
    cycle: u64,
    window: u64,
}

// Expand four byte enables to the corresponding little-endian data lanes.
fn byte_mask(strobe: u32) -> u32 {
    let mut mask: u32 = 0;
    for lane in 0..4 {
        if strobe & 1 << lane != 0 {
            mask |= 0xff << 8 * lane;
        }
    }
    mask
}

// Convert a naturally aligned size code into a nonzero byte-lane mask.
fn lanes(address: u64, size: u32) -> u32 {
    if size > 2 || address > 0xffffffff {
        return 0;
    }
    let bytes: u32 = 1 << size;
    if address & (bytes - 1) as u64 != 0 {
        return 0;
    }
    (1 << bytes) - 1 << (address & 3)
}

fn core_reset(m: &mut Model) {
    m.core = CoreState::default();
}

fn core_read(m: &Model, offset: u32, _strobe: u32, _commit: bool, value: &mut u32) -> Status {
    let c = &m.core;
    match offset {
        DMA_SRC => {
            *value = c.src;
        }
        DMA_DST => {
            *value = c.dst;
        }
        DMA_LENGTH => {
            *value = c.length;
        }
        DMA_COMMAND => {
            *value = 0;
        }
        DMA_STATUS => {
            *value = (bit(c.phase != DMA_IDLE) as isize | (bit(c.done) as isize) << 1 | (bit(c.failed) as isize) << 2) as u32;
        }
        DMAIRQ_EN => {
            *value = c.irq_enable;
        }
        DMA_REMAINING => {
            *value = c.remaining;
        }
        DMA_FAULT => {
            *value = c.fault;
        }
        _ => {}
    }
    STATUS_OK
}

fn dma_fail(c: &mut CoreState, address: u32) {
    c.fault = address;
    c.failed = true;
    c.phase = DMA_IDLE;
}

// Reject wrapping descriptors and copy backward when the destination overlaps the source.
fn dma_start(c: &mut CoreState) {
    c.done = false;
    c.failed = false;
    c.fault = 0;
    c.remaining = c.length;
    if c.length == 0 {
        c.done = true;
    } else if c.src as u64 + c.length as u64 > 0x100000000 {
        dma_fail(c, c.src);
    } else if c.dst as u64 + c.length as u64 > 0x100000000 {
        dma_fail(c, c.dst);
    } else {
        c.reverse = c.dst > c.src && c.dst - c.src < c.length;
        let tail: u32 = if c.reverse { c.length - 1 } else { 0 };
        c.src_cursor = c.src + tail;
        c.dst_cursor = c.dst + tail;
        c.phase = READ_REQUEST;
    }
}

fn core_write(m: &mut Model, offset: u32, strobe: u32, data: u32) -> Status {
    if strobe == 0 {
        return STATUS_OK;
    }
    let mask = byte_mask(strobe);
    let mut old: u32 = 0;
    core_read(m, offset, 15, false, &mut old);
    let c = &mut m.core;
    let value = old & !mask | data & mask;
    if offset <= DMA_LENGTH && c.phase != DMA_IDLE {
        return STATUS_ACCESS_ERROR;
    }
    match offset {
        DMA_SRC => {
            c.src = value;
        }
        DMA_DST => {
            c.dst = value;
        }
        DMA_LENGTH => {
            c.length = value;
        }
        DMA_COMMAND => {
            if value & 1 != 0 {
                if c.phase != DMA_IDLE {
                    return STATUS_ACCESS_ERROR;
                }
                dma_start(c);
            }
        }
        DMA_STATUS => {
            c.done = c.done && data & mask & 2 == 0;
            c.failed = c.failed && data & mask & 4 == 0;
        }
        DMAIRQ_EN => {
            c.irq_enable = value & 3;
        }
        _ => {
            return STATUS_ACCESS_ERROR;
        }
    }
    STATUS_OK
}

// Use a whole word only when both cursors align in the current copy direction.
fn full_word(c: &CoreState) -> bool {
    let lane: u32 = if c.reverse { 3 } else { 0 };
    c.remaining >= 4 && c.src_cursor & 3 == lane && c.dst_cursor & 3 == lane
}

fn core_before(m: &mut Model, _i: &Input, o: &mut Output) {
    let c = &m.core;
    let write = c.phase == WRITE_REQUEST;
    let cursor: u32 = if write { c.dst_cursor } else { c.src_cursor };
    o.irq = c.irq_enable & (bit(c.done) as isize | (bit(c.failed) as isize) << 1) as u32 != 0;
    o.mem_req_valid = c.phase == READ_REQUEST || write;
    o.mem_req_write = write;
    o.mem_rsp_ready = c.phase == READ_RESPONSE || c.phase == WRITE_RESPONSE;
    if o.mem_req_valid {
        o.mem_req_addr = cursor & !0x3;
    }
    if write {
        o.mem_req_wdata = c.wdata;
        if full_word(c) {
            o.mem_req_wstrb = 15;
        } else {
            o.mem_req_wstrb = 1 << (cursor & 3);
        }
    }
}

// Advance progress only after the memory peer acknowledges a write.
fn core_after(m: &mut Model, i: &Input, o: &Output) {
    let c = &mut m.core;
    if o.mem_req_valid && i.mem_req_ready {
        if o.mem_req_write {
            c.phase = WRITE_RESPONSE;
        } else {
            c.phase = READ_RESPONSE;
        }
    } else if o.mem_rsp_ready && i.mem_rsp_valid {
        if i.mem_rsp_error {
            let mut address = c.dst_cursor;
            if c.phase == READ_RESPONSE {
                address = c.src_cursor;
            }
            dma_fail(c, address);
        } else if c.phase == READ_RESPONSE {
            if full_word(c) {
                c.wdata = i.mem_rsp_rdata;
            } else {
                c.wdata = (i.mem_rsp_rdata >> 8 * (c.src_cursor & 3) & 255) << 8 * (c.dst_cursor & 3);
            }
            c.phase = WRITE_REQUEST;
        } else {
            let amount: u32 = if full_word(c) { 4 } else { 1 };
            c.remaining -= amount;
            if c.remaining == 0 {
                c.done = true;
                c.phase = DMA_IDLE;
            } else {
                if c.reverse {
                    c.src_cursor -= amount;
                    c.dst_cursor -= amount;
                } else {
                    c.src_cursor += amount;
                    c.dst_cursor += amount;
                }
                c.phase = READ_REQUEST;
            }
        }
    }
}

// Compute each address from the burst descriptor instead of buffering every beat.
fn beat_address(b: &AxiBurst, index: u32) -> u64 {
    let stride: u64 = 0x1 << b.size;
    let next = b.address as u64 + index as u64 * stride;
    if b.kind == 0 {
        return b.address as u64;
    }
    if b.kind == 2 {
        let span = b.count as u64 * stride;
        let base = b.address as u64 / span * span;
        return base + (next - base) % span;
    }
    next
}

fn start_burst(
    b: &mut AxiBurst,
    address: u32,
    length: u32,
    size: u32,
    kind: u32,
    id: u32,
    lock: bool,
    width: u32,
) {
    b.active = true;
    b.valid = false;
    b.address = address;
    if length < 256 {
        b.count = length + 1;
    } else {
        b.count = 256;
    }
    b.index = 0;
    b.size = size;
    b.kind = kind;
    b.id = id;
    b.error = STATUS_ACCESS_ERROR;
    if lanes(address as u64, size) == 0
        || length > 255
        || kind > 2
        || lock
        || id >= 1 << width
        || kind == 0 && b.count > 16
        || kind == 2 && b.count != 2 && b.count != 4 && b.count != 8 && b.count != 16
    {
        return;
    }
    for beat in 0..b.count {
        let a = beat_address(b, beat);
        if a / 4096 != (address / 4096) as u64
            || (a + (1 << size) - 1) / 4096 != (address / 4096) as u64
        {
            return;
        }
    }
    b.error = STATUS_OK;
    b.valid = true;
}

// A one-beat elastic W buffer allows write data to arrive before its address.
fn bus_tick(m: &mut Model, s: &mut BusState, i: &Input, o: &mut Output) {
    if i.reset {
        return;
    }
    o.aw_ready = !s.aw.active && !s.bvalid;
    o.w_ready = !s.wbuf && !s.bvalid;
    o.ar_ready = !s.ar.active && !s.rvalid;
    o.b_valid = s.bvalid;
    o.r_valid = s.rvalid;
    if s.bvalid {
        o.bid = s.bid;
        o.b_resp = s.bresp;
        if i.b_ready {
            s.bvalid = false;
        }
    }
    if s.rvalid {
        o.rid = s.rid;
        o.r_data = s.rdata;
        o.r_resp = s.rresp;
        o.r_last = s.rlast;
        if i.r_ready {
            if s.rlast {
                s.ar.active = false;
            }
            s.rvalid = false;
        }
    }
    if i.aw_valid && o.aw_ready {
        start_burst(&mut s.aw, i.aw_addr, i.aw_len, i.aw_size, i.aw_burst, i.awid, i.aw_lock, m.config.id_width);
    }
    if i.ar_valid && o.ar_ready {
        start_burst(&mut s.ar, i.ar_addr, i.ar_len, i.ar_size, i.ar_burst, i.arid, i.ar_lock, m.config.id_width);
    }
    if i.w_valid && o.w_ready {
        s.wbuf = true;
        s.wdata = i.w_data;
        s.strobe = i.w_strb;
        s.last = i.w_last;
    }
    if s.aw.active && s.wbuf {
        let b = &mut s.aw;
        let last_beat = b.index + 1 == b.count;
        let mut status: Status = STATUS_OK;
        // Keep processing valid beats after a prior per-beat error.
        if last_beat != s.last {
            status = STATUS_ACCESS_ERROR;
        } else if b.valid {
            let address = beat_address(b, b.index) as u32;
            let lane_mask = lanes(address as u64, b.size);
            if s.strobe & !lane_mask != 0 {
                status = STATUS_ACCESS_ERROR;
            } else {
                status = write_word(m, address, s.strobe, s.wdata);
            }
        }
        if status > b.error {
            b.error = status;
        }
        b.index += 1;
        s.wbuf = false;
        if last_beat || s.last {
            b.active = false;
            s.bvalid = true;
            s.bid = b.id;
            s.bresp = b.error;
        }
    } else if s.ar.active && !s.rvalid {
        let b = &mut s.ar;
        s.rdata = 0;
        s.rresp = b.error;
        if b.error == STATUS_OK {
            let address = beat_address(b, b.index) as u32;
            s.rresp = read_word(m, address, lanes(address as u64, b.size), true, &mut s.rdata);
        }
        s.rvalid = true;
        b.index += 1;
        s.rlast = b.index == b.count;
        s.rid = b.id;
    }
}

// Keep unmapped addresses distinct from access errors for protocols with both codes.
fn in_window(m: &Model, address: u32) -> bool {
    address >= m.config.base_addr && ((address - m.config.base_addr) as u64) < m.window
}

fn read_word(m: &mut Model, address: u32, strobe: u32, commit: bool, value: &mut u32) -> Status {
    *value = 0;
    if !in_window(m, address) {
        return STATUS_DECODE_ERROR;
    }
    if strobe > 15 {
        return STATUS_ACCESS_ERROR;
    }
    let offset = address - m.config.base_addr & !0x3;
    let status = core_read(m, offset, strobe, commit, value);
    *value &= byte_mask(strobe);
    status
}

fn write_word(m: &mut Model, address: u32, strobe: u32, data: u32) -> Status {
    if !in_window(m, address) {
        return STATUS_DECODE_ERROR;
    }
    if strobe > 15 {
        return STATUS_ACCESS_ERROR;
    }
    let offset = address - m.config.base_addr & !0x3;
    core_write(m, offset, strobe, data)
}

fn drive_transfer(
    m: &mut Model,
    write: bool,
    address: u32,
    size: u32,
    mask: u32,
    value: &mut u32,
) -> Status {
    let mut i: Input = Input::default();
    i.aw_valid = write;
    i.w_valid = write;
    i.ar_valid = !write;
    i.aw_addr = address;
    i.ar_addr = address;
    i.aw_size = size;
    i.ar_size = size;
    i.aw_burst = 1;
    i.ar_burst = 1;
    i.w_last = true;
    i.w_strb = mask;
    i.w_data = *value;
    i.b_ready = true;
    i.r_ready = true;
    let mut accepted = false;
    for _ in 0..m.config.timeout {
        let o = m.tick(i);
        if accepted && write && o.b_valid {
            return o.b_resp;
        }
        if accepted && !write && o.r_valid {
            *value = o.r_data;
            return o.r_resp;
        }
        i.aw_valid = i.aw_valid && !o.aw_ready;
        i.w_valid = i.w_valid && !o.w_ready;
        i.ar_valid = i.ar_valid && !o.ar_ready;
        accepted = !i.aw_valid && !i.w_valid && !i.ar_valid;
    }
    STATUS_TIMEOUT
}

const ADDRESS_LIMIT: u64 = 4294967296;

// bit encodes a hardware flag in a register or signal word.
fn bit(value: bool) -> u32 {
    if value {
        return 1;
    }
    0
}

impl Default for Config {
    fn default() -> Self {
        Self {
            base_addr: 0,
            wait_states: 0,
            id_width: 4,
            timeout: 32,
            word_addressed: false,
        }
    }
}

impl Model {
    /// Validates the configuration and initializes an independent cycle model.
    pub fn new(c: Config) -> Result<Self, &'static str> {
        if c.base_addr % 4 != 0 || !(1..=16).contains(&c.id_width) || c.timeout == 0 {
            return Err("invalid bus configuration");
        }
        let window = 32;
        if u64::from(c.base_addr) + window > ADDRESS_LIMIT {
            return Err("peripheral window exceeds the bus address space");
        }
        let mut model = Self {
            config: c,
            core: CoreState::default(),
            ports: vec![BusState::default(); 1],
            cycle: 0,
            window,
        };
        core_reset(&mut model);
        Ok(model)
    }

    /// Samples the outputs for one bus cycle, then advances model state.
    pub fn tick(&mut self, input: Input) -> Output {
        if input.reset {
            self.ports.fill(BusState::default());
            core_reset(self);
        }
        let mut state = self.ports[0];
        let mut out = Output::default();
        core_before(self, &input, &mut out);
        bus_tick(self, &mut state, &input, &mut out);
        self.ports[0] = state;
        if !input.reset {
            core_after(self, &input, &out);
        }
        self.cycle = self.cycle.wrapping_add(1);
        out
    }

    /// Returns the number of elapsed model clocks.
    pub fn cycle(&self) -> u64 {
        self.cycle
    }

    /// Reads a right-justified value through the bus at the supplied byte offset.
    pub fn read(&mut self, offset: u32, bytes: u32) -> (u32, Status) {
        let mut value = 0;
        let status = self.transfer(false, offset, bytes, &mut value);
        (value, status)
    }

    /// Writes a right-justified value through the bus at the supplied byte offset.
    pub fn write(&mut self, offset: u32, bytes: u32, mut value: u32) -> Status {
        self.transfer(true, offset, bytes, &mut value)
    }

    /// Inspects a word by absolute byte address without consuming data or advancing the clock.
    pub fn peek(&mut self, address: u32) -> (u32, Status) {
        let mut value = 0;
        let status = read_word(self, address, 15, false, &mut value);
        (value, status)
    }

    fn transfer(&mut self, write: bool, offset: u32, bytes: u32, value: &mut u32) -> Status {
        let size = match bytes {
            1 => 0,
            2 => 1,
            4 => 2,
            _ => return STATUS_ACCESS_ERROR,
        };
        let address = u64::from(self.config.base_addr) + u64::from(offset);
        let mask = lanes(address, size);
        if mask == 0 || (write && bytes < 4 && *value >= (1 << (8 * bytes))) {
            return STATUS_ACCESS_ERROR;
        }
        let shift = 8 * (address & 3);
        let mut data = if write { *value << shift } else { 0 };
        let status = drive_transfer(self, write, address as u32, size, mask, &mut data);
        if status == STATUS_OK && !write {
            *value = (data & byte_mask(mask)) >> shift;
        }
        status
    }
}
