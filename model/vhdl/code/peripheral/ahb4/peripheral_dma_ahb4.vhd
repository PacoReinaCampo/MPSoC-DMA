-- Single-channel memory-to-memory DMA with a register interface on AHB4.
-- The memory port uses the bus clock and shares its reset.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity peripheral_dma_ahb4 is
  generic (
    BASE_ADDR     : unsigned(31 downto 0) := x"00000000"
  );
  port (
    hclk      : in  std_logic;
    hresetn   : in  std_logic;

    -- Level interrupt from enabled completion or error flags.
    irq       : out std_logic;

    -- AHB4 address and control phase.
    hsel      : in  std_logic;
    haddr     : in  std_logic_vector(31 downto 0);
    htrans    : in  std_logic_vector(1 downto 0);
    hwrite    : in  std_logic;
    hsize     : in  std_logic_vector(2 downto 0);
    hburst    : in  std_logic_vector(2 downto 0);
    hprot     : in  std_logic_vector(3 downto 0);
    hmastlock : in  std_logic;

    -- AHB4 data phase and response.
    hwdata    : in  std_logic_vector(31 downto 0);
    hready    : in  std_logic;
    hrdata    : out std_logic_vector(31 downto 0);
    hreadyout : out std_logic;
    hresp     : out std_logic;

    -- Memory requests use aligned byte addresses and little-endian write strobes.
    -- Keep the response valid until ready. Return one response per accepted request.
    -- Reset the memory peer with the DMA to discard outstanding transactions.
    mem_req_valid : out std_logic;
    mem_req_ready : in  std_logic;
    mem_req_write : out std_logic;
    mem_req_addr  : out std_logic_vector(31 downto 0);
    mem_req_wdata : out std_logic_vector(31 downto 0);
    mem_req_wstrb : out std_logic_vector(3 downto 0);
    mem_rsp_valid : in  std_logic;
    mem_rsp_ready : out std_logic;
    mem_rsp_rdata : in  std_logic_vector(31 downto 0);
    mem_rsp_error : in  std_logic
  );
end entity;

architecture rtl of peripheral_dma_ahb4 is
  subtype word_t is unsigned(31 downto 0);
  constant WINDOW_SIZE : positive := 32;

  -- Byte offsets from BASE_ADDR. Program SRC, DST, and LENGTH, then write START.
  -- Addresses and lengths are in bytes. A zero-length transfer completes without memory traffic.
  constant REG_SRC       : integer :=  0;  -- R/W: source byte address.
  constant REG_DST       : integer :=  4;  -- R/W: destination byte address.
  constant REG_LENGTH    : integer :=  8;  -- R/W: number of bytes to copy.
  constant REG_COMMAND   : integer := 12;  -- W: bit 0 starts a transfer; reads return zero.
  constant REG_STATUS    : integer := 16;  -- R: busy, done, error in bits 0, 1, 2. Done/error are W1C.
  constant REG_IRQ_EN    : integer := 20;  -- R/W: interrupt enables for done and error in bits 0 and 1.
  constant REG_REMAINING : integer := 24;  -- R: bytes without a successful write response.
  constant REG_FAULT     : integer := 28;  -- R: byte address of the failed access or invalid range.

  constant RESP_OKAY   : integer := 0;
  constant RESP_SLVERR : integer := 2;
  constant RESP_DECERR : integer := 3;

  type phase_t is (IDLE, READ_REQUEST, READ_RESPONSE, WRITE_REQUEST, WRITE_RESPONSE);
  type state_t is record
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
    -- Saved AHB4 address phase and error response state.
    pending     : integer;
    address     : word_t;
    wr          : integer;
    size        : integer;
    error_phase : integer;
  end record;

  type result_t is record
    data : word_t;
    err  : integer;
  end record;

  -- Bus protocol encodings.
  constant HTRANS_NONSEQ  : integer := 2;

  function word(n : integer) return word_t is
  begin
    return to_unsigned(n, 32);
  end function;

  function shl(v : word_t; n : integer) return word_t is
  begin
    return shift_left(v, n);
  end function;

  function pow2(n : integer) return integer is
  begin
    return to_integer(shift_left(to_unsigned(1, 32), n));
  end function;

  function field(v : word_t; lo, width : integer) return integer is
  begin
    return to_integer(shift_right(v, lo) and to_unsigned(pow2(width) - 1, 32));
  end function;

  function bitval(n, k : integer) return integer is
  begin
    return to_integer(shift_right(to_unsigned(n, 32), k) and to_unsigned(1, 32));
  end function;

  function has(n, k : integer) return boolean is
  begin
    return bitval(n, k) = 1;
  end function;

  function byte_mask(m : integer) return word_t is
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

  function iand(a, b : integer) return integer is
  begin
    return to_integer(to_unsigned(a, 32) and to_unsigned(b, 32));
  end function;

  function lanes(addr : word_t; size : integer) return integer is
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

  function bit_in(v : std_logic) return integer is
  begin
    if v = '1' then
      return 1;
    end if;
    return 0;
  end function;

  function bit_out(v : integer) return std_logic is
  begin
    if v /= 0 then
      return '1';
    end if;
    return '0';
  end function;

  -- The elaboration check prevents address-space wrap in the register window.
  function decode(addr : word_t) return integer is
    variable delta : word_t;
  begin
    delta := addr - BASE_ADDR;
    if delta >= word(WINDOW_SIZE) then
      return -1;
    end if;
    return (to_integer(delta) / 4) * 4;
  end function;

  function irq_active(s : state_t) return boolean is
  begin
    return (s.done and s.irq_enable(0) = '1') or (s.failed and s.irq_enable(1) = '1');
  end function;

  function peek_reg(s : state_t; offset : integer) return word_t is
  begin
    case offset is
      when REG_SRC       => return s.source;
      when REG_DST       => return s.destination;
      when REG_LENGTH    => return s.length;
      when REG_STATUS    => return word(boolean'pos(s.phase /= IDLE) +
        2 * boolean'pos(s.done) + 4 * boolean'pos(s.failed));
      when REG_IRQ_EN    => return resize(s.irq_enable, word_t'length);
      when REG_REMAINING => return s.remaining;
      when REG_FAULT     => return s.fault_addr;
      when others        => return word(0);
    end case;
  end function;

  function range_valid(addr, length : word_t) return boolean is
    constant ADDRESS_LIMIT : unsigned(32 downto 0) := '1' & x"00000000";
  begin
    return resize(addr, 33) + resize(length, 33) <= ADDRESS_LIMIT;
  end function;

  -- Overlapping ranges are copied backward when DST is above SRC.
  -- An invalid range sets ERROR without issuing a memory request.
  procedure start_dma(variable s : inout state_t) is
  begin
    s.done := false;
    s.failed := false;
    s.fault_addr := word(0);
    s.remaining := s.length;
    s.phase := IDLE;
    if s.length = 0 then
      s.done := true;
    elsif not range_valid(s.source, s.length) then
      s.failed := true;
      s.fault_addr := s.source;
    elsif not range_valid(s.destination, s.length) then
      s.failed := true;
      s.fault_addr := s.destination;
    else
      s.reverse_copy := (s.destination > s.source) and ((s.destination - s.source) < s.length);
      if s.reverse_copy then
        s.source_cursor := s.source + (s.length - 1);
        s.dest_cursor := s.destination + (s.length - 1);
      else
        s.source_cursor := s.source;
        s.dest_cursor := s.destination;
      end if;
      s.phase := READ_REQUEST;
    end if;
  end procedure;

  -- Merge only enabled byte lanes. The descriptor stays fixed while busy.
  procedure access_reg(
    variable s : inout state_t;
    addr : in word_t;
    wr : in integer;
    data : in word_t;
    mask : in integer;
    variable result : out result_t
  ) is
    variable offset : integer;
    variable enabled, value : word_t;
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
        if s.phase /= IDLE then
          result.err := RESP_SLVERR;
        else
          case offset is
            when REG_SRC => s.source := value;
            when REG_DST => s.destination := value;
            when others  => s.length := value;
          end case;
        end if;
      when REG_COMMAND =>
        if value(0) = '1' then
          if s.phase /= IDLE then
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
      when others     => result.err := RESP_SLVERR;
    end case;
  end procedure;

  -- Use a whole-word beat when both cursors cover the same number of aligned bytes.
  -- Otherwise read a word, extract the selected byte, and write with one byte strobe.
  function full_word(s : state_t) return boolean is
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
  procedure tick_dma(
    variable s : inout state_t;
    current : in state_t;
    req_ready, rsp_valid, rsp_error : in std_logic;
    rsp_data : in word_t
  ) is
    variable amount : word_t;
  begin
    case current.phase is
      when READ_REQUEST =>
        if req_ready = '1' then
          s.phase := READ_RESPONSE;
        end if;
      when READ_RESPONSE =>
        if rsp_valid = '1' then
          if rsp_error = '1' then
            s.fault_addr := current.source_cursor;
            s.failed := true;
            s.phase := IDLE;
          else
            if full_word(current) then
              s.write_data := rsp_data;
            else
              s.write_data := shift_left(
                shift_right(rsp_data, 8 * to_integer(current.source_cursor(1 downto 0))) and word(255),
                8 * to_integer(current.dest_cursor(1 downto 0)));
            end if;
            s.phase := WRITE_REQUEST;
          end if;
        end if;
      when WRITE_REQUEST =>
        if req_ready = '1' then
          s.phase := WRITE_RESPONSE;
        end if;
      when WRITE_RESPONSE =>
        if rsp_valid = '1' then
          if rsp_error = '1' then
            s.fault_addr := current.dest_cursor;
            s.failed := true;
            s.phase := IDLE;
          else
            amount := word(1);
            if full_word(current) then
              amount := word(4);
            end if;
            s.remaining := current.remaining - amount;
            if s.remaining = 0 then
              s.done := true;
              s.phase := IDLE;
            else
              if current.reverse_copy then
                s.source_cursor := current.source_cursor - amount;
                s.dest_cursor := current.dest_cursor - amount;
              else
                s.source_cursor := current.source_cursor + amount;
                s.dest_cursor := current.dest_cursor + amount;
              end if;
              s.phase := READ_REQUEST;
            end if;
          end if;
        end if;
      when IDLE => null;
    end case;
  end procedure;

  function reset_state return state_t is
    variable s : state_t;
  begin
    s.source := word(0);
    s.destination := word(0);
    s.length := word(0);
    s.remaining := word(0);
    s.source_cursor := word(0);
    s.dest_cursor := word(0);
    s.write_data := word(0);
    s.fault_addr := word(0);
    s.phase := IDLE;
    s.reverse_copy := false;
    s.done := false;
    s.failed := false;
    s.irq_enable := "00";
    s.pending := 0;
    s.address := word(0);
    s.wr := 0;
    s.size := 0;
    s.error_phase := 0;
    return s;
  end function;

  signal q, next_state : state_t := reset_state;
begin

  -- Validate the complete DMA register window.
  assert BASE_ADDR(1 downto 0) = "00"
    report "BASE_ADDR must be word aligned" severity failure;
  assert BASE_ADDR <= unsigned'(x"FFFFFFFF") - word(WINDOW_SIZE - 1)
    report "DMA register window exceeds the address space" severity failure;

  -- Drive the external memory port from registered state so requests stay stable
  -- under backpressure. The model waits for a response before issuing another request.
  memory_port : process(all)
  begin
    mem_req_valid <= '0';
    mem_req_write <= '0';
    mem_req_addr  <= (others => '0');
    mem_req_wdata <= (others => '0');
    mem_req_wstrb <= (others => '0');
    mem_rsp_ready <= '0';
    if hresetn = '1' then
      case q.phase is
        when READ_REQUEST =>
          mem_req_valid <= '1';
          mem_req_addr  <= std_logic_vector(q.source_cursor(31 downto 2)) & "00";
        when WRITE_REQUEST =>
          mem_req_valid <= '1';
          mem_req_write <= '1';
          mem_req_addr  <= std_logic_vector(q.dest_cursor(31 downto 2)) & "00";
          mem_req_wdata <= std_logic_vector(q.write_data);
          if full_word(q) then
            mem_req_wstrb <= "1111";
          else
            mem_req_wstrb <= std_logic_vector(shift_left(to_unsigned(1, 4), to_integer(q.dest_cursor(1 downto 0))));
          end if;
        when READ_RESPONSE | WRITE_RESPONSE =>
          mem_rsp_ready <= '1';
        when IDLE =>
          null;
      end case;
    end if;
  end process;

  -- Drive bus and interrupt outputs and compute the next state from the current clock cycle.
  next_logic : process(all)
    variable s           : state_t;
    variable res         : result_t;
    variable trial       : state_t;
    variable mask        : integer;
    variable p_hresetn   : integer;
    variable p_irq       : integer;
    variable p_hsel      : integer;
    variable p_haddr     : word_t;
    variable p_htrans    : integer;
    variable p_hwrite    : integer;
    variable p_hsize     : integer;
    variable p_hburst    : integer;
    variable p_hprot     : integer;
    variable p_hmastlock : integer;
    variable p_hwdata    : word_t;
    variable p_hready    : integer;
    variable p_hrdata    : word_t;
    variable p_hreadyout : integer;
    variable p_hresp     : integer;
  begin
    p_hresetn   := bit_in(hresetn);
    p_irq       := 0;
    p_hsel      := bit_in(hsel);
    p_haddr     := unsigned(haddr);
    p_htrans    := to_integer(unsigned(htrans));
    p_hwrite    := bit_in(hwrite);
    p_hsize     := to_integer(unsigned(hsize));
    p_hburst    := to_integer(unsigned(hburst));
    p_hprot     := to_integer(unsigned(hprot));
    p_hmastlock := bit_in(hmastlock);
    p_hwdata    := unsigned(hwdata);
    p_hready    := bit_in(hready);
    p_hrdata    := word(0);
    p_hreadyout := 0;
    p_hresp     := 0;
    s           := q;
    res.data    := word(0);
    res.err     := RESP_OKAY;
    if (p_hresetn = 0) then
      s := reset_state;
    else
      p_irq := boolean'pos(irq_active(s));

      -- The address phase is pipelined; write data belongs to the saved address phase.
      -- The master generates burst addresses; protection and lock arbitration are external.
      p_hreadyout := 1;
      if (s.pending = 1) then
        -- Complete the second cycle of the AHB4 error response.
        if (s.error_phase = 1) then
          p_hresp := 1;
          if (p_hready = 1) then
            s.pending     := 0;
            s.error_phase := 0;
          end if;
        else
          -- Stage register side effects until HREADY completes the data phase.
          trial    := s;
          mask     := lanes(s.address, s.size);
          res.err  := RESP_SLVERR;
          res.data := word(0);
          if (mask /= 0) then
            access_reg(trial, s.address, s.wr, p_hwdata, mask, res);
          end if;
          if (res.err /= RESP_OKAY) then
            p_hresp       := 1;
            p_hreadyout   := 0;
            s.error_phase := 1;
          else
            p_hrdata := res.data;
            if (p_hready = 1) then
              s         := trial;
              s.pending := 0;
            end if;
          end if;
        end if;
      end if;

      -- Capture the next selected NONSEQ or SEQ address phase.
      if ((p_hready = 1) and (p_hreadyout = 1) and (p_hsel = 1) and (p_htrans >= HTRANS_NONSEQ)) then
        s.pending     := 1;
        s.address     := p_haddr;
        s.wr          := p_hwrite;
        s.size        := p_hsize;
        s.error_phase := 0;
      end if;

      -- Apply handshakes from the memory outputs driven by the current state.
      tick_dma(s, q, mem_req_ready, mem_rsp_valid, mem_rsp_error, unsigned(mem_rsp_rdata));
    end if;

    -- Publish the updated state and interface outputs.
    next_state <= s;
    irq        <= bit_out(p_irq);
    hrdata     <= std_logic_vector(p_hrdata);
    hreadyout  <= bit_out(p_hreadyout);
    hresp      <= bit_out(p_hresp);
  end process;

  -- Commit the next state on the clock edge and apply the interface reset.
  registers : process(hclk, hresetn)
  begin
    if hresetn = '0' then
      q <= reset_state;
    elsif rising_edge(hclk) then
      q <= next_state;
    end if;
  end process;
end architecture;
