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
        AXI_ADDR_WIDTH = 32;
        AXI_DATA_WIDTH = 32;
        AXI_STRB_WIDTH = 4;
        OKAY = 0;
        EXOKAY = 1;
        SLVERR = 2;
        DECERR = 3;
        FIXED = 0;
        INCR = 1;
        WRAP = 2;
    end

    properties (SetAccess = private)
        id_width
    end

    properties (Access = private)
        aw = [];
        ar = [];
        w = [];
        b = [];
        r = [];
    end

    methods
        % Initialize the DMA and the AXI4 interface state.
        function obj = peripheral_design(base_addr, id_width)
            if nargin < 1
                base_addr = 0;
            end
            if nargin < 2
                id_width = 4;
            end
            obj.set_base(base_addr);
            validateattributes(id_width, {'numeric'}, {'scalar', 'integer', '>=', 1, '<=', 16});
            obj.id_width = id_width;
        end

        % Buffer independent address and data handshakes and hold B and R responses under backpressure.
        function o = tick(obj, varargin)
            s = obj.inputs(struct('awvalid', false, 'awaddr', 0, 'awlen', 0, 'awsize', 2, ...
                'awburst', 1, 'awid', 0, 'awlock', 0, 'awcache', 0, 'awprot', 0, 'awqos', 0, 'awregion', 0, ...
                'wvalid', false, 'wdata', 0, 'wstrb', 15, 'wlast', true, 'bready', false, ...
                'arvalid', false, 'araddr', 0, 'arlen', 0, 'arsize', 2, 'arburst', 1, 'arid', 0, 'arlock', 0, ...
                'arcache', 0, 'arprot', 0, 'arqos', 0, 'arregion', 0, 'rready', false, 'aresetn', true, ...
                'mem_req_ready', false, 'mem_rsp_valid', false, 'mem_rsp_rdata', 0, 'mem_rsp_error', false), varargin{:});
            if ~s.aresetn
                obj.clear_channels();
                obj.reset_core();
            end
            o = struct('awready', s.aresetn && isempty(obj.aw) && isempty(obj.b), ...
                'wready', s.aresetn && isempty(obj.w) && isempty(obj.b), ...
                'arready', s.aresetn && isempty(obj.ar) && isempty(obj.r), ...
                'bvalid', ~isempty(obj.b), 'bid', 0, 'bresp', obj.OKAY, 'rvalid', ~isempty(obj.r), ...
                'rid', 0, 'rdata', uint32(0), 'rresp', obj.OKAY, 'rlast', false);
            o = obj.memory_outputs(o);
            if o.bvalid
                o.bid = obj.b.ident;
                o.bresp = obj.b.resp;
            end
            if o.rvalid
                o.rid = obj.r.ident;
                o.rdata = obj.r.data;
                o.rresp = obj.r.resp;
                o.rlast = obj.r.last;
            end
            if ~s.aresetn
                return;
            end
            if o.bvalid && s.bready
                obj.b = [];
            end
            if o.rvalid && s.rready
                if obj.r.last
                    obj.ar = [];
                end
                obj.r = [];
            end
            if s.awvalid && o.awready
                obj.aw = obj.burst(s.awaddr, s.awlen, s.awsize, s.awburst, s.awid, s.awlock);
            end
            if s.arvalid && o.arready
                obj.ar = obj.burst(s.araddr, s.arlen, s.arsize, s.arburst, s.arid, s.arlock);
            end
            if s.wvalid && o.wready
                obj.w = struct('data', s.wdata, 'strobe', s.wstrb, 'last', logical(s.wlast));
            end
            % Buffer W independently so write data may precede its address.
            if ~isempty(obj.aw) && ~isempty(obj.w)
                t = obj.aw;
                w = obj.w;
                expected = t.index == t.count;
                if w.last ~= expected
                    t.resp = max(t.resp, obj.SLVERR);
                elseif ~isempty(t.addresses)
                    a = t.addresses(t.index);
                    try
                        obj.byte_mask(w.strobe);
                        assert(bitand(uint32(w.strobe), bitcmp(obj.lanes(a, t.size))) == 0, ...
                            'DMA:Access', 'Strobe outside transfer lanes');
                        obj.write_word(a, w.data, w.strobe);
                    catch exc
                        if ~obj.is_bus_error(exc)
                            rethrow(exc);
                        end
                        t.resp = max(t.resp, obj.error_response(exc));
                    end
                end
                obj.w = [];
                t.index = t.index+1;
                obj.aw = t;
                if expected || w.last
                    obj.b = struct('ident', t.ident, 'resp', t.resp);
                    obj.aw = [];
                end
            elseif ~isempty(obj.ar) && isempty(obj.r)
                t = obj.ar;
                d = uint32(0);
                resp = t.resp;
                if ~isempty(t.addresses)
                    a = t.addresses(t.index);
                    try
                        d = obj.read_word(a, obj.lanes(a, t.size));
                    catch exc
                        if ~obj.is_bus_error(exc)
                            rethrow(exc);
                        end
                        resp = obj.error_response(exc);
                    end
                end
                obj.r = struct('ident', t.ident, 'data', d, 'resp', resp, 'last', t.index == t.count);
                t.index = t.index+1;
                obj.ar = t;
            end
            obj.advance(o, s);
        end

        % Send one AW/W request pair and collect the B response.
        function o = write_transfer(obj, offset, data, strobe, size_code)
            if nargin < 4
                strobe = 15;
            end
            if nargin < 5
                size_code = 2;
            end
            o = obj.tick('awvalid', true, 'awaddr', obj.base_addr+offset, 'awsize', size_code, ...
                'wvalid', true, 'wdata', data, 'wstrb', strobe);
            assert(o.awready && o.wready, 'DMA:Busy', 'AXI write request not accepted');
            o = obj.tick('bready', true);
            assert(o.bvalid, 'DMA:Timeout', 'Missing AXI write response');
        end

        % Send one AR request and collect the R response.
        function o = read_transfer(obj, offset, size_code)
            if nargin < 3
                size_code = 2;
            end
            o = obj.tick('arvalid', true, 'araddr', obj.base_addr+offset, 'arsize', size_code);
            assert(o.arready, 'DMA:Busy', 'AXI read request not accepted');
            o = obj.tick('rready', true);
            assert(o.rvalid && o.rlast, 'DMA:Timeout', 'Missing AXI read response');
        end

        % Write a DMA register through the bus adapter.
        function write(obj, offset, data)
            o = obj.write_transfer(offset, data);
            assert(o.bresp == obj.OKAY, 'DMA:Access', 'AXI write failed');
        end

        % Read a DMA register through the bus adapter.
        function data = read(obj, offset)
            o = obj.read_transfer(offset);
            assert(o.rresp == obj.OKAY, 'DMA:Access', 'AXI read failed');
            data = o.rdata;
        end
    end

    methods (Access = private)
        % Discard outstanding AXI4 channel state on reset.
        function clear_channels(obj)
            obj.aw = [];
            obj.ar = [];
            obj.w = [];
            obj.b = [];
            obj.r = [];
        end

        % Validate the burst and compute beat addresses without crossing a 4 KiB boundary.
        function t = burst(obj, address, len, size_code, kind, ident, lock)
            a = double(address);
            n = double(len)+1;
            z = double(size_code);
            count_valid = isscalar(n) && isfinite(n) && n == floor(n) && n >= 1 && n <= 256;
            valid = count_valid && any(z == [0 1 2]) && a >= 0 && a <= 4294967295 && a == floor(a) && ...
                mod(a, 2^z) == 0 && any(kind == [obj.FIXED obj.INCR obj.WRAP]) && ~lock && ...
                (kind ~= obj.FIXED || n <= 16) && (kind ~= obj.WRAP || any(n == [2 4 8 16])) && ...
                ident >= 0 && ident<2^obj.id_width && ident == floor(ident);
            addresses = [];
            if valid
                step = 2^z;
                boundary = floor(a/(n*step))*(n*step);
                if kind == obj.FIXED
                    addresses = repmat(a, 1, n);
                else
                    addresses = a+(0:n-1)*step;
                end
                if kind == obj.WRAP
                    addresses = boundary+mod(addresses-boundary, n*step);
                end
                valid = all(floor(addresses/4096) == floor(a/4096)) && ...
                    all(floor((addresses+step-1)/4096) == floor(a/4096)) && all(addresses+step-1 <= 4294967295);
            end
            resp = obj.OKAY;
            if ~valid
                addresses = [];
                resp = obj.SLVERR;
            end
            t = struct('addresses', addresses, 'count', max(1, min(n, 256)), 'index', 1, 'size', z, 'ident', ident, 'resp', resp);
        end

        % Translate an address decode or register access failure to an AXI4 response.
        function r = error_response(obj, exc)
            r = obj.SLVERR;
            if strcmp(exc.identifier, 'DMA:Decode')
                r = obj.DECERR;
            end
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
