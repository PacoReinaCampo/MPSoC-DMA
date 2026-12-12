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

#include "../../../library/core/ahb4/peripheral_design.h"

#include <stdio.h>
#include <stdlib.h>

#define CHECK(expression)                                                                          \
    do {                                                                                           \
        if (!(expression)) {                                                                       \
            fprintf(stderr, "%s:%d: %s\n", "DMA / AHB4", __LINE__, #expression);                   \
            peripheral_destroy(model);                                                             \
            return EXIT_FAILURE;                                                                   \
        }                                                                                          \
    } while (0)

int main(void)
{
    peripheral_config config = peripheral_defaults();
    peripheral_design *model = peripheral_create(&config);
    peripheral_input idle = {0};
    uint32_t value;
    CHECK(model != NULL);
    CHECK(peripheral_cycle(model) == 0);
    idle.reset = true;
    peripheral_tick(model, idle);
    idle.reset = false;
    CHECK(peripheral_cycle(model) == 1);

    value = 0x101;
    CHECK(peripheral_transfer(model, true, DMA_SRC, 4, &value) == PERIPHERAL_OK);
    value = 0x203;
    CHECK(peripheral_transfer(model, true, DMA_DST, 4, &value) == PERIPHERAL_OK);
    value = 1;
    CHECK(peripheral_transfer(model, true, DMA_LENGTH, 4, &value) == PERIPHERAL_OK);
    CHECK(peripheral_transfer(model, true, DMA_IRQ_EN, 4, &value) == PERIPHERAL_OK);
    CHECK(peripheral_transfer(model, true, DMA_COMMAND, 4, &value) == PERIPHERAL_OK);
    idle.mem_req_ready = true;
    peripheral_output out = peripheral_tick(model, idle);
    CHECK(out.mem_req_valid && !out.mem_req_write && out.mem_req_addr == 0x100);
    idle.mem_req_ready = false;
    idle.mem_rsp_valid = true;
    idle.mem_rsp_rdata = UINT32_C(0x12345678);
    CHECK(peripheral_tick(model, idle).mem_rsp_ready);
    idle.mem_rsp_valid = false;
    idle.mem_req_ready = true;
    out = peripheral_tick(model, idle);
    CHECK(out.mem_req_valid && out.mem_req_write && out.mem_req_addr == 0x200);
    CHECK(out.mem_req_wstrb == 8 && out.mem_req_wdata == UINT32_C(0x56000000));
    idle.mem_rsp_valid = true;
    CHECK(peripheral_tick(model, idle).mem_rsp_ready);
    CHECK(peripheral_tick(model, idle).irq);
    CHECK(peripheral_peek(model, config.base_addr + DMA_REMAINING, &value) == PERIPHERAL_OK);
    CHECK(value == 0);

    peripheral_destroy(model);
    puts("DMA / AHB4 passed");
    return EXIT_SUCCESS;
}
