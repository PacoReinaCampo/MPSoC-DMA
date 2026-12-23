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
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_axi4_pkg.all;

-- Expose DMA descriptor programming and status over AXI4.

entity peripheral_dma_interface_axi4 is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32;

    -- Request table capacity and index sizing.
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := 2;

    -- Local tile identity for packet routing.
    TILEID : integer := 0
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- AXI4-Lite Write Address Channel
    axi4_if_awaddr  : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_if_awprot  : in    std_logic_vector(2 downto 0);
    axi4_if_awvalid : in    std_logic;
    axi4_if_awready : out   std_logic;

    -- AXI4-Lite Write Data Channel
    axi4_if_wdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_if_wstrb  : in    std_logic_vector(3 downto 0);
    axi4_if_wvalid : in    std_logic;
    axi4_if_wready : out   std_logic;

    -- AXI4-Lite Write Response Channel
    axi4_if_bresp  : out   std_logic_vector(1 downto 0);
    axi4_if_bvalid : out   std_logic;
    axi4_if_bready : in    std_logic;

    -- AXI4-Lite Read Address Channel
    axi4_if_araddr  : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    axi4_if_arprot  : in    std_logic_vector(2 downto 0);
    axi4_if_arvalid : in    std_logic;
    axi4_if_arready : out   std_logic;

    -- AXI4-Lite Read Data Channel
    axi4_if_rdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    axi4_if_rresp  : out   std_logic_vector(1 downto 0);
    axi4_if_rvalid : out   std_logic;
    axi4_if_rready : in    std_logic;

    -- Descriptor data, field enables and entry selection.
    if_write_req    : out   std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
    if_write_pos    : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    if_write_select : out   std_logic_vector(DMA_REQMASK_WIDTH - 1 downto 0);
    if_write_en     : out   std_logic;

    -- Interface read (status) interface
    if_valid_pos  : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    if_valid_set  : out   std_logic;
    if_valid_en   : out   std_logic;
    if_validrd_en : out   std_logic;

    -- Completion state of the request table entries.
    done : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0)
  );
end peripheral_dma_interface_axi4;

-- Decode the request table address and generate per-field write enables.

architecture rtl of peripheral_dma_interface_axi4 is

  -- Buffered AXI address, data and response state.
  signal aw_latched : std_logic;
  signal awaddr_r   : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal w_latched  : std_logic;
  signal wdata_r    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal bvalid_r   : std_logic;

  -- Buffered AXI read response and data.
  signal rvalid_r : std_logic;
  signal rdata_r  : std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- Internal readiness for each AXI request channel.
  signal axi4_if_awready_sgn : std_logic;
  signal axi4_if_wready_sgn  : std_logic;
  signal axi4_if_arready_sgn : std_logic;

  -- Address and data handshakes used to assemble a complete write.
  signal aw_accept : std_logic;
  signal w_accept  : std_logic;
  signal wr_fire   : std_logic;
  signal rd_fire   : std_logic;
  signal wr_addr   : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal wr_data   : std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- Request table index for the status access.
  signal if_valid_pos_sgn : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);

begin

  -- AXI4-Lite handshakes
  axi4_if_awready_sgn <= not aw_latched and not bvalid_r;
  axi4_if_wready_sgn  <= not w_latched and not bvalid_r;

  axi4_if_awready <= axi4_if_awready_sgn;
  axi4_if_wready  <= axi4_if_wready_sgn;

  aw_accept <= axi4_if_awvalid and axi4_if_awready_sgn;
  w_accept  <= axi4_if_wvalid and axi4_if_wready_sgn;
  wr_fire   <= (aw_latched or aw_accept) and (w_latched or w_accept);

  wr_addr <= awaddr_r when aw_latched = '1' else axi4_if_awaddr;
  wr_data <= wdata_r when w_latched = '1' else axi4_if_wdata;

  axi4_if_arready_sgn <= not rvalid_r and not wr_fire;
  axi4_if_arready     <= axi4_if_arready_sgn;
  rd_fire             <= axi4_if_arvalid and axi4_if_arready_sgn;

  -- Register write / status interface
  if_write_req <= '0' & wr_data(DMA_REQFIELD_LADDR_WIDTH - 1 downto 0) &
                  wr_data(DMA_REQFIELD_SIZE_WIDTH - 1 downto 0) &
                  wr_data(DMA_REQFIELD_RTILE_WIDTH - 1 downto 0) &
                  wr_data(DMA_REQFIELD_RADDR_WIDTH - 1 downto 0) &
                  wr_data(0);

  if_write_pos <= wr_addr(TABLE_ENTRIES_PTRWIDTH + 4 downto 5);
  if_write_en  <= wr_fire;

  if_valid_pos_sgn <= wr_addr(TABLE_ENTRIES_PTRWIDTH + 4 downto 5) when wr_fire = '1' else axi4_if_araddr(TABLE_ENTRIES_PTRWIDTH + 4 downto 5);
  if_valid_pos     <= if_valid_pos_sgn;
  if_valid_en      <= wr_fire and to_stdlogic(wr_addr(4 downto 0) = "10100");
  if_validrd_en    <= rd_fire and to_stdlogic(axi4_if_araddr(4 downto 0) = "10100");
  if_valid_set     <= wr_fire or (not wr_fire and not done(to_integer(unsigned(if_valid_pos_sgn))));

  axi4_if_bvalid <= bvalid_r;
  axi4_if_bresp  <= AXI_RESPONSE_OKAY;
  axi4_if_rvalid <= rvalid_r;
  axi4_if_rdata  <= rdata_r;
  axi4_if_rresp  <= AXI_RESPONSE_OKAY;

  -- Capture independent AXI write channels and hold responses until accepted.
  p_channel_state : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        aw_latched <= '0';
        awaddr_r   <= (others => '0');
        w_latched  <= '0';
        wdata_r    <= (others => '0');
        bvalid_r   <= '0';
        rvalid_r   <= '0';
        rdata_r    <= (others => '0');
      else
        -- Write channels
        if (wr_fire = '1') then
          aw_latched <= '0';
          w_latched  <= '0';
          bvalid_r   <= '1';
        else
          if (aw_accept = '1') then
            aw_latched <= '1';
            awaddr_r   <= axi4_if_awaddr;
          end if;
          if (w_accept = '1') then
            w_latched <= '1';
            wdata_r   <= axi4_if_wdata;
          end if;
          if (bvalid_r = '1' and axi4_if_bready = '1') then
            bvalid_r <= '0';
          end if;
        end if;

        -- Read channels
        if (rd_fire = '1') then
          rvalid_r <= '1';
          if (axi4_if_araddr(4 downto 0) = "10100") then
            rdata_r <= (DATA_WIDTH - 1 downto 1 => '0') & done(to_integer(unsigned(axi4_if_araddr(TABLE_ENTRIES_PTRWIDTH + 4 downto 5))));
          else
            rdata_r <= (others => '0');
          end if;
        elsif (rvalid_r = '1' and axi4_if_rready = '1') then
          rvalid_r <= '0';
        end if;
      end if;
    end if;

  end process p_channel_state;

  -- This assumes, that mask and address match

  gen_write_select : for i in 0 to DMA_REQMASK_WIDTH - 1 generate
    if_write_select(i) <= to_stdlogic(wr_addr(4 downto 2) = std_logic_vector(to_unsigned(i, 3)));
  end generate gen_write_select;

end rtl;
