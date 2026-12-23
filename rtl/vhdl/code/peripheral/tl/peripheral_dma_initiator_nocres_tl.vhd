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
--   Michael Tempelmeier <michael.tempelmeier@tum.de>
--   Stefan Wallentowitz <stefan@wallentowitz.de>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_tl_pkg.all;

-- Accept NoC responses and coordinate completion through the TileLink path.

entity peripheral_dma_initiator_nocres_tl is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32;

    -- Data path widths and transfer configuration.
    FLIT_WIDTH : integer := 34;

    -- Request table capacity and index sizing.
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));

    -- Maximum packet size in flits.
    NOC_PACKET_SIZE : integer := 16;

    -- Width and encodings of the transaction state.
    STATE_WIDTH    : integer                      := 3;
    STATE_IDLE     : std_logic_vector(2 downto 0) := "000";
    STATE_GET_ADDR : std_logic_vector(2 downto 0) := "001";
    STATE_DATA_A   : std_logic_vector(2 downto 0) := "010";
    STATE_GET_SIZE : std_logic_vector(2 downto 0) := "011";
    STATE_DATA_D   : std_logic_vector(2 downto 0) := "100"
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- Incoming flits and flow control.
    noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_valid : in    std_logic;
    noc_in_ready : out   std_logic;

    -- TileLink UL Channel A (Write Master Request)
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

    -- TileLink UL Channel D (Write Master Response)
    tl_d_opcode  : in    std_logic_vector(2 downto 0);
    tl_d_param   : in    std_logic_vector(2 downto 0);
    tl_d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    tl_d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    tl_d_sink    : in    std_logic;
    tl_d_denied  : in    std_logic;
    tl_d_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_d_corrupt : in    std_logic;
    tl_d_valid   : in    std_logic;
    tl_d_ready   : out   std_logic;

    -- Completion index and write enable for the request table.
    ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_done_en  : out   std_logic
  );
end peripheral_dma_initiator_nocres_tl;

-- Drain buffered responses and return completion updates to the request table.

architecture rtl of peripheral_dma_initiator_nocres_tl is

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

  -- Current transaction state and associated control information.
  signal state                       : std_logic_vector(STATE_WIDTH - 1 downto 0);
  signal nxt_state                   : std_logic_vector(STATE_WIDTH - 1 downto 0);
  signal resp_address                : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal nxt_resp_address            : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal last_packet_of_response     : std_logic;
  signal nxt_last_packet_of_response : std_logic;
  signal resp_id                     : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal nxt_resp_id                 : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);

  -- Packet buffer output and backpressure handshake.
  signal buf_flit  : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal buf_valid : std_logic;
  signal buf_ready : std_logic;

  -- Marks the final flit of the buffered packet.
  signal buf_last_flit : std_logic;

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

  -- TileLink UL Channel A static fields (PutFullData request)
  tl_a_opcode  <= TL_A_PUT_FULL_DATA;
  tl_a_param   <= "000";
  tl_a_size    <= TL_SIZE_WORD;
  tl_a_source  <= X"01";
  tl_a_address <= resp_address;
  tl_a_mask    <= "1111";
  tl_a_data    <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);
  tl_a_corrupt <= '0';

  -- Next state, counting, control signals
  p_response_control : process (state, resp_id, resp_address, last_packet_of_response, buf_flit, buf_valid, buf_last_flit, tl_a_ready, tl_d_valid)
  begin

    nxt_resp_id                 <= resp_id;
    nxt_resp_address            <= resp_address;
    nxt_last_packet_of_response <= last_packet_of_response;
    tl_a_valid                  <= '0';
    tl_d_ready                  <= '0';
    ctrl_done_en                <= '0';
    ctrl_done_pos               <= (others => '0');
    buf_ready                   <= '0';

    case (state) is

      when "000" =>

        buf_ready                   <= '1';
        nxt_resp_id                 <= buf_flit(PACKET_ID_LSB + TABLE_ENTRIES_PTRWIDTH - 1 downto PACKET_ID_LSB);
        nxt_last_packet_of_response <= buf_flit(PACKET_RESP_LAST);

        if (buf_valid = '1') then
          if (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_L2R_RESP) then
            ctrl_done_en  <= '1';
            ctrl_done_pos <= buf_flit(PACKET_ID_LSB + TABLE_ENTRIES_PTRWIDTH - 1 downto PACKET_ID_LSB);
            nxt_state     <= STATE_IDLE;
          elsif (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_R2L_RESP) then
            nxt_state <= STATE_GET_SIZE;
          else
            nxt_state <= STATE_IDLE;
          end if;
        else
          nxt_state <= STATE_IDLE;
        end if;

      when "011" =>

        buf_ready <= '1';
        nxt_state <= STATE_GET_ADDR;

      when "001" =>

        buf_ready        <= '1';
        nxt_resp_address <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);

        if (buf_valid = '1') then
          nxt_state <= STATE_DATA_A;
        else
          nxt_state <= STATE_GET_ADDR;
        end if;

      when "010" =>

        -- TileLink Channel A PutFullData request
        tl_a_valid <= '1';

        if (tl_a_ready = '1') then
          nxt_state <= STATE_DATA_D;
        else
          nxt_state <= STATE_DATA_A;
        end if;

      when "100" =>

        -- TileLink Channel D AccessAck response
        tl_d_ready <= '1';

        if (tl_d_valid = '1') then
          nxt_resp_address <= std_logic_vector(unsigned(resp_address) + to_unsigned(4, ADDR_WIDTH));
          buf_ready        <= '1';
          if (buf_last_flit = '1') then
            nxt_state <= STATE_IDLE;
            if (last_packet_of_response = '1') then
              ctrl_done_en  <= '1';
              ctrl_done_pos <= resp_id;
            end if;
          else
            nxt_state <= STATE_DATA_A;
          end if;
        else
          buf_ready <= '0';
          nxt_state <= STATE_DATA_D;
        end if;

      when others =>

        nxt_state <= STATE_IDLE;

    end case;

  end process p_response_control;

  -- Register the response state and packet metadata on each rising edge.
  p_response_registers : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        state                   <= STATE_IDLE;
        resp_address            <= (others => '0');
        last_packet_of_response <= '0';
        resp_id                 <= (others => '0');
      else
        state                   <= nxt_state;
        resp_address            <= nxt_resp_address;
        last_packet_of_response <= nxt_last_packet_of_response;
        resp_id                 <= nxt_resp_id;
      end if;
    end if;

  end process p_response_registers;

end rtl;
