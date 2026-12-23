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
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_tl_pkg.all;

-- Fetch local payload words over TileLink for an outgoing request.

entity peripheral_dma_initiator_req_tl is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- TileLink UL Channel A (Read Master Request)
    tl_req_a_opcode  : out   std_logic_vector(2 downto 0);
    tl_req_a_param   : out   std_logic_vector(2 downto 0);
    tl_req_a_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    tl_req_a_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    tl_req_a_address : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    tl_req_a_mask    : out   std_logic_vector(TL_DBW - 1 downto 0);
    tl_req_a_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_req_a_corrupt : out   std_logic;
    tl_req_a_valid   : out   std_logic;
    tl_req_a_ready   : in    std_logic;

    -- TileLink UL Channel D (Read Master Response)
    tl_req_d_opcode  : in    std_logic_vector(2 downto 0);
    tl_req_d_param   : in    std_logic_vector(2 downto 0);
    tl_req_d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    tl_req_d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    tl_req_d_sink    : in    std_logic;
    tl_req_d_denied  : in    std_logic;
    tl_req_d_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_req_d_corrupt : in    std_logic;
    tl_req_d_valid   : in    std_logic;
    tl_req_d_ready   : out   std_logic;

    -- Local transfer command and payload flow control.
    req_start      : in    std_logic;
    req_is_l2r     : in    std_logic;
    req_size       : in    std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
    req_laddr      : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    req_data_valid : out   std_logic;
    req_data       : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    req_data_ready : in    std_logic
  );
end peripheral_dma_initiator_req_tl;

-- Decouple local read completion from packet transmission with a data FIFO.

architecture rtl of peripheral_dma_initiator_req_tl is

  -- Local bus request state encodings.
  constant STATE_TL_REQ_IDLE : std_logic_vector(1 downto 0) := "00";
  constant STATE_TL_REQ_A    : std_logic_vector(1 downto 0) := "01";
  constant STATE_TL_REQ_D    : std_logic_vector(1 downto 0) := "10";
  constant STATE_TL_REQ_WAIT : std_logic_vector(1 downto 0) := "11";

  -- Queue of three local data words.

  type data_fifo_t is array (0 to 2) of std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- Current and next request state.
  signal tl_req_state     : std_logic_vector(1 downto 0);
  signal nxt_tl_req_state : std_logic_vector(1 downto 0);

  -- Number of words tracked by the local request path.
  signal tl_req_count     : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal nxt_tl_req_count : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);

  -- Local data queue with push and pop controls.
  signal data_fifo      : data_fifo_t;
  signal data_fifo_pop  : std_logic;
  signal data_fifo_push : std_logic;

  -- Words presented at the queue output and input.
  signal data_fifo_out : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal data_fifo_in  : std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- One-hot queue occupancy.
  signal data_fifo_pos : std_logic_vector(3 downto 0);

  -- Occupancy flags controlling local bus and packet flow.
  signal data_fifo_empty : std_logic;
  signal data_fifo_ready : std_logic;

begin

  -- Connect the fifo signals to the ports
  data_fifo_pop  <= req_data_ready;
  req_data_valid <= not data_fifo_empty;
  req_data       <= data_fifo_out;

  data_fifo_empty <= data_fifo_pos(0);
  data_fifo_out   <= data_fifo(0);
  data_fifo_in    <= tl_req_d_data;
  data_fifo_ready <= reduce_nor(data_fifo_pos(3 downto 2));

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

  -- TileLink UL Channel A static fields (Get request)
  tl_req_a_opcode  <= TL_A_GET;
  tl_req_a_param   <= "000";
  tl_req_a_size    <= TL_SIZE_WORD;
  tl_req_a_source  <= X"00";
  tl_req_a_address <= std_logic_vector(unsigned(req_laddr) + (resize(unsigned(tl_req_count), ADDR_WIDTH) sll 2));
  tl_req_a_mask    <= "1111";
  tl_req_a_data    <= (others => '0');
  tl_req_a_corrupt <= '0';

  -- Next state, combinatorial signals and counting
  p_request_control : process (tl_req_state, tl_req_count, req_start, req_is_l2r, req_size, tl_req_a_ready, tl_req_d_valid, data_fifo_ready)
  begin

    tl_req_a_valid   <= '0';
    tl_req_d_ready   <= '0';
    nxt_tl_req_count <= tl_req_count;
    data_fifo_push   <= '0';

    case (tl_req_state) is

      when STATE_TL_REQ_IDLE =>

        if (req_start = '1' and req_is_l2r = '1') then
          nxt_tl_req_state <= STATE_TL_REQ_A;
        else
          nxt_tl_req_state <= STATE_TL_REQ_IDLE;
        end if;

        nxt_tl_req_count <= (others => '0');

      when STATE_TL_REQ_A =>

        -- TileLink Channel A Get request
        tl_req_a_valid <= '1';

        if (tl_req_a_ready = '1') then
          nxt_tl_req_state <= STATE_TL_REQ_D;
        else
          nxt_tl_req_state <= STATE_TL_REQ_A;
        end if;

      when STATE_TL_REQ_D =>

        -- TileLink Channel D AccessAckData response
        tl_req_d_ready <= '1';

        if (tl_req_d_valid = '1') then
          data_fifo_push   <= '1';
          nxt_tl_req_count <= std_logic_vector(unsigned(tl_req_count) + to_unsigned(1, DMA_REQFIELD_SIZE_WIDTH - 2));
          if (unsigned(tl_req_count) = unsigned(req_size) - to_unsigned(1, DMA_REQFIELD_SIZE_WIDTH - 2)) then
            nxt_tl_req_state <= STATE_TL_REQ_IDLE;
          elsif (data_fifo_ready = '1') then
            nxt_tl_req_state <= STATE_TL_REQ_A;
          else
            nxt_tl_req_state <= STATE_TL_REQ_WAIT;
          end if;
        else
          nxt_tl_req_state <= STATE_TL_REQ_D;
        end if;

      when STATE_TL_REQ_WAIT =>

        if (data_fifo_ready = '1') then
          nxt_tl_req_state <= STATE_TL_REQ_A;
        else
          nxt_tl_req_state <= STATE_TL_REQ_WAIT;
        end if;

      when others =>

        nxt_tl_req_state <= STATE_TL_REQ_IDLE;

    end case;

  end process p_request_control;

  -- Sequential part of the state machine
  p_request_registers : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        tl_req_state <= STATE_TL_REQ_IDLE;
        tl_req_count <= (others => '0');
      else
        tl_req_state <= nxt_tl_req_state;
        tl_req_count <= nxt_tl_req_count;
      end if;
    end if;

  end process p_request_registers;

end rtl;
