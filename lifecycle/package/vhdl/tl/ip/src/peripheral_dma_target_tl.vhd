--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              MPSoC-RISCV CPU                                               --
--              Direct Access Memory Interface                                --
--              TileLink UL Bus Interface                                     --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2018-2019 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Stefan Wallentowitz <stefan@wallentowitz.de>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_tl_pkg.all;

-- Service incoming DMA requests using the local TileLink interface.

entity peripheral_dma_target_tl is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32;

    -- Data path widths and transfer configuration.
    FLIT_WIDTH         : integer                      := 34;
    STATE_WIDTH        : integer                      := 4;
    STATE_IDLE         : std_logic_vector(3 downto 0) := "0000";
    STATE_L2R_GETADDR  : std_logic_vector(3 downto 0) := "0001";
    STATE_L2R_A        : std_logic_vector(3 downto 0) := "0010";
    STATE_L2R_D        : std_logic_vector(3 downto 0) := "0011";
    STATE_L2R_SENDRESP : std_logic_vector(3 downto 0) := "0100";
    STATE_R2L_GETLADDR : std_logic_vector(3 downto 0) := "0101";
    STATE_R2L_GETRADDR : std_logic_vector(3 downto 0) := "0110";
    STATE_R2L_GENHDR   : std_logic_vector(3 downto 0) := "0111";
    STATE_R2L_GENADDR  : std_logic_vector(3 downto 0) := "1000";
    STATE_R2L_DATA     : std_logic_vector(3 downto 0) := "1001";

    -- Request table capacity and index sizing.
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
    TILEID                 : integer := 0;
    NOC_PACKET_SIZE        : integer := 16
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- NOC-Interface
    noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_out_valid : out   std_logic;
    noc_out_ready : in    std_logic;

    -- Incoming flits and flow control.
    noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_valid : in    std_logic;
    noc_in_ready : out   std_logic;

    -- TileLink UL Channel A (Master Request)
    tl_a_opcode  : out   std_logic_vector(2 downto 0);
    tl_a_param   : out   std_logic_vector(2 downto 0);
    tl_a_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    tl_a_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    tl_a_address : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    tl_a_mask    : out   std_logic_vector(TL_DBW - 1 downto 0);
    tl_a_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_a_corrupt : out   std_logic;
    tl_a_valid   : out   std_logic;
    tl_a_ready   : in    std_logic;

    -- TileLink UL Channel D (Master Response)
    tl_d_opcode  : in    std_logic_vector(2 downto 0);
    tl_d_param   : in    std_logic_vector(2 downto 0);
    tl_d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    tl_d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    tl_d_sink    : in    std_logic;
    tl_d_denied  : in    std_logic;
    tl_d_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_d_corrupt : in    std_logic;
    tl_d_valid   : in    std_logic;
    tl_d_ready   : out   std_logic
  );
end peripheral_dma_target_tl;

-- Buffer incoming packets and generate responses for local bus transactions.

architecture rtl of peripheral_dma_target_tl is

  component peripheral_dma_packet_buffer
    generic (
      -- Data path widths and transfer configuration.
      DATA_WIDTH : integer := 32;
      FIFO_DEPTH : integer := 16;
      SIZE_WIDTH : integer := integer(ceil(log2(real(FIFO_DEPTH + 1))));
      READY      : std_logic := '0';
      BUSY       : std_logic := '1'
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Input flit with ready and valid flow control.
      in_flit  : in    std_logic_vector(DATA_WIDTH + 1 downto 0);
      in_valid : in    std_logic;
      in_ready : out   std_logic;

      -- Buffered flit and output handshake.
      out_flit  : out   std_logic_vector(DATA_WIDTH + 1 downto 0);
      out_valid : out   std_logic;
      out_ready : in    std_logic;

      -- Buffered packet length.
      out_size : out   std_logic_vector(SIZE_WIDTH - 1 downto 0)
    );
  end component;

  -- Queue of three local data words.

  type data_fifo_t is array (0 to 2) of std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- Packet buffer output and backpressure handshake.
  signal buf_flit  : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal buf_valid : std_logic;
  signal buf_ready : std_logic;

  -- Current transaction state and associated control information.
  signal state     : std_logic_vector(STATE_WIDTH - 1 downto 0);
  signal nxt_state : std_logic_vector(STATE_WIDTH - 1 downto 0);

  -- Pending bus operation and completion tracking.
  signal tl_waiting     : std_logic;
  signal nxt_tl_waiting : std_logic;
  signal tl_d_phase     : std_logic;
  signal nxt_tl_d_phase : std_logic;

  -- Source address and tile for the return packet.
  signal src_address        : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal nxt_src_address    : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal address            : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal nxt_address        : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal end_of_request     : std_logic;
  signal nxt_end_of_request : std_logic;
  signal src_tile           : std_logic_vector(SOURCE_WIDTH - 1 downto 0);
  signal nxt_src_tile       : std_logic_vector(SOURCE_WIDTH - 1 downto 0);
  signal packet_id          : std_logic_vector(PACKET_ID_WIDTH - 1 downto 0);
  signal nxt_packet_id      : std_logic_vector(PACKET_ID_WIDTH - 1 downto 0);

  -- Response word count and packet sizing.
  signal noc_resp_wcounter     : std_logic_vector(SIZE_WIDTH - 1 downto 0);
  signal nxt_noc_resp_wcounter : std_logic_vector(SIZE_WIDTH - 1 downto 0);

  -- Current word count within the response packet.
  signal noc_resp_packet_wcount     : std_logic_vector(4 downto 0);
  signal nxt_noc_resp_packet_wcount : std_logic_vector(4 downto 0);

  -- Response word count and packet sizing.
  signal noc_resp_packet_wsize     : std_logic_vector(4 downto 0);
  signal nxt_noc_resp_packet_wsize : std_logic_vector(4 downto 0);

  -- Response payload length in words.
  signal resp_wsize        : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal nxt_resp_wsize    : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal tl_resp_count     : std_logic_vector(DMA_RESPFIELD_SIZE_WIDTH - 3 downto 0);
  signal nxt_tl_resp_count : std_logic_vector(DMA_RESPFIELD_SIZE_WIDTH - 3 downto 0);

  -- Validity of the queued data word.
  signal data_fifo_valid : std_logic;
  signal data_fifo       : data_fifo_t;
  signal data_fifo_pop   : std_logic;
  signal data_fifo_push  : std_logic;

  -- Words presented at the queue output and input.
  signal data_fifo_out : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal data_fifo_in  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal data_fifo_pos : std_logic_vector(3 downto 0);

  -- Occupancy flags controlling local bus and packet flow.
  signal data_fifo_empty : std_logic;
  signal data_fifo_ready : std_logic;

  -- Marks the final flit of the buffered packet.
  signal buf_last_flit : std_logic;

  -- Validity of the outgoing network flit.
  signal noc_out_valid_sgn : std_logic;

begin

  -- Input buffer that stores flits until we have one complete packet
  u_dma_packet_buffer : peripheral_dma_packet_buffer
    generic map (
      FIFO_DEPTH => NOC_PACKET_SIZE
    )
    port map (
      clk => clk,
      rst => rst,

      -- Out
      out_flit  => buf_flit(FLIT_WIDTH - 1 downto 0),
      out_valid => buf_valid,
      out_ready => buf_ready,

      -- In
      in_flit  => noc_in_flit(FLIT_WIDTH - 1 downto 0),
      in_valid => noc_in_valid,
      in_ready => noc_in_ready,

      out_size => open
    );

  -- Is this the last flit of a packet?
  buf_last_flit <= to_stdlogic(buf_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) = FLIT_TYPE_LAST) or
                   to_stdlogic(buf_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) = FLIT_TYPE_SINGLE);

  -- Connect the fifo signals
  data_fifo_valid <= not data_fifo_empty;
  data_fifo_empty <= data_fifo_pos(0);
  data_fifo_ready <= reduce_nor(data_fifo_pos(3 downto 2));
  data_fifo_in    <= tl_d_data;
  data_fifo_out   <= data_fifo(0);

  -- FIFO position pointer logic
  p_fifo_position : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        data_fifo_pos <= "0001";
      elsif (data_fifo_push = '1' and data_fifo_pop = '0') then
        data_fifo_pos <= data_fifo_pos(2 downto 0) & '0';
      elsif (data_fifo_push = '0' and data_fifo_pop = '1') then
        data_fifo_pos <= '0' & data_fifo_pos(3 downto 1);
      else
        data_fifo_pos <= data_fifo_pos;
      end if;
    end if;

  end process p_fifo_position;

  -- FIFO data shifting logic
  p_fifo_data : process (clk)
  begin

    if (rising_edge(clk)) then

      for i in 0 to 2 loop

        if (data_fifo_pop = '1') then
          if (data_fifo_push = '1' and data_fifo_pos(i + 1) = '1') then
            data_fifo(i) <= data_fifo_in;
          elsif (i < 2) then
            data_fifo(i) <= data_fifo(i + 1);
          else
            data_fifo(i) <= data_fifo(i);
          end if;
        elsif (data_fifo_push = '1' and data_fifo_pos(i) = '1') then
          data_fifo(i) <= data_fifo_in;
        else
          data_fifo(i) <= data_fifo(i);
        end if;

      end loop;

    end if;

  end process p_fifo_data;

  -- TileLink UL Channel A static fields
  tl_a_param   <= "000";
  tl_a_size    <= TL_SIZE_WORD;
  tl_a_source  <= X"02";
  tl_a_address <= address;
  tl_a_mask    <= "1111";
  tl_a_data    <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);
  tl_a_corrupt <= '0';

  noc_out_valid <= noc_out_valid_sgn;

  -- Next state, counting, control signals
  p_target_control : process (state, address, resp_wsize, end_of_request, src_address, src_tile, packet_id,
                          tl_resp_count, noc_resp_packet_wcount, noc_resp_packet_wsize, tl_waiting,
                          tl_d_phase, noc_resp_wcounter, buf_flit, buf_valid, buf_last_flit,
                          tl_a_ready, tl_d_valid, noc_out_ready, data_fifo_valid, data_fifo_out, data_fifo_ready)

    -- Local flit validity while composing the outgoing packet.
    variable noc_out_valid_v : std_logic;

  begin

    -- Default values are old values
    nxt_address                <= address;
    nxt_resp_wsize             <= resp_wsize;
    nxt_end_of_request         <= end_of_request;
    nxt_src_address            <= src_address;
    nxt_src_tile               <= src_tile;
    nxt_packet_id              <= packet_id;
    nxt_tl_resp_count          <= tl_resp_count;
    nxt_noc_resp_packet_wcount <= noc_resp_packet_wcount;
    nxt_noc_resp_packet_wsize  <= noc_resp_packet_wsize;
    nxt_tl_waiting             <= tl_waiting;
    nxt_tl_d_phase             <= tl_d_phase;
    nxt_noc_resp_wcounter      <= noc_resp_wcounter;
    -- Default control signals
    tl_a_opcode       <= TL_A_GET;
    tl_a_valid        <= '0';
    tl_d_ready        <= '0';
    noc_out_valid_v   := '0';
    noc_out_valid_sgn <= '0';
    noc_out_flit      <= (others => '0');
    data_fifo_push    <= '0';
    data_fifo_pop     <= '0';
    buf_ready         <= '0';

    case (state) is

      when "0000" =>

        buf_ready             <= '1';
        nxt_end_of_request    <= buf_flit(PACKET_REQ_LAST);
        nxt_src_tile          <= buf_flit(SOURCE_MSB downto SOURCE_LSB);
        nxt_resp_wsize        <= std_logic_vector(resize(unsigned(buf_flit(SIZE_MSB - 2 downto SIZE_LSB)), DMA_REQFIELD_SIZE_WIDTH - 2));
        nxt_packet_id         <= buf_flit(PACKET_ID_MSB downto PACKET_ID_LSB);
        nxt_noc_resp_wcounter <= (others => '0');
        nxt_tl_resp_count     <= std_logic_vector(to_unsigned(1, DMA_RESPFIELD_SIZE_WIDTH - 2));
        nxt_tl_waiting        <= '0';
        nxt_tl_d_phase        <= '0';

        if (buf_valid = '1') then
          if (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_L2R_REQ) then
            nxt_state <= STATE_L2R_GETADDR;
          elsif (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_R2L_REQ) then
            nxt_state <= STATE_R2L_GETLADDR;
          else
            nxt_state <= STATE_IDLE;
          end if;
        else
          nxt_state <= STATE_IDLE;
        end if;

      -- L2R-handling
      when "0001" =>

        buf_ready   <= '1';
        nxt_address <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);

        if (buf_valid = '1') then
          nxt_state <= STATE_L2R_A;
        else
          nxt_state <= STATE_L2R_GETADDR;
        end if;

      when "0010" =>

        -- TileLink Channel A PutFullData request
        tl_a_opcode <= TL_A_PUT_FULL_DATA;
        tl_a_valid  <= '1';

        if (tl_a_ready = '1') then
          nxt_state <= STATE_L2R_D;
        else
          nxt_state <= STATE_L2R_A;
        end if;

      when "0011" =>

        -- TileLink Channel D AccessAck response
        tl_d_ready <= '1';

        if (tl_d_valid = '1') then
          nxt_address <= std_logic_vector(unsigned(address) + to_unsigned(4, ADDR_WIDTH));
          buf_ready   <= '1';
          if (buf_last_flit = '1') then
            if (end_of_request = '1') then
              nxt_state <= STATE_L2R_SENDRESP;
            else
              nxt_state <= STATE_IDLE;
            end if;
          else
            nxt_state <= STATE_L2R_A;
          end if;
        else
          buf_ready <= '0';
          nxt_state <= STATE_L2R_D;
        end if;

      when "0100" =>

        noc_out_valid_sgn                                      <= '1';
        noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB)       <= FLIT_TYPE_SINGLE;
        noc_out_flit(FLIT_DEST_MSB downto FLIT_DEST_LSB)       <= src_tile;
        noc_out_flit(PACKET_CLASS_MSB downto PACKET_CLASS_LSB) <= PACKET_CLASS_DMA;
        noc_out_flit(PACKET_ID_MSB downto PACKET_ID_LSB)       <= packet_id;
        noc_out_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB)   <= PACKET_TYPE_L2R_RESP;

        if (noc_out_ready = '1') then
          nxt_state <= STATE_IDLE;
        else
          nxt_state <= STATE_L2R_SENDRESP;
        end if;

      -- R2L handling
      when "0101" =>

        buf_ready   <= '1';
        nxt_address <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);

        if (buf_valid = '1') then
          nxt_state <= STATE_R2L_GETRADDR;
        else
          nxt_state <= STATE_R2L_GETLADDR;
        end if;

      when "0110" =>

        buf_ready       <= '1';
        nxt_src_address <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);

        if (buf_valid = '1') then
          nxt_state <= STATE_R2L_GENHDR;
        else
          nxt_state <= STATE_R2L_GETRADDR;
        end if;

      when "0111" =>

        noc_out_valid_sgn                                      <= '1';
        noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB)       <= FLIT_TYPE_HEADER;
        noc_out_flit(FLIT_DEST_MSB downto FLIT_DEST_LSB)       <= src_tile;
        noc_out_flit(PACKET_CLASS_MSB downto PACKET_CLASS_LSB) <= PACKET_CLASS_DMA;
        noc_out_flit(PACKET_ID_MSB downto PACKET_ID_LSB)       <= packet_id;
        noc_out_flit(SOURCE_MSB downto SOURCE_LSB)             <= std_logic_vector(to_unsigned(TILEID, SOURCE_WIDTH));
        noc_out_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB)   <= PACKET_TYPE_R2L_RESP;

        if (resize(unsigned(noc_resp_wcounter), DMA_REQFIELD_SIZE_WIDTH - 2) + to_unsigned(NOC_PACKET_SIZE - 2, DMA_REQFIELD_SIZE_WIDTH - 2) < unsigned(resp_wsize)) then
          noc_out_flit(SIZE_MSB downto SIZE_LSB) <= std_logic_vector(to_unsigned(120, SIZE_WIDTH));
          noc_out_flit(PACKET_RESP_LAST)         <= '0';
          nxt_noc_resp_packet_wsize              <= std_logic_vector(to_unsigned(NOC_PACKET_SIZE - 2, 5));
          nxt_noc_resp_packet_wcount             <= "00001";
        else
          noc_out_flit(SIZE_MSB downto SIZE_LSB) <= std_logic_vector(resize(unsigned(resp_wsize) - resize(unsigned(noc_resp_wcounter), DMA_REQFIELD_SIZE_WIDTH - 2), SIZE_WIDTH));
          noc_out_flit(PACKET_RESP_LAST)         <= '1';
          nxt_noc_resp_packet_wsize              <= std_logic_vector(resize(unsigned(resp_wsize) - resize(unsigned(noc_resp_wcounter), DMA_REQFIELD_SIZE_WIDTH - 2), 5));
          nxt_noc_resp_packet_wcount             <= "00001";
        end if;

        if (noc_out_ready = '1') then
          nxt_state <= STATE_R2L_GENADDR;
        else
          nxt_state <= STATE_R2L_GENHDR;
        end if;

      when "1000" =>

        noc_out_valid_sgn                                      <= '1';
        noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB)       <= FLIT_TYPE_PAYLOAD;
        noc_out_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB) <= std_logic_vector(unsigned(src_address) + resize(unsigned(noc_resp_wcounter) & "00", ADDR_WIDTH));

        if (noc_out_ready = '1') then
          nxt_state <= STATE_R2L_DATA;
        else
          nxt_state <= STATE_R2L_GENADDR;
        end if;

      when "1001" =>

        -- NOC-handling: hold last flit until any in-flight TileLink response completes
        if (noc_resp_packet_wcount = noc_resp_packet_wsize and tl_d_phase = '1') then
          noc_out_valid_v := '0';
        else
          noc_out_valid_v := data_fifo_valid;
        end if;

        noc_out_valid_sgn                                      <= noc_out_valid_v;
        noc_out_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB) <= data_fifo_out;

        if (noc_resp_packet_wcount = noc_resp_packet_wsize) then
          noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) <= FLIT_TYPE_LAST;
          if (noc_out_valid_v = '1' and noc_out_ready = '1') then
            data_fifo_pop <= '1';
            if (resize(unsigned(noc_resp_wcounter), DMA_REQFIELD_SIZE_WIDTH - 2) + to_unsigned(NOC_PACKET_SIZE - 2, DMA_REQFIELD_SIZE_WIDTH - 2) < unsigned(resp_wsize)) then
              nxt_state             <= STATE_R2L_GENHDR;
              nxt_noc_resp_wcounter <= std_logic_vector(unsigned(noc_resp_wcounter) + resize(unsigned(noc_resp_packet_wcount), SIZE_WIDTH));
            else
              nxt_state <= STATE_IDLE;
            end if;
          else
            nxt_state <= STATE_R2L_DATA;
          end if;
        else
          noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) <= FLIT_TYPE_PAYLOAD;
          if (noc_out_valid_v = '1' and noc_out_ready = '1') then
            data_fifo_pop              <= '1';
            nxt_noc_resp_packet_wcount <= std_logic_vector(unsigned(noc_resp_packet_wcount) + to_unsigned(1, 5));
          end if;
          nxt_state <= STATE_R2L_DATA;
        end if;

        -- TileLink UL R2L read FIFO-handling (Channel A Get -> Channel D AccessAckData)
        if (tl_waiting = '1') then
          tl_a_valid     <= '0';
          tl_d_ready     <= '0';
          data_fifo_push <= '0';
          if (data_fifo_ready = '1' and unsigned(tl_resp_count) <= unsigned(resp_wsize)) then
            nxt_tl_waiting <= '0';
          else
            nxt_tl_waiting <= '1';
          end if;
        elsif (tl_d_phase = '1') then
          -- Channel D response phase
          tl_d_ready <= '1';
          if (tl_d_valid = '1') then
            nxt_tl_d_phase <= '0';
            if (data_fifo_ready = '0' or unsigned(tl_resp_count) = unsigned(resp_wsize)) then
              nxt_tl_waiting <= '1';
            else
              nxt_tl_waiting <= '0';
            end if;
            nxt_tl_resp_count <= std_logic_vector(unsigned(tl_resp_count) + to_unsigned(1, DMA_RESPFIELD_SIZE_WIDTH - 2));
            nxt_address       <= std_logic_vector(unsigned(address) + to_unsigned(4, ADDR_WIDTH));
            data_fifo_push    <= '1';
          end if;
        else
          -- Channel A request phase
          if ((noc_resp_packet_wcount = noc_resp_packet_wsize and noc_out_valid_v = '1' and noc_out_ready = '1') or (unsigned(tl_resp_count) > unsigned(resp_wsize))) then
            tl_a_valid <= '0';
          else
            tl_a_opcode <= TL_A_GET;
            tl_a_valid  <= '1';
            if (tl_a_ready = '1') then
              nxt_tl_d_phase <= '1';
            end if;
          end if;
        end if;

      when others =>

        nxt_state <= STATE_IDLE;

    end case;

  end process p_target_control;

  -- Capture the next target state and transfer counters on the rising edge.
  p_target_registers : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        state                  <= STATE_IDLE;
        address                <= (others => '0');
        end_of_request         <= '0';
        src_tile               <= (others => '0');
        resp_wsize             <= (others => '0');
        packet_id              <= (others => '0');
        src_address            <= (others => '0');
        noc_resp_wcounter      <= (others => '0');
        noc_resp_packet_wsize  <= (others => '0');
        noc_resp_packet_wcount <= (others => '0');
        tl_resp_count          <= (others => '0');
        tl_waiting             <= '0';
        tl_d_phase             <= '0';
      else
        state                  <= nxt_state;
        address                <= nxt_address;
        end_of_request         <= nxt_end_of_request;
        src_tile               <= nxt_src_tile;
        resp_wsize             <= nxt_resp_wsize;
        packet_id              <= nxt_packet_id;
        src_address            <= nxt_src_address;
        noc_resp_wcounter      <= nxt_noc_resp_wcounter;
        noc_resp_packet_wsize  <= nxt_noc_resp_packet_wsize;
        noc_resp_packet_wcount <= nxt_noc_resp_packet_wcount;
        tl_resp_count          <= nxt_tl_resp_count;
        tl_waiting             <= nxt_tl_waiting;
        tl_d_phase             <= nxt_tl_d_phase;
      end if;
    end if;

  end process p_target_registers;

end rtl;
