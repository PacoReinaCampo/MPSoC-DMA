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

classdef peripheral_design < handle
    % Cycle-based, single-channel memory-to-memory DMA.
    % Each bus tick returns the bus and memory outputs before advancing one clock.
    % The DMA uses aligned little-endian memory requests with byte write enables.
    % The memory peer returns one response per request and holds it until ready.
    % Reset both peers together to discard any outstanding transaction.

    properties (Constant)
        % Byte offsets from the bus base address.
        SRC = 0;
        DST = 4;
        LENGTH = 8;
        COMMAND = 12;
        STATUS = 16;
        IRQ_EN = 20;
        REMAINING = 24;
        FAULT = 28;
    end

    properties (Constant, Access = private)
        DMA_IDLE = 0;
        READ_REQUEST = 1;
        READ_RESPONSE = 2;
        WRITE_REQUEST = 3;
        WRITE_RESPONSE = 4;
    end

    properties (SetAccess = private)
        base_addr
    end

    properties (Access = private)
        source = 0
        destination = 0
        length_bytes = 0
        remaining = 0
        fault = 0
        source_cursor = 0
        dest_cursor = 0
        write_data = uint32(0)
        reverse = false
        done = false
        failed = false
        irq_enable = uint32(0)
        phase = 0
    end

    properties (Dependent, SetAccess = private)
        busy
        irq
    end

    methods
        function ready = get.busy(obj)
            ready = obj.phase ~= obj.DMA_IDLE;
        end

        function active = get.irq(obj)
            flags = uint32(obj.done + 2 * obj.failed);
            active = bitand(obj.irq_enable, flags) ~= 0;
        end

        function reg = decode(obj, address)
            address = double(address);
            assert(isscalar(address) && isfinite(address) && address == floor(address) && ...
                address >= obj.base_addr && address < obj.base_addr + 32, ...
                'DMA:Decode', 'Unmapped register address');
            reg = 4 * floor((address - obj.base_addr) / 4);
        end

        function value = read_word(obj, address, lanes)
            if nargin < 3
                lanes = 15;
            end
            value = bitand(obj.read_reg(obj.decode(address)), obj.byte_mask(lanes));
        end

        function write_word(obj, address, data, strobe)
            if nargin < 4
                strobe = 15;
            end
            reg = obj.decode(address);
            mask = obj.byte_mask(strobe);
            validateattributes(data, {'numeric'}, {'scalar', 'real', 'finite', 'integer', '>=', 0, '<=', 4294967295});
            if mask ~= 0
                obj.write_reg(reg, uint32(data), mask);
            end
        end
    end

    methods (Access = private)
        function set_base(obj, base_addr)
            validateattributes(base_addr, {'numeric'}, ...
                {'scalar', 'real', 'finite', 'integer', '>=', 0, '<=', 4294967264});
            assert(mod(double(base_addr), 4) == 0, 'DMA:Config', 'Base address must be word aligned');
            obj.base_addr = double(base_addr);
        end

        function reset_core(obj)
            % Clear the descriptor, progress, memory handshakes, and interrupt flags.
            obj.source = 0;
            obj.destination = 0;
            obj.length_bytes = 0;
            obj.remaining = 0;
            obj.fault = 0;
            obj.source_cursor = 0;
            obj.dest_cursor = 0;
            obj.write_data = uint32(0);
            obj.reverse = false;
            obj.done = false;
            obj.failed = false;
            obj.irq_enable = uint32(0);
            obj.phase = obj.DMA_IDLE;
        end

        function value = read_reg(obj, reg)
            % STATUS holds BUSY, DONE, and ERROR in bits 0, 1, and 2.
            switch reg
                case obj.SRC
                    value = uint32(obj.source);
                case obj.DST
                    value = uint32(obj.destination);
                case obj.LENGTH
                    value = uint32(obj.length_bytes);
                case obj.COMMAND
                    value = uint32(0);
                case obj.STATUS
                    value = uint32(obj.busy + 2 * obj.done + 4 * obj.failed);
                case obj.IRQ_EN
                    value = obj.irq_enable;
                case obj.REMAINING
                    value = uint32(obj.remaining);
                otherwise
                    value = uint32(obj.fault);
            end
        end

        function write_reg(obj, reg, data, mask)
            % Merge enabled lanes. STATUS uses write-one-to-clear rather than a merge.
            value = bitor(bitand(obj.read_reg(reg), bitcmp(mask)), bitand(data, mask));
            switch reg
                case {obj.SRC, obj.DST, obj.LENGTH}
                    assert(~obj.busy, 'DMA:Access', 'The descriptor is locked while busy');
                    switch reg
                        case obj.SRC
                            obj.source = double(value);
                        case obj.DST
                            obj.destination = double(value);
                        otherwise
                            obj.length_bytes = double(value);
                    end
                case obj.COMMAND
                    if bitget(value, 1)
                        assert(~obj.busy, 'DMA:Access', 'Cannot start while busy');
                        obj.start();
                    end
                case obj.STATUS
                    clear_bits = bitand(data, mask);
                    obj.done = obj.done && ~bitget(clear_bits, 2);
                    obj.failed = obj.failed && ~bitget(clear_bits, 3);
                case obj.IRQ_EN
                    obj.irq_enable = bitand(value, uint32(3));
                otherwise
                    error('DMA:Access', 'Read-only register');
            end
        end

        function start(obj)
            % Reject wrapping ranges. Copy backward if DST overlaps a higher part of SRC.
            obj.done = false;
            obj.failed = false;
            obj.fault = 0;
            obj.remaining = obj.length_bytes;
            if obj.length_bytes == 0
                obj.done = true;
            elseif obj.source + obj.length_bytes > 2^32
                obj.fail(obj.source);
            elseif obj.destination + obj.length_bytes > 2^32
                obj.fail(obj.destination);
            else
                delta = obj.destination - obj.source;
                obj.reverse = delta > 0 && delta < obj.length_bytes;
                tail = double(obj.reverse) * (obj.length_bytes - 1);
                obj.source_cursor = obj.source + tail;
                obj.dest_cursor = obj.destination + tail;
                obj.phase = obj.READ_REQUEST;
            end
        end

        function fail(obj, address)
            obj.fault = address;
            obj.failed = true;
            obj.phase = obj.DMA_IDLE;
        end

        function yes = full_word(obj)
            lane = 3 * double(obj.reverse);
            yes = obj.remaining >= 4 && mod(obj.source_cursor, 4) == lane && mod(obj.dest_cursor, 4) == lane;
        end

        function out = memory_outputs(obj, out)
            % Drive the memory port from the current phase. A stalled request stays stable.
            out.irq = obj.irq;
            out.mem_req_valid = any(obj.phase == [obj.READ_REQUEST obj.WRITE_REQUEST]);
            out.mem_req_write = obj.phase == obj.WRITE_REQUEST;
            out.mem_req_addr = 0;
            out.mem_req_wdata = uint32(0);
            out.mem_req_wstrb = 0;
            out.mem_rsp_ready = any(obj.phase == [obj.READ_RESPONSE obj.WRITE_RESPONSE]);
            if obj.phase == obj.READ_REQUEST
                out.mem_req_addr = 4 * floor(obj.source_cursor / 4);
            elseif obj.phase == obj.WRITE_REQUEST
                out.mem_req_addr = 4 * floor(obj.dest_cursor / 4);
                out.mem_req_wdata = obj.write_data;
                if obj.full_word()
                    out.mem_req_wstrb = 15;
                else
                    out.mem_req_wstrb = 2^mod(obj.dest_cursor, 4);
                end
            end
        end

        function advance(obj, out, signals)
            % Use the pre-edge handshakes. A new START cannot consume a request on this edge.
            if out.mem_req_valid && signals.mem_req_ready
                if out.mem_req_write
                    obj.phase = obj.WRITE_RESPONSE;
                else
                    obj.phase = obj.READ_RESPONSE;
                end
            elseif out.mem_rsp_ready && signals.mem_rsp_valid
                if obj.phase == obj.READ_RESPONSE
                    if signals.mem_rsp_error
                        obj.fail(obj.source_cursor);
                    else
                        validateattributes(signals.mem_rsp_rdata, {'numeric'}, ...
                            {'scalar', 'real', 'finite', 'integer', '>=', 0, '<=', 4294967295});
                        value = uint32(signals.mem_rsp_rdata);
                        if ~obj.full_word()
                            value = bitand(bitshift(value, -8 * mod(obj.source_cursor, 4)), uint32(255));
                            value = bitshift(value, 8 * mod(obj.dest_cursor, 4));
                        end
                        obj.write_data = value;
                        obj.phase = obj.WRITE_REQUEST;
                    end
                elseif signals.mem_rsp_error
                    obj.fail(obj.dest_cursor);
                else
                    % Count bytes only after the memory acknowledges the write.
                    amount = 1 + 3 * double(obj.full_word());
                    obj.remaining = obj.remaining - amount;
                    if obj.remaining == 0
                        obj.done = true;
                        obj.phase = obj.DMA_IDLE;
                    else
                        increment = amount * (1 - 2 * double(obj.reverse));
                        obj.source_cursor = obj.source_cursor + increment;
                        obj.dest_cursor = obj.dest_cursor + increment;
                        obj.phase = obj.READ_REQUEST;
                    end
                end
            end
        end
    end

    properties (Constant)
        ADDRESS_BITS = 32;
        DATA_BITS = 32;
        MASK_BITS = 4;
        PUT_FULL_DATA = 0;
        PUT_PARTIAL_DATA = 1;
        GET = 4;
        ACCESS_ACK = 0;
        ACCESS_ACK_DATA = 1;
    end

    properties (SetAccess = private)
        source_width
    end

    properties (Access = private)
        response = []
    end

    methods
        % Initialize the DMA and the TileLink UL interface state.
        function obj = peripheral_design(base_addr, source_width)
            if nargin < 1
                base_addr = 0;
            end
            if nargin < 2
                source_width = 4;
            end
            obj.set_base(base_addr);
            validateattributes(source_width, {'numeric'}, {'scalar', 'integer', '>=', 1, '<=', 16});
            obj.source_width = source_width;
        end

        % Validate an A-channel request and keep the D-channel response stable until accepted.
        function o = tick(obj, varargin)
            s = obj.inputs(struct('a_valid', false, 'a_opcode', 4, 'a_param', 0, 'a_size', 2, ...
                'a_source', 0, 'a_address', 0, 'a_mask', 15, 'a_data', 0, 'a_corrupt', false, ...
                'd_ready', false, 'reset', false, ...
                'mem_req_ready', false, 'mem_rsp_valid', false, 'mem_rsp_rdata', 0, 'mem_rsp_error', false), varargin{:});
            if s.reset
                obj.response = [];
                obj.reset_core();
            end
            o = struct('a_ready', ~s.reset && isempty(obj.response), 'd_valid', ~isempty(obj.response), ...
                'd_opcode', 0, 'd_param', 0, 'd_size', 0, 'd_source', 0, 'd_sink', 0, ...
                'd_denied', false, 'd_data', uint32(0), 'd_corrupt', false);
            o = obj.memory_outputs(o);
            if ~isempty(obj.response)
                names = fieldnames(obj.response);
                for k = 1:numel(names)
                    n = names{k};
                    o.(n) = obj.response.(n);
                end
            end
            if s.reset
                return;
            end
            if o.d_valid && s.d_ready
                obj.response = [];
            end
            if s.a_valid && o.a_ready
                d = uint32(0);
                denied = false;
                get = s.a_opcode == obj.GET;
                try
                    m = obj.lanes(s.a_address, s.a_size);
                    obj.byte_mask(s.a_mask);
                    assert(s.a_param == 0 && ~s.a_corrupt && s.a_source >= 0 && ...
                        s.a_source<2^obj.source_width && s.a_source == floor(s.a_source), ...
                        'DMA:Access', 'Invalid TileLink request');
                    if any(s.a_opcode == [obj.GET obj.PUT_FULL_DATA])
                        assert(s.a_mask == m, 'DMA:Access', 'Invalid full-transfer mask');
                    elseif s.a_opcode == obj.PUT_PARTIAL_DATA
                        assert(bitand(uint32(s.a_mask), bitcmp(m)) == 0, 'DMA:Access', 'Partial mask outside transfer lanes');
                    else
                        error('DMA:Access', 'Unsupported TL-UL opcode');
                    end
                    if get
                        d = obj.read_word(s.a_address, m);
                    else
                        obj.write_word(s.a_address, s.a_data, s.a_mask);
                    end
                catch exc
                    if ~obj.is_bus_error(exc)
                        rethrow(exc);
                    end
                    denied = true;
                end
                % Hold D payload until the receiver accepts it.
                obj.response = struct('d_opcode', double(get), 'd_size', s.a_size, 'd_source', s.a_source, ...
                    'd_denied', denied, 'd_data', d, 'd_corrupt', denied && get);
            end
            obj.advance(o, s);
        end

        % Send a request on A and collect its response on D.
        function o = transfer(obj, offset, data, opcode, size_code, mask)
            if nargin < 3
                data = [];
            end
            if nargin < 4
                opcode = obj.PUT_FULL_DATA;
                if isempty(data)
                    opcode = obj.GET;
                end
            end
            if nargin < 5
                size_code = 2;
            end
            if nargin < 6
                mask = 15;
            end
            if isempty(data)
                data = 0;
            end
            r = obj.tick('a_valid', true, 'a_address', obj.base_addr+offset, 'a_data', data, ...
                'a_opcode', opcode, 'a_size', size_code, 'a_mask', mask);
            assert(r.a_ready, 'DMA:Busy', 'TileLink request not accepted');
            o = obj.tick('d_ready', true);
            assert(o.d_valid, 'DMA:Timeout', 'Missing TileLink response');
        end

        % Write a DMA register through the bus adapter.
        function write(obj, offset, data)
            o = obj.transfer(offset, data);
            assert(~o.d_denied, 'DMA:Access', 'TileLink write failed');
        end

        % Read a DMA register through the bus adapter.
        function data = read(obj, offset)
            o = obj.transfer(offset);
            assert(~o.d_denied, 'DMA:Access', 'TileLink read failed');
            data = o.d_data;
        end
    end

    methods (Static, Access = private)
        function s = inputs(s, varargin)
            if numel(varargin) == 1 && isstruct(varargin{1})
                t = varargin{1};
                assert(isscalar(t), 'DMA:Input', 'Expected scalar structure');
                names = fieldnames(t);
                for k = 1:numel(names)
                    n = names{k};
                    assert(isfield(s, n), 'DMA:Input', 'Unknown field: %s', n);
                    s.(n) = t.(n);
                end
            else
                assert(mod(numel(varargin), 2) == 0, 'DMA:Input', 'Expected name/value pairs');
                for k = 1:2:numel(varargin)
                    n = char(varargin{k});
                    assert(isfield(s, n), 'DMA:Input', 'Unknown field: %s', n);
                    s.(n) = varargin{k+1};
                end
            end
        end

        function s = lanes(address, size_code)
            a = double(address);
            n = double(size_code);
            assert(isscalar(a) && isfinite(a) && a >= 0 && a <= 4294967295 && a == floor(a) && ...
                isscalar(n) && any(n == [0 1 2]) && mod(a, 2^n) == 0, 'DMA:Access', 'Unsupported size or alignment');
            s = uint32((2^(2^n)-1)*2^mod(a, 4));
        end

        function mask = byte_mask(strobe)
            validateattributes(strobe, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', 15});
            mask = uint32(0);
            for k = 0:3
                if bitget(uint32(strobe), k+1)
                    mask = bitor(mask, bitshift(uint32(255), 8*k));
                end
            end
        end

        function yes = is_bus_error(exc)
            yes = strncmp(exc.identifier, 'DMA:', 4) || strncmp(exc.identifier, 'MATLAB:expected', 15) || ...
                strncmp(exc.identifier, 'MATLAB:validators:', 18) || strncmp(exc.identifier, 'Octave:invalid-input-arg', 24);
        end

        function n = wait_count(n)
            validateattributes(n, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'});
            n = double(n);
        end
    end
end
