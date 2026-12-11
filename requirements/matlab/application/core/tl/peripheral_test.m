%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%%                                            __ _      _     _                  ##
%%                                           / _(_)    | |   | |                 ##
%%                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |                 ##
%%               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |                 ##
%%              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |                 ##
%%               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|                 ##
%%                  | |                                                          ##
%%                  |_|                                                          ##
%%                                                                               ##
%%                                                                               ##
%%              Peripheral-DMA for MPSoC                                         ##
%%              Direct Memory Access for MPSoC                                   ##
%%                                                                               ##
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%%                                                                               ##
%% Copyright (c) 2020-2024 by the author(s)                                      ##
%%                                                                               ##
%% Permission is hereby granted, free of charge, to any person obtaining a copy  ##
%% of this software and associated documentation files (the "Software"), to deal ##
%% in the Software without restriction, including without limitation the rights  ##
%% to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ##
%% copies of the Software, and to permit persons to whom the Software is         ##
%% furnished to do so, subject to the following conditions:                      ##
%%                                                                               ##
%% The above copyright notice and this permission notice shall be included in    ##
%% all copies or substantial portions of the Software.                           ##
%%                                                                               ##
%% THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ##
%% IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ##
%% FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ##
%% AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ##
%% LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ##
%% OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ##
%% THE SOFTWARE.                                                                 ##
%%                                                                               ##
%% ============================================================================= ##
%% Author(s):                                                                    ##
%%   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           ##
%%                                                                               ##
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

% Load the model paired with this bus test whether or not the current directory matches.
test_dir = fileparts(mfilename('fullpath'));
addpath(fullfile(test_dir, '..', '..', '..', 'library', 'core', 'tl'));
dma = peripheral_design();
dma.write(dma.IRQ_EN, 3);

% Source, destination, length, failure mode (0 none, 1 read, 2 write), expected beats.
cases = [
    16 96  9 0 3;
    17 98  5 0 5;
    16 20 10 0 4;
    16 96  0 0 0;
    17 98  5 1 0;
    17 98  5 2 0
];
for item = cases.'
    source = item(1);
    destination = item(2);
    len = item(3);
    failure = item(4);

    % Use a byte-addressed memory peer and keep a separate reference image.
    memory = uint8(mod(37 + 29 * (0:255), 256));
    reference = memory;
    if failure == 0
        reference(destination + (1:len)) = memory(source + (1:len));
    end
    dma.write(dma.SRC, source);
    dma.write(dma.DST, destination);
    dma.write(dma.LENGTH, len);
    dma.write(dma.COMMAND, 1);
    assert(double(dma.read(dma.STATUS)) == 1 + double(len == 0));
    fault = 0;
    beats = 0;
    left = len;

    while left > 0
        % Keep the request stalled for a cycle, then accept the same payload.
        req = dma.tick();
        assert(req.mem_req_valid && ~req.mem_rsp_ready && ~req.mem_req_write);
        assert(isequal(dma.tick('mem_req_ready', true), req));
        ack = dma.tick();
        assert(ack.mem_rsp_ready && ~ack.mem_req_valid);
        addr = req.mem_req_addr;
        assert(mod(addr, 4) == 0);
        if failure == 1
            fault = source;
            dma.tick('mem_rsp_valid', true, 'mem_rsp_error', true);
            break;
        end

        word = uint32(0);
        for lane = 0:3
            word = bitor(word, bitshift(uint32(memory(addr + lane + 1)), 8 * lane));
        end
        dma.tick('mem_rsp_valid', true, 'mem_rsp_rdata', word);
        req = dma.tick('mem_req_ready', true);
        assert(req.mem_req_valid && req.mem_req_write);
        addr = req.mem_req_addr;
        assert(mod(addr, 4) == 0);
        mask = req.mem_req_wstrb;
        assert(any(mask == [1 2 4 8 15]));
        ack = dma.tick();
        assert(ack.mem_rsp_ready && ~ack.mem_req_valid);
        if failure == 2
            fault = destination;
            dma.tick('mem_rsp_valid', true, 'mem_rsp_error', true);
            break;
        end
        for lane = 0:3
            if bitget(uint32(mask), lane + 1)
                memory(addr + lane + 1) = uint8(bitand(bitshift(req.mem_req_wdata, -8 * lane), uint32(255)));
            end
        end
        dma.tick('mem_rsp_valid', true);
        left = left - (1 + 3 * double(mask == 15));
        beats = beats + 1;
    end

    out = dma.tick();
    assert(~out.mem_req_valid && ~dma.busy && isequal(memory, reference));
    assert(double(dma.read(dma.STATUS)) == 2 + 2 * double(failure ~= 0));
    assert(double(dma.read(dma.REMAINING)) == left && double(dma.read(dma.FAULT)) == fault);
    assert(dma.irq && beats == item(5));
    dma.write(dma.STATUS, 6);
    assert(~dma.irq && dma.read(dma.STATUS) == 0);
end

% An overflowing range fails before any memory request is emitted.
dma.write(dma.SRC, hex2dec('FFFFFFFE'));
dma.write(dma.LENGTH, 3);
dma.write(dma.COMMAND, 1);
assert(dma.read(dma.STATUS) == 4 && dma.read(dma.REMAINING) == 3);
assert(dma.read(dma.FAULT) == uint32(hex2dec('FFFFFFFE')));
out = dma.tick();
assert(~out.mem_req_valid);

% Reset clears registers and interrupts.
dma.tick('reset', true);
assert(dma.read(dma.STATUS) == 0 && dma.read(dma.IRQ_EN) == 0 && ~dma.irq);
fprintf('TileLink UL DMA tests passed.\n');
