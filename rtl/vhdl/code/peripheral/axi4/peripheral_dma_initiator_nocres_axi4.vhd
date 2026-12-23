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
--   Michael Tempelmeier <michael.tempelmeier@tum.de>
--   Stefan Wallentowitz <stefan@wallentowitz.de>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_axi4_pkg.all;

-- Accept NoC responses and coordinate completion through the AXI4 path.

entity peripheral_dma_initiator_nocres_axi4 is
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
    STATE_WIDTH     : integer                      := 3;
    STATE_IDLE      : std_logic_vector(2 downto 0) := "000";
    STATE_GET_ADDR  : std_logic_vector(2 downto 0) := "001";
    STATE_DATA_AW_W : std_logic_vector(2 downto 0) := "010";
    STATE_GET_SIZE  : std_logic_vector(2 downto 0) := "011";
    STATE_DATA_B    : std_logic_vector(2 downto 0) := "100"
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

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

    -- AXI4-Lite Read Address Channel (unused, write-only master)
    axi4_araddr  : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_arprot  : out   std_logic_vector(2 downto 0);
    axi4_arvalid : out   std_logic;
    axi4_arready : in    std_logic;

    -- AXI4-Lite Read Data Channel
    axi4_rdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_rresp  : in    std_logic_vector(1 downto 0);
    axi4_rvalid : in    std_logic;
    axi4_rready : out   std_logic;

    -- Completion index and write enable for the request table.
    ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_done_en  : out   std_logic
  );
end peripheral_dma_initiator_nocres_axi4;

-- Drain buffered responses and return completion updates to the request table.

architecture rtl of peripheral_dma_initiator_nocres_axi4 is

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
  signal aw_done                     : std_logic;
  signal nxt_aw_done                 : std_logic;
  signal w_done                      : std_logic;
  signal nxt_w_done                  : std_logic;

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

  -- AXI4-Lite signal generation
  axi4_awaddr <= resp_address;
  axi4_awprot <= AXI_PROTECTION_NORMAL;
  axi4_wdata  <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);
  axi4_wstrb  <= "1111";

  -- Unused AXI4-Lite read channels
  axi4_araddr  <= (others => '0');
  axi4_arprot  <= AXI_PROTECTION_NORMAL;
  axi4_arvalid <= '0';
  axi4_rready  <= '0';

  -- Next state, counting, control signals
  p_response_control : process (state, resp_id, resp_address, last_packet_of_response, aw_done, w_done,
                          buf_flit, buf_valid, buf_last_flit, axi4_awready, axi4_wready, axi4_bvalid)
  begin

    -- Default values are old values
    nxt_resp_id                 <= resp_id;
    nxt_resp_address            <= resp_address;
    nxt_last_packet_of_response <= last_packet_of_response;
    nxt_aw_done                 <= aw_done;
    nxt_w_done                  <= w_done;
    -- Default control signals
    axi4_awvalid  <= '0';
    axi4_wvalid   <= '0';
    axi4_bready   <= '0';
    ctrl_done_en  <= '0';
    ctrl_done_pos <= (others => '0');
    buf_ready     <= '0';

    case (state) is

      when "000" =>

        buf_ready                   <= '1';
        nxt_resp_id                 <= buf_flit(PACKET_ID_LSB + TABLE_ENTRIES_PTRWIDTH - 1 downto PACKET_ID_LSB);
        nxt_last_packet_of_response <= buf_flit(PACKET_RESP_LAST);
        nxt_aw_done                 <= '0';
        nxt_w_done                  <= '0';

        if (buf_valid = '1') then
          if (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_L2R_RESP) then
            ctrl_done_en  <= '1';
            ctrl_done_pos <= buf_flit(PACKET_ID_LSB + TABLE_ENTRIES_PTRWIDTH - 1 downto PACKET_ID_LSB);
            nxt_state     <= STATE_IDLE;
          elsif (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_R2L_RESP) then
            -- The response header already contains the packet size.
            nxt_state <= STATE_GET_ADDR;
          else
            nxt_state <= STATE_IDLE;
          end if;
        else
          nxt_state <= STATE_IDLE;
        end if;

      when "001" =>

        buf_ready        <= '1';
        nxt_resp_address <= buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB);
        nxt_aw_done      <= '0';
        nxt_w_done       <= '0';

        if (buf_valid = '1') then
          nxt_state <= STATE_DATA_AW_W;
        else
          nxt_state <= STATE_GET_ADDR;
        end if;

      when "010" =>

        -- AXI4-Lite Write Address and Write Data channels
        axi4_awvalid <= not aw_done;
        axi4_wvalid  <= not w_done;

        if ((aw_done = '1' or axi4_awready = '1') and (w_done = '1' or axi4_wready = '1')) then
          nxt_aw_done <= '0';
          nxt_w_done  <= '0';
          nxt_state   <= STATE_DATA_B;
        else
          nxt_aw_done <= aw_done or axi4_awready;
          nxt_w_done  <= w_done or axi4_wready;
          nxt_state   <= STATE_DATA_AW_W;
        end if;

      when "100" =>

        -- AXI4-Lite Write Response channel
        axi4_bready <= '1';

        if (axi4_bvalid = '1') then
          nxt_resp_address <= std_logic_vector(unsigned(resp_address) + to_unsigned(4, ADDR_WIDTH));
          buf_ready        <= '1';
          if (buf_last_flit = '1') then
            nxt_state <= STATE_IDLE;
            if (last_packet_of_response = '1') then
              ctrl_done_en  <= '1';
              ctrl_done_pos <= resp_id;
            end if;
          else
            nxt_state <= STATE_DATA_AW_W;
          end if;
        else
          buf_ready <= '0';
          nxt_state <= STATE_DATA_B;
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
        aw_done                 <= '0';
        w_done                  <= '0';
      else
        state                   <= nxt_state;
        resp_address            <= nxt_resp_address;
        last_packet_of_response <= nxt_last_packet_of_response;
        resp_id                 <= nxt_resp_id;
        aw_done                 <= nxt_aw_done;
        w_done                  <= nxt_w_done;
      end if;
    end if;

  end process p_response_registers;

end rtl;
