// Single-channel memory-to-memory DMA with a register interface on AXI4.
// The memory port uses the bus clock and shares its reset.

// Model the DMA registers and byte transfer engine behind a AXI control port.
module peripheral_dma_axi4 #(
  // Interface widths and sizing parameters.
  parameter int          ID_WIDTH  = 4,
  parameter logic [31:0] BASE_ADDR = 32'h00000000
) (
  // Bus clock and active-low reset.
  input logic aclk,
  input logic aresetn,

  // Level interrupt from enabled completion or error flags.
  output logic irq,

  // AXI4 write address channel (AW).
  input  logic [ID_WIDTH - 1:0] awid,
  input  logic [          31:0] awaddr,
  input  logic [           7:0] awlen,
  input  logic [           2:0] awsize,
  input  logic [           1:0] awburst,
  input  logic                  awlock,
  input  logic [           3:0] awcache,
  input  logic [           2:0] awprot,
  input  logic [           3:0] awqos,
  input  logic [           3:0] awregion,
  input  logic                  awvalid,
  output logic                  awready,

  // AXI4 write data channel (W).
  input  logic [31:0] wdata,
  input  logic [ 3:0] wstrb,
  input  logic        wlast,
  input  logic        wvalid,
  output logic        wready,

  // AXI4 write response channel (B).
  output logic [ID_WIDTH - 1:0] bid,
  output logic [           1:0] bresp,
  output logic                  bvalid,
  input  logic                  bready,

  // AXI4 read address channel (AR).
  input  logic [ID_WIDTH - 1:0] arid,
  input  logic [          31:0] araddr,
  input  logic [           7:0] arlen,
  input  logic [           2:0] arsize,
  input  logic [           1:0] arburst,
  input  logic                  arlock,
  input  logic [           3:0] arcache,
  input  logic [           2:0] arprot,
  input  logic [           3:0] arqos,
  input  logic [           3:0] arregion,
  input  logic                  arvalid,
  output logic                  arready,

  // AXI4 read data channel (R).
  output logic [ID_WIDTH - 1:0] rid,
  output logic [          31:0] rdata,
  output logic [           1:0] rresp,
  output logic                  rlast,
  output logic                  rvalid,
  input  logic                  rready,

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

  // Burst mode and length encodings.
  localparam int AXI_FIXED = 0;
  localparam int AXI_INCR = 1;
  localparam int AXI_WRAP = 2;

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
    // AXI4 write burst address, beat counters, ID, and accumulated response.
    logic signed [31:0] aw_active;
    word_t aw_address;
    logic signed [31:0] aw_count;
    logic signed [31:0] aw_left;
    logic signed [31:0] aw_size;
    logic signed [31:0] aw_burst;
    logic signed [31:0] aw_ident;
    logic signed [31:0] aw_error;
    logic signed [31:0] aw_bad;

    // Buffered AXI4 write-data beat and byte strobes.
    logic signed [31:0] w_pending;
    word_t w_value;
    logic signed [31:0] w_mask;
    logic signed [31:0] w_last;

    // Buffered AXI4 write response.
    logic signed [31:0] b_pending;
    logic signed [31:0] b_ident;
    logic signed [31:0] b_error;

    // AXI4 read burst address, beat counters, and ID.
    logic signed [31:0] ar_active;
    word_t ar_address;
    logic signed [31:0] ar_count;
    logic signed [31:0] ar_left;
    logic signed [31:0] ar_size;
    logic signed [31:0] ar_burst;
    logic signed [31:0] ar_ident;
    logic signed [31:0] ar_bad;

    // Buffered AXI4 read response beat.
    logic signed [31:0] r_pending;
    word_t r_value;
    logic signed [31:0] r_ident;
    logic signed [31:0] r_error;
    logic signed [31:0] r_last;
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

  // Check whether the requested burst fits the supported transfer rules.
  function automatic bit burst_ok(input word_t addr,  // Address of the transfer.
                                  input int count,  // Burst transfer count.
                                  input int size,  // Encoded transfer size.
                                  input int burst,  // Burst address mode.
                                  input int lock_bit  // Exclusive access indicator.
                                    );
    // Burst increment and address wrap calculations.
    int step;
    int low;
    if (((lanes(addr, size) == 0) || (lock_bit != 0) || (burst > 2))) begin
      return 1'b0;
    end
    step = pow2(size);
    low  = field(addr, 0, 12);
    if ((burst == AXI_FIXED)) begin
      return ((count <= 16) && ((low + step) <= 4096));
    end
    if ((burst == AXI_INCR)) begin
      return ((low + (count * step)) <= 4096);
    end
    return ((count == 2) || (count == 4) || (count == 8) || (count == 16));
  endfunction

  // Calculate the next transfer address for the selected burst mode.
  function automatic word_t burst_next(input word_t addr,  // Address of the transfer.
                                       input int count,  // Burst transfer count.
                                       input int size,  // Encoded transfer size.
                                       input int burst  // Burst address mode.
                                         );
    // Burst increment and address wrap calculations.
    int step;
    int span;
    if (((burst == AXI_FIXED) || (size > 2))) begin
      return addr;
    end
    step = pow2(size);
    span = (count * step);
    if (((burst == AXI_WRAP) && (span > 0))) begin
      if ((iand(field(addr, 0, 12), (span - 1)) == (span - step))) begin
        return (addr - word((span - step)));
      end
    end
    return (addr + word(step));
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
    // Limit the transaction ID to the supported width.
    a_id_width :
    assert (ID_WIDTH >= 1 && ID_WIDTH <= 16)
    else $fatal(1, "ID_WIDTH must be between 1 and 16");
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
    if (aresetn == 1'b1) begin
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
    int      expected;
    int      mask;
    int      p_aresetn;
    int      p_irq;
    int      p_awid;
    word_t   p_awaddr;
    int      p_awlen;
    int      p_awsize;
    int      p_awburst;
    int      p_awlock;
    int      p_awcache;
    int      p_awprot;
    int      p_awqos;
    int      p_awregion;
    int      p_awvalid;
    int      p_awready;
    word_t   p_wdata;
    int      p_wstrb;
    int      p_wlast;
    int      p_wvalid;
    int      p_wready;
    int      p_bid;
    int      p_bresp;
    int      p_bvalid;
    int      p_bready;
    int      p_arid;
    word_t   p_araddr;
    int      p_arlen;
    int      p_arsize;
    int      p_arburst;
    int      p_arlock;
    int      p_arcache;
    int      p_arprot;
    int      p_arqos;
    int      p_arregion;
    int      p_arvalid;
    int      p_arready;
    int      p_rid;
    word_t   p_rdata;
    int      p_rresp;
    int      p_rlast;
    int      p_rvalid;
    int      p_rready;

    p_aresetn  = int'(aresetn);
    p_irq      = 0;
    p_awid     = int'(awid);
    p_awaddr   = awaddr;
    p_awlen    = int'(awlen);
    p_awsize   = int'(awsize);
    p_awburst  = int'(awburst);
    p_awlock   = int'(awlock);
    p_awcache  = int'(awcache);
    p_awprot   = int'(awprot);
    p_awqos    = int'(awqos);
    p_awregion = int'(awregion);
    p_awvalid  = int'(awvalid);
    p_awready  = 0;
    p_wdata    = wdata;
    p_wstrb    = int'(wstrb);
    p_wlast    = int'(wlast);
    p_wvalid   = int'(wvalid);
    p_wready   = 0;
    p_bid      = 0;
    p_bresp    = 0;
    p_bvalid   = 0;
    p_bready   = int'(bready);
    p_arid     = int'(arid);
    p_araddr   = araddr;
    p_arlen    = int'(arlen);
    p_arsize   = int'(arsize);
    p_arburst  = int'(arburst);
    p_arlock   = int'(arlock);
    p_arcache  = int'(arcache);
    p_arprot   = int'(arprot);
    p_arqos    = int'(arqos);
    p_arregion = int'(arregion);
    p_arvalid  = int'(arvalid);
    p_arready  = 0;
    p_rid      = 0;
    p_rdata    = word(0);
    p_rresp    = 0;
    p_rlast    = 0;
    p_rvalid   = 0;
    p_rready   = int'(rready);
    s          = q;
    res.data   = word(0);
    res.err    = RESP_OKAY;
    if ((p_aresetn == 0)) begin
      s = reset_state();
    end else begin
      p_irq = int'(irq_active(s));

      // Independent address and data buffers feed a register port that gives writes priority.
      // The model accepts cache, protection, QoS, and region attributes as sideband inputs.
      if (((s.aw_active == 0) && (s.b_pending == 0))) begin
        p_awready = 1;
      end
      if (((s.w_pending == 0) && (s.b_pending == 0))) begin
        p_wready = 1;
      end
      if (((s.ar_active == 0) && (s.r_pending == 0))) begin
        p_arready = 1;
      end

      // Hold B and R responses until their respective handshakes.
      p_bvalid = s.b_pending;
      p_bid    = s.b_ident;
      p_bresp  = s.b_error;
      p_rvalid = s.r_pending;
      p_rid    = s.r_ident;
      p_rdata  = s.r_value;
      p_rresp  = s.r_error;
      p_rlast  = s.r_last;
      if (((p_bvalid == 1) && (p_bready == 1))) begin
        s.b_pending = 0;
      end
      if (((p_rvalid == 1) && (p_rready == 1))) begin
        s.r_pending = 0;
      end

      // Capture independent AW, W, and AR handshakes.
      if (((p_awready == 1) && (p_awvalid == 1))) begin
        s.aw_active  = 1;
        s.aw_address = p_awaddr;
        s.aw_count   = (p_awlen + 1);
        s.aw_left    = s.aw_count;
        s.aw_size    = p_awsize;
        s.aw_burst   = p_awburst;
        s.aw_ident   = p_awid;
        s.aw_error   = RESP_OKAY;
        s.aw_bad     = 0;
        if ((!burst_ok(p_awaddr, s.aw_count, p_awsize, p_awburst, p_awlock))) begin
          s.aw_bad   = 1;
          s.aw_error = RESP_SLVERR;
        end
      end
      if (((p_wready == 1) && (p_wvalid == 1))) begin
        s.w_pending = 1;
        s.w_value   = p_wdata;
        s.w_mask    = p_wstrb;
        s.w_last    = p_wlast;
      end
      if (((p_arready == 1) && (p_arvalid == 1))) begin
        s.ar_active  = 1;
        s.ar_address = p_araddr;
        s.ar_count   = (p_arlen + 1);
        s.ar_left    = s.ar_count;
        s.ar_size    = p_arsize;
        s.ar_burst   = p_arburst;
        s.ar_ident   = p_arid;
        s.ar_bad     = 0;
        if ((!burst_ok(p_araddr, s.ar_count, p_arsize, p_arburst, p_arlock))) begin
          s.ar_bad = 1;
        end
      end

      // Service one write beat, checking WLAST and byte strobes before register access.
      if (((s.aw_active == 1) && (s.w_pending == 1))) begin
        expected = 0;
        if ((s.aw_left == 1)) begin
          expected = 1;
        end
        mask = lanes(s.aw_address, s.aw_size);
        if (((s.w_last != expected) || (iand(s.w_mask, (15 - mask)) != 0))) begin
          if ((s.aw_error < RESP_SLVERR)) begin
            s.aw_error = RESP_SLVERR;
          end
        end else begin
          if ((s.aw_bad == 0)) begin
            access_reg(s, s.aw_address, 1, s.w_value, s.w_mask, res);
            if ((res.err > s.aw_error)) begin
              s.aw_error = res.err;
            end
          end
        end
        s.w_pending = 0;
        s.aw_left   = (s.aw_left - 1);
        if (((expected == 1) || (s.w_last == 1))) begin
          s.b_pending = 1;
          s.b_ident   = s.aw_ident;
          s.b_error   = s.aw_error;
          s.aw_active = 0;
        end else begin
          s.aw_address = burst_next(s.aw_address, s.aw_count, s.aw_size, s.aw_burst);
        end
      end else begin
        // Fill a free R response slot when the register port is available.
        if (((s.ar_active == 1) && (s.r_pending == 0))) begin
          s.r_value = word(0);
          s.r_error = RESP_SLVERR;
          if ((s.ar_bad == 0)) begin
            access_reg(s, s.ar_address, 0, word(0), lanes(s.ar_address, s.ar_size), res);
            s.r_value = res.data;
            s.r_error = res.err;
          end
          s.r_ident   = s.ar_ident;
          s.r_pending = 1;
          s.r_last    = 0;
          s.ar_left   = (s.ar_left - 1);
          if ((s.ar_left == 0)) begin
            s.r_last    = 1;
            s.ar_active = 0;
          end else begin
            s.ar_address = burst_next(s.ar_address, s.ar_count, s.ar_size, s.ar_burst);
          end
        end
      end

      // Apply handshakes from the memory outputs driven by the current state.
      tick_dma(s, q, mem_req_ready, mem_rsp_valid, mem_rsp_error, mem_rsp_rdata);
    end

    // Publish the updated state and interface outputs.
    next_state = s;
    irq        = (p_irq != 0);
    awready    = (p_awready != 0);
    wready     = (p_wready != 0);
    bid        = p_bid[ID_WIDTH-1:0];
    bresp      = p_bresp[2-1:0];
    bvalid     = (p_bvalid != 0);
    arready    = (p_arready != 0);
    rid        = p_rid[ID_WIDTH-1:0];
    rdata      = p_rdata;
    rresp      = p_rresp[2-1:0];
    rlast      = (p_rlast != 0);
    rvalid     = (p_rvalid != 0);
  end

  // Commit the next state on the clock edge and apply the interface reset.
  always_ff @(posedge aclk or negedge aresetn) begin : p_register_state
    if (aresetn == 1'b0) q <= reset_state();
    else q <= next_state;
  end
endmodule
