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
--              Peripheral-DMA for MPSoC                                      --
--              Network on Chip for MPSoC                                     --
--              AMBA4 AXI4 Bus Interface                                      --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2018-2026 by the author(s)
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
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Expose the packaged AXI4 DMA peripheral.

entity peripheral_dma_axi4_vhdl is
  generic (
    -- Local tile identity for packet routing.
    TILEID : integer := 0
  );
  port (
    -- Common signals
    aclk    : in    std_logic;
    aresetn : in    std_logic;
    irq     : out   std_logic_vector(3 downto 0);

    -- Network on Chip
    noc_in_req_flit   : in    std_logic_vector(33 downto 0);
    noc_in_req_valid  : in    std_logic;
    noc_in_req_ready  : out   std_logic;
    noc_in_res_flit   : in    std_logic_vector(33 downto 0);
    noc_in_res_valid  : in    std_logic;
    noc_in_res_ready  : out   std_logic;
    noc_out_req_flit  : out   std_logic_vector(33 downto 0);
    noc_out_req_valid : out   std_logic;
    noc_out_req_ready : in    std_logic;
    noc_out_res_flit  : out   std_logic_vector(33 downto 0);
    noc_out_res_valid : out   std_logic;
    noc_out_res_ready : in    std_logic;

    -- AXI4 Slave Interface (DMA Configuration)
    s_axi_awid     : in    std_logic_vector(3 downto 0);
    s_axi_awaddr   : in    std_logic_vector(11 downto 0);
    s_axi_awlen    : in    std_logic_vector(7 downto 0);
    s_axi_awsize   : in    std_logic_vector(2 downto 0);
    s_axi_awburst  : in    std_logic_vector(1 downto 0);
    s_axi_awlock   : in    std_logic;
    s_axi_awcache  : in    std_logic_vector(3 downto 0);
    s_axi_awprot   : in    std_logic_vector(2 downto 0);
    s_axi_awqos    : in    std_logic_vector(3 downto 0);
    s_axi_awregion : in    std_logic_vector(3 downto 0);
    s_axi_awvalid  : in    std_logic;
    s_axi_awready  : out   std_logic;
    s_axi_wdata    : in    std_logic_vector(31 downto 0);
    s_axi_wstrb    : in    std_logic_vector(3 downto 0);
    s_axi_wlast    : in    std_logic;
    s_axi_wvalid   : in    std_logic;
    s_axi_wready   : out   std_logic;
    s_axi_bid      : out   std_logic_vector(3 downto 0);
    s_axi_bresp    : out   std_logic_vector(1 downto 0);
    s_axi_bvalid   : out   std_logic;
    s_axi_bready   : in    std_logic;
    s_axi_arid     : in    std_logic_vector(3 downto 0);
    s_axi_araddr   : in    std_logic_vector(11 downto 0);
    s_axi_arlen    : in    std_logic_vector(7 downto 0);
    s_axi_arsize   : in    std_logic_vector(2 downto 0);
    s_axi_arburst  : in    std_logic_vector(1 downto 0);
    s_axi_arlock   : in    std_logic;
    s_axi_arcache  : in    std_logic_vector(3 downto 0);
    s_axi_arprot   : in    std_logic_vector(2 downto 0);
    s_axi_arqos    : in    std_logic_vector(3 downto 0);
    s_axi_arregion : in    std_logic_vector(3 downto 0);
    s_axi_arvalid  : in    std_logic;
    s_axi_arready  : out   std_logic;
    s_axi_rid      : out   std_logic_vector(3 downto 0);
    s_axi_rdata    : out   std_logic_vector(31 downto 0);
    s_axi_rresp    : out   std_logic_vector(1 downto 0);
    s_axi_rlast    : out   std_logic;
    s_axi_rvalid   : out   std_logic;
    s_axi_rready   : in    std_logic;

    -- AXI4 Master Interface (Local Memory)
    m_axi_awid     : out   std_logic_vector(3 downto 0);
    m_axi_awaddr   : out   std_logic_vector(31 downto 0);
    m_axi_awlen    : out   std_logic_vector(7 downto 0);
    m_axi_awsize   : out   std_logic_vector(2 downto 0);
    m_axi_awburst  : out   std_logic_vector(1 downto 0);
    m_axi_awlock   : out   std_logic;
    m_axi_awcache  : out   std_logic_vector(3 downto 0);
    m_axi_awprot   : out   std_logic_vector(2 downto 0);
    m_axi_awqos    : out   std_logic_vector(3 downto 0);
    m_axi_awregion : out   std_logic_vector(3 downto 0);
    m_axi_awvalid  : out   std_logic;
    m_axi_awready  : in    std_logic;
    m_axi_wdata    : out   std_logic_vector(31 downto 0);
    m_axi_wstrb    : out   std_logic_vector(3 downto 0);
    m_axi_wlast    : out   std_logic;
    m_axi_wvalid   : out   std_logic;
    m_axi_wready   : in    std_logic;
    m_axi_bid      : in    std_logic_vector(3 downto 0);
    m_axi_bresp    : in    std_logic_vector(1 downto 0);
    m_axi_bvalid   : in    std_logic;
    m_axi_bready   : out   std_logic;
    m_axi_arid     : out   std_logic_vector(3 downto 0);
    m_axi_araddr   : out   std_logic_vector(31 downto 0);
    m_axi_arlen    : out   std_logic_vector(7 downto 0);
    m_axi_arsize   : out   std_logic_vector(2 downto 0);
    m_axi_arburst  : out   std_logic_vector(1 downto 0);
    m_axi_arlock   : out   std_logic;
    m_axi_arcache  : out   std_logic_vector(3 downto 0);
    m_axi_arprot   : out   std_logic_vector(2 downto 0);
    m_axi_arqos    : out   std_logic_vector(3 downto 0);
    m_axi_arregion : out   std_logic_vector(3 downto 0);
    m_axi_arvalid  : out   std_logic;
    m_axi_arready  : in    std_logic;
    m_axi_rid      : in    std_logic_vector(3 downto 0);
    m_axi_rdata    : in    std_logic_vector(31 downto 0);
    m_axi_rresp    : in    std_logic_vector(1 downto 0);
    m_axi_rlast    : in    std_logic;
    m_axi_rvalid   : in    std_logic;
    m_axi_rready   : out   std_logic
  );
end peripheral_dma_axi4_vhdl;

-- Connect the package interface to the DMA core.

architecture rtl of peripheral_dma_axi4_vhdl is

  -- Convert aligned word bursts to individual DMA register accesses.

  type write_state_t is (STATE_WR_IDLE, STATE_WR_DATA, STATE_WR_SEND, STATE_WR_WAIT, STATE_WR_NEXT, STATE_WR_RESPOND);

  -- AXI read address, data and response phases.

  type read_state_t is (STATE_RD_IDLE, STATE_RD_SEND, STATE_RD_WAIT, STATE_RD_RESPOND);

  -- Burst progress for the AXI read and write paths.
  signal wr_state : write_state_t;
  signal rd_state : read_state_t;

  -- Address and payload assembled from the write channels.
  signal wr_addr  : unsigned(11 downto 0);
  signal rd_addr  : unsigned(11 downto 0);
  signal wr_left  : unsigned(7 downto 0);
  signal rd_left  : unsigned(7 downto 0);
  signal wr_len   : unsigned(7 downto 0);
  signal rd_len   : unsigned(7 downto 0);
  signal wr_burst : std_logic_vector(1 downto 0);
  signal rd_burst : std_logic_vector(1 downto 0);
  signal wr_resp  : std_logic_vector(1 downto 0);
  signal rd_resp  : std_logic_vector(1 downto 0);
  signal wr_id    : std_logic_vector(3 downto 0);
  signal rd_id    : std_logic_vector(3 downto 0);
  signal wr_bad   : boolean;
  signal rd_bad   : boolean;
  signal rd_data  : std_logic_vector(31 downto 0);

  -- Internal reset and bus adapter signals.
  signal rst         : std_logic;
  signal cfg_awaddr  : std_logic_vector(31 downto 0);
  signal cfg_araddr  : std_logic_vector(31 downto 0);
  signal cfg_awprot  : std_logic_vector(2 downto 0);
  signal cfg_arprot  : std_logic_vector(2 downto 0);
  signal cfg_awvalid : std_logic;
  signal cfg_wvalid  : std_logic;
  signal cfg_awready : std_logic;
  signal cfg_wready  : std_logic;
  signal cfg_wdata   : std_logic_vector(31 downto 0);
  signal cfg_rdata   : std_logic_vector(31 downto 0);
  signal cfg_wstrb   : std_logic_vector(3 downto 0);
  signal cfg_bvalid  : std_logic;
  signal cfg_bready  : std_logic;
  signal cfg_arvalid : std_logic;
  signal cfg_arready : std_logic;
  signal cfg_rvalid  : std_logic;
  signal cfg_rready  : std_logic;
  signal cfg_bresp   : std_logic_vector(1 downto 0);
  signal cfg_rresp   : std_logic_vector(1 downto 0);

  -- Calculate the next burst address.

  function next_addr (
    -- Address and transfer parameters to decode.
    addr  : unsigned(11 downto 0);
    burst : std_logic_vector(1 downto 0);
    len   : unsigned(7 downto 0)
  ) return unsigned is

    -- Byte selection for the current access.
    variable mask : unsigned(11 downto 0);

  begin

    mask := "00" & len & "11";

    case burst is

      when "00" => return addr;

      when "10" => return (addr and not mask) or ((addr + 4) and mask);

      when others => return addr + 4;

    end case;

  end next_addr;

begin

  rst         <= not aresetn;
  cfg_awaddr  <= std_logic_vector(resize(wr_addr, 32));
  cfg_araddr  <= std_logic_vector(resize(rd_addr, 32));
  cfg_wstrb   <= "1111";
  cfg_bready  <= '1' when wr_state = STATE_WR_WAIT else '0';
  cfg_arvalid <= '1' when rd_state = STATE_RD_SEND and not rd_bad and rd_addr < 128 else '0';
  cfg_rready  <= '1' when rd_state = STATE_RD_WAIT else '0';

  s_axi_awready <= aresetn when wr_state = STATE_WR_IDLE else '0';
  s_axi_wready  <= '1' when wr_state = STATE_WR_DATA else '0';
  s_axi_bvalid  <= '1' when wr_state = STATE_WR_RESPOND else '0';
  s_axi_bid     <= wr_id;
  s_axi_bresp   <= wr_resp;

  -- Sequence AXI write beats and return a response for the burst.
  p_write_channel : process (aclk)
  begin

    if rising_edge(aclk) then
      if rst = '1' then
        wr_state    <= STATE_WR_IDLE;
        cfg_awvalid <= '0';
        cfg_wvalid  <= '0';
      else

        case wr_state is

          when STATE_WR_IDLE =>

            if s_axi_awvalid = '1' then
              wr_id      <= s_axi_awid;
              wr_addr    <= unsigned(s_axi_awaddr);
              wr_left    <= unsigned(s_axi_awlen);
              wr_len     <= unsigned(s_axi_awlen);
              wr_burst   <= s_axi_awburst;
              cfg_awprot <= s_axi_awprot;
              wr_bad     <= s_axi_awsize /= "010" or s_axi_awaddr(1 downto 0) /= "00" or s_axi_awburst = "11";
              wr_resp    <= "00";
              wr_state   <= STATE_WR_DATA;
            end if;

          when STATE_WR_DATA =>

            if s_axi_wvalid = '1' then
              -- Invalid accesses must not start a transfer or change the table.
              if wr_bad or ((s_axi_wlast = '1') /= (wr_left = 0)) or (s_axi_wstrb /= "0000" and s_axi_wstrb /= "1111") then
                wr_resp  <= "10";
                wr_state <= STATE_WR_NEXT;
              elsif wr_addr >= 128 then
                wr_resp  <= "11";
                wr_state <= STATE_WR_NEXT;
              elsif s_axi_wstrb = "0000" then
                wr_state <= STATE_WR_NEXT;
              else
                cfg_wdata   <= s_axi_wdata;
                cfg_awvalid <= '1';
                cfg_wvalid  <= '1';
                wr_state    <= STATE_WR_SEND;
              end if;
            end if;

          when STATE_WR_SEND =>

            if cfg_awready = '1' then
              cfg_awvalid <= '0';
            end if;
            if cfg_wready = '1' then
              cfg_wvalid <= '0';
            end if;
            if (cfg_awvalid = '0' or cfg_awready = '1') and (cfg_wvalid = '0' or cfg_wready = '1') then
              wr_state <= STATE_WR_WAIT;
            end if;

          when STATE_WR_WAIT =>

            if cfg_bvalid = '1' then
              if cfg_bresp /= "00" then
                wr_resp <= cfg_bresp;
              end if;
              wr_state <= STATE_WR_NEXT;
            end if;

          when STATE_WR_NEXT =>

            if wr_left = 0 then
              wr_state <= STATE_WR_RESPOND;
            else
              wr_addr  <= next_addr(wr_addr, wr_burst, wr_len);
              wr_left  <= wr_left - 1;
              wr_state <= STATE_WR_DATA;
            end if;

          when STATE_WR_RESPOND =>

            if s_axi_bready = '1' then
              wr_state <= STATE_WR_IDLE;
            end if;

        end case;

      end if;
    end if;

  end process p_write_channel;

  s_axi_arready <= aresetn when rd_state = STATE_RD_IDLE else '0';
  s_axi_rvalid  <= '1' when rd_state = STATE_RD_RESPOND else '0';
  s_axi_rid     <= rd_id;
  s_axi_rresp   <= rd_resp;
  s_axi_rdata   <= rd_data;
  s_axi_rlast   <= '1' when rd_left = 0 else '0';

  -- Sequence AXI read addresses and return the corresponding data beats.
  p_read_channel : process (aclk)
  begin

    if rising_edge(aclk) then
      if rst = '1' then
        rd_state <= STATE_RD_IDLE;
      else

        case rd_state is

          when STATE_RD_IDLE =>

            if s_axi_arvalid = '1' then
              rd_id      <= s_axi_arid;
              rd_addr    <= unsigned(s_axi_araddr);
              rd_left    <= unsigned(s_axi_arlen);
              rd_len     <= unsigned(s_axi_arlen);
              rd_burst   <= s_axi_arburst;
              cfg_arprot <= s_axi_arprot;
              rd_bad     <= s_axi_arsize /= "010" or s_axi_araddr(1 downto 0) /= "00" or s_axi_arburst = "11";
              rd_state   <= STATE_RD_SEND;
            end if;

          when STATE_RD_SEND =>

            if rd_bad or rd_addr >= 128 then
              if rd_bad then
                rd_resp <= "10";
              else
                rd_resp <= "11";
              end if;
              rd_data  <= (others => '0');
              rd_state <= STATE_RD_RESPOND;
            elsif cfg_arready = '1' then
              rd_state <= STATE_RD_WAIT;
            end if;

          when STATE_RD_WAIT =>

            if cfg_rvalid = '1' then
              rd_resp  <= cfg_rresp;
              rd_data  <= cfg_rdata;
              rd_state <= STATE_RD_RESPOND;
            end if;

          when STATE_RD_RESPOND =>

            if s_axi_rready = '1' then
              if rd_left = 0 then
                rd_state <= STATE_RD_IDLE;
              else
                rd_addr  <= next_addr(rd_addr, rd_burst, rd_len);
                rd_left  <= rd_left - 1;
                rd_state <= STATE_RD_SEND;
              end if;
            end if;

        end case;

      end if;
    end if;

  end process p_read_channel;

  -- Local memory accesses are single 32-bit AXI4 transfers.
  m_axi_awid     <= "0000";
  m_axi_awlen    <= "00000000";
  m_axi_awsize   <= "010";
  m_axi_awburst  <= "01";
  m_axi_awlock   <= '0';
  m_axi_awcache  <= "0000";
  m_axi_awqos    <= "0000";
  m_axi_awregion <= "0000";
  m_axi_wlast    <= '1';
  m_axi_arid     <= "0000";
  m_axi_arlen    <= "00000000";
  m_axi_arsize   <= "010";
  m_axi_arburst  <= "01";
  m_axi_arlock   <= '0';
  m_axi_arcache  <= "0000";
  m_axi_arqos    <= "0000";
  m_axi_arregion <= "0000";

  -- Bind the packaged ports to the AXI4 DMA implementation.
  u_peripheral_dma_top_axi4_i : entity work.peripheral_dma_top_axi4
    generic map (
      TILEID => TILEID
    )
    port map (
      clk               => aclk,
      rst               => rst,
      noc_in_req_flit   => noc_in_req_flit,
      noc_in_req_valid  => noc_in_req_valid,
      noc_in_req_ready  => noc_in_req_ready,
      noc_in_res_flit   => noc_in_res_flit,
      noc_in_res_valid  => noc_in_res_valid,
      noc_in_res_ready  => noc_in_res_ready,
      noc_out_req_flit  => noc_out_req_flit,
      noc_out_req_valid => noc_out_req_valid,
      noc_out_req_ready => noc_out_req_ready,
      noc_out_res_flit  => noc_out_res_flit,
      noc_out_res_valid => noc_out_res_valid,
      noc_out_res_ready => noc_out_res_ready,
      axi4_if_awaddr    => cfg_awaddr,
      axi4_if_awprot    => cfg_awprot,
      axi4_if_awvalid   => cfg_awvalid,
      axi4_if_awready   => cfg_awready,
      axi4_if_wdata     => cfg_wdata,
      axi4_if_wstrb     => cfg_wstrb,
      axi4_if_wvalid    => cfg_wvalid,
      axi4_if_wready    => cfg_wready,
      axi4_if_bresp     => cfg_bresp,
      axi4_if_bvalid    => cfg_bvalid,
      axi4_if_bready    => cfg_bready,
      axi4_if_araddr    => cfg_araddr,
      axi4_if_arprot    => cfg_arprot,
      axi4_if_arvalid   => cfg_arvalid,
      axi4_if_arready   => cfg_arready,
      axi4_if_rdata     => cfg_rdata,
      axi4_if_rresp     => cfg_rresp,
      axi4_if_rvalid    => cfg_rvalid,
      axi4_if_rready    => cfg_rready,
      axi4_awaddr       => m_axi_awaddr,
      axi4_awprot       => m_axi_awprot,
      axi4_awvalid      => m_axi_awvalid,
      axi4_awready      => m_axi_awready,
      axi4_wdata        => m_axi_wdata,
      axi4_wstrb        => m_axi_wstrb,
      axi4_wvalid       => m_axi_wvalid,
      axi4_wready       => m_axi_wready,
      axi4_bresp        => m_axi_bresp,
      axi4_bvalid       => m_axi_bvalid,
      axi4_bready       => m_axi_bready,
      axi4_araddr       => m_axi_araddr,
      axi4_arprot       => m_axi_arprot,
      axi4_arvalid      => m_axi_arvalid,
      axi4_arready      => m_axi_arready,
      axi4_rdata        => m_axi_rdata,
      axi4_rresp        => m_axi_rresp,
      axi4_rvalid       => m_axi_rvalid,
      axi4_rready       => m_axi_rready,
      irq               => irq
    );

end rtl;
