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
--              AMBA4 AHB-Lite Bus Interface                                  --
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
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_ahb4_pkg.all;

-- Fetch local payload words over AHB4 for an outgoing request.

entity peripheral_dma_initiator_req_ahb4 is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- AHB4 request signals for the initiator read path.
    ahb4_req_hsel      : out   std_logic;
    ahb4_req_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    ahb4_req_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_req_hwrite    : out   std_logic;
    ahb4_req_hsize     : out   std_logic_vector(2 downto 0);
    ahb4_req_hburst    : out   std_logic_vector(2 downto 0);
    ahb4_req_hprot     : out   std_logic_vector(3 downto 0);
    ahb4_req_htrans    : out   std_logic_vector(1 downto 0);
    ahb4_req_hmastlock : out   std_logic;

    -- AHB4 read data signals for the initiator read path.
    ahb4_req_hrdata : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_req_hready : in    std_logic;
    ahb4_req_hresp  : in    std_logic;

    -- Local transfer command and payload flow control.
    req_start      : in    std_logic;
    req_is_l2r     : in    std_logic;
    req_size       : in    std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
    req_laddr      : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    req_data_valid : out   std_logic;
    req_data       : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    req_data_ready : in    std_logic
  );
end peripheral_dma_initiator_req_ahb4;

-- Decouple local read completion from packet transmission with a data FIFO.

architecture rtl of peripheral_dma_initiator_req_ahb4 is

  -- Local bus request state encodings.
  constant AHB_REQ_WIDTH      : integer                      := 2;
  constant STATE_AHB_REQ_IDLE : std_logic_vector(1 downto 0) := "00";
  constant STATE_AHB_REQ_ADDR : std_logic_vector(1 downto 0) := "01";
  constant STATE_AHB_REQ_DATA : std_logic_vector(1 downto 0) := "10";
  constant STATE_AHB_REQ_WAIT : std_logic_vector(1 downto 0) := "11";

  -- Queue of three local data words.

  type data_fifo_t is array (2 downto 0) of std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- Current and next request state.
  signal ahb4_req_state     : std_logic_vector(AHB_REQ_WIDTH - 1 downto 0);
  signal nxt_ahb4_req_state : std_logic_vector(AHB_REQ_WIDTH - 1 downto 0);

  -- Number of words tracked by the local request path.
  signal ahb4_req_count     : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal nxt_ahb4_req_count : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);

  -- Local data queue with push and pop controls.
  signal data_fifo      : data_fifo_t;
  signal data_fifo_pop  : std_logic;
  signal data_fifo_push : std_logic;

  -- Words presented at the queue output and input.
  signal data_fifo_out : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal data_fifo_in  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal data_fifo_pos : std_logic_vector(3 downto 0);

  -- Occupancy flags controlling local bus and packet flow.
  signal data_fifo_empty : std_logic;
  signal data_fifo_ready : std_logic;

begin

  data_fifo_pop  <= req_data_ready;
  req_data_valid <= not data_fifo_empty;
  req_data       <= data_fifo_out;

  data_fifo_empty <= data_fifo_pos(0);
  data_fifo_out   <= data_fifo(0);
  data_fifo_ready <= reduce_nor(data_fifo_pos(3 downto 2));

  -- FIFO position pointer logic
  p_fifo_position : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        data_fifo_pos <= "0001";
      elsif (data_fifo_push = '1' and data_fifo_pop = '0') then
        data_fifo_pos <= std_logic_vector(unsigned(data_fifo_pos) sll 1);
      elsif (data_fifo_push = '0' and data_fifo_pop = '1') then
        data_fifo_pos <= std_logic_vector(unsigned(data_fifo_pos) srl 1);
      else
        data_fifo_pos <= data_fifo_pos;
      end if;
    end if;

  end process p_fifo_position;

  -- FIFO data shifting logic
  p_fifo_data : process (clk)
  begin

    if (rising_edge(clk)) then

      for i in 0 to 3 - 1 loop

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

  -- AHB-Lite static read control signals
  ahb4_req_hwdata    <= (others => '0');
  ahb4_req_hwrite    <= '0';
  ahb4_req_hsize     <= HSIZE_WORD;
  ahb4_req_hburst    <= HBURST_SINGLE;
  ahb4_req_hprot     <= HPROT_DATA or HPROT_PRIVILEGED;
  ahb4_req_hmastlock <= '0';

  data_fifo_in <= ahb4_req_hrdata;

  -- Next state, AHB-Lite combinatorial signals and counting
  p_request_control : process (ahb4_req_state, ahb4_req_count, req_start, req_is_l2r, req_laddr, req_size, data_fifo_ready, ahb4_req_hready)
  begin

    nxt_ahb4_req_count <= ahb4_req_count;
    ahb4_req_hsel      <= '0';
    ahb4_req_htrans    <= HTRANS_IDLE;
    ahb4_req_haddr     <= (others => '0');
    data_fifo_push     <= '0';

    case (ahb4_req_state) is

      when STATE_AHB_REQ_IDLE =>

        nxt_ahb4_req_count <= (others => '0');

        if (req_start = '1' and req_is_l2r = '1') then
          nxt_ahb4_req_state <= STATE_AHB_REQ_ADDR;
        else
          nxt_ahb4_req_state <= STATE_AHB_REQ_IDLE;
        end if;

      when STATE_AHB_REQ_ADDR =>

        -- AHB-Lite Address Phase
        ahb4_req_hsel   <= '1';
        ahb4_req_htrans <= HTRANS_NONSEQ;
        ahb4_req_haddr  <= std_logic_vector(unsigned(req_laddr) + (resize(unsigned(ahb4_req_count), ADDR_WIDTH) sll 2));

        if (ahb4_req_hready = '1') then
          nxt_ahb4_req_state <= STATE_AHB_REQ_DATA;
        else
          nxt_ahb4_req_state <= STATE_AHB_REQ_ADDR;
        end if;

      when STATE_AHB_REQ_DATA =>

        -- AHB-Lite Data Phase
        ahb4_req_hsel   <= '1';
        ahb4_req_htrans <= HTRANS_IDLE;
        ahb4_req_haddr  <= std_logic_vector(unsigned(req_laddr) + (resize(unsigned(ahb4_req_count), ADDR_WIDTH) sll 2));

        if (ahb4_req_hready = '1') then
          nxt_ahb4_req_count <= std_logic_vector(unsigned(ahb4_req_count) + to_unsigned(1, DMA_REQFIELD_SIZE_WIDTH - 2));
          data_fifo_push     <= '1';
          if (unsigned(ahb4_req_count) = unsigned(req_size) - to_unsigned(1, DMA_REQFIELD_SIZE_WIDTH - 2)) then
            nxt_ahb4_req_state <= STATE_AHB_REQ_IDLE;
          elsif (data_fifo_ready = '1') then
            nxt_ahb4_req_state <= STATE_AHB_REQ_ADDR;
          else
            nxt_ahb4_req_state <= STATE_AHB_REQ_WAIT;
          end if;
        else
          nxt_ahb4_req_state <= STATE_AHB_REQ_DATA;
        end if;

      when STATE_AHB_REQ_WAIT =>

        if (data_fifo_ready = '1') then
          nxt_ahb4_req_state <= STATE_AHB_REQ_ADDR;
        else
          nxt_ahb4_req_state <= STATE_AHB_REQ_WAIT;
        end if;

      when others =>

        nxt_ahb4_req_state <= STATE_AHB_REQ_IDLE;

    end case;

  end process p_request_control;

  -- Sequential part of the state machine
  p_request_registers : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        ahb4_req_state <= STATE_AHB_REQ_IDLE;
        ahb4_req_count <= (others => '0');
      else
        ahb4_req_state <= nxt_ahb4_req_state;
        ahb4_req_count <= nxt_ahb4_req_count;
      end if;
    end if;

  end process p_request_registers;

end rtl;
