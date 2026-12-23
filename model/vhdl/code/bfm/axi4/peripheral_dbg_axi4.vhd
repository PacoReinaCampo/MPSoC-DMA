-- AXI4 bus functional model with a ready/valid command interface.
-- Submit one command at a time. REQ_ADDR is a byte address and REQ_SIZE is log2(bytes).
-- Request and response data are right justified. The model selects the bus byte lanes.
-- Hold REQ_VALID and its payload until REQ_READY. Hold the response until RESP_READY.
-- Response codes: 0 = OK, 1 = invalid command or protocol response, 2 = target error,
-- 3 = AXI decode error. The model waits for bus completion or an explicit reset.
-- The bus pins can connect to the optional reference target included below.
-- AXI4 commands generate one beat. AW and W may handshake independently.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Convert host commands to AXI4 transactions.

entity peripheral_dbg_axi4 is
  generic (
    -- AXI transaction ID width in bits.
    ID_WIDTH : positive := 4
  );
  port (
    -- Clock and reset for this interface.
    aclk    : in    std_logic;
    aresetn : in    std_logic;

    -- Host command and response channels.
    req_valid  : in    std_logic;
    req_ready  : out   std_logic;
    req_write  : in    std_logic;
    req_addr   : in    std_logic_vector(31 downto 0);
    req_size   : in    std_logic_vector(1 downto 0);
    req_wdata  : in    std_logic_vector(31 downto 0);
    resp_valid : out   std_logic;
    resp_ready : in    std_logic;
    resp_code  : out   std_logic_vector(1 downto 0);
    resp_rdata : out   std_logic_vector(31 downto 0);
    req_id     : in    std_logic_vector(ID_WIDTH - 1 downto 0);

    -- Bus master pins for the reference target.
    awid     : out   std_logic_vector(ID_WIDTH - 1 downto 0);
    awaddr   : out   std_logic_vector(31 downto 0);
    awlen    : out   std_logic_vector(7 downto 0);
    awsize   : out   std_logic_vector(2 downto 0);
    awburst  : out   std_logic_vector(1 downto 0);
    awlock   : out   std_logic;
    awcache  : out   std_logic_vector(3 downto 0);
    awprot   : out   std_logic_vector(2 downto 0);
    awqos    : out   std_logic_vector(3 downto 0);
    awregion : out   std_logic_vector(3 downto 0);
    awvalid  : out   std_logic;
    awready  : in    std_logic;
    wdata    : out   std_logic_vector(31 downto 0);
    wstrb    : out   std_logic_vector(3 downto 0);
    wlast    : out   std_logic;
    wvalid   : out   std_logic;
    wready   : in    std_logic;
    bid      : in    std_logic_vector(ID_WIDTH - 1 downto 0);
    bresp    : in    std_logic_vector(1 downto 0);
    bvalid   : in    std_logic;
    bready   : out   std_logic;
    arid     : out   std_logic_vector(ID_WIDTH - 1 downto 0);
    araddr   : out   std_logic_vector(31 downto 0);
    arlen    : out   std_logic_vector(7 downto 0);
    arsize   : out   std_logic_vector(2 downto 0);
    arburst  : out   std_logic_vector(1 downto 0);
    arlock   : out   std_logic;
    arcache  : out   std_logic_vector(3 downto 0);
    arprot   : out   std_logic_vector(2 downto 0);
    arqos    : out   std_logic_vector(3 downto 0);
    arregion : out   std_logic_vector(3 downto 0);
    arvalid  : out   std_logic;
    arready  : in    std_logic;
    rid      : in    std_logic_vector(ID_WIDTH - 1 downto 0);
    rdata    : in    std_logic_vector(31 downto 0);
    rresp    : in    std_logic_vector(1 downto 0);
    rlast    : in    std_logic;
    rvalid   : in    std_logic;
    rready   : out   std_logic
  );
end entity;

-- Drive one host command at a time and retain the response until accepted.

architecture model of peripheral_dbg_axi4 is

  -- Host status codes for completed and rejected commands.
  constant OKAY         : std_logic_vector(1 downto 0) := "00";
  constant PROTOCOL     : std_logic_vector(1 downto 0) := "01";
  constant TARGET_ERROR : std_logic_vector(1 downto 0) := "10";

  -- 32-bit data representation for bus accesses.

  subtype word_t is std_logic_vector(31 downto 0);

  -- One enable per byte of a 32-bit word.

  subtype lanes_t is std_logic_vector(3 downto 0);

  -- Command issue and response handshake phases.

  type state_t is (STATE_IDLE, STATE_RESPONSE, STATE_WRITE_CHANNELS, STATE_WRITE_RESPONSE, STATE_READ_ADDRESS, STATE_READ_RESPONSE, STATE_DRAIN_READ);

  -- Current transaction state and associated control information.
  signal state         : state_t;
  signal address       : std_logic_vector(32 - 1 downto 0);
  signal size_code     : std_logic_vector(2 - 1 downto 0);
  signal payload       : std_logic_vector(32 - 1 downto 0);
  signal strobe        : std_logic_vector(4 - 1 downto 0);
  signal response_code : std_logic_vector(2 - 1 downto 0);
  signal response_data : std_logic_vector(32 - 1 downto 0);
  signal request_id    : std_logic_vector(ID_WIDTH - 1 downto 0);
  signal aw_sent       : std_logic;
  signal w_sent        : std_logic;

  -- Translate the abstract transfer size and byte address to bus byte enables.

  function select_lanes (
    -- Size code and any associated address information.
    size : std_logic_vector(1 downto 0);
    addr : word_t
  ) return lanes_t is

    -- Starting byte lane within the addressed word.
    variable lane : natural := to_integer(unsigned(addr(1 downto 0)));

  begin

    case size is

      when "00" => return std_logic_vector(shift_left(to_unsigned(1, 4), lane));

      when "01" => return std_logic_vector(shift_left(to_unsigned(3, 4), lane));

      when "10" => return "1111";

      when others => return "0000";

    end case;

  end function;

  -- Select the low data bits for the requested transfer size.

  function data_mask (
    -- Size code and any associated address information.
    size : std_logic_vector(1 downto 0)
  ) return word_t is
  begin

    case size is

      when "00" => return x"000000FF";

      when "01" => return x"0000FFFF";

      when others => return x"FFFFFFFF";

    end case;

  end function;

  -- Align the selected bytes to the least significant end of the word.

  function unpack_data (
    -- Data and byte selection for this transfer.
    data : word_t;
    addr : word_t;
    size : std_logic_vector(1 downto 0)
  ) return word_t is
  begin

    return std_logic_vector(shift_right(unsigned(data), 8 * to_integer(unsigned(addr(1 downto 0)))))
               and data_mask(size);

  end function;

  -- Reject unsupported transfer attributes before driving the bus.

  function valid_command (
    -- Address and transfer parameters to decode.
    addr : word_t;
    data : word_t;
    size : std_logic_vector(1 downto 0);
    wr : std_logic
  ) return boolean is
  begin

    return size /= "11" and (size /= "01" or addr(0) = '0') and
               (size /= "10" or addr(1 downto 0) = "00") and
               (wr = '0' or (data and not data_mask(size)) = x"00000000");

  end function;

begin

  -- Constrain the transaction identifier to the supported width range.
  a_id_width_must_be_between_1_and_16 : assert ID_WIDTH >= 1 and ID_WIDTH <= 16
    report "ID_WIDTH must be between 1 and 16" severity failure;

  -- Derive bus outputs from the latched command and the current handshake phase.
  p_drive_bus : process (all)
  begin

    req_ready  <= '0';
    resp_valid <= '0';
    resp_code  <= (others => '0');
    resp_rdata <= (others => '0');
    awid       <= (others => '0');
    awaddr     <= (others => '0');
    awlen      <= (others => '0');
    awsize     <= (others => '0');
    awburst    <= (others => '0');
    awlock     <= '0';
    awcache    <= (others => '0');
    awprot     <= (others => '0');
    awqos      <= (others => '0');
    awregion   <= (others => '0');
    awvalid    <= '0';
    wdata      <= (others => '0');
    wstrb      <= (others => '0');
    wlast      <= '0';
    wvalid     <= '0';
    bready     <= '0';
    arid       <= (others => '0');
    araddr     <= (others => '0');
    arlen      <= (others => '0');
    arsize     <= (others => '0');
    arburst    <= (others => '0');
    arlock     <= '0';
    arcache    <= (others => '0');
    arprot     <= (others => '0');
    arqos      <= (others => '0');
    arregion   <= (others => '0');
    arvalid    <= '0';
    rready     <= '0';

    if (aresetn = '1') then

      case state is

        when STATE_IDLE =>

          req_ready <= '1';

        when STATE_RESPONSE =>

          resp_valid <= '1';
          resp_code  <= response_code;
          resp_rdata <= response_data;

        when STATE_WRITE_CHANNELS =>

          -- AW and W may be accepted in either order.
          awid    <= request_id;
          awaddr  <= address;
          awsize  <= '0' & size_code;
          awburst <= "01";
          awvalid <= not aw_sent;
          wdata   <= payload;
          wstrb   <= strobe;
          wlast   <= '1';
          wvalid  <= not w_sent;

        when STATE_WRITE_RESPONSE =>

          bready <= '1';

        when STATE_READ_ADDRESS =>

          arid    <= request_id;
          araddr  <= address;
          arsize  <= '0' & size_code;
          arburst <= "01";
          arvalid <= '1';

        when STATE_READ_RESPONSE | STATE_DRAIN_READ =>

          rready <= '1';

      end case;

    end if;

  end process p_drive_bus;

  -- Latch an accepted command once and retain its response until consumed.
  p_registers : process (aclk)
  begin

    if rising_edge(aclk) then
      if (aresetn = '0') then
        state         <= STATE_IDLE;
        address       <= "00000000000000000000000000000000";
        size_code     <= "00";
        payload       <= "00000000000000000000000000000000";
        strobe        <= "0000";
        response_code <= OKAY;
        response_data <= "00000000000000000000000000000000";
        request_id    <= (others => '0');
        aw_sent       <= '0';
        w_sent        <= '0';
      else

        case state is

          when STATE_IDLE =>

            if (req_valid = '1') then
              if valid_command(req_addr, req_wdata, req_size, req_write) then
                address    <= req_addr;
                size_code  <= req_size;
                payload    <= std_logic_vector(shift_left(unsigned(req_wdata),
                                                          8 * to_integer(unsigned(req_addr(1 downto 0)))));
                strobe     <= select_lanes(req_size, req_addr);
                request_id <= req_id;
                aw_sent    <= '0';
                w_sent     <= '0';
                if (req_write = '1') then
                  state <= STATE_WRITE_CHANNELS;
                else
                  state <= STATE_READ_ADDRESS;
                end if;
              else
                response_code <= PROTOCOL;
                response_data <= (others => '0');
                state         <= STATE_RESPONSE;
              end if;
            end if;

          when STATE_RESPONSE =>

            if (resp_ready = '1') then
              state <= STATE_IDLE;
            end if;

          when STATE_WRITE_CHANNELS =>

            if (awready = '1') then
              aw_sent <= '1';
            end if;
            if (wready = '1') then
              w_sent <= '1';
            end if;
            if (((aw_sent = '1') or (awready = '1')) and ((w_sent = '1') or (wready = '1'))) then
              state <= STATE_WRITE_RESPONSE;
            end if;

          when STATE_WRITE_RESPONSE =>

            if (bvalid = '1') then
              if ((bid /= request_id) or (bresp = PROTOCOL)) then
                response_code <= PROTOCOL;
                response_data <= (others => '0');
                state         <= STATE_RESPONSE;
              else
                response_code <= bresp;
                response_data <= (others => '0');
                state         <= STATE_RESPONSE;
              end if;
            end if;

          when STATE_READ_ADDRESS =>

            if (arready = '1') then
              state <= STATE_READ_RESPONSE;
            end if;

          when STATE_READ_RESPONSE =>

            if (rvalid = '1') then
              if (rlast = '0') then
                -- Drain an invalid multi-beat response through RLAST before taking a new request.
                state <= STATE_DRAIN_READ;
              else
                if ((rid /= request_id) or (rresp = PROTOCOL)) then
                  response_code <= PROTOCOL;
                  response_data <= (others => '0');
                  state         <= STATE_RESPONSE;
                else
                  if (rresp = OKAY) then
                    response_code <= OKAY;
                    response_data <= unpack_data(rdata, address, size_code);
                    state         <= STATE_RESPONSE;
                  else
                    response_code <= rresp;
                    response_data <= (others => '0');
                    state         <= STATE_RESPONSE;
                  end if;
                end if;
              end if;
            end if;

          when STATE_DRAIN_READ =>

            if ((rvalid = '1') and (rlast = '1')) then
              response_code <= PROTOCOL;
              response_data <= (others => '0');
              state         <= STATE_RESPONSE;
            end if;

        end case;

      end if;
    end if;

  end process p_registers;

end architecture model;

-- Optional AXI4 reference target for the BFM.
-- The default window contains eight 32-bit registers. Reset clears their contents.
-- Byte enables select writable lanes within each register.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Provide a reference AXI4 register bank.

entity peripheral_bfm_target_axi4 is
  generic (
    -- Reference memory depth and address configuration.
    DEPTH_WORDS : positive              := 8;
    ID_WIDTH    : integer               := 4;
    BASE_ADDR   : unsigned(31 downto 0) := x"00000000"
  );
  port (
    -- Clock and reset for this interface.
    aclk    : in    std_logic;
    aresetn : in    std_logic;

    -- AXI4 write address channel (AW).
    awid     : in    std_logic_vector(ID_WIDTH - 1 downto 0);
    awaddr   : in    std_logic_vector(31 downto 0);
    awlen    : in    std_logic_vector(7 downto 0);
    awsize   : in    std_logic_vector(2 downto 0);
    awburst  : in    std_logic_vector(1 downto 0);
    awlock   : in    std_logic;
    awcache  : in    std_logic_vector(3 downto 0);
    awprot   : in    std_logic_vector(2 downto 0);
    awqos    : in    std_logic_vector(3 downto 0);
    awregion : in    std_logic_vector(3 downto 0);
    awvalid  : in    std_logic;
    awready  : out   std_logic;

    -- AXI4 write data channel (W).
    wdata  : in    std_logic_vector(31 downto 0);
    wstrb  : in    std_logic_vector(3 downto 0);
    wlast  : in    std_logic;
    wvalid : in    std_logic;
    wready : out   std_logic;

    -- AXI4 write response channel (B).
    bid    : out   std_logic_vector(ID_WIDTH - 1 downto 0);
    bresp  : out   std_logic_vector(1 downto 0);
    bvalid : out   std_logic;
    bready : in    std_logic;

    -- AXI4 read address channel (AR).
    arid     : in    std_logic_vector(ID_WIDTH - 1 downto 0);
    araddr   : in    std_logic_vector(31 downto 0);
    arlen    : in    std_logic_vector(7 downto 0);
    arsize   : in    std_logic_vector(2 downto 0);
    arburst  : in    std_logic_vector(1 downto 0);
    arlock   : in    std_logic;
    arcache  : in    std_logic_vector(3 downto 0);
    arprot   : in    std_logic_vector(2 downto 0);
    arqos    : in    std_logic_vector(3 downto 0);
    arregion : in    std_logic_vector(3 downto 0);
    arvalid  : in    std_logic;
    arready  : out   std_logic;

    -- AXI4 read data channel (R).
    rid    : out   std_logic_vector(ID_WIDTH - 1 downto 0);
    rdata  : out   std_logic_vector(31 downto 0);
    rresp  : out   std_logic_vector(1 downto 0);
    rlast  : out   std_logic;
    rvalid : out   std_logic;
    rready : in    std_logic
  );
end entity;

-- Stage bus transactions and commit accepted writes to the local register bank.

architecture rtl of peripheral_bfm_target_axi4 is

  -- Size of the mapped address window in bytes.
  constant WINDOW_SIZE : positive := DEPTH_WORDS * 4;

  -- Internal access result codes for bus responses.
  constant RESP_OKAY   : integer := 0;
  constant RESP_SLVERR : integer := 2;
  constant RESP_DECERR : integer := 3;

  -- Bus protocol encodings.
  constant AXI_FIXED : integer := 0;
  constant AXI_INCR  : integer := 1;
  constant AXI_WRAP  : integer := 2;

  -- 32-bit data representation for bus accesses.

  subtype word_t is unsigned(31 downto 0);

  -- Reference storage indexed by word offset.

  type ram_t is array (0 to DEPTH_WORDS - 1) of word_t;

  -- Persistent transfer state and buffered protocol information.

  type state_t is record
    -- One staged write. A bus adapter commits it only when the transfer completes.
    write_index : integer;
    write_mask  : integer;
    write_data  : word_t;

    -- Transaction state for the bus interface.
    -- AXI4 write burst address, beat counters, ID, and accumulated response.
    aw_active  : integer;
    aw_address : word_t;
    aw_count   : integer;
    aw_left    : integer;
    aw_size    : integer;
    aw_burst   : integer;
    aw_ident   : integer;
    aw_error   : integer;
    aw_bad     : integer;

    -- Buffered AXI4 write-data beat and byte strobes.
    w_pending : integer;
    w_value   : word_t;
    w_mask    : integer;
    w_last    : integer;

    -- Buffered AXI4 write response.
    b_pending : integer;
    b_ident   : integer;
    b_error   : integer;

    -- AXI4 read burst address, beat counters, and ID.
    ar_active  : integer;
    ar_address : word_t;
    ar_count   : integer;
    ar_left    : integer;
    ar_size    : integer;
    ar_burst   : integer;
    ar_ident   : integer;
    ar_bad     : integer;

    -- Buffered AXI4 read response beat.
    r_pending : integer;
    r_value   : word_t;
    r_ident   : integer;
    r_error   : integer;
    r_last    : integer;
  end record;

  -- Read data paired with access status.

  type result_t is record
    -- Register data and error status.
    data : word_t;
    err  : integer;
  end record;

  -- The reference register bank is cleared by the bus clock during reset.
  signal ram : ram_t;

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

  -- Check the burst attributes before accepting a transfer.

  function burst_ok (
    -- Address and transfer parameters to decode.
    addr : word_t;
    count : integer;
    size : integer;
    burst : integer;
    lock_bit : integer
  ) return boolean is

    -- Address increment for the next transfer.
    variable step : integer;
    variable low  : integer;

  begin

    if ((lanes(addr, size) = 0) or (lock_bit /= 0) or (burst > 2)) then
      return false;
    end if;

    step := pow2(size);
    low  := field(addr, 0, 12);

    if (burst = AXI_FIXED) then
      return ((count <= 16) and ((low + step) <= 4096));
    end if;

    if (burst = AXI_INCR) then
      return ((low + (count * step)) <= 4096);
    end if;

    return ((count = 2) or (count = 4) or (count = 8) or (count = 16));

  end function;

  -- Advance the address according to the burst mode.

  function burst_next (
    -- Address and transfer parameters to decode.
    addr : word_t;
    count : integer;
    size : integer;
    burst : integer
  ) return word_t is

    -- Address increment for the next transfer.
    variable step : integer;
    variable span : integer;

  begin

    if ((burst = AXI_FIXED) or (size > 2)) then
      return addr;
    end if;

    step := pow2(size);
    span := (count * step);

    if ((burst = AXI_WRAP) and (span > 0)) then
      if (iand(field(addr, 0, 12), (span - 1)) = (span - step)) then
        return (addr - word((span - step)));
      end if;
    end if;

    return (addr + word(step));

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

  -- Decode byte addresses inside the exact memory window, even for a non-power-of-two depth.
  -- The base-address check prevents address-space wrap in the decoded window.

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

    return to_integer(delta) / 4;

  end function;

  -- Service one read or stage one byte-enabled write to the single memory port.
  -- The bus adapter separately checks protocol-specific alignment and strobes.

  procedure access_ram (
    -- Update the working state for the current operation.
    variable s : inout state_t;
    -- Expose buffered contents in slot order.
    signal contents : in ram_t;
    -- Address and transfer parameters to decode.
    addr : in word_t;
    wr   : in integer;
    data : in word_t;
    mask : in integer;
    -- Access data and status returned to the bus adapter.
    variable result : out result_t
  ) is

    -- Word index and local access state.
    variable index : integer;

  begin

    result := (data => word(0), err => RESP_OKAY);
    index  := decode(addr);

    if index < 0 then
      result.err := RESP_DECERR;
    elsif wr = 0 then
      result.data := contents(index) and byte_mask(mask);
    else
      s.write_index := index;
      s.write_mask  := mask;
      s.write_data  := data;
    end if;

  end procedure;

  -- Construct the initial protocol and transaction state.

  function reset_state return state_t is

    -- Local state used to construct the transaction result.
    variable s : state_t;

  begin

    s.write_index := 0;
    s.write_mask  := 0;
    s.write_data  := word(0);
    s.aw_active   := 0;
    s.aw_address  := word(0);
    s.aw_count    := 0;
    s.aw_left     := 0;
    s.aw_size     := 0;
    s.aw_burst    := 0;
    s.aw_ident    := 0;
    s.aw_error    := 0;
    s.aw_bad      := 0;
    s.w_pending   := 0;
    s.w_value     := word(0);
    s.w_mask      := 0;
    s.w_last      := 0;
    s.b_pending   := 0;
    s.b_ident     := 0;
    s.b_error     := 0;
    s.ar_active   := 0;
    s.ar_address  := word(0);
    s.ar_count    := 0;
    s.ar_left     := 0;
    s.ar_size     := 0;
    s.ar_burst    := 0;
    s.ar_ident    := 0;
    s.ar_bad      := 0;
    s.r_pending   := 0;
    s.r_value     := word(0);
    s.r_ident     := 0;
    s.r_error     := 0;
    s.r_last      := 0;
    return s;

  end function;

  -- Current and next state initialized by the reset function.
  signal q          : state_t := reset_state;
  signal next_state : state_t := reset_state;

begin

  -- Validate the complete RAM window.
  a_base_addr_must_be_word_aligned : assert BASE_ADDR(1 downto 0) = "00"
    report "BASE_ADDR must be word aligned" severity failure;
  -- Require the entire mapped window to fit in the 32-bit address space.
  a_ram_window_exceeds_the_address_space : assert BASE_ADDR <= unsigned'(x"FFFFFFFF") - word(WINDOW_SIZE - 1)
    report "RAM window exceeds the address space" severity failure;
  -- Constrain the transaction identifier to the supported width range.
  a_id_width_must_be_between_1_and_16 : assert ID_WIDTH >= 1 and ID_WIDTH <= 16
    report "ID_WIDTH must be between 1 and 16" severity failure;

  -- Commit only the selected lanes at the clock edge. Read data is captured
  -- by the bus adapter where the protocol requires a buffered response.
  p_memory_write : process (aclk)
  begin

    if rising_edge(aclk) then
      if aresetn = '0' then
        ram <= (others => (others => '0'));
      else

        for lane in 0 to 3 loop

          if has(next_state.write_mask, lane) then
            ram(next_state.write_index)(8 * lane + 7 downto 8 * lane) <=
                                                                         next_state.write_data(8 * lane + 7 downto 8 * lane);
          end if;

        end loop;

      end if;
    end if;

  end process p_memory_write;

  -- Drive bus outputs and compute the next state from the current clock cycle.
  p_next_logic : process (all)

    -- Local state used to construct the transaction result.
    variable s          : state_t;
    variable res        : result_t;
    variable expected   : integer;
    variable mask       : integer;
    variable p_aresetn  : integer;
    variable p_awid     : integer;
    variable p_awaddr   : word_t;
    variable p_awlen    : integer;
    variable p_awsize   : integer;
    variable p_awburst  : integer;
    variable p_awlock   : integer;
    variable p_awcache  : integer;
    variable p_awprot   : integer;
    variable p_awqos    : integer;
    variable p_awregion : integer;
    variable p_awvalid  : integer;
    variable p_awready  : integer;
    variable p_wdata    : word_t;
    variable p_wstrb    : integer;
    variable p_wlast    : integer;
    variable p_wvalid   : integer;
    variable p_wready   : integer;
    variable p_bid      : integer;
    variable p_bresp    : integer;
    variable p_bvalid   : integer;
    variable p_bready   : integer;
    variable p_arid     : integer;
    variable p_araddr   : word_t;
    variable p_arlen    : integer;
    variable p_arsize   : integer;
    variable p_arburst  : integer;
    variable p_arlock   : integer;
    variable p_arcache  : integer;
    variable p_arprot   : integer;
    variable p_arqos    : integer;
    variable p_arregion : integer;
    variable p_arvalid  : integer;
    variable p_arready  : integer;
    variable p_rid      : integer;
    variable p_rdata    : word_t;
    variable p_rresp    : integer;
    variable p_rlast    : integer;
    variable p_rvalid   : integer;
    variable p_rready   : integer;

  begin

    p_aresetn    := bit_in(aresetn);
    p_awid       := to_integer(unsigned(awid));
    p_awaddr     := unsigned(awaddr);
    p_awlen      := to_integer(unsigned(awlen));
    p_awsize     := to_integer(unsigned(awsize));
    p_awburst    := to_integer(unsigned(awburst));
    p_awlock     := bit_in(awlock);
    p_awcache    := to_integer(unsigned(awcache));
    p_awprot     := to_integer(unsigned(awprot));
    p_awqos      := to_integer(unsigned(awqos));
    p_awregion   := to_integer(unsigned(awregion));
    p_awvalid    := bit_in(awvalid);
    p_awready    := 0;
    p_wdata      := unsigned(wdata);
    p_wstrb      := to_integer(unsigned(wstrb));
    p_wlast      := bit_in(wlast);
    p_wvalid     := bit_in(wvalid);
    p_wready     := 0;
    p_bid        := 0;
    p_bresp      := 0;
    p_bvalid     := 0;
    p_bready     := bit_in(bready);
    p_arid       := to_integer(unsigned(arid));
    p_araddr     := unsigned(araddr);
    p_arlen      := to_integer(unsigned(arlen));
    p_arsize     := to_integer(unsigned(arsize));
    p_arburst    := to_integer(unsigned(arburst));
    p_arlock     := bit_in(arlock);
    p_arcache    := to_integer(unsigned(arcache));
    p_arprot     := to_integer(unsigned(arprot));
    p_arqos      := to_integer(unsigned(arqos));
    p_arregion   := to_integer(unsigned(arregion));
    p_arvalid    := bit_in(arvalid);
    p_arready    := 0;
    p_rid        := 0;
    p_rdata      := word(0);
    p_rresp      := 0;
    p_rlast      := 0;
    p_rvalid     := 0;
    p_rready     := bit_in(rready);
    s            := q;
    s.write_mask := 0;
    res.data     := word(0);
    res.err      := RESP_OKAY;

    if (p_aresetn = 0) then
      s := reset_state;
    else
      -- Independent address and data buffers feed a register port that gives writes priority.
      -- The model accepts cache, protection, QoS, and region attributes as sideband inputs.
      if ((s.aw_active = 0) and (s.b_pending = 0)) then
        p_awready := 1;
      end if;
      if ((s.w_pending = 0) and (s.b_pending = 0)) then
        p_wready := 1;
      end if;
      if ((s.ar_active = 0) and (s.r_pending = 0)) then
        p_arready := 1;
      end if;

      -- Hold B and R responses until their respective handshakes.
      p_bvalid := s.b_pending;
      p_bid    := s.b_ident;
      p_bresp  := s.b_error;
      p_rvalid := s.r_pending;
      p_rid    := s.r_ident;
      p_rdata  := s.r_value;
      p_rresp  := s.r_error;
      p_rlast  := s.r_last;
      if ((p_bvalid = 1) and (p_bready = 1)) then
        s.b_pending := 0;
      end if;
      if ((p_rvalid = 1) and (p_rready = 1)) then
        s.r_pending := 0;
      end if;

      -- Capture independent AW, W, and AR handshakes.
      if ((p_awready = 1) and (p_awvalid = 1)) then
        s.aw_active  := 1;
        s.aw_address := p_awaddr;
        s.aw_count   := (p_awlen + 1);
        s.aw_left    := s.aw_count;
        s.aw_size    := p_awsize;
        s.aw_burst   := p_awburst;
        s.aw_ident   := p_awid;
        s.aw_error   := RESP_OKAY;
        s.aw_bad     := 0;
        if (not burst_ok(p_awaddr, s.aw_count, p_awsize, p_awburst, p_awlock)) then
          s.aw_bad   := 1;
          s.aw_error := RESP_SLVERR;
        end if;
      end if;
      if ((p_wready = 1) and (p_wvalid = 1)) then
        s.w_pending := 1;
        s.w_value   := p_wdata;
        s.w_mask    := p_wstrb;
        s.w_last    := p_wlast;
      end if;
      if ((p_arready = 1) and (p_arvalid = 1)) then
        s.ar_active  := 1;
        s.ar_address := p_araddr;
        s.ar_count   := (p_arlen + 1);
        s.ar_left    := s.ar_count;
        s.ar_size    := p_arsize;
        s.ar_burst   := p_arburst;
        s.ar_ident   := p_arid;
        s.ar_bad     := 0;
        if (not burst_ok(p_araddr, s.ar_count, p_arsize, p_arburst, p_arlock)) then
          s.ar_bad := 1;
        end if;
      end if;

      -- Service one write beat, checking WLAST and byte strobes before register access.
      if ((s.aw_active = 1) and (s.w_pending = 1)) then
        expected := 0;
        if (s.aw_left = 1) then
          expected := 1;
        end if;
        mask := lanes(s.aw_address, s.aw_size);
        if ((s.w_last /= expected) or (iand(s.w_mask, (15 - mask)) /= 0)) then
          if (s.aw_error < RESP_SLVERR) then
            s.aw_error := RESP_SLVERR;
          end if;
        else
          if (s.aw_bad = 0) then
            access_ram(s, ram, s.aw_address, 1, s.w_value, s.w_mask, res);
            if (res.err > s.aw_error) then
              s.aw_error := res.err;
            end if;
          end if;
        end if;
        s.w_pending := 0;
        s.aw_left   := (s.aw_left - 1);
        if ((expected = 1) or (s.w_last = 1)) then
          s.b_pending := 1;
          s.b_ident   := s.aw_ident;
          s.b_error   := s.aw_error;
          s.aw_active := 0;
        else
          s.aw_address := burst_next(s.aw_address, s.aw_count, s.aw_size, s.aw_burst);
        end if;
      else
        -- Fill a free R response slot when the register port is available.
        if ((s.ar_active = 1) and (s.r_pending = 0)) then
          s.r_value := word(0);
          s.r_error := RESP_SLVERR;
          if (s.ar_bad = 0) then
            access_ram(s, ram, s.ar_address, 0, word(0), lanes(s.ar_address, s.ar_size), res);
            s.r_value := res.data;
            s.r_error := res.err;
          end if;
          s.r_ident   := s.ar_ident;
          s.r_pending := 1;
          s.r_last    := 0;
          s.ar_left   := (s.ar_left - 1);
          if (s.ar_left = 0) then
            s.r_last    := 1;
            s.ar_active := 0;
          else
            s.ar_address := burst_next(s.ar_address, s.ar_count, s.ar_size, s.ar_burst);
          end if;
        end if;
      end if;
    end if;

    -- Publish the updated state and interface outputs.
    next_state <= s;
    awready    <= bit_out(p_awready);
    wready     <= bit_out(p_wready);
    bid        <= std_logic_vector(to_unsigned(p_bid, ID_WIDTH));
    bresp      <= std_logic_vector(to_unsigned(p_bresp, 2));
    bvalid     <= bit_out(p_bvalid);
    arready    <= bit_out(p_arready);
    rid        <= std_logic_vector(to_unsigned(p_rid, ID_WIDTH));
    rdata      <= std_logic_vector(p_rdata);
    rresp      <= std_logic_vector(to_unsigned(p_rresp, 2));
    rlast      <= bit_out(p_rlast);
    rvalid     <= bit_out(p_rvalid);

  end process p_next_logic;

  -- Commit the next state on the clock edge and apply the interface reset.
  p_registers : process (aclk, aresetn)
  begin

    if aresetn = '0' then
      q <= reset_state;
    elsif rising_edge(aclk) then
      q <= next_state;
    end if;

  end process p_registers;

end architecture;
