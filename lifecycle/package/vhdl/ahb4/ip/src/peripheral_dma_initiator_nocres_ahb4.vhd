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

-- Accept NoC responses and coordinate completion through the AHB4 path.

entity peripheral_dma_initiator_nocres_ahb4 is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH             : integer := 32;
    DATA_WIDTH             : integer := 32;
    FLIT_WIDTH             : integer := 34;
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(ceil(log2(real(4))));
    NOC_PACKET_SIZE        : integer := 16;
    STATE_WIDTH            : integer := 3;

    -- State encodings for transaction sequencing.
    STATE_IDLE      : std_logic_vector(2 downto 0) := "000";
    STATE_GET_ADDR  : std_logic_vector(2 downto 0) := "001";
    STATE_DATA_ADDR : std_logic_vector(2 downto 0) := "010";
    STATE_GET_SIZE  : std_logic_vector(2 downto 0) := "011";
    STATE_DATA      : std_logic_vector(2 downto 0) := "100"
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- Incoming flits and flow control.
    noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_valid : in    std_logic;
    noc_in_ready : out   std_logic;

    -- AHB-Lite interface for R2L data store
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
    ahb4_hresp  : in    std_logic;

    -- Completion index and write enable for the request table.
    ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_done_en  : out   std_logic
  );
end peripheral_dma_initiator_nocres_ahb4;

-- Drain buffered responses and return completion updates to the request table.

architecture rtl of peripheral_dma_initiator_nocres_ahb4 is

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

  -- Current transaction state and associated control information.
  signal state                       : std_logic_vector(2 downto 0);
  signal nxt_state                   : std_logic_vector(STATE_WIDTH - 1 downto 0);
  signal resp_address                : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal nxt_resp_address            : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal last_packet_of_response     : std_logic;
  signal nxt_last_packet_of_response : std_logic;
  signal resp_id                     : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal nxt_resp_id                 : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);

  -- Packet buffer output and backpressure handshake.
  signal buf_flit      : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal buf_valid     : std_logic;
  signal buf_ready     : std_logic;
  signal buf_last_flit : std_logic;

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

  ahb4_haddr     <= resp_address;
  ahb4_hwdata    <= std_logic_vector(resize(unsigned(buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB)), DATA_WIDTH));
  ahb4_hsize     <= HSIZE_WORD;
  ahb4_hburst    <= HBURST_SINGLE;
  ahb4_hprot     <= HPROT_DATA or HPROT_PRIVILEGED;
  ahb4_hmastlock <= '0';

  -- Decode incoming response flits and schedule local writes or completion.
  p_response_control : process (state, resp_id, resp_address, last_packet_of_response, buf_valid, buf_flit, buf_last_flit, ahb4_hready)
  begin

    ahb4_hsel   <= '0';
    ahb4_hwrite <= '0';
    ahb4_htrans <= HTRANS_IDLE;

    ctrl_done_en  <= '0';
    ctrl_done_pos <= (others => '0');

    nxt_resp_id                 <= resp_id;
    nxt_resp_address            <= resp_address;
    nxt_last_packet_of_response <= last_packet_of_response;

    buf_ready <= '0';

    case (state) is

      when "000" =>

        buf_ready <= '1';

        if (buf_valid = '1') then
          nxt_resp_id                 <= buf_flit(PACKET_ID_LSB + TABLE_ENTRIES_PTRWIDTH - 1 downto PACKET_ID_LSB);
          nxt_last_packet_of_response <= buf_flit(PACKET_RESP_LAST);
          if (buf_flit(PACKET_TYPE_MSB downto PACKET_TYPE_LSB) = PACKET_TYPE_L2R_RESP) then
            nxt_state     <= STATE_IDLE;
            ctrl_done_en  <= '1';
            ctrl_done_pos <= buf_flit(PACKET_ID_LSB + TABLE_ENTRIES_PTRWIDTH - 1 downto PACKET_ID_LSB);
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
        nxt_resp_address <= std_logic_vector(resize(unsigned(buf_flit(FLIT_CONTENT_MSB downto FLIT_CONTENT_LSB)), ADDR_WIDTH));
        nxt_state        <= STATE_DATA_ADDR;

      when "010" =>

        -- AHB-Lite Address Phase
        ahb4_hsel   <= '1';
        ahb4_hwrite <= '1';
        ahb4_htrans <= HTRANS_NONSEQ;

        if (ahb4_hready = '1') then
          nxt_state <= STATE_DATA;
        else
          nxt_state <= STATE_DATA_ADDR;
        end if;

      when "100" =>

        -- AHB-Lite Data Phase
        ahb4_hsel   <= '1';
        ahb4_hwrite <= '1';
        ahb4_htrans <= HTRANS_IDLE;

        if (ahb4_hready = '1') then
          nxt_resp_address <= std_logic_vector(unsigned(resp_address) + to_unsigned(4, ADDR_WIDTH));
          buf_ready        <= '1';
          if (buf_last_flit = '1') then
            nxt_state <= STATE_IDLE;
            if (last_packet_of_response = '1') then
              ctrl_done_en  <= '1';
              ctrl_done_pos <= resp_id;
            end if;
          else
            nxt_state <= STATE_DATA_ADDR;
          end if;
        else
          buf_ready <= '0';
          nxt_state <= STATE_DATA;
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
