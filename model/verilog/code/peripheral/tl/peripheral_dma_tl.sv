// Single-channel memory-to-memory DMA with a register interface on TileLink UL.
// The memory port uses the bus clock and shares its reset.

module peripheral_dma_tl #(
    parameter int SOURCE_WIDTH       = 4,
    parameter logic [31:0] BASE_ADDR = 32'h00000000
) (
    input logic clk,
    input logic rst,

    // Level interrupt from enabled completion or error flags.
    output logic irq,

    // TileLink request channel (A).
    input logic a_valid,
    output logic a_ready,
    input logic [2:0] a_opcode,
    input logic [2:0] a_param,
    input logic [2:0] a_size,
    input logic [SOURCE_WIDTH - 1:0] a_source,
    input logic [31:0] a_address,
    input logic [3:0] a_mask,
    input logic [31:0] a_data,
    input logic a_corrupt,

    // TileLink response channel (D).
    output logic d_valid,
    input logic d_ready,
    output logic [2:0] d_opcode,
    output logic [1:0] d_param,
    output logic [2:0] d_size,
    output logic [SOURCE_WIDTH - 1:0] d_source,
    output logic d_sink,
    output logic d_denied,
    output logic [31:0] d_data,
    output logic d_corrupt,

    // Memory requests use aligned byte addresses and little-endian write strobes.
    // Keep the response valid until ready. Return one response per accepted request.
    // Reset the memory peer with the DMA to discard outstanding transactions.
    output logic mem_req_valid,
    input  logic mem_req_ready,
    output logic mem_req_write,
    output logic [31:0] mem_req_addr,
    output logic [31:0] mem_req_wdata,
    output logic [3:0] mem_req_wstrb,
    input  logic mem_rsp_valid,
    output logic mem_rsp_ready,
    input  logic [31:0] mem_rsp_rdata,
    input  logic mem_rsp_error
);
    typedef logic [31:0] word_t;
    localparam int WINDOW_SIZE = 32;

    // Byte offsets from BASE_ADDR. Program SRC, DST, and LENGTH, then write START.
    // Addresses and lengths are in bytes. A zero-length transfer completes without memory traffic.
    localparam int REG_SRC       =  0;  // R/W: source byte address.
    localparam int REG_DST       =  4;  // R/W: destination byte address.
    localparam int REG_LENGTH    =  8;  // R/W: number of bytes to copy.
    localparam int REG_COMMAND   = 12;  // W: bit 0 starts a transfer; reads return zero.
    localparam int REG_STATUS    = 16;  // R: busy, done, error in bits 0, 1, 2. Done/error are W1C.
    localparam int REG_IRQ_EN    = 20;  // R/W: interrupt enables for done and error in bits 0 and 1.
    localparam int REG_REMAINING = 24;  // R: bytes without a successful write response.
    localparam int REG_FAULT     = 28;  // R: byte address of the failed access or invalid range.

    localparam int RESP_OKAY   = 0;
    localparam int RESP_SLVERR = 2;
    localparam int RESP_DECERR = 3;

    typedef enum logic [2:0] {
        IDLE, READ_REQUEST, READ_RESPONSE, WRITE_REQUEST, WRITE_RESPONSE
    } phase_t;

    typedef struct packed {
        word_t source;
        word_t destination;
        word_t length;
        word_t remaining;
        word_t source_cursor;
        word_t dest_cursor;
        word_t write_data;
        word_t fault_addr;
        phase_t phase;
        logic reverse;
        logic done;
        logic error;
        logic [1:0] irq_enable;

        // Transaction state for the bus interface.
        // Buffered TileLink D-channel response.
        logic signed [31:0] d_pending;
        logic signed [31:0] d_op;
        logic signed [31:0] d_sz;
        logic signed [31:0] d_src;
        logic signed [31:0] d_error;
        word_t d_value;
        logic signed [31:0] d_bad;
    } state_t;

    typedef struct packed {
        word_t data;
        int err;
    } result_t;

    // Bus protocol encodings.
    localparam int TL_PUT_FULL        = 0;
    localparam int TL_PUT_PARTIAL     = 1;
    localparam int TL_GET             = 4;
    localparam int TL_ACCESS_ACK      = 0;
    localparam int TL_ACCESS_ACK_DATA = 1;

    function automatic word_t word(input int n);
        return word_t'(n);
    endfunction

    function automatic word_t shl(input word_t v, input int n);
        return v << n;
    endfunction

    function automatic int pow2(input int n);
        return 32'd1 << n;
    endfunction

    function automatic int field(input word_t v, input int lo, input int width);
        return int'((v >> lo) & ((32'h1 << width) - 1));
    endfunction

    function automatic int bitval(input int n, input int k);
        return (n >> k) & 1;
    endfunction

    function automatic bit has(input int n, input int k);
        return bitval(n, k) == 1;
    endfunction

    function automatic word_t byte_mask(input int m);
        word_t v;
        v = word(0);
        for (int k = 0; k < 4; k++) begin
            if (has(m, k)) begin
                v = (v | shl(word(255), (8 * k)));
            end
        end
        return v;
    endfunction

    function automatic int iand(input int a, b);
        return a & b;
    endfunction

    function automatic int lanes(input word_t addr, input int size);
        int lo;
        int n;
        if (((size < 0) || (size > 2))) begin
            return 0;
        end
        lo = field(addr, 0, 2);
        n = pow2(size);
        if ((iand(lo, (n - 1)) != 0)) begin
            return 0;
        end
        return ((pow2(n) - 1) * pow2(lo));
    endfunction

    // The elaboration check prevents address-space wrap in the register window.
    function automatic int decode(input word_t addr);
        word_t delta;
        delta = addr - BASE_ADDR;
        if (delta >= word(WINDOW_SIZE))
            return -1;
        return int'(delta & 32'hFFFFFFFC);
    endfunction

    function automatic bit irq_active(input state_t s);
        return (s.done && s.irq_enable[0]) || (s.error && s.irq_enable[1]);
    endfunction

    function automatic word_t peek_reg(input state_t s, input int offset);
        case (offset)
            REG_SRC:       return s.source;
            REG_DST:       return s.destination;
            REG_LENGTH:    return s.length;
            REG_STATUS:    return {29'b0, s.error, s.done, (s.phase != IDLE)};
            REG_IRQ_EN:    return word(int'(s.irq_enable));
            REG_REMAINING: return s.remaining;
            REG_FAULT:     return s.fault_addr;
            default:       return '0;
        endcase
    endfunction

    function automatic bit range_valid(input word_t addr, input word_t length);
        return (33'(addr) + 33'(length)) <= 33'h100000000;
    endfunction

    // Overlapping ranges are copied backward when DST is above SRC.
    // An invalid range sets ERROR without issuing a memory request.
    task automatic start_dma(inout state_t s);
        s.done = 1'b0;
        s.error = 1'b0;
        s.fault_addr = '0;
        s.remaining = s.length;
        s.phase = IDLE;
        if (s.length == 0)
            s.done = 1'b1;
        else if (!range_valid(s.source, s.length)) begin
            s.error = 1'b1;
            s.fault_addr = s.source;
        end else if (!range_valid(s.destination, s.length)) begin
            s.error = 1'b1;
            s.fault_addr = s.destination;
        end else begin
            s.reverse = (s.destination > s.source) && ((s.destination - s.source) < s.length);
            s.source_cursor = s.reverse ? s.source + (s.length - 1) : s.source;
            s.dest_cursor = s.reverse ? s.destination + (s.length - 1) : s.destination;
            s.phase = READ_REQUEST;
        end
    endtask

    // Merge only enabled byte lanes. The descriptor stays fixed while busy.
    task automatic access_reg(
        inout state_t s,
        input word_t addr,
        input int wr,
        input word_t data,
        input int mask,
        output result_t result
    );
        int offset;
        word_t enabled, value;
        result = '{data: '0, err: RESP_OKAY};
        offset = decode(addr);
        if (offset < 0) begin
            result.err = RESP_DECERR;
            return;
        end
        enabled = byte_mask(mask);
        if (wr == 0) begin
            result.data = peek_reg(s, offset) & enabled;
            return;
        end
        if (mask == 0)
            return;

        value = (peek_reg(s, offset) & ~enabled) | (data & enabled);
        case (offset)
            REG_SRC, REG_DST, REG_LENGTH: begin
                if (s.phase != IDLE)
                    result.err = RESP_SLVERR;
                else begin
                    case (offset)
                        REG_SRC: s.source = value;
                        REG_DST: s.destination = value;
                        default: s.length = value;
                    endcase
                end
            end
            REG_COMMAND: begin
                if (value[0]) begin
                    if (s.phase != IDLE)
                        result.err = RESP_SLVERR;
                    else
                        start_dma(s);
                end
            end
            REG_STATUS: begin
                if ((mask & 1) != 0) begin
                    if (data[1]) s.done = 1'b0;
                    if (data[2]) s.error = 1'b0;
                end
            end
            REG_IRQ_EN: s.irq_enable = value[1:0];
            default: result.err = RESP_SLVERR;
        endcase
    endtask

    // Use a whole-word beat when both cursors cover the same number of aligned bytes.
    // Otherwise read a word, extract the selected byte, and write with one byte strobe.
    function automatic bit full_word(input state_t s);
        logic [1:0] edge_lane;
        edge_lane = s.reverse ? 2'd3 : 2'd0;
        return (s.remaining >= 4) &&
               (s.source_cursor[1:0] == edge_lane) && (s.dest_cursor[1:0] == edge_lane);
    endfunction

    // Advance only on accepted memory requests and responses. A start written this
    // cycle enters READ_REQUEST at the next edge and cannot consume a handshake early.
    task automatic tick_dma(
        inout state_t s,
        input state_t current,
        input bit req_ready,
        input bit rsp_valid,
        input bit rsp_error,
        input word_t rsp_data
    );
        word_t amount;
        case (current.phase)
            READ_REQUEST: if (req_ready) s.phase = READ_RESPONSE;
            READ_RESPONSE: if (rsp_valid) begin
                if (rsp_error) begin
                    s.fault_addr = current.source_cursor;
                    s.error = 1'b1;
                    s.phase = IDLE;
                end else begin
                    if (full_word(current))
                        s.write_data = rsp_data;
                    else
                        s.write_data = ((rsp_data >> (8 * int'(current.source_cursor[1:0]))) & 32'hFF)
                                       << (8 * int'(current.dest_cursor[1:0]));
                    s.phase = WRITE_REQUEST;
                end
            end
            WRITE_REQUEST: if (req_ready) s.phase = WRITE_RESPONSE;
            WRITE_RESPONSE: if (rsp_valid) begin
                if (rsp_error) begin
                    s.fault_addr = current.dest_cursor;
                    s.error = 1'b1;
                    s.phase = IDLE;
                end else begin
                    amount = full_word(current) ? 32'd4 : 32'd1;
                    s.remaining = current.remaining - amount;
                    if (s.remaining == 0) begin
                        s.done = 1'b1;
                        s.phase = IDLE;
                    end else begin
                        s.source_cursor = current.reverse ? current.source_cursor - amount
                                                          : current.source_cursor + amount;
                        s.dest_cursor = current.reverse ? current.dest_cursor - amount
                                                        : current.dest_cursor + amount;
                        s.phase = READ_REQUEST;
                    end
                end
            end
            default: begin end
        endcase
    endtask

    function automatic state_t reset_state();
        return '0;
    endfunction

    state_t q, next_state;

    // Validate the complete DMA register window.
    initial begin
        assert (BASE_ADDR[1:0] == 2'b00)
            else $fatal(1, "BASE_ADDR must be word aligned");
        assert (33'(BASE_ADDR) + 33'(WINDOW_SIZE) <= 33'h100000000)
            else $fatal(1, "DMA register window exceeds the address space");
        assert (SOURCE_WIDTH >= 1 && SOURCE_WIDTH <= 16)
            else $fatal(1, "SOURCE_WIDTH must be between 1 and 16");
    end

    // Drive the external memory port from registered state so requests stay stable
    // under backpressure. The model waits for a response before issuing another request.
    always_comb begin : memory_port
        mem_req_valid = 1'b0;
        mem_req_write = 1'b0;
        mem_req_addr  = '0;
        mem_req_wdata = '0;
        mem_req_wstrb = '0;
        mem_rsp_ready = 1'b0;
        if (rst == 1'b0) begin
            case (q.phase)
                READ_REQUEST: begin
                    mem_req_valid = 1'b1;
                    mem_req_addr = {q.source_cursor[31:2], 2'b00};
                end
                WRITE_REQUEST: begin
                    mem_req_valid = 1'b1;
                    mem_req_write = 1'b1;
                    mem_req_addr = {q.dest_cursor[31:2], 2'b00};
                    mem_req_wdata = q.write_data;
                    mem_req_wstrb = full_word(q) ? 4'b1111 : (4'b0001 << q.dest_cursor[1:0]);
                end
                READ_RESPONSE, WRITE_RESPONSE: mem_rsp_ready = 1'b1;
                default: begin end
            endcase
        end
    end

    // Drive bus and interrupt outputs and compute the next state from the current clock cycle.
    always_comb begin : next_logic
        state_t s;
        result_t res;
        int mask;
        bit valid;
        int p_rst;
        int p_irq;
        int p_a_valid;
        int p_a_ready;
        int p_a_opcode;
        int p_a_param;
        int p_a_size;
        int p_a_source;
        word_t p_a_address;
        int p_a_mask;
        word_t p_a_data;
        int p_a_corrupt;
        int p_d_valid;
        int p_d_ready;
        int p_d_opcode;
        int p_d_param;
        int p_d_size;
        int p_d_source;
        int p_d_sink;
        int p_d_denied;
        word_t p_d_data;
        int p_d_corrupt;

        p_rst = int'(rst);
        p_irq = 0;
        p_a_valid = int'(a_valid);
        p_a_ready = 0;
        p_a_opcode = int'(a_opcode);
        p_a_param = int'(a_param);
        p_a_size = int'(a_size);
        p_a_source = int'(a_source);
        p_a_address = a_address;
        p_a_mask = int'(a_mask);
        p_a_data = a_data;
        p_a_corrupt = int'(a_corrupt);
        p_d_valid = 0;
        p_d_ready = int'(d_ready);
        p_d_opcode = 0;
        p_d_param = 0;
        p_d_size = 0;
        p_d_source = 0;
        p_d_sink = 0;
        p_d_denied = 0;
        p_d_data = word(0);
        p_d_corrupt = 0;
        s = q;
        res.data = word(0);
        res.err = RESP_OKAY;
        if ((p_rst == 1)) begin
            s = reset_state();
        end else begin
            p_irq = int'(irq_active(s));

            // Buffer one D-channel response and keep it stable under backpressure.
            if ((s.d_pending == 0)) begin
                p_a_ready = 1;
            end
            p_d_valid = s.d_pending;
            p_d_opcode = s.d_op;
            p_d_size = s.d_sz;
            p_d_source = s.d_src;
            p_d_denied = s.d_error;
            p_d_data = s.d_value;
            p_d_corrupt = s.d_bad;
            if (((p_d_valid == 1) && (p_d_ready == 1))) begin
                s.d_pending = 0;
            end

            // Check request opcode, size, alignment, byte mask, and integrity before access.
            if (((p_a_valid == 1) && (p_a_ready == 1))) begin
                mask = lanes(p_a_address, p_a_size);
                valid = ((mask != 0) && (p_a_param == 0) && (p_a_corrupt == 0));
                s.d_op = TL_ACCESS_ACK;
                if ((p_a_opcode == TL_GET)) begin
                    s.d_op = TL_ACCESS_ACK_DATA;
                end
                if (((p_a_opcode == TL_GET) || (p_a_opcode == TL_PUT_FULL))) begin
                    if ((p_a_mask != mask)) begin
                        valid = 1'b0;
                    end
                end else begin
                    if ((p_a_opcode == TL_PUT_PARTIAL)) begin
                        if ((iand(p_a_mask, (15 - mask)) != 0)) begin
                            valid = 1'b0;
                        end
                    end else begin
                        valid = 1'b0;
                    end
                end
                res.err = RESP_SLVERR;
                res.data = word(0);
                if (valid) begin
                    if ((p_a_opcode == TL_GET)) begin
                        access_reg(s, p_a_address, 0, word(0), mask, res);
                    end else begin
                        access_reg(s, p_a_address, 1, p_a_data, p_a_mask, res);
                    end
                end

                // Save the response and mark failed GET data as corrupt.
                s.d_pending = 1;
                s.d_sz = p_a_size;
                s.d_src = p_a_source;
                s.d_value = res.data;
                s.d_error = 0;
                s.d_bad = 0;
                if ((res.err != RESP_OKAY)) begin
                    s.d_error = 1;
                    if ((p_a_opcode == TL_GET)) begin
                        s.d_bad = 1;
                    end
                end
            end

            // Apply handshakes from the memory outputs driven by the current state.
            tick_dma(s, q, mem_req_ready, mem_rsp_valid, mem_rsp_error, mem_rsp_rdata);
        end

        // Publish the updated state and interface outputs.
        next_state = s;
        irq = (p_irq != 0);
        a_ready = (p_a_ready != 0);
        d_valid = (p_d_valid != 0);
        d_opcode = p_d_opcode[3 - 1:0];
        d_param = p_d_param[2 - 1:0];
        d_size = p_d_size[3 - 1:0];
        d_source = p_d_source[SOURCE_WIDTH - 1:0];
        d_sink = (p_d_sink != 0);
        d_denied = (p_d_denied != 0);
        d_data = p_d_data;
        d_corrupt = (p_d_corrupt != 0);
    end

    // Commit the next state on the clock edge and apply the interface reset.
    always_ff @(posedge clk or posedge rst) begin
        if (rst == 1'b1)
            q <= reset_state();
        else
            q <= next_state;
    end
endmodule
