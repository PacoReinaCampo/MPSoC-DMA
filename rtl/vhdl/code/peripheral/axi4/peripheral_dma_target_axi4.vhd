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
--              AMBA4 AXI-Lite Bus Interface                                  --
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
  use work.peripheral_axi4_pkg.all;

-- Service incoming DMA requests using the local AXI4 interface.

entity peripheral_dma_target_axi4 is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32;

    -- Data path widths and transfer configuration.
    FLIT_WIDTH         : integer                      := 34;
    STATE_WIDTH        : integer                      := 4;
    STATE_IDLE         : std_logic_vector(3 downto 0) := "0000";
    STATE_L2R_GETADDR  : std_logic_vector(3 downto 0) := "0001";
    STATE_L2R_AW_W     : std_logic_vector(3 downto 0) := "0010";
    STATE_L2R_B        : std_logic_vector(3 downto 0) := "0011";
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

    -- AXI4-Lite Write Address Channel
    axi4_awaddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_awprot  : out   std_logic_vector(2 downto 0);
    axi4_awvalid : out   std_logic;
    axi4_awready : in    std_logic;

    -- AXI4-Lite Write Data Channel
    axi4_wdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_wstrb  : out   std_logic_vector(3 downto 0);
    axi4_wvalid : out   std_logic;
    axi4_wready : in    std_logic;

    -- AXI4-Lite Write Response Channel
    axi4_bresp  : in    std_logic_vector(1 downto 0);
    axi4_bvalid : in    std_logic;
    axi4_bready : out   std_logic;

    -- AXI4-Lite Read Address Channel
    axi4_araddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_arprot  : out   std_logic_vector(2 downto 0);
    axi4_arvalid : out   std_logic;
    axi4_arready : in    std_logic;

    -- AXI4-Lite Read Data Channel
    axi4_rdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_rresp  : in    std_logic_vector(1 downto 0);
    axi4_rvalid : in    std_logic;
    axi4_rready : out   std_logic
  );
end peripheral_dma_target_axi4;

-- Buffer incoming packets and generate responses for local bus transactions.

architecture rtl of peripheral_dma_target_axi4 is

  -- Decode the transfer size before the address flits.
  constant STATE_R2L_GETSIZE : std_logic_vector(3 downto 0) := "1010";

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
  signal axi4_waiting     : std_logic;
  signal nxt_axi4_waiting : std_logic;
  signal axi4_r_phase     : std_logic;
  signal nxt_axi4_r_phase : std_logic;
  signal aw_done          : std_logic;
  signal nxt_aw_done      : std_logic;
  signal w_done           : std_logic;
  signal nxt_w_done       : std_logic;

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
  signal axi4_resp_count     : std_logic_vector(DMA_RESPFIELD_SIZE_WIDTH - 3 downto 0);
  signal nxt_axi4_resp_count : std_logic_vector(DMA_RESPFIELD_SIZE_WIDTH - 3 downto 0);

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
  data_fifo_in    <= axi4_rdata;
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

  -- AXI4-Lite signal generation
  axi4_awaddr <= address;
  axi4_awprot <= AXI_PROTECTION_NORMAL;
  axi4_wdata  <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);
  axi4_wstrb  <= "1111";
  axi4_araddr <= address;
  axi4_arprot <= AXI_PROTECTION_NORMAL;

  noc_out_valid <= noc_out_valid_sgn;

  -- Next state, counting, control signals
  p_target_control : process (state, address, resp_wsize, end_of_request, src_address, src_tile, packet_id,
                          axi4_resp_count, noc_resp_packet_wcount, noc_resp_packet_wsize, axi4_waiting,
                          axi4_r_phase, aw_done, w_done, noc_resp_wcounter, buf_flit, buf_valid,
                          buf_last_flit, axi4_awready, axi4_wready, axi4_bvalid, axi4_arready,
                          axi4_rvalid, noc_out_ready, data_fifo_valid, data_fifo_out, data_fifo_ready)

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
    nxt_axi4_resp_count        <= axi4_resp_count;
    nxt_noc_resp_packet_wcount <= noc_resp_packet_wcount;
    nxt_noc_resp_packet_wsize  <= noc_resp_packet_wsize;
    nxt_axi4_waiting           <= axi4_waiting;
    nxt_axi4_r_phase           <= axi4_r_phase;
    nxt_aw_done                <= aw_done;
    nxt_w_done                 <= w_done;
    nxt_noc_resp_wcounter      <= noc_resp_wcounter;
    -- Default control signals
    axi4_awvalid      <= '0';
    axi4_wvalid       <= '0';
    axi4_bready       <= '0';
    axi4_arvalid      <= '0';
    axi4_rready       <= '0';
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
        nxt_packet_id         <= buf_flit(PACKET_ID_MSB downto PACKET_ID_LSB);
        nxt_noc_resp_wcounter <= (others => '0');
        nxt_axi4_resp_count   <= std_logic_vector(to_unsigned(1, DMA_RESPFIELD_SIZE_WIDTH - 2));
        nxt_axi4_waiting      <= '0';
        nxt_axi4_r_phase      <= '0';
        nxt_aw_done           <= '0';
        nxt_w_done            <= '0';

        if (buf_valid = '1') then
          if (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_L2R_REQ) then
            nxt_state <= STATE_L2R_GETADDR;
          elsif (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_R2L_REQ) then
            nxt_state <= STATE_R2L_GETSIZE;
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
        nxt_aw_done <= '0';
        nxt_w_done  <= '0';

        if (buf_valid = '1') then
          nxt_state <= STATE_L2R_AW_W;
        else
          nxt_state <= STATE_L2R_GETADDR;
        end if;

      when "0010" =>

        -- AXI4-Lite Write Address and Write Data channels
        axi4_awvalid <= not aw_done;
        axi4_wvalid  <= not w_done;

        if ((aw_done = '1' or axi4_awready = '1') and (w_done = '1' or axi4_wready = '1')) then
          nxt_aw_done <= '0';
          nxt_w_done  <= '0';
          nxt_state   <= STATE_L2R_B;
        else
          nxt_aw_done <= aw_done or axi4_awready;
          nxt_w_done  <= w_done or axi4_wready;
          nxt_state   <= STATE_L2R_AW_W;
        end if;

      when "0011" =>

        -- AXI4-Lite Write Response channel
        axi4_bready <= '1';

        if (axi4_bvalid = '1') then
          nxt_address <= std_logic_vector(unsigned(address) + to_unsigned(4, ADDR_WIDTH));
          buf_ready   <= '1';
          if (buf_last_flit = '1') then
            if (end_of_request = '1') then
              nxt_state <= STATE_L2R_SENDRESP;
            else
              nxt_state <= STATE_IDLE;
            end if;
          else
            nxt_state <= STATE_L2R_AW_W;
          end if;
        else
          buf_ready <= '0';
          nxt_state <= STATE_L2R_B;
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
      when STATE_R2L_GETSIZE =>

        buf_ready      <= '1';
        nxt_resp_wsize <= buf_flit(SIZE_MSB - 2 downto SIZE_LSB);

        if (buf_valid = '1') then
          nxt_state <= STATE_R2L_GETLADDR;
        else
          nxt_state <= STATE_R2L_GETSIZE;
        end if;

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
          noc_out_flit(PACKET_RESP_LAST - 1 downto 0) <= std_logic_vector(to_unsigned(NOC_PACKET_SIZE - 2, PACKET_RESP_LAST));
          noc_out_flit(PACKET_RESP_LAST)              <= '0';
          nxt_noc_resp_packet_wsize                   <= std_logic_vector(to_unsigned(NOC_PACKET_SIZE - 2, 5));
          nxt_noc_resp_packet_wcount                  <= "00001";
        else
          noc_out_flit(PACKET_RESP_LAST - 1 downto 0) <= std_logic_vector(resize(unsigned(resp_wsize) - unsigned(noc_resp_wcounter), PACKET_RESP_LAST));
          noc_out_flit(PACKET_RESP_LAST)              <= '1';
          nxt_noc_resp_packet_wsize                   <= std_logic_vector(resize(unsigned(resp_wsize) - resize(unsigned(noc_resp_wcounter), DMA_REQFIELD_SIZE_WIDTH - 2), 5));
          nxt_noc_resp_packet_wcount                  <= "00001";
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

        -- NOC-handling: hold last flit until any in-flight AXI4-Lite read completes
        if (noc_resp_packet_wcount = noc_resp_packet_wsize and axi4_r_phase = '1') then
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

        -- AXI4-Lite R2L read FIFO-handling (AR -> R)
        if (axi4_waiting = '1') then
          axi4_arvalid   <= '0';
          axi4_rready    <= '0';
          data_fifo_push <= '0';
          if (data_fifo_ready = '1' and unsigned(axi4_resp_count) <= unsigned(resp_wsize)) then
            nxt_axi4_waiting <= '0';
          else
            nxt_axi4_waiting <= '1';
          end if;
        elsif (axi4_r_phase = '1') then
          -- Read Data phase
          axi4_rready <= '1';
          if (axi4_rvalid = '1') then
            nxt_axi4_r_phase <= '0';
            if (data_fifo_ready = '0' or unsigned(axi4_resp_count) = unsigned(resp_wsize)) then
              nxt_axi4_waiting <= '1';
            else
              nxt_axi4_waiting <= '0';
            end if;
            nxt_axi4_resp_count <= std_logic_vector(unsigned(axi4_resp_count) + to_unsigned(1, DMA_RESPFIELD_SIZE_WIDTH - 2));
            nxt_address         <= std_logic_vector(unsigned(address) + to_unsigned(4, ADDR_WIDTH));
            data_fifo_push      <= '1';
          end if;
        else
          -- Read Address phase
          if ((noc_resp_packet_wcount = noc_resp_packet_wsize and noc_out_valid_v = '1' and noc_out_ready = '1') or (unsigned(axi4_resp_count) > unsigned(resp_wsize))) then
            axi4_arvalid <= '0';
          else
            axi4_arvalid <= '1';
            if (axi4_arready = '1') then
              nxt_axi4_r_phase <= '1';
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
        axi4_resp_count        <= (others => '0');
        axi4_waiting           <= '0';
        axi4_r_phase           <= '0';
        aw_done                <= '0';
        w_done                 <= '0';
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
        axi4_resp_count        <= nxt_axi4_resp_count;
        axi4_waiting           <= nxt_axi4_waiting;
        axi4_r_phase           <= nxt_axi4_r_phase;
        aw_done                <= nxt_aw_done;
        w_done                 <= nxt_w_done;
      end if;
    end if;

  end process p_target_registers;

end rtl;
