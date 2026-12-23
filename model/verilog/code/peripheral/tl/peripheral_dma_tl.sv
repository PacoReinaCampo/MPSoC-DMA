// Single-channel memory-to-memory DMA with a register interface on TileLink UL.
// The memory port uses the bus clock and shares its reset.

// Model the DMA registers and byte transfer engine behind a TileLink control port.
module peripheral_dma_tl #(
  // Interface widths and sizing parameters.
  parameter int          SOURCE_WIDTH = 4,
  parameter logic [31:0] BASE_ADDR    = 32'h00000000
) (
  // Clock and reset for synchronous transfers.
  input logic clk,
  input logic rst,

  // Level interrupt from enabled completion or error flags.
  output logic irq,

  // TileLink request channel (A).
  input  logic                      a_valid,
  output logic                      a_ready,
  input  logic [               2:0] a_opcode,
  input  logic [               2:0] a_param,
  input  logic [               2:0] a_size,
  input  logic [SOURCE_WIDTH - 1:0] a_source,
  input  logic [              31:0] a_address,
  input  logic [               3:0] a_mask,
  input  logic [              31:0] a_data,
  input  logic                      a_corrupt,

  // TileLink response channel (D).
  output logic                      d_valid,
  input  logic                      d_ready,
  output logic [               2:0] d_opcode,
  output logic [               1:0] d_param,
  output logic [               2:0] d_size,
  output logic [SOURCE_WIDTH - 1:0] d_source,
  output logic                      d_sink,
  output logic                      d_denied,
  output logic [              31:0] d_data,
  output logic                      d_corrupt,

  // Memory requests use aligned byte addresses and little-endian write strobes.
  // Keep the response valid until ready. Return one response per accepted request.
  // Reset the memory peer with the DMA to discard outstanding transactions.
  output logic        mem_req_valid,
  input  logic        mem_req_ready,
  output logic        mem_req_write,
  output logic [31:0] mem_req_addr,
  output logic [31:0] mem_req_wdata,
  output logic [ 3:0] mem_req_wstrb,
  input  logic        mem_rsp_valid,
  output logic        mem_rsp_ready,
  input  logic [31:0] mem_rsp_rdata,
  input  logic        mem_rsp_error
);
  // Number of bytes in the decoded address window.
  localparam int WINDOW_SIZE = 32;

  // Byte offsets from BASE_ADDR. Program SRC, DST, and LENGTH, then write START.
  // Addresses and lengths are in bytes. A zero-length transfer completes without memory traffic.
  localparam int REG_SRC = 0;  // R/W: source byte address.
  localparam int REG_DST = 4;  // R/W: destination byte address.
  localparam int REG_LENGTH = 8;  // R/W: number of bytes to copy.
  localparam int REG_COMMAND = 12;  // W: bit 0 starts a transfer; reads return zero.
  localparam int REG_STATUS = 16;  // R: busy, done, error in bits 0, 1, 2. Done/error are W1C.
  localparam int REG_IRQ_EN = 20;  // R/W: interrupt enables for done and error in bits 0 and 1.
  localparam int REG_REMAINING = 24;  // R: bytes without a successful write response.
  localparam int REG_FAULT = 28;  // R: byte address of the failed access or invalid range.

  // Response codes returned for successful and failed accesses.
  localparam int RESP_OKAY = 0;
  localparam int RESP_SLVERR = 2;
  localparam int RESP_DECERR = 3;

  // TileLink operations supported by the model.
  localparam int OPCODE_TL_PUT_FULL = 0;
  localparam int OPCODE_TL_PUT_PARTIAL = 1;
  localparam int OPCODE_TL_GET = 4;
  localparam int OPCODE_TL_ACCESS_ACK = 0;
  localparam int OPCODE_TL_ACCESS_ACK_DATA = 1;

  // Unsigned 32-bit bus word.
  typedef logic [31:0] word_t;
  // DMA phases for issuing reads and writes and waiting for their responses.
  typedef enum logic [2:0] {
    STATE_IDLE,
    STATE_READ_REQUEST,
    STATE_READ_RESPONSE,
    STATE_WRITE_REQUEST,
    STATE_WRITE_RESPONSE
  } phase_t;

  // Packed state retained across clock edges.
  typedef struct packed {
    // Packed fields of the state record.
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

  // Returned data and status for a decoded access.
  typedef struct packed {
    // Transfer data and response status.
    word_t data;
    int err;
  } result_t;

  // Bus protocol encodings.

  // Convert the integer to the model's word representation.
  function automatic word_t word(
  // Integer value to convert.
                                 input int n);
    return word_t'(n);
  endfunction

  // Shift the data left within the word width.
  function automatic word_t shl(input word_t v,  // Source word.
                                input int n  // Shift distance in bits.
                                  );
    return v << n;
  endfunction

  // Compute the power of two for a bit position or size code.
  function automatic int pow2(
  // Exponent for the power of two.
                              input int n);
    return 32'd1 << n;
  endfunction

  // Extract a field of the requested width from the given bit position.
  function automatic int field(input word_t v,  // Source word.
                               input int lo,  // Least significant bit position.
                               input int width  // Number of bits to extract.
                                 );
    return int'((v >> lo) & ((32'h1 << width) - 1));
  endfunction

  // Extract a single bit by position.
  function automatic int bitval(input int n,  // Integer operand.
                                input int k  // Bit position to inspect.
                                  );
    return (n >> k) & 1;
  endfunction

  // Test whether the indexed bit is set.
  function automatic bit has(input int n,  // Integer operand.
                             input int k  // Bit position to inspect.
                               );
    return bitval(n, k) == 1;
  endfunction

  // Expand lane enables to a word-wide data mask.
  function automatic word_t byte_mask(
  // Mask of the enabled byte lanes.
                                      input int m);
    // Word mask assembled from enabled byte lanes.
    word_t v;
    v = word(0);
    for (int k = 0; k < 4; k++) begin
      if (has(m, k)) begin
        v = (v | shl(word(255), (8 * k)));
      end
    end
    return v;
  endfunction

  // Combine the operand bit masks using a bitwise AND.
  function automatic int iand(input int a,  // First integer operand.
                              input int b  // Second integer operand.
                                );
    return a & b;
  endfunction

  // Calculate the enabled byte lanes from the address and transfer size.
  function automatic int lanes(input word_t addr,  // Address of the transfer.
                               input int size  // Encoded transfer size.
                                 );
    // Offset and transfer width used to compute byte enables.
    int lo;
    int n;
    if (((size < 0) || (size > 2))) begin
      return 0;
    end
    lo = field(addr, 0, 2);
    n  = pow2(size);
    if ((iand(lo, (n - 1)) != 0)) begin
      return 0;
    end
    return ((pow2(n) - 1) * pow2(lo));
  endfunction

  // The elaboration check prevents address-space wrap in the register window.
  function automatic int decode(
  // Byte address to decode.
                                input word_t addr);
    // Byte offset relative to the configured base address.
    word_t delta;
    delta = addr - BASE_ADDR;
    if (delta >= word(WINDOW_SIZE)) return -1;
    return int'(delta & 32'hFFFFFFFC);
  endfunction

  // Check the completion and error flags against their interrupt enables.
  function automatic bit irq_active(
  // DMA state for this operation.
                                    input state_t s);
    return (s.done && s.irq_enable[0]) || (s.error && s.irq_enable[1]);
  endfunction

  // Return the value of the register selected by the byte offset.
  function automatic word_t peek_reg(input state_t s,  // State used by the model.
                                     input int offset  // Decoded register offset in bytes.
                                       );
    case (offset)
      REG_SRC:       return s.source;
      REG_DST:       return s.destination;
      REG_LENGTH:    return s.length;
      REG_STATUS:    return {29'b0, s.error, s.done, (s.phase != STATE_IDLE)};
      REG_IRQ_EN:    return word(int'(s.irq_enable));
      REG_REMAINING: return s.remaining;
      REG_FAULT:     return s.fault_addr;
      default:       return '0;
    endcase
  endfunction

  // Check the address range with an extra carry bit to detect wraparound.
  function automatic bit range_valid(input word_t addr,  // Address of the transfer.
                                     input word_t length  // Number of bytes in the range.
                                       );
    return (33'(addr) + 33'(length)) <= 33'h100000000;
  endfunction

  // Overlapping ranges are copied backward when DST is above SRC.
  // An invalid range sets ERROR without issuing a memory request.
  task automatic start_dma(
  // DMA state for this operation.
                           inout state_t s);
    s.done       = 1'b0;
    s.error      = 1'b0;
    s.fault_addr = '0;
    s.remaining  = s.length;
    s.phase      = STATE_IDLE;
    if (s.length == 0) s.done = 1'b1;
    else if (!range_valid(s.source, s.length)) begin
      s.error      = 1'b1;
      s.fault_addr = s.source;
    end else if (!range_valid(s.destination, s.length)) begin
      s.error      = 1'b1;
      s.fault_addr = s.destination;
    end else begin
      s.reverse       = (s.destination > s.source) && ((s.destination - s.source) < s.length);
      s.source_cursor = s.reverse ? s.source + (s.length - 1) : s.source;
      s.dest_cursor   = s.reverse ? s.destination + (s.length - 1) : s.destination;
      s.phase         = STATE_READ_REQUEST;
    end
  endtask

  // Merge only enabled byte lanes. The descriptor stays fixed while busy.
  task automatic access_reg(inout state_t s,  // State used by the model.
                            input word_t addr,  // Address of the transfer.
                            input int wr,  // Write operation selector.
                            input word_t data,  // Transfer payload.
                            input int mask,  // Enabled byte lanes.
                            output result_t result  // Returned data and status.
                              );
    // Decoded register offset and data for the current access.
    int    offset;
    word_t enabled;
    word_t value;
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
    if (mask == 0) return;

    value = (peek_reg(s, offset) & ~enabled) | (data & enabled);
    case (offset)
      REG_SRC, REG_DST, REG_LENGTH: begin
        if (s.phase != STATE_IDLE) result.err = RESP_SLVERR;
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
          if (s.phase != STATE_IDLE) result.err = RESP_SLVERR;
          else start_dma(s);
        end
      end
      REG_STATUS: begin
        if ((mask & 1) != 0) begin
          if (data[1]) s.done = 1'b0;
          if (data[2]) s.error = 1'b0;
        end
      end
      REG_IRQ_EN: s.irq_enable = value[1:0];
      default:    result.err = RESP_SLVERR;
    endcase
  endtask

  // Use a whole-word beat when both cursors cover the same number of aligned bytes.
  // Otherwise read a word, extract the selected byte, and write with one byte strobe.
  function automatic bit full_word(
  // DMA state for this operation.
                                   input state_t s);
    // Required byte lane for a full-word copy in the current direction.
    logic [1:0] edge_lane;
    edge_lane = s.reverse ? 2'd3 : 2'd0;
    return (s.remaining >= 4) && (s.source_cursor[1:0] == edge_lane) && (s.dest_cursor[1:0] == edge_lane);
  endfunction

  // Advance only on accepted memory requests and responses. A start written this
  // cycle enters STATE_READ_REQUEST at the next edge and cannot consume a handshake early.
  task automatic tick_dma(inout state_t s,  // State used by the model.
                          input state_t current,  // Registered state before the clock edge.
                          input bit req_ready,  // Memory request acceptance.
                          input bit rsp_valid,  // Memory response available.
                          input bit rsp_error,  // Memory access error indication.
                          input word_t rsp_data  // Read data from memory.
                            );
    // Number of bytes retired on a successful write response.
    word_t amount;
    case (current.phase)
      STATE_READ_REQUEST:  if (req_ready) s.phase = STATE_READ_RESPONSE;
      STATE_READ_RESPONSE:
      if (rsp_valid) begin
        if (rsp_error) begin
          s.fault_addr = current.source_cursor;
          s.error      = 1'b1;
          s.phase      = STATE_IDLE;
        end else begin
          if (full_word(current)) s.write_data = rsp_data;
          else
            s.write_data = ((rsp_data >> (8 * int'(current.source_cursor[1:0]))) & 32'hFF) <<
              (8 * int'(current.dest_cursor[1:0]));
          s.phase = STATE_WRITE_REQUEST;
        end
      end
      STATE_WRITE_REQUEST: if (req_ready) s.phase = STATE_WRITE_RESPONSE;
      STATE_WRITE_RESPONSE:
      if (rsp_valid) begin
        if (rsp_error) begin
          s.fault_addr = current.dest_cursor;
          s.error      = 1'b1;
          s.phase      = STATE_IDLE;
        end else begin
          amount      = full_word(current) ? 32'd4 : 32'd1;
          s.remaining = current.remaining - amount;
          if (s.remaining == 0) begin
            s.done  = 1'b1;
            s.phase = STATE_IDLE;
          end else begin
            s.source_cursor = current.reverse ? current.source_cursor - amount : current.source_cursor + amount;
            s.dest_cursor   = current.reverse ? current.dest_cursor - amount : current.dest_cursor + amount;
            s.phase         = STATE_READ_REQUEST;
          end
        end
      end
      default: begin
      end
    endcase
  endtask

  // Construct the state used when reset is asserted.
  function automatic state_t reset_state();
    return '0;
  endfunction

  // Current state and transfer context.
  state_t q;
  state_t next_state;

  // Validate the complete DMA register window.
  initial begin : p_check_parameters
    // Require a word-aligned base address.
    a_word_alignment :
    assert (BASE_ADDR[1:0] == 2'b00)
    else $fatal(1, "BASE_ADDR must be word aligned");
    // Keep the decoded window inside the address space.
    a_window_bounds :
    assert (33'(BASE_ADDR) + 33'(WINDOW_SIZE) <= 33'h100000000)
    else $fatal(1, "DMA register window exceeds the address space");
    // Limit the source ID to the supported width.
    a_source_width :
    assert (SOURCE_WIDTH >= 1 && SOURCE_WIDTH <= 16)
    else $fatal(1, "SOURCE_WIDTH must be between 1 and 16");
  end

  // Drive the external memory port from registered state so requests stay stable
  // under backpressure. The model waits for a response before issuing another request.
  always_comb begin : p_memory_port
    mem_req_valid = 1'b0;
    mem_req_write = 1'b0;
    mem_req_addr  = '0;
    mem_req_wdata = '0;
    mem_req_wstrb = '0;
    mem_rsp_ready = 1'b0;
    if (rst == 1'b0) begin
      case (q.phase)
        STATE_READ_REQUEST: begin
          mem_req_valid = 1'b1;
          mem_req_addr  = {q.source_cursor[31:2], 2'b00};
        end
        STATE_WRITE_REQUEST: begin
          mem_req_valid = 1'b1;
          mem_req_write = 1'b1;
          mem_req_addr  = {q.dest_cursor[31:2], 2'b00};
          mem_req_wdata = q.write_data;
          mem_req_wstrb = full_word(q) ? 4'b1111 : (4'b0001 << q.dest_cursor[1:0]);
        end
        STATE_READ_RESPONSE, STATE_WRITE_RESPONSE: mem_rsp_ready = 1'b1;
        default: begin
        end
      endcase
    end
  end

  // Drive bus and interrupt outputs and compute the next state from the current clock cycle.
  always_comb begin : p_next_logic
    // Working state for the current model evaluation.
    state_t  s;
    result_t res;
    int      mask;
    bit      valid;
    int      p_rst;
    int      p_irq;
    int      p_a_valid;
    int      p_a_ready;
    int      p_a_opcode;
    int      p_a_param;
    int      p_a_size;
    int      p_a_source;
    word_t   p_a_address;
    int      p_a_mask;
    word_t   p_a_data;
    int      p_a_corrupt;
    int      p_d_valid;
    int      p_d_ready;
    int      p_d_opcode;
    int      p_d_param;
    int      p_d_size;
    int      p_d_source;
    int      p_d_sink;
    int      p_d_denied;
    word_t   p_d_data;
    int      p_d_corrupt;

    p_rst       = int'(rst);
    p_irq       = 0;
    p_a_valid   = int'(a_valid);
    p_a_ready   = 0;
    p_a_opcode  = int'(a_opcode);
    p_a_param   = int'(a_param);
    p_a_size    = int'(a_size);
    p_a_source  = int'(a_source);
    p_a_address = a_address;
    p_a_mask    = int'(a_mask);
    p_a_data    = a_data;
    p_a_corrupt = int'(a_corrupt);
    p_d_valid   = 0;
    p_d_ready   = int'(d_ready);
    p_d_opcode  = 0;
    p_d_param   = 0;
    p_d_size    = 0;
    p_d_source  = 0;
    p_d_sink    = 0;
    p_d_denied  = 0;
    p_d_data    = word(0);
    p_d_corrupt = 0;
    s           = q;
    res.data    = word(0);
    res.err     = RESP_OKAY;
    if ((p_rst == 1)) begin
      s = reset_state();
    end else begin
      p_irq = int'(irq_active(s));

      // Buffer one D-channel response and keep it stable under backpressure.
      if ((s.d_pending == 0)) begin
        p_a_ready = 1;
      end
      p_d_valid   = s.d_pending;
      p_d_opcode  = s.d_op;
      p_d_size    = s.d_sz;
      p_d_source  = s.d_src;
      p_d_denied  = s.d_error;
      p_d_data    = s.d_value;
      p_d_corrupt = s.d_bad;
      if (((p_d_valid == 1) && (p_d_ready == 1))) begin
        s.d_pending = 0;
      end

      // Check request opcode, size, alignment, byte mask, and integrity before access.
      if (((p_a_valid == 1) && (p_a_ready == 1))) begin
        mask   = lanes(p_a_address, p_a_size);
        valid  = ((mask != 0) && (p_a_param == 0) && (p_a_corrupt == 0));
        s.d_op = OPCODE_TL_ACCESS_ACK;
        if ((p_a_opcode == OPCODE_TL_GET)) begin
          s.d_op = OPCODE_TL_ACCESS_ACK_DATA;
        end
        if (((p_a_opcode == OPCODE_TL_GET) || (p_a_opcode == OPCODE_TL_PUT_FULL))) begin
          if ((p_a_mask != mask)) begin
            valid = 1'b0;
          end
        end else begin
          if ((p_a_opcode == OPCODE_TL_PUT_PARTIAL)) begin
            if ((iand(p_a_mask, (15 - mask)) != 0)) begin
              valid = 1'b0;
            end
          end else begin
            valid = 1'b0;
          end
        end
        res.err  = RESP_SLVERR;
        res.data = word(0);
        if (valid) begin
          if ((p_a_opcode == OPCODE_TL_GET)) begin
            access_reg(s, p_a_address, 0, word(0), mask, res);
          end else begin
            access_reg(s, p_a_address, 1, p_a_data, p_a_mask, res);
          end
        end

        // Save the response and mark failed GET data as corrupt.
        s.d_pending = 1;
        s.d_sz      = p_a_size;
        s.d_src     = p_a_source;
        s.d_value   = res.data;
        s.d_error   = 0;
        s.d_bad     = 0;
        if ((res.err != RESP_OKAY)) begin
          s.d_error = 1;
          if ((p_a_opcode == OPCODE_TL_GET)) begin
            s.d_bad = 1;
          end
        end
      end

      // Apply handshakes from the memory outputs driven by the current state.
      tick_dma(s, q, mem_req_ready, mem_rsp_valid, mem_rsp_error, mem_rsp_rdata);
    end

    // Publish the updated state and interface outputs.
    next_state = s;
    irq        = (p_irq != 0);
    a_ready    = (p_a_ready != 0);
    d_valid    = (p_d_valid != 0);
    d_opcode   = p_d_opcode[3-1:0];
    d_param    = p_d_param[2-1:0];
    d_size     = p_d_size[3-1:0];
    d_source   = p_d_source[SOURCE_WIDTH-1:0];
    d_sink     = (p_d_sink != 0);
    d_denied   = (p_d_denied != 0);
    d_data     = p_d_data;
    d_corrupt  = (p_d_corrupt != 0);
  end

  // Commit the next state on the clock edge and apply the interface reset.
  always_ff @(posedge clk or posedge rst) begin : p_register_state
    if (rst == 1'b1) q <= reset_state();
    else q <= next_state;
  end
endmodule
