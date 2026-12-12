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

#ifndef MPSOC_DMA_AXI4_PERIPHERAL_DESIGN_HPP
#define MPSOC_DMA_AXI4_PERIPHERAL_DESIGN_HPP
#include <cstddef>
#include <cstdint>
#include <memory>

namespace mpsoc
{
namespace dma
{
namespace axi4
{

enum Status {
    PERIPHERAL_OK = 0,
    PERIPHERAL_ACCESS_ERROR = 2,
    PERIPHERAL_DECODE_ERROR = 3,
    PERIPHERAL_TIMEOUT = 4
};

/* Options supplied when allocating an independent model instance. */
struct Config {
    std::uint32_t base_addr{};
    unsigned wait_states{}, id_width{}, timeout{};
    bool word_addressed{};
};

/* DMA descriptor, progress and interrupt registers. */
enum Register {
    DMA_SRC = 0,
    DMA_DST = 4,
    DMA_LENGTH = 8,
    DMA_COMMAND = 12,
    DMA_STATUS = 16,
    DMA_IRQ_EN = 20,
    DMA_REMAINING = 24,
    DMA_FAULT = 28
};

/* AXI4 accepts independent AW, W and AR handshakes and retains stalled responses. */
struct Input {
    bool reset{}, awvalid{}, awlock{}, wvalid{}, wlast{true}, bready{}, arvalid{}, arlock{},
        rready{};
    std::uint32_t awaddr{}, araddr{}, wdata{};
    unsigned awid{}, awlen{}, awsize{2}, awburst{1}, wstrb{15}, arid{}, arlen{}, arsize{2},
        arburst{1};
    bool mem_req_ready{}, mem_rsp_valid{}, mem_rsp_error{};
    std::uint32_t mem_rsp_rdata{};
};
struct Output {
    bool awready{}, wready{}, bvalid{}, arready{}, rvalid{}, rlast{};
    std::uint32_t rdata{};
    unsigned bid{}, bresp{}, rid{}, rresp{};

    bool irq{}, mem_req_valid{}, mem_req_write{}, mem_rsp_ready{};
    std::uint32_t mem_req_addr{}, mem_req_wdata{};
    unsigned mem_req_wstrb{};
};

namespace detail
{
struct ModelState;
}

/* An independently owned peripheral and its AXI4 bus state. */
class PeripheralDesign
{
  public:
    static Config defaults() noexcept;

    // Allocate the model and reject invalid configuration with std::invalid_argument.
    explicit PeripheralDesign(const Config &config = defaults());
    ~PeripheralDesign();

    // Sample bus and peripheral outputs, then advance one clock.
    Output tick(const Input &input = Input{});

    // Drive a blocking 1-, 2- or 4-byte transfer with right-justified data.
    // Call while the bus is idle. A failed read leaves value unchanged.
    Status transfer(bool write, std::uint32_t offset, unsigned bytes, std::uint32_t &value);

    // Inspect a word by absolute byte address without side effects or a clock edge.
    Status peek(std::uint32_t address, std::uint32_t &value) const;
    std::uint64_t cycle() const noexcept;

  private:
    std::unique_ptr<detail::ModelState> state_;
};

} // namespace axi4
} // namespace dma
} // namespace mpsoc

#endif // MPSOC_DMA_AXI4_PERIPHERAL_DESIGN_HPP
