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

#include "peripheral_design.h"

#include <stdlib.h>
#include <string.h>

struct axi_burst {
    bool active, valid;
    uint32_t address;
    unsigned count, index, size, type, id;
    peripheral_status error;
};
typedef struct {
    struct axi_burst aw, ar;
    bool wbuf, last, bvalid, rvalid, rlast;
    unsigned strobe, bid, rid;
    peripheral_status bresp, rresp;
    uint32_t wdata, rdata;
} bus_state;

typedef enum { DMA_IDLE, READ_REQUEST, READ_RESPONSE, WRITE_REQUEST, WRITE_RESPONSE } dma_phase;
typedef struct {
    uint32_t src, dst, length, remaining, fault, src_cursor, dst_cursor, wdata, irq_enable;
    bool reverse, done, failed;
    dma_phase phase;
} core_state;

struct peripheral_design {
    peripheral_config config;
    core_state core;
    bus_state *ports;
    uint64_t cycle;
    uint64_t window;
};

/* Expand four byte enables to the corresponding little-endian data lanes. */
static uint32_t byte_mask(unsigned strobe)
{
    uint32_t mask = 0;
    for (unsigned lane = 0; lane < 4; ++lane) {
        if (strobe & (1u << lane))
            mask |= UINT32_C(0xff) << (8 * lane);
    }
    return mask;
}

/* Convert a naturally aligned size code into a nonzero byte-lane mask. */
static unsigned lanes(uint64_t address, unsigned size)
{
    if (size > 2 || address > UINT32_MAX)
        return 0;
    unsigned bytes = 1u << size;
    if (address & (bytes - 1))
        return 0;
    return ((1u << bytes) - 1) << (address & 3);
}

static bool in_window(const peripheral_design *m, uint32_t address);
static peripheral_status drive_transfer(peripheral_design *m, bool write, uint32_t address,
                                        unsigned size, unsigned mask, uint32_t *value);
static peripheral_status read_word(peripheral_design *m, uint32_t address, unsigned strobe,
                                   bool commit, uint32_t *value);
static peripheral_status write_word(peripheral_design *m, uint32_t address, unsigned strobe,
                                    uint32_t data);

static bool core_init(peripheral_design *m)
{
    m->window = 32;
    return true;
}

static void core_destroy(peripheral_design *m)
{
    (void)m;
}

static void core_reset(peripheral_design *m)
{
    memset(&m->core, 0, sizeof(m->core));
}

static peripheral_status core_read(peripheral_design *m, uint32_t offset, unsigned strobe,
                                   bool commit, uint32_t *value)
{
    (void)strobe;
    (void)commit;
    const core_state *c = &m->core;
    switch (offset) {
    case DMA_SRC:
        *value = c->src;
        break;
    case DMA_DST:
        *value = c->dst;
        break;
    case DMA_LENGTH:
        *value = c->length;
        break;
    case DMA_COMMAND:
        *value = 0;
        break;
    case DMA_STATUS:
        *value = (c->phase != DMA_IDLE) | (c->done << 1) | (c->failed << 2);
        break;
    case DMA_IRQ_EN:
        *value = c->irq_enable;
        break;
    case DMA_REMAINING:
        *value = c->remaining;
        break;
    case DMA_FAULT:
        *value = c->fault;
        break;
    }
    return PERIPHERAL_OK;
}

static void dma_fail(core_state *c, uint32_t address)
{
    c->fault = address;
    c->failed = true;
    c->phase = DMA_IDLE;
}

/* Reject wrapping descriptors and copy backward when the destination overlaps the source. */
static void dma_start(core_state *c)
{
    c->done = c->failed = false;
    c->fault = 0;
    c->remaining = c->length;
    if (!c->length) {
        c->done = true;
    } else if ((uint64_t)c->src + c->length > UINT64_C(0x100000000)) {
        dma_fail(c, c->src);
    } else if ((uint64_t)c->dst + c->length > UINT64_C(0x100000000)) {
        dma_fail(c, c->dst);
    } else {
        c->reverse = c->dst > c->src && c->dst - c->src < c->length;
        const uint32_t tail = c->reverse ? c->length - 1 : 0;
        c->src_cursor = c->src + tail;
        c->dst_cursor = c->dst + tail;
        c->phase = READ_REQUEST;
    }
}

static peripheral_status core_write(peripheral_design *m, uint32_t offset, unsigned strobe,
                                    uint32_t data)
{
    if (!strobe)
        return PERIPHERAL_OK;
    core_state *c = &m->core;
    uint32_t mask = byte_mask(strobe);
    uint32_t old = 0;
    core_read(m, offset, 15, false, &old);
    uint32_t value = (old & ~mask) | (data & mask);
    if (offset <= DMA_LENGTH && c->phase != DMA_IDLE)
        return PERIPHERAL_ACCESS_ERROR;
    switch (offset) {
    case DMA_SRC:
        c->src = value;
        break;
    case DMA_DST:
        c->dst = value;
        break;
    case DMA_LENGTH:
        c->length = value;
        break;
    case DMA_COMMAND:
        if (value & 1) {
            if (c->phase != DMA_IDLE)
                return PERIPHERAL_ACCESS_ERROR;
            dma_start(c);
        }
        break;
    case DMA_STATUS:
        c->done = c->done && !(data & mask & 2);
        c->failed = c->failed && !(data & mask & 4);
        break;
    case DMA_IRQ_EN:
        c->irq_enable = value & 3;
        break;
    default:
        return PERIPHERAL_ACCESS_ERROR;
    }
    return PERIPHERAL_OK;
}

/* Use a whole word only when both cursors align in the current copy direction. */
static bool full_word(const core_state *c)
{
    unsigned lane = c->reverse ? 3 : 0;
    return c->remaining >= 4 && (c->src_cursor & 3) == lane && (c->dst_cursor & 3) == lane;
}

static void core_before(peripheral_design *m, const peripheral_input *i, peripheral_output *o)
{
    (void)i;
    const core_state *c = &m->core;
    const bool write = c->phase == WRITE_REQUEST;
    uint32_t cursor = write ? c->dst_cursor : c->src_cursor;
    o->irq = (c->irq_enable & (c->done | (c->failed << 1))) != 0;
    o->mem_req_valid = c->phase == READ_REQUEST || write;
    o->mem_req_write = write;
    o->mem_rsp_ready = c->phase == READ_RESPONSE || c->phase == WRITE_RESPONSE;
    if (o->mem_req_valid)
        o->mem_req_addr = cursor & ~UINT32_C(3);
    if (write) {
        o->mem_req_wdata = c->wdata;
        o->mem_req_wstrb = full_word(c) ? 15 : 1u << (cursor & 3);
    }
}

/* Advance progress only after the memory peer acknowledges a write. */
static void core_after(peripheral_design *m, const peripheral_input *i, const peripheral_output *o)
{
    core_state *c = &m->core;
    if (o->mem_req_valid && i->mem_req_ready) {
        c->phase = o->mem_req_write ? WRITE_RESPONSE : READ_RESPONSE;
    } else if (o->mem_rsp_ready && i->mem_rsp_valid) {
        if (i->mem_rsp_error) {
            dma_fail(c, c->phase == READ_RESPONSE ? c->src_cursor : c->dst_cursor);
        } else if (c->phase == READ_RESPONSE) {
            c->wdata = full_word(c) ? i->mem_rsp_rdata
                                    : ((i->mem_rsp_rdata >> (8 * (c->src_cursor & 3))) & 255)
                                          << (8 * (c->dst_cursor & 3));
            c->phase = WRITE_REQUEST;
        } else {
            uint32_t amount = full_word(c) ? 4 : 1;
            c->remaining -= amount;
            if (!c->remaining) {
                c->done = true;
                c->phase = DMA_IDLE;
            } else {
                c->src_cursor += c->reverse ? 0u - amount : amount;
                c->dst_cursor += c->reverse ? 0u - amount : amount;
                c->phase = READ_REQUEST;
            }
        }
    }
}

/* Compute each address from the burst descriptor instead of buffering every beat. */
static uint64_t beat_address(const struct axi_burst *b, unsigned index)
{
    const uint64_t stride = UINT64_C(1) << b->size;
    const uint64_t next = (uint64_t)b->address + index * stride;
    if (b->type == 0)
        return b->address;
    if (b->type == 2) {
        const uint64_t span = b->count * stride;
        const uint64_t base = (uint64_t)b->address / span * span;
        return base + (next - base) % span;
    }
    return next;
}

static void start_burst(struct axi_burst *b, uint32_t address, unsigned length, unsigned size,
                        unsigned type, unsigned id, bool lock, unsigned width)
{
    b->active = true;
    b->valid = false;
    b->address = address;
    b->count = length < 256 ? length + 1 : 256;
    b->index = 0;
    b->size = size;
    b->type = type;
    b->id = id;
    b->error = PERIPHERAL_ACCESS_ERROR;
    if (!lanes(address, size) || length > 255 || type > 2 || lock || id >= (1u << width) ||
        (type == 0 && b->count > 16) ||
        (type == 2 && b->count != 2 && b->count != 4 && b->count != 8 && b->count != 16))
        return;
    for (unsigned beat = 0; beat < b->count; ++beat) {
        const uint64_t a = beat_address(b, beat);
        if (a / 4096 != address / 4096 || (a + (1u << size) - 1) / 4096 != address / 4096)
            return;
    }
    b->error = PERIPHERAL_OK;
    b->valid = true;
}

/* A one-beat elastic W buffer allows write data to arrive before its address. */
static void bus_tick(peripheral_design *m, bus_state *s, const peripheral_input *i,
                     peripheral_output *o)
{
    if (i->reset)
        return;
    o->awready = !s->aw.active && !s->bvalid;
    o->wready = !s->wbuf && !s->bvalid;
    o->arready = !s->ar.active && !s->rvalid;
    o->bvalid = s->bvalid;
    o->rvalid = s->rvalid;
    if (s->bvalid) {
        o->bid = s->bid;
        o->bresp = s->bresp;
        if (i->bready)
            s->bvalid = false;
    }
    if (s->rvalid) {
        o->rid = s->rid;
        o->rdata = s->rdata;
        o->rresp = s->rresp;
        o->rlast = s->rlast;
        if (i->rready) {
            if (s->rlast)
                s->ar.active = false;
            s->rvalid = false;
        }
    }
    if (i->awvalid && o->awready)
        start_burst(&s->aw, i->awaddr, i->awlen, i->awsize, i->awburst, i->awid, i->awlock,
                    m->config.id_width);
    if (i->arvalid && o->arready)
        start_burst(&s->ar, i->araddr, i->arlen, i->arsize, i->arburst, i->arid, i->arlock,
                    m->config.id_width);
    if (i->wvalid && o->wready) {
        s->wbuf = true;
        s->wdata = i->wdata;
        s->strobe = i->wstrb;
        s->last = i->wlast;
    }
    if (s->aw.active && s->wbuf) {
        struct axi_burst *b = &s->aw;
        const bool final = b->index + 1 == b->count;
        peripheral_status status = PERIPHERAL_OK;
        /* Keep processing valid beats after a prior per-beat error. */
        if (final != s->last) {
            status = PERIPHERAL_ACCESS_ERROR;
        } else if (b->valid) {
            const uint32_t address = (uint32_t)beat_address(b, b->index);
            const unsigned select = lanes(address, b->size);
            status = (s->strobe & ~select) ? PERIPHERAL_ACCESS_ERROR
                                           : write_word(m, address, s->strobe, s->wdata);
        }
        if (status > b->error)
            b->error = status;
        ++b->index;
        s->wbuf = false;
        if (final || s->last) {
            b->active = false;
            s->bvalid = true;
            s->bid = b->id;
            s->bresp = b->error;
        }
    } else if (s->ar.active && !s->rvalid) {
        struct axi_burst *b = &s->ar;
        s->rdata = 0;
        s->rresp = b->error;
        if (b->error == PERIPHERAL_OK) {
            const uint32_t address = (uint32_t)beat_address(b, b->index);
            s->rresp = read_word(m, address, lanes(address, b->size), true, &s->rdata);
        }
        s->rvalid = true;
        s->rlast = ++b->index == b->count;
        s->rid = b->id;
    }
}

peripheral_config peripheral_defaults(void)
{
    peripheral_config options = {0};
    options.base_addr = 0;
    options.id_width = 4;
    options.timeout = 32;

    return options;
}

peripheral_design *peripheral_create(const peripheral_config *config)
{
    peripheral_design *m = (peripheral_design *)calloc(1, sizeof(*m));
    if (!m)
        return NULL;
    m->config = config ? *config : peripheral_defaults();
    if (m->config.base_addr % 4 || m->config.id_width < 1 || m->config.id_width > 16 ||
        !m->config.timeout || !core_init(m) ||
        (uint64_t)m->config.base_addr + m->window > UINT64_C(0x100000000) ||
        1 > SIZE_MAX / sizeof(*m->ports)) {
        peripheral_destroy(m);
        return NULL;
    }
    m->ports = (bus_state *)calloc(1, sizeof(*m->ports));
    if (!m->ports) {
        peripheral_destroy(m);
        return NULL;
    }
    core_reset(m);
    return m;
}

void peripheral_destroy(peripheral_design *m)
{
    if (m) {
        core_destroy(m);
        free(m->ports);
        free(m);
    }
}

/* Keep unmapped addresses distinct from access errors for protocols with both codes. */
static bool in_window(const peripheral_design *m, uint32_t address)
{
    return address >= m->config.base_addr && address - m->config.base_addr < m->window;
}

static peripheral_status read_word(peripheral_design *m, uint32_t address, unsigned strobe,
                                   bool commit, uint32_t *value)
{
    *value = 0;
    if (!in_window(m, address))
        return PERIPHERAL_DECODE_ERROR;
    if (strobe > 15)
        return PERIPHERAL_ACCESS_ERROR;
    const uint32_t offset = (address - m->config.base_addr) & ~UINT32_C(3);
    peripheral_status status = core_read(m, offset, strobe, commit, value);
    *value &= byte_mask(strobe);
    return status;
}

static peripheral_status write_word(peripheral_design *m, uint32_t address, unsigned strobe,
                                    uint32_t data)
{
    if (!in_window(m, address))
        return PERIPHERAL_DECODE_ERROR;
    if (strobe > 15)
        return PERIPHERAL_ACCESS_ERROR;
    const uint32_t offset = (address - m->config.base_addr) & ~UINT32_C(3);
    return core_write(m, offset, strobe, data);
}

peripheral_status peripheral_peek(peripheral_design *m, uint32_t address, uint32_t *value)
{
    if (!m || !value)
        return PERIPHERAL_ACCESS_ERROR;
    return read_word(m, address, 15, false, value);
}

uint64_t peripheral_cycle(const peripheral_design *m)
{
    return m->cycle;
}

peripheral_output peripheral_tick(peripheral_design *m, peripheral_input i)
{
    const bool reset = i.reset;
    bus_state *s = m->ports;
    if (reset) {
        memset(s, 0, 1 * sizeof(*s));
        core_reset(m);
    }
    peripheral_output o = {0};
    core_before(m, &i, &o);
    bus_tick(m, s, &i, &o);
    if (!reset)
        core_after(m, &i, &o);
    ++m->cycle;
    return o;
}

peripheral_status peripheral_transfer(peripheral_design *m, bool write, uint32_t offset,
                                      unsigned bytes, uint32_t *value)
{
    if (!m || !value || (bytes != 1 && bytes != 2 && bytes != 4))
        return PERIPHERAL_ACCESS_ERROR;
    uint64_t address = (uint64_t)m->config.base_addr + offset;
    unsigned size = bytes == 4 ? 2 : bytes - 1;
    unsigned mask = lanes(address, size);
    if (!mask || (write && bytes < 4 && *value > ((1u << (8 * bytes)) - 1)))
        return PERIPHERAL_ACCESS_ERROR;

    const unsigned shift = 8 * (address & 3);
    uint32_t data = write ? *value << shift : 0;
    peripheral_status status = drive_transfer(m, write, (uint32_t)address, size, mask, &data);
    if (status == PERIPHERAL_OK && !write)
        *value = (data & byte_mask(mask)) >> shift;
    return status;
}

static peripheral_status drive_transfer(peripheral_design *m, bool write, uint32_t address,
                                        unsigned size, unsigned mask, uint32_t *value)
{
    peripheral_input i = {0};

    i.awvalid = i.wvalid = write;
    i.arvalid = !write;
    i.awaddr = i.araddr = address;
    i.awsize = i.arsize = size;
    i.awburst = i.arburst = 1;
    i.wlast = true;
    i.wstrb = mask;
    i.wdata = *value;
    i.bready = i.rready = true;
    bool accepted = false;
    for (unsigned cycle = 0; cycle < m->config.timeout; ++cycle) {
        peripheral_output o = peripheral_tick(m, i);
        if (accepted && write && o.bvalid)
            return (peripheral_status)o.bresp;
        if (accepted && !write && o.rvalid) {
            *value = o.rdata;
            return (peripheral_status)o.rresp;
        }
        i.awvalid = i.awvalid && !o.awready;
        i.wvalid = i.wvalid && !o.wready;
        i.arvalid = i.arvalid && !o.arready;
        accepted = !i.awvalid && !i.wvalid && !i.arvalid;
    }
    return PERIPHERAL_TIMEOUT;
}
