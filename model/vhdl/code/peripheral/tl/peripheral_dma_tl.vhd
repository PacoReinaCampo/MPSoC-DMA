-- Single-channel memory-to-memory DMA with a register interface on TileLink UL.
-- The memory port uses the bus clock and shares its reset.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Model a memory-copy engine with a TileLink control port.

entity peripheral_dma_tl is
  generic (
    -- TileLink source identifier width in bits.
    SOURCE_WIDTH : integer               := 4;
    BASE_ADDR    : unsigned(31 downto 0) := x"00000000"
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- Level interrupt from enabled completion or error flags.
    irq : out   std_logic;

    -- TileLink request channel (A).
    a_valid   : in    std_logic;
    a_ready   : out   std_logic;
    a_opcode  : in    std_logic_vector(2 downto 0);
    a_param   : in    std_logic_vector(2 downto 0);
    a_size    : in    std_logic_vector(2 downto 0);
    a_source  : in    std_logic_vector(SOURCE_WIDTH - 1 downto 0);
    a_address : in    std_logic_vector(31 downto 0);
    a_mask    : in    std_logic_vector(3 downto 0);
    a_data    : in    std_logic_vector(31 downto 0);
    a_corrupt : in    std_logic;

    -- TileLink response channel (D).
    d_valid   : out   std_logic;
    d_ready   : in    std_logic;
    d_opcode  : out   std_logic_vector(2 downto 0);
    d_param   : out   std_logic_vector(1 downto 0);
    d_size    : out   std_logic_vector(2 downto 0);
    d_source  : out   std_logic_vector(SOURCE_WIDTH - 1 downto 0);
    d_sink    : out   std_logic;
    d_denied  : out   std_logic;
    d_data    : out   std_logic_vector(31 downto 0);
    d_corrupt : out   std_logic;

    -- Memory requests use aligned byte addresses and little-endian write strobes.
    -- Keep the response valid until ready. Return one response per accepted request.
    -- Reset the memory peer with the DMA to discard outstanding transactions.
    mem_req_valid : out   std_logic;
    mem_req_ready : in    std_logic;
    mem_req_write : out   std_logic;
    mem_req_addr  : out   std_logic_vector(31 downto 0);
    mem_req_wdata : out   std_logic_vector(31 downto 0);
    mem_req_wstrb : out   std_logic_vector(3 downto 0);
    mem_rsp_valid : in    std_logic;
    mem_rsp_ready : out   std_logic;
    mem_rsp_rdata : in    std_logic_vector(31 downto 0);
    mem_rsp_error : in    std_logic
  );
end entity;

-- Coordinate register accesses and memory requests through the DMA state machine.

architecture rtl of peripheral_dma_tl is

  -- Size of the mapped address window in bytes.
  constant WINDOW_SIZE : positive := 32;

  -- Byte offsets from BASE_ADDR. Program SRC, DST, and LENGTH, then write START.
  -- Addresses and lengths are in bytes. A zero-length transfer completes without memory traffic.
  constant REG_SRC       : integer := 0;  -- R/W: source byte address.
  constant REG_DST       : integer := 4;  -- R/W: destination byte address.
  constant REG_LENGTH    : integer := 8;  -- R/W: number of bytes to copy.
  constant REG_COMMAND   : integer := 12; -- W: bit 0 starts a transfer; reads return zero.
  constant REG_STATUS    : integer := 16; -- R: busy, done, error in bits 0, 1, 2. Done/error are W1C.
  constant REG_IRQ_EN    : integer := 20; -- R/W: interrupt enables for done and error in bits 0 and 1.
  constant REG_REMAINING : integer := 24; -- R: bytes without a successful write response.
  constant REG_FAULT     : integer := 28; -- R: byte address of the failed access or invalid range.

  constant RESP_OKAY   : integer := 0;
  constant RESP_SLVERR : integer := 2;
  constant RESP_DECERR : integer := 3;

  -- Bus protocol encodings.
  constant TL_PUT_FULL        : integer := 0;
  constant TL_PUT_PARTIAL     : integer := 1;
  constant TL_GET             : integer := 4;
  constant TL_ACCESS_ACK      : integer := 0;
  constant TL_ACCESS_ACK_DATA : integer := 1;

  -- 32-bit data representation for bus accesses.

  subtype word_t is unsigned(31 downto 0);

  -- Memory request and response phases for the copy engine.

  type phase_t is (STATE_IDLE, STATE_READ_REQUEST, STATE_READ_RESPONSE, STATE_WRITE_REQUEST, STATE_WRITE_RESPONSE);

  -- Persistent transfer state and buffered protocol information.

  type state_t is record
    -- Programmed descriptor, live transfer progress and interrupt status.
    source        : word_t;
    destination   : word_t;
    length        : word_t;
    remaining     : word_t;
    source_cursor : word_t;
    dest_cursor   : word_t;
    write_data    : word_t;
    fault_addr    : word_t;
    phase         : phase_t;
    reverse_copy  : boolean;
    done          : boolean;
    failed        : boolean;
    irq_enable    : unsigned(1 downto 0);

    -- Transaction state for the bus interface.
    -- Buffered TileLink D-channel response.
    d_pending : integer;
    d_op      : integer;
    d_sz      : integer;
    d_src     : integer;
    d_error   : integer;
    d_value   : word_t;
    d_bad     : integer;
  end record;

  -- Read data paired with access status.

  type result_t is record
    -- Register data and error status.
    data : word_t;
    err  : integer;
  end record;

  -- Convert the integer operand to a 32-bit unsigned word.

  function word (
    -- Integer operand and any required bit position.
    n : integer
  ) return word_t is
  begin

    return to_unsigned(n, 32);

  end function;

  -- Shift an unsigned word left by the requested bit count.

  function shl (
    -- Value to convert or slice.
    v : word_t;
    n : integer
  ) return word_t is
  begin

    return shift_left(v, n);

  end function;

  -- Compute a power of two by shifting an unsigned one.

  function pow2 (
    -- Integer operand and any required bit position.
    n : integer
  ) return integer is
  begin

    return to_integer(shift_left(to_unsigned(1, 32), n));

  end function;

  -- Shift and mask the requested slice of an unsigned word.

  function field (
    -- Value to convert or slice.
    v : word_t;
    lo : integer;
    width : integer
  ) return integer is
  begin

    return to_integer(shift_right(v, lo) and to_unsigned(pow2(width) - 1, 32));

  end function;

  -- Extract one bit from the unsigned representation of an integer.

  function bitval (
    -- Integer operand and any required bit position.
    n : integer;
    k : integer
  ) return integer is
  begin

    return to_integer(shift_right(to_unsigned(n, 32), k) and to_unsigned(1, 32));

  end function;

  -- Test whether the selected bit is set.

  function has (
    -- Integer operand and any required bit position.
    n : integer;
    k : integer
  ) return boolean is
  begin

    return bitval(n, k) = 1;

  end function;

  -- Expand enabled byte lanes into an unsigned bit mask.

  function byte_mask (
    -- Mask containing one enable bit per byte.
    m : integer
  ) return word_t is

    -- Working value for the result of this operation.
    variable v : word_t;

  begin

    v := word(0);

    for k in 0 to 4 - 1 loop

      if has(m, k) then
        v := (v or shl(word(255), (8 * k)));
      end if;

    end loop;

    return v;

  end function;

  -- Compute a bitwise AND using unsigned 32-bit operands.

  function iand (
    -- Integer operands for the bitwise operation.
    a : integer;
    b : integer
  ) return integer is
  begin

    return to_integer(to_unsigned(a, 32) and to_unsigned(b, 32));

  end function;

  -- Derive byte enables from the address and transfer size.

  function lanes (
    -- Address and transfer parameters to decode.
    addr : word_t;
    size : integer
  ) return integer is

    -- Low byte offset and number of addressed lanes.
    variable lo : integer;
    variable n  : integer;

  begin

    if ((size < 0) or (size > 2)) then
      return 0;
    end if;

    lo := field(addr, 0, 2);
    n  := pow2(size);

    if (iand(lo, (n - 1)) /= 0) then
      return 0;
    end if;

    return ((pow2(n) - 1) * pow2(lo));

  end function;

  -- Convert logic one to 1 and every other logic value to 0.

  function bit_in (
    -- Value to convert or slice.
    v : std_logic
  ) return integer is
  begin

    if v = '1' then
      return 1;
    end if;

    return 0;

  end function;

  -- Convert any nonzero value to logic one.

  function bit_out (
    -- Value to convert or slice.
    v : integer
  ) return std_logic is
  begin

    if v /= 0 then
      return '1';
    end if;

    return '0';

  end function;

  -- The elaboration check prevents address-space wrap in the register window.

  function decode (
    -- Address and transfer parameters to decode.
    addr : word_t
  ) return integer is

    -- Byte displacement from the start of the mapped window.
    variable delta : word_t;

  begin

    delta := addr - BASE_ADDR;

    if delta >= word(WINDOW_SIZE) then
      return -1;
    end if;

    return (to_integer(delta) / 4) * 4;

  end function;

  -- Combine enabled completion and fault indications.

  function irq_active (
    -- Transfer state to inspect.
    s : state_t
  ) return boolean is
  begin

    return (s.done and s.irq_enable(0) = '1') or (s.failed and s.irq_enable(1) = '1');

  end function;

  -- Read the selected register without modifying transfer state.

  function peek_reg (
    -- Transfer state to inspect.
    s : state_t;
    offset : integer
  ) return word_t is
  begin

    case offset is

      when REG_SRC => return s.source;

      when REG_DST => return s.destination;

      when REG_LENGTH => return s.length;

      when REG_STATUS => return word(boolean'pos(s.phase /= STATE_IDLE) +
        2 * boolean'pos(s.done) + 4 * boolean'pos(s.failed));

      when REG_IRQ_EN => return resize(s.irq_enable, word_t'length);

      when REG_REMAINING => return s.remaining;

      when REG_FAULT => return s.fault_addr;

      when others => return word(0);

    end case;

  end function;

  -- Use an extra address bit to detect wraparound at the end of a transfer.

  function range_valid (
    -- Address and transfer parameters to decode.
    addr : word_t;
    length : word_t
  ) return boolean is

    -- First address beyond the 32-bit address space.
    constant ADDRESS_LIMIT : unsigned(32 downto 0) := '1' & x"00000000";

  begin

    return resize(addr, 33) + resize(length, 33) <= ADDRESS_LIMIT;

  end function;

  -- Overlapping ranges are copied backward when DST is above SRC.
  -- An invalid range sets ERROR without issuing a memory request.

  procedure start_dma (
    -- Update the working state for the current operation.
    variable s : inout state_t
  ) is
  begin

    s.done       := false;
    s.failed     := false;
    s.fault_addr := word(0);
    s.remaining  := s.length;
    s.phase      := STATE_IDLE;

    if s.length = 0 then
      s.done := true;
    elsif not range_valid(s.source, s.length) then
      s.failed     := true;
      s.fault_addr := s.source;
    elsif not range_valid(s.destination, s.length) then
      s.failed     := true;
      s.fault_addr := s.destination;
    else
      s.reverse_copy := (s.destination > s.source) and ((s.destination - s.source) < s.length);
      if s.reverse_copy then
        s.source_cursor := s.source + (s.length - 1);
        s.dest_cursor   := s.destination + (s.length - 1);
      else
        s.source_cursor := s.source;
        s.dest_cursor   := s.destination;
      end if;
      s.phase := STATE_READ_REQUEST;
    end if;

  end procedure;

  -- Merge only enabled byte lanes. The descriptor stays fixed while busy.

  procedure access_reg (
    -- Update the working state for the current operation.
    variable s : inout state_t;
    -- Address and transfer parameters to decode.
    addr : in word_t;
    wr   : in integer;
    data : in word_t;
    mask : in integer;
    -- Access data and status returned to the bus adapter.
    variable result : out result_t
  ) is

    -- Byte offset within the register window.
    variable offset  : integer;
    variable enabled : word_t;
    variable value   : word_t;

  begin

    result := (data => word(0), err => RESP_OKAY);
    offset := decode(addr);

    if offset < 0 then
      result.err := RESP_DECERR;
      return;
    end if;

    enabled := byte_mask(mask);

    if wr = 0 then
      result.data := peek_reg(s, offset) and enabled;
      return;
    end if;

    if mask = 0 then
      return;
    end if;

    value := (peek_reg(s, offset) and not enabled) or (data and enabled);

    case offset is

      when REG_SRC | REG_DST | REG_LENGTH =>

        if s.phase /= STATE_IDLE then
          result.err := RESP_SLVERR;
        else

          case offset is

            when REG_SRC => s.source := value;

            when REG_DST => s.destination := value;

            when others => s.length := value;

          end case;

        end if;

      when REG_COMMAND =>

        if value(0) = '1' then
          if s.phase /= STATE_IDLE then
            result.err := RESP_SLVERR;
          else
            start_dma(s);
          end if;
        end if;

      when REG_STATUS =>

        if mask mod 2 = 1 then
          if data(1) = '1' then s.done := false; end if;
          if data(2) = '1' then s.failed := false; end if;
        end if;

      when REG_IRQ_EN => s.irq_enable := value(1 downto 0);

      when others => result.err := RESP_SLVERR;

    end case;

  end procedure;

  -- Use a whole-word beat when both cursors cover the same number of aligned bytes.
  -- Otherwise read a word, extract the selected byte, and write with one byte strobe.

  function full_word (
    -- Transfer state to inspect.
    s : state_t
  ) return boolean is

    -- Required byte lane at the leading edge of a full word.
    variable edge_lane : unsigned(1 downto 0);

  begin

    edge_lane := "00";

    if s.reverse_copy then
      edge_lane := "11";
    end if;

    return s.remaining >= 4 and
      s.source_cursor(1 downto 0) = edge_lane and s.dest_cursor(1 downto 0) = edge_lane;

  end function;

  -- Advance only on accepted memory requests and responses. A start written this
  -- cycle enters READ_REQUEST at the next edge and cannot consume a handshake early.

  procedure tick_dma (
    -- Update the working state for the current operation.
    variable s : inout state_t;
    -- Current transfer and bus response information.
    current   : in state_t;
    req_ready : in std_logic;
    rsp_valid : in std_logic;
    rsp_error : in std_logic;
    rsp_data  : in word_t
  ) is

    -- Number of bytes advanced in this transfer step.
    variable amount : word_t;

  begin

    case current.phase is

      when STATE_READ_REQUEST =>

        if req_ready = '1' then
          s.phase := STATE_READ_RESPONSE;
        end if;

      when STATE_READ_RESPONSE =>

        if rsp_valid = '1' then
          if rsp_error = '1' then
            s.fault_addr := current.source_cursor;
            s.failed     := true;
            s.phase      := STATE_IDLE;
          else
            if full_word(current) then
              s.write_data := rsp_data;
            else
              s.write_data := shift_left(
                                         shift_right(rsp_data, 8 * to_integer(current.source_cursor(1 downto 0))) and word(255),
                                         8 * to_integer(current.dest_cursor(1 downto 0)));
            end if;
            s.phase := STATE_WRITE_REQUEST;
          end if;
        end if;

      when STATE_WRITE_REQUEST =>

        if req_ready = '1' then
          s.phase := STATE_WRITE_RESPONSE;
        end if;

      when STATE_WRITE_RESPONSE =>

        if rsp_valid = '1' then
          if rsp_error = '1' then
            s.fault_addr := current.dest_cursor;
            s.failed     := true;
            s.phase      := STATE_IDLE;
          else
            amount := word(1);
            if full_word(current) then
              amount := word(4);
            end if;
            s.remaining := current.remaining - amount;
            if s.remaining = 0 then
              s.done  := true;
              s.phase := STATE_IDLE;
            else
              if current.reverse_copy then
                s.source_cursor := current.source_cursor - amount;
                s.dest_cursor   := current.dest_cursor - amount;
              else
                s.source_cursor := current.source_cursor + amount;
                s.dest_cursor   := current.dest_cursor + amount;
              end if;
              s.phase := STATE_READ_REQUEST;
            end if;
          end if;
        end if;

      when STATE_IDLE => null;

    end case;

  end procedure;

  -- Construct the initial protocol and transaction state.

  function reset_state return state_t is

    -- Local state used to construct the transaction result.
    variable s : state_t;

  begin

    s.source        := word(0);
    s.destination   := word(0);
    s.length        := word(0);
    s.remaining     := word(0);
    s.source_cursor := word(0);
    s.dest_cursor   := word(0);
    s.write_data    := word(0);
    s.fault_addr    := word(0);
    s.phase         := STATE_IDLE;
    s.reverse_copy  := false;
    s.done          := false;
    s.failed        := false;
    s.irq_enable    := "00";
    s.d_pending     := 0;
    s.d_op          := 0;
    s.d_sz          := 0;
    s.d_src         := 0;
    s.d_error       := 0;
    s.d_value       := word(0);
    s.d_bad         := 0;
    return s;

  end function;

  -- Current and next state initialized by the reset function.
  signal q          : state_t := reset_state;
  signal next_state : state_t := reset_state;

begin

  -- Validate the complete DMA register window.
  a_base_addr_must_be_word_aligned : assert BASE_ADDR(1 downto 0) = "00"
    report "BASE_ADDR must be word aligned" severity failure;
  -- Require the entire mapped window to fit in the 32-bit address space.
  a_dma_register_window_exceeds_the_address_space : assert BASE_ADDR <= unsigned'(x"FFFFFFFF") - word(WINDOW_SIZE - 1)
    report "DMA register window exceeds the address space" severity failure;
  -- Constrain the transaction identifier to the supported width range.
  a_source_width_must_be_between_1_and_16 : assert SOURCE_WIDTH >= 1 and SOURCE_WIDTH <= 16
    report "SOURCE_WIDTH must be between 1 and 16" severity failure;

  -- Drive the external memory port from registered state so requests stay stable
  -- under backpressure. The model waits for a response before issuing another request.
  p_memory_port : process (all)
  begin

    mem_req_valid <= '0';
    mem_req_write <= '0';
    mem_req_addr  <= (others => '0');
    mem_req_wdata <= (others => '0');
    mem_req_wstrb <= (others => '0');
    mem_rsp_ready <= '0';

    if rst = '0' then

      case q.phase is

        when STATE_READ_REQUEST =>

          mem_req_valid <= '1';
          mem_req_addr  <= std_logic_vector(q.source_cursor(31 downto 2)) & "00";

        when STATE_WRITE_REQUEST =>

          mem_req_valid <= '1';
          mem_req_write <= '1';
          mem_req_addr  <= std_logic_vector(q.dest_cursor(31 downto 2)) & "00";
          mem_req_wdata <= std_logic_vector(q.write_data);
          if full_word(q) then
            mem_req_wstrb <= "1111";
          else
            mem_req_wstrb <= std_logic_vector(shift_left(to_unsigned(1, 4), to_integer(q.dest_cursor(1 downto 0))));
          end if;

        when STATE_READ_RESPONSE | STATE_WRITE_RESPONSE =>

          mem_rsp_ready <= '1';

        when STATE_IDLE =>

          null;

      end case;

    end if;

  end process p_memory_port;

  -- Drive bus and interrupt outputs and compute the next state from the current clock cycle.
  p_next_logic : process (all)

    -- Local state used to construct the transaction result.
    variable s           : state_t;
    variable res         : result_t;
    variable mask        : integer;
    variable valid       : boolean;
    variable p_rst       : integer;
    variable p_irq       : integer;
    variable p_a_valid   : integer;
    variable p_a_ready   : integer;
    variable p_a_opcode  : integer;
    variable p_a_param   : integer;
    variable p_a_size    : integer;
    variable p_a_source  : integer;
    variable p_a_address : word_t;
    variable p_a_mask    : integer;
    variable p_a_data    : word_t;
    variable p_a_corrupt : integer;
    variable p_d_valid   : integer;
    variable p_d_ready   : integer;
    variable p_d_opcode  : integer;
    variable p_d_param   : integer;
    variable p_d_size    : integer;
    variable p_d_source  : integer;
    variable p_d_sink    : integer;
    variable p_d_denied  : integer;
    variable p_d_data    : word_t;
    variable p_d_corrupt : integer;

  begin

    p_rst       := bit_in(rst);
    p_irq       := 0;
    p_a_valid   := bit_in(a_valid);
    p_a_ready   := 0;
    p_a_opcode  := to_integer(unsigned(a_opcode));
    p_a_param   := to_integer(unsigned(a_param));
    p_a_size    := to_integer(unsigned(a_size));
    p_a_source  := to_integer(unsigned(a_source));
    p_a_address := unsigned(a_address);
    p_a_mask    := to_integer(unsigned(a_mask));
    p_a_data    := unsigned(a_data);
    p_a_corrupt := bit_in(a_corrupt);
    p_d_valid   := 0;
    p_d_ready   := bit_in(d_ready);
    p_d_opcode  := 0;
    p_d_param   := 0;
    p_d_size    := 0;
    p_d_source  := 0;
    p_d_sink    := 0;
    p_d_denied  := 0;
    p_d_data    := word(0);
    p_d_corrupt := 0;
    s           := q;
    res.data    := word(0);
    res.err     := RESP_OKAY;

    if (p_rst = 1) then
      s := reset_state;
    else
      p_irq := boolean'pos(irq_active(s));

      -- Buffer one D-channel response and keep it stable under backpressure.
      if (s.d_pending = 0) then
        p_a_ready := 1;
      end if;
      p_d_valid   := s.d_pending;
      p_d_opcode  := s.d_op;
      p_d_size    := s.d_sz;
      p_d_source  := s.d_src;
      p_d_denied  := s.d_error;
      p_d_data    := s.d_value;
      p_d_corrupt := s.d_bad;
      if ((p_d_valid = 1) and (p_d_ready = 1)) then
        s.d_pending := 0;
      end if;

      -- Check request opcode, size, alignment, byte mask, and integrity before access.
      if ((p_a_valid = 1) and (p_a_ready = 1)) then
        mask   := lanes(p_a_address, p_a_size);
        valid  := ((mask /= 0) and (p_a_param = 0) and (p_a_corrupt = 0));
        s.d_op := TL_ACCESS_ACK;
        if (p_a_opcode = TL_GET) then
          s.d_op := TL_ACCESS_ACK_DATA;
        end if;
        if ((p_a_opcode = TL_GET) or (p_a_opcode = TL_PUT_FULL)) then
          if (p_a_mask /= mask) then
            valid := false;
          end if;
        else
          if (p_a_opcode = TL_PUT_PARTIAL) then
            if (iand(p_a_mask, (15 - mask)) /= 0) then
              valid := false;
            end if;
          else
            valid := false;
          end if;
        end if;
        res.err  := RESP_SLVERR;
        res.data := word(0);
        if valid then
          if (p_a_opcode = TL_GET) then
            access_reg(s, p_a_address, 0, word(0), mask, res);
          else
            access_reg(s, p_a_address, 1, p_a_data, p_a_mask, res);
          end if;
        end if;

        -- Save the response and mark failed GET data as corrupt.
        s.d_pending := 1;
        s.d_sz      := p_a_size;
        s.d_src     := p_a_source;
        s.d_value   := res.data;
        s.d_error   := 0;
        s.d_bad     := 0;
        if (res.err /= RESP_OKAY) then
          s.d_error := 1;
          if (p_a_opcode = TL_GET) then
            s.d_bad := 1;
          end if;
        end if;
      end if;

      -- Apply handshakes from the memory outputs driven by the current state.
      tick_dma(s, q, mem_req_ready, mem_rsp_valid, mem_rsp_error, unsigned(mem_rsp_rdata));
    end if;

    -- Publish the updated state and interface outputs.
    next_state <= s;
    irq        <= bit_out(p_irq);
    a_ready    <= bit_out(p_a_ready);
    d_valid    <= bit_out(p_d_valid);
    d_opcode   <= std_logic_vector(to_unsigned(p_d_opcode, 3));
    d_param    <= std_logic_vector(to_unsigned(p_d_param, 2));
    d_size     <= std_logic_vector(to_unsigned(p_d_size, 3));
    d_source   <= std_logic_vector(to_unsigned(p_d_source, SOURCE_WIDTH));
    d_sink     <= bit_out(p_d_sink);
    d_denied   <= bit_out(p_d_denied);
    d_data     <= std_logic_vector(p_d_data);
    d_corrupt  <= bit_out(p_d_corrupt);

  end process p_next_logic;

  -- Commit the next state on the clock edge and apply the interface reset.
  p_registers : process (clk, rst)
  begin

    if rst = '1' then
      q <= reset_state;
    elsif rising_edge(clk) then
      q <= next_state;
    end if;

  end process p_registers;

end architecture;
