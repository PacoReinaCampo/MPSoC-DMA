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

use core_library_ahb4::code::peripheral_design::*;

fn main() {
    let mut invalid = Config::default();
    invalid.base_addr |= 1;
    assert!(Model::new(invalid).is_err());

    let config = Config::default();
    let mut model = Model::new(config).expect("valid configuration");

    let mut idle = Input::default();
    let mut value: u32;
    assert_eq!(model.cycle(), 0);
    idle.reset = true;
    model.tick(idle);
    idle.reset = false;
    assert_eq!(model.cycle(), 1);
    value = 0x101;
    assert_eq!(model.write(DMA_SRC, 4, value), STATUS_OK);
    value = 0x203;
    assert_eq!(model.write(DMA_DST, 4, value), STATUS_OK);
    value = 1;
    assert_eq!(model.write(DMA_LENGTH, 4, value), STATUS_OK);
    assert_eq!(model.write(DMAIRQ_EN, 4, value), STATUS_OK);
    assert_eq!(model.write(DMA_COMMAND, 4, value), STATUS_OK);
    idle.mem_req_ready = true;
    let mut out = model.tick(idle);
    assert!(out.mem_req_valid && !out.mem_req_write && out.mem_req_addr == 0x100);
    idle.mem_req_ready = false;
    idle.mem_rsp_valid = true;
    idle.mem_rsp_rdata = 0x12345678;
    assert!(model.tick(idle).mem_rsp_ready);
    idle.mem_rsp_valid = false;
    idle.mem_req_ready = true;
    out = model.tick(idle);
    assert!(out.mem_req_valid && out.mem_req_write && out.mem_req_addr == 0x200);
    assert!(out.mem_req_wstrb == 8 && out.mem_req_wdata == 0x56000000);
    idle.mem_rsp_valid = true;
    assert!(model.tick(idle).mem_rsp_ready);
    assert!(model.tick(idle).irq);
    assert_eq!(peek_into(&mut model, config.base_addr + DMA_REMAINING, &mut value), STATUS_OK);
    assert_eq!(value, 0);
    println!("DMA / AHB4 passed");
}

fn peek_into(model: &mut Model, address: u32, value: &mut u32) -> Status {
    let (data, status) = model.peek(address);
    *value = data;
    status
}
