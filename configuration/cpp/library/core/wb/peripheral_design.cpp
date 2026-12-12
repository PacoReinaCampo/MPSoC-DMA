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


#include "peripheral_design.hpp"

#include <algorithm>
#include <stdexcept>
#include <vector>

namespace mpsoc
{
namespace dma
{
namespace wb
{

namespace detail
{
struct BusState {

    bool pending, write;
    std::uint32_t addr, data;
    unsigned strobe, wait;
};

enum DmaPhase { DMA_IDLE, READ_REQUEST, READ_RESPONSE, WRITE_REQUEST, WRITE_RESPONSE };
struct CoreState {
    std::uint32_t src, dst, length, remaining, fault, src_cursor, dst_cursor, wdata, irq_enable;
    bool reverse, done, failed;
    DmaPhase phase;
};

struct ModelState {
    Config config;
    CoreState core;
    std::vector<BusState> ports;
    std::uint64_t cycle;
    std::uint64_t window;
};

/* Expand four byte enables to the corresponding little-endian data lanes. */
static std::uint32_t byte_mask(unsigned strobe)
{
    std::uint32_t mask = 0;
    for (unsigned lane = 0; lane < 4; ++lane) {
        if (strobe & (1u << lane))
            mask |= UINT32_C(0xff) << (8 * lane);
    }
    return mask;
}

/* Convert a naturally aligned size code into a nonzero byte-lane mask. */
static unsigned lanes(std::uint64_t address, unsigned size)
{
    if (size > 2 || address > UINT32_MAX)
        return 0;
    unsigned bytes = 1u << size;
    if (address & (bytes - 1))
        return 0;
    return ((1u << bytes) - 1) << (address & 3);
}

static bool in_window(const ModelState *m, std::uint32_t address);
static Status drive_transfer(ModelState *m, bool write, std::uint32_t address, unsigned size,
                             unsigned mask, std::uint32_t *value);
static Status read_word(ModelState *m, std::uint32_t address, unsigned strobe, bool commit,
                        std::uint32_t *value);
static Status write_word(ModelState *m, std::uint32_t address, unsigned strobe, std::uint32_t data);

static bool core_init(ModelState *m)
{
    m->window = 32;
    return true;
}

static void core_reset(ModelState *m)
{
    m->core = CoreState{};
}

static Status core_read(ModelState *m, std::uint32_t offset, unsigned strobe, bool commit,
                        std::uint32_t *value)
{
    (void)strobe;
    (void)commit;
    const CoreState *c = &m->core;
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

static void dma_fail(CoreState *c, std::uint32_t address)
{
    c->fault = address;
    c->failed = true;
    c->phase = DMA_IDLE;
}

/* Reject wrapping descriptors and copy backward when the destination overlaps the source. */
static void dma_start(CoreState *c)
{
    c->done = c->failed = false;
    c->fault = 0;
    c->remaining = c->length;
    if (!c->length) {
        c->done = true;
    } else if (static_cast<std::uint64_t>(c->src) + c->length > UINT64_C(0x100000000)) {
        dma_fail(c, c->src);
    } else if (static_cast<std::uint64_t>(c->dst) + c->length > UINT64_C(0x100000000)) {
        dma_fail(c, c->dst);
    } else {
        c->reverse = c->dst > c->src && c->dst - c->src < c->length;
        const std::uint32_t tail = c->reverse ? c->length - 1 : 0;
        c->src_cursor = c->src + tail;
        c->dst_cursor = c->dst + tail;
        c->phase = READ_REQUEST;
    }
}

static Status core_write(ModelState *m, std::uint32_t offset, unsigned strobe, std::uint32_t data)
{
    if (!strobe)
        return PERIPHERAL_OK;
    CoreState *c = &m->core;
    std::uint32_t mask = byte_mask(strobe);
    std::uint32_t old = 0;
    core_read(m, offset, 15, false, &old);
    std::uint32_t value = (old & ~mask) | (data & mask);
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
static bool full_word(const CoreState *c)
{
    unsigned lane = c->reverse ? 3 : 0;
    return c->remaining >= 4 && (c->src_cursor & 3) == lane && (c->dst_cursor & 3) == lane;
}

static void core_before(ModelState *m, const Input *i, Output *o)
{
    (void)i;
    const CoreState *c = &m->core;
    const bool write = c->phase == WRITE_REQUEST;
    std::uint32_t cursor = write ? c->dst_cursor : c->src_cursor;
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
static void core_after(ModelState *m, const Input *i, const Output *o)
{
    CoreState *c = &m->core;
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
            std::uint32_t amount = full_word(c) ? 4 : 1;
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

/* A Classic cycle terminates once, after any configured wait states. */
static void bus_tick(ModelState *m, BusState *s, const Input *i, Output *o)
{
    if (i->reset || !i->cyc_i || !i->stb_i) {
        s->pending = false;
        return;
    }
    if (!s->pending) {
        s->pending = true;
        s->addr = i->adr_i;
        s->data = i->dat_i;
        s->write = i->we_i;
        s->strobe = i->sel_i;
        s->wait = m->config.wait_states;
        return;
    }
    if (s->wait) {
        --s->wait;
        return;
    }
    const std::uint64_t addr =
        m->config.word_addressed ? static_cast<std::uint64_t>(s->addr) * 4 : s->addr;
    Status status = PERIPHERAL_ACCESS_ERROR;
    if (s->addr == i->adr_i && s->data == i->dat_i && s->write == i->we_i &&
        s->strobe == i->sel_i && s->strobe <= 15 && lanes(addr, 2)) {
        if (s->write)
            status = write_word(m, static_cast<std::uint32_t>(addr), s->strobe, s->data);
        else if (s->strobe)
            status = read_word(m, static_cast<std::uint32_t>(addr), s->strobe, true, &o->dat_o);
        else
            status = read_word(m, static_cast<std::uint32_t>(addr), 15, false, &o->dat_o);
        if (!s->strobe)
            o->dat_o = 0;
    }
    o->ack_o = status == PERIPHERAL_OK;
    o->err_o = !o->ack_o;
    s->pending = false;
}

/* Keep unmapped addresses distinct from access errors for protocols with both codes. */
static bool in_window(const ModelState *m, std::uint32_t address)
{
    return address >= m->config.base_addr && address - m->config.base_addr < m->window;
}

static Status read_word(ModelState *m, std::uint32_t address, unsigned strobe, bool commit,
                        std::uint32_t *value)
{
    *value = 0;
    if (!in_window(m, address))
        return PERIPHERAL_DECODE_ERROR;
    if (strobe > 15)
        return PERIPHERAL_ACCESS_ERROR;
    const std::uint32_t offset = (address - m->config.base_addr) & ~UINT32_C(3);
    Status status = core_read(m, offset, strobe, commit, value);
    *value &= byte_mask(strobe);
    return status;
}

static Status write_word(ModelState *m, std::uint32_t address, unsigned strobe, std::uint32_t data)
{
    if (!in_window(m, address))
        return PERIPHERAL_DECODE_ERROR;
    if (strobe > 15)
        return PERIPHERAL_ACCESS_ERROR;
    const std::uint32_t offset = (address - m->config.base_addr) & ~UINT32_C(3);
    return core_write(m, offset, strobe, data);
}

static Output tick(ModelState *m, const Input &i)
{
    const bool reset = i.reset;
    auto *s = &m->ports.front();
    if (reset) {
        std::fill(m->ports.begin(), m->ports.end(), BusState{});
        core_reset(m);
    }
    Output o{};
    core_before(m, &i, &o);
    bus_tick(m, s, &i, &o);
    if (!reset)
        core_after(m, &i, &o);
    ++m->cycle;
    return o;
}

static Status transfer(ModelState *m, bool write, std::uint32_t offset, unsigned bytes,
                       std::uint32_t *value)
{
    if (bytes != 1 && bytes != 2 && bytes != 4)
        return PERIPHERAL_ACCESS_ERROR;
    std::uint64_t address = static_cast<std::uint64_t>(m->config.base_addr) + offset;
    unsigned size = bytes == 4 ? 2 : bytes - 1;
    unsigned mask = lanes(address, size);
    if (!mask || (write && bytes < 4 && *value > ((1u << (8 * bytes)) - 1)))
        return PERIPHERAL_ACCESS_ERROR;

    const unsigned shift = 8 * (address & 3);
    std::uint32_t data = write ? *value << shift : 0;
    Status status =
        drive_transfer(m, write, static_cast<std::uint32_t>(address), size, mask, &data);
    if (status == PERIPHERAL_OK && !write)
        *value = (data & byte_mask(mask)) >> shift;
    return status;
}

static Status drive_transfer(ModelState *m, bool write, std::uint32_t address, unsigned size,
                             unsigned mask, std::uint32_t *value)
{
    (void)size;
    Input i{};

    i.cyc_i = i.stb_i = true;
    i.we_i = write;
    i.adr_i = m->config.word_addressed ? address >> 2 : address & ~UINT32_C(3);
    i.dat_i = *value;
    i.sel_i = mask;
    tick(m, i);
    for (unsigned cycle = 0; cycle < m->config.timeout; ++cycle) {
        Output o = tick(m, i);
        if (o.ack_o || o.err_o) {
            if (!write)
                *value = o.dat_o;
            return o.err_o ? PERIPHERAL_ACCESS_ERROR : PERIPHERAL_OK;
        }
    }
    return PERIPHERAL_TIMEOUT;
}

} // namespace detail

Config PeripheralDesign::defaults() noexcept
{
    Config options{};
    options.base_addr = 0;
    options.id_width = 4;
    options.timeout = 32;

    return options;
}

PeripheralDesign::PeripheralDesign(const Config &config) : state_(new detail::ModelState{})
{
    auto *m = state_.get();
    m->config = config;
    if (m->config.base_addr % 4 || m->config.id_width < 1 || m->config.id_width > 16 ||
        !m->config.timeout || !detail::core_init(m) ||
        static_cast<std::uint64_t>(m->config.base_addr) + m->window > UINT64_C(0x100000000))
        throw std::invalid_argument("Invalid peripheral configuration");

    m->ports.resize(1);
    detail::core_reset(m);
}

PeripheralDesign::~PeripheralDesign() = default;

Output PeripheralDesign::tick(const Input &input)
{
    return detail::tick(state_.get(), input);
}

Status PeripheralDesign::transfer(bool write, std::uint32_t offset, unsigned bytes,
                                  std::uint32_t &value)
{
    return detail::transfer(state_.get(), write, offset, bytes, &value);
}

Status PeripheralDesign::peek(std::uint32_t address, std::uint32_t &value) const
{
    return detail::read_word(state_.get(), address, 15, false, &value);
}

std::uint64_t PeripheralDesign::cycle() const noexcept
{
    return state_->cycle;
}

} // namespace wb
} // namespace dma
} // namespace mpsoc
