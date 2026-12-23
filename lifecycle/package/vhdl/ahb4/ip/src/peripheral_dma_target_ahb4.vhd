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
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_ahb4_pkg.all;

-- Service incoming DMA requests using the local AHB4 interface.

entity peripheral_dma_target_ahb4 is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH  : integer := 32;
    DATA_WIDTH  : integer := 32;
    FLIT_WIDTH  : integer := 34;
    STATE_WIDTH : integer := 4;

    -- State encodings for transaction sequencing.
    STATE_IDLE         : std_logic_vector(3 downto 0) := "0000";
    STATE_L2R_GETADDR  : std_logic_vector(3 downto 0) := "0001";
    STATE_L2R_ADDR     : std_logic_vector(3 downto 0) := "0010";
    STATE_L2R_DATA     : std_logic_vector(3 downto 0) := "0011";
    STATE_L2R_SENDRESP : std_logic_vector(3 downto 0) := "0100";
    STATE_R2L_GETLADDR : std_logic_vector(3 downto 0) := "0101";
    STATE_R2L_GETRADDR : std_logic_vector(3 downto 0) := "0110";
    STATE_R2L_GENHDR   : std_logic_vector(3 downto 0) := "0111";
    STATE_R2L_GENADDR  : std_logic_vector(3 downto 0) := "1000";
    STATE_R2L_DATA     : std_logic_vector(3 downto 0) := "1001";

    -- Request table capacity and index sizing.
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(ceil(log2(real(4))));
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

    -- AHB-Lite interface for L2R data store / R2L data fetch
    ahb4_hsel      : out   std_logic;
    ahb4_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    ahb4_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_hwrite    : out   std_logic;
    ahb4_hsize     : out   std_logic_vector(2 downto 0);
    ahb4_hburst    : out   std_logic_vector(2 downto 0);
    ahb4_hprot     : out   std_logic_vector(3 downto 0);
    ahb4_htrans    : out   std_logic_vector(1 downto 0);
    ahb4_hmastlock : out   std_logic;

    -- AHB4 read data signals for the local bus path.
    ahb4_hrdata : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_hready : in    std_logic;
    ahb4_hresp  : in    std_logic
  );
end peripheral_dma_target_ahb4;

-- Buffer incoming packets and generate responses for local bus transactions.

architecture rtl of peripheral_dma_target_ahb4 is

  component peripheral_dma_packet_buffer
    generic (
      -- Data path widths and transfer configuration.
      DATA_WIDTH : integer   := 32;
      FLIT_WIDTH : integer   := 34;
      FIFO_DEPTH : integer   := 16;
      SIZE_WIDTH : integer   := integer(ceil(log2(real(17))));
      READY      : std_logic := '0';
      BUSY       : std_logic := '1'
    );
    port (
      -- Clock and reset for this interface.
      clk       : in    std_logic;
      rst       : in    std_logic;
      in_flit   : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
      in_valid  : in    std_logic;
      in_ready  : out   std_logic;
      out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      out_valid : out   std_logic;
      out_ready : in    std_logic;
      out_size  : out   std_logic_vector(SIZE_WIDTH - 1 downto 0)
    );
  end component;

  -- Queue of three local data words.

  type data_fifo_t is array (2 downto 0) of std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- Packet buffer output and backpressure handshake.
  signal buf_flit  : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal buf_valid : std_logic;
  signal buf_ready : std_logic;

  -- Current transaction state and associated control information.
  signal state     : std_logic_vector(3 downto 0);
  signal nxt_state : std_logic_vector(3 downto 0);

  -- Pending bus operation and completion tracking.
  signal ahb4_waiting        : std_logic;
  signal nxt_ahb4_waiting    : std_logic;
  signal ahb4_data_phase     : std_logic;
  signal nxt_ahb4_data_phase : std_logic;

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
  signal resp_wsize          : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal nxt_resp_wsize      : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal ahb4_resp_count     : std_logic_vector(DMA_RESPFIELD_SIZE_WIDTH - 3 downto 0);
  signal nxt_ahb4_resp_count : std_logic_vector(DMA_RESPFIELD_SIZE_WIDTH - 3 downto 0);

  -- Validity of the queued data word.
  signal data_fifo_valid : std_logic;
  signal data_fifo       : data_fifo_t;
  signal data_fifo_pop   : std_logic;
  signal data_fifo_push  : std_logic;

  -- Words presented at the queue output and input.
  signal data_fifo_out   : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal data_fifo_in    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal data_fifo_pos   : std_logic_vector(3 downto 0);
  signal data_fifo_empty : std_logic;
  signal data_fifo_ready : std_logic;

  -- Marks the final flit of the buffered packet.
  signal buf_last_flit : std_logic;
  signal noc_sgn_valid : std_logic;

begin

  -- Collect incoming flits before starting packet processing.
  u_packet_buffer : peripheral_dma_packet_buffer
    generic map (
      FIFO_DEPTH => NOC_PACKET_SIZE
    )
    port map (
      in_ready  => noc_in_ready,
      out_flit  => buf_flit(FLIT_WIDTH - 1 downto 0),
      out_valid => buf_valid,
      out_size  => open,
      clk       => clk,
      rst       => rst,
      in_flit   => noc_in_flit(FLIT_WIDTH - 1 downto 0),
      in_valid  => noc_in_valid,
      out_ready => buf_ready
    );

  buf_last_flit <= to_stdlogic(buf_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) = FLIT_TYPE_LAST) or
                   to_stdlogic(buf_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) = FLIT_TYPE_SINGLE);

  data_fifo_valid <= not data_fifo_empty;
  data_fifo_empty <= data_fifo_pos(0);
  data_fifo_ready <= reduce_nor(data_fifo_pos(3 downto 2));
  data_fifo_in    <= ahb4_hrdata;
  data_fifo_out   <= data_fifo(0);

  -- Track FIFO occupancy with a one-hot position.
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

  -- Shift buffered words on a pop and insert incoming data on a push.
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

  -- AHB-Lite signal generation
  ahb4_hsize     <= HSIZE_WORD;
  ahb4_hburst    <= HBURST_SINGLE;
  ahb4_hprot     <= HPROT_DATA or HPROT_PRIVILEGED;
  ahb4_hmastlock <= '0';
  ahb4_hwdata    <= std_logic_vector(resize(unsigned(buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB)), DATA_WIDTH));
  ahb4_haddr     <= address;

  -- Decode packet fields and coordinate local bus accesses with NoC responses.
  p_target_control : process (state, address, resp_wsize, end_of_request, src_address, src_tile, packet_id, ahb4_resp_count, noc_resp_packet_wcount, noc_resp_packet_wsize, ahb4_waiting, ahb4_data_phase, noc_resp_wcounter, buf_flit, buf_valid, buf_last_flit, ahb4_hready, noc_out_ready, data_fifo_valid, data_fifo_out, data_fifo_ready)

    -- Outgoing validity for remote-to-local data.
    variable r2l_noc_valid_v : std_logic;

  begin

    nxt_address                <= address;
    nxt_resp_wsize             <= resp_wsize;
    nxt_end_of_request         <= end_of_request;
    nxt_src_address            <= src_address;
    nxt_src_tile               <= src_tile;
    nxt_packet_id              <= packet_id;
    nxt_ahb4_resp_count        <= ahb4_resp_count;
    nxt_noc_resp_packet_wcount <= noc_resp_packet_wcount;
    nxt_noc_resp_packet_wsize  <= noc_resp_packet_wsize;
    nxt_ahb4_waiting           <= ahb4_waiting;
    nxt_ahb4_data_phase        <= ahb4_data_phase;
    nxt_noc_resp_wcounter      <= noc_resp_wcounter;

    ahb4_hsel      <= '0';
    ahb4_hwrite    <= '0';
    ahb4_htrans    <= HTRANS_IDLE;
    noc_sgn_valid  <= '0';
    noc_out_flit   <= (others => '0');
    data_fifo_push <= '0';
    data_fifo_pop  <= '0';
    buf_ready      <= '0';

    case (state) is

      when "0000" =>

        buf_ready             <= '1';
        nxt_end_of_request    <= buf_flit(PACKET_REQ_LAST);
        nxt_src_tile          <= buf_flit(SOURCE_MSB downto SOURCE_LSB);
        nxt_resp_wsize        <= buf_flit(SIZE_MSB - 2 downto SIZE_LSB);
        nxt_packet_id         <= buf_flit(PACKET_ID_MSB downto PACKET_ID_LSB);
        nxt_noc_resp_wcounter <= (others => '0');
        nxt_ahb4_resp_count   <= std_logic_vector(to_unsigned(1, DMA_RESPFIELD_SIZE_WIDTH - 2));
        nxt_ahb4_waiting      <= '0';
        nxt_ahb4_data_phase   <= '0';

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

      when "0001" =>

        buf_ready   <= '1';
        nxt_address <= std_logic_vector(resize(unsigned(buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB)), ADDR_WIDTH));

        if (buf_valid = '1') then
          nxt_state <= STATE_L2R_ADDR;
        else
          nxt_state <= STATE_L2R_GETADDR;
        end if;

      when "0010" =>

        -- AHB-Lite Address Phase
        ahb4_hsel   <= '1';
        ahb4_hwrite <= '1';
        ahb4_htrans <= HTRANS_NONSEQ;

        if (ahb4_hready = '1') then
          nxt_state <= STATE_L2R_DATA;
        else
          nxt_state <= STATE_L2R_ADDR;
        end if;

      when "0011" =>

        -- AHB-Lite Data Phase
        ahb4_hsel   <= '1';
        ahb4_hwrite <= '1';
        ahb4_htrans <= HTRANS_IDLE;

        if (ahb4_hready = '1') then
          nxt_address <= std_logic_vector(unsigned(address) + to_unsigned(4, ADDR_WIDTH));
          buf_ready   <= '1';
          if (buf_last_flit = '1') then
            if (end_of_request = '1') then
              nxt_state <= STATE_L2R_SENDRESP;
            else
              nxt_state <= STATE_IDLE;
            end if;
          else
            nxt_state <= STATE_L2R_ADDR;
          end if;
        else
          buf_ready <= '0';
          nxt_state <= STATE_L2R_DATA;
        end if;

      when "0100" =>

        noc_sgn_valid                                          <= '1';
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

      when "0101" =>

        buf_ready   <= '1';
        nxt_address <= std_logic_vector(resize(unsigned(buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB)), ADDR_WIDTH));

        if (buf_valid = '1') then
          nxt_state <= STATE_R2L_GETRADDR;
        else
          nxt_state <= STATE_R2L_GETLADDR;
        end if;

      when "0110" =>

        buf_ready       <= '1';
        nxt_src_address <= std_logic_vector(resize(unsigned(buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB)), ADDR_WIDTH));

        if (buf_valid = '1') then
          nxt_state <= STATE_R2L_GENHDR;
        else
          nxt_state <= STATE_R2L_GETRADDR;
        end if;

      when "0111" =>

        noc_sgn_valid                                          <= '1';
        noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB)       <= FLIT_TYPE_HEADER;
        noc_out_flit(FLIT_DEST_MSB downto FLIT_DEST_LSB)       <= src_tile;
        noc_out_flit(PACKET_CLASS_MSB downto PACKET_CLASS_LSB) <= PACKET_CLASS_DMA;
        noc_out_flit(PACKET_ID_MSB downto PACKET_ID_LSB)       <= packet_id;
        noc_out_flit(SOURCE_MSB downto SOURCE_LSB)             <= std_logic_vector(to_unsigned(TILEID, SOURCE_MSB - SOURCE_LSB + 1));
        noc_out_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB)   <= PACKET_TYPE_R2L_RESP;

        if ((unsigned(noc_resp_wcounter) + to_unsigned(NOC_PACKET_SIZE - 2, SIZE_WIDTH)) < unsigned(resp_wsize)) then
          noc_out_flit(SIZE_MSB downto SIZE_LSB) <= std_logic_vector(to_unsigned(120, SIZE_MSB - SIZE_LSB + 1));
          noc_out_flit(PACKET_RESP_LAST)         <= '0';
          nxt_noc_resp_packet_wsize              <= std_logic_vector(to_unsigned(NOC_PACKET_SIZE - 2, 5));
          nxt_noc_resp_packet_wcount             <= std_logic_vector(to_unsigned(1, 5));
        else
          noc_out_flit(SIZE_MSB downto SIZE_LSB) <= std_logic_vector(resize(unsigned(resp_wsize), SIZE_WIDTH) - unsigned(noc_resp_wcounter));
          noc_out_flit(PACKET_RESP_LAST)         <= '1';
          nxt_noc_resp_packet_wsize              <= std_logic_vector(resize(unsigned(resp_wsize) - unsigned(noc_resp_wcounter), 5));
          nxt_noc_resp_packet_wcount             <= std_logic_vector(to_unsigned(1, 5));
        end if;

        if (noc_out_ready = '1') then
          nxt_state <= STATE_R2L_GENADDR;
        else
          nxt_state <= STATE_R2L_GENHDR;
        end if;

      when "1000" =>

        noc_sgn_valid                                          <= '1';
        noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB)       <= FLIT_TYPE_PAYLOAD;
        noc_out_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB) <= std_logic_vector(resize(unsigned(src_address) + (resize(unsigned(noc_resp_wcounter), ADDR_WIDTH) sll 2), FLIT_CONTENT_WIDTH));

        if (noc_out_ready = '1') then
          nxt_state <= STATE_R2L_DATA;
        else
          nxt_state <= STATE_R2L_GENADDR;
        end if;

      when "1001" =>

        -- NOC-handling
        r2l_noc_valid_v                                        := data_fifo_valid and not (to_stdlogic(noc_resp_packet_wcount = noc_resp_packet_wsize) and ahb4_data_phase);
        noc_sgn_valid                                          <= r2l_noc_valid_v;
        noc_out_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB) <= std_logic_vector(resize(unsigned(data_fifo_out), FLIT_CONTENT_WIDTH));

        if (noc_resp_packet_wcount = noc_resp_packet_wsize) then
          noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) <= FLIT_TYPE_LAST;
          if (r2l_noc_valid_v = '1' and noc_out_ready = '1') then
            data_fifo_pop <= '1';
            if ((unsigned(noc_resp_wcounter) + to_unsigned(NOC_PACKET_SIZE - 2, SIZE_WIDTH)) < unsigned(resp_wsize)) then
              nxt_state             <= STATE_R2L_GENHDR;
              nxt_noc_resp_wcounter <= std_logic_vector(unsigned(noc_resp_wcounter) + unsigned(noc_resp_packet_wcount));
            else
              nxt_state <= STATE_IDLE;
            end if;
          else
            nxt_state <= STATE_R2L_DATA;
          end if;
        else
          noc_out_flit(FLIT_TYPE_MSB downto FLIT_TYPE_LSB) <= FLIT_TYPE_PAYLOAD;
          if (r2l_noc_valid_v = '1' and noc_out_ready = '1') then
            data_fifo_pop              <= '1';
            nxt_noc_resp_packet_wcount <= std_logic_vector(unsigned(noc_resp_packet_wcount) + to_unsigned(1, 5));
          end if;
          nxt_state <= STATE_R2L_DATA;
        end if;

        -- AHB-Lite R2L read FIFO-handling (2-phase Address -> Data)
        if (ahb4_waiting = '1') then
          ahb4_hsel      <= '0';
          ahb4_htrans    <= HTRANS_IDLE;
          data_fifo_push <= '0';
          if (data_fifo_ready = '1' and unsigned(ahb4_resp_count) <= unsigned(resp_wsize)) then
            nxt_ahb4_waiting <= '0';
          else
            nxt_ahb4_waiting <= '1';
          end if;
        elsif (ahb4_data_phase = '1') then
          ahb4_hsel   <= '1';
          ahb4_htrans <= HTRANS_IDLE;
          if (ahb4_hready = '1') then
            nxt_ahb4_data_phase <= '0';
            if ((data_fifo_ready = '0') or (unsigned(ahb4_resp_count) = unsigned(resp_wsize))) then
              nxt_ahb4_waiting <= '1';
            else
              nxt_ahb4_waiting <= '0';
            end if;
            nxt_ahb4_resp_count <= std_logic_vector(unsigned(ahb4_resp_count) + to_unsigned(1, DMA_RESPFIELD_SIZE_WIDTH - 2));
            nxt_address         <= std_logic_vector(unsigned(address) + to_unsigned(4, ADDR_WIDTH));
            data_fifo_push      <= '1';
          end if;
        else
          if (((noc_resp_packet_wcount = noc_resp_packet_wsize) and r2l_noc_valid_v = '1' and noc_out_ready = '1') or (unsigned(ahb4_resp_count) > unsigned(resp_wsize))) then
            ahb4_hsel   <= '0';
            ahb4_htrans <= HTRANS_IDLE;
          else
            ahb4_hsel   <= '1';
            ahb4_htrans <= HTRANS_NONSEQ;
            if (ahb4_hready = '1') then
              nxt_ahb4_data_phase <= '1';
            end if;
          end if;
        end if;

      when others =>

        nxt_state <= STATE_IDLE;

    end case;

  end process p_target_control;

  noc_out_valid <= noc_sgn_valid;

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
        ahb4_resp_count        <= (others => '0');
        ahb4_waiting           <= '0';
        ahb4_data_phase        <= '0';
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
        ahb4_resp_count        <= nxt_ahb4_resp_count;
        ahb4_waiting           <= nxt_ahb4_waiting;
        ahb4_data_phase        <= nxt_ahb4_data_phase;
      end if;
    end if;

  end process p_target_registers;

end rtl;
