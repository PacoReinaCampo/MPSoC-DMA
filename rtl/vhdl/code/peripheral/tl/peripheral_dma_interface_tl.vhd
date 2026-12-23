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
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_tl_pkg.all;

-- Expose DMA descriptor programming and status over TileLink.

entity peripheral_dma_interface_tl is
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

    -- TileLink UL Channel A (Slave Request)
    tl_if_a_opcode  : in    std_logic_vector(2 downto 0);
    tl_if_a_param   : in    std_logic_vector(2 downto 0);
    tl_if_a_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    tl_if_a_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    tl_if_a_address : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    tl_if_a_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
    tl_if_a_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_if_a_corrupt : in    std_logic;
    tl_if_a_valid   : in    std_logic;
    tl_if_a_ready   : out   std_logic;

    -- TileLink UL Channel D (Slave Response)
    tl_if_d_opcode  : out   std_logic_vector(2 downto 0);
    tl_if_d_param   : out   std_logic_vector(2 downto 0);
    tl_if_d_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    tl_if_d_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    tl_if_d_sink    : out   std_logic;
    tl_if_d_denied  : out   std_logic;
    tl_if_d_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_if_d_corrupt : out   std_logic;
    tl_if_d_valid   : out   std_logic;
    tl_if_d_ready   : in    std_logic;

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
end peripheral_dma_interface_tl;

-- Decode the request table address and generate per-field write enables.

architecture rtl of peripheral_dma_interface_tl is

  -- Internal request readiness for the TileLink A channel.
  signal tl_if_a_ready_sgn : std_logic;
  signal a_fire            : std_logic;
  signal is_write          : std_logic;
  signal is_read           : std_logic;

  -- Registered D-channel response and its validity.
  signal d_valid_r  : std_logic;
  signal d_opcode_r : std_logic_vector(2 downto 0);
  signal d_size_r   : std_logic_vector(TL_SZW - 1 downto 0);
  signal d_source_r : std_logic_vector(TL_SRCW - 1 downto 0);
  signal d_data_r   : std_logic_vector(DATA_WIDTH - 1 downto 0);

  -- Request table index for the status access.
  signal if_valid_pos_sgn : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);

begin

  tl_if_a_ready_sgn <= not d_valid_r;
  tl_if_a_ready     <= tl_if_a_ready_sgn;
  a_fire            <= tl_if_a_valid and tl_if_a_ready_sgn;
  is_write          <= to_stdlogic(tl_if_a_opcode = TL_A_PUT_FULL_DATA) or to_stdlogic(tl_if_a_opcode = TL_A_PUT_PARTIAL_DATA);
  is_read           <= to_stdlogic(tl_if_a_opcode = TL_A_GET);

  if_write_req <= '0' & tl_if_a_data(DMA_REQFIELD_LADDR_WIDTH - 1 downto 0) &
                  tl_if_a_data(DMA_REQFIELD_SIZE_WIDTH - 1 downto 0) &
                  tl_if_a_data(DMA_REQFIELD_RTILE_WIDTH - 1 downto 0) &
                  tl_if_a_data(DMA_REQFIELD_RADDR_WIDTH - 1 downto 0) &
                  tl_if_a_data(0);

  if_write_pos <= tl_if_a_address(TABLE_ENTRIES_PTRWIDTH + 4 downto 5);
  if_write_en  <= a_fire and is_write;

  if_valid_pos_sgn <= tl_if_a_address(TABLE_ENTRIES_PTRWIDTH + 4 downto 5);
  if_valid_pos     <= if_valid_pos_sgn;
  if_valid_en      <= a_fire and is_write and to_stdlogic(tl_if_a_address(4 downto 0) = "10100");
  if_validrd_en    <= a_fire and is_read and to_stdlogic(tl_if_a_address(4 downto 0) = "10100");
  if_valid_set     <= is_write or (not is_write and not done(to_integer(unsigned(if_valid_pos_sgn))));

  tl_if_d_opcode  <= d_opcode_r;
  tl_if_d_param   <= "000";
  tl_if_d_size    <= d_size_r;
  tl_if_d_source  <= d_source_r;
  tl_if_d_sink    <= '0';
  tl_if_d_denied  <= '0';
  tl_if_d_data    <= d_data_r;
  tl_if_d_corrupt <= '0';
  tl_if_d_valid   <= d_valid_r;

  -- Hold the TileLink response until the D-channel handshake.
  p_response_channel : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        d_valid_r  <= '0';
        d_opcode_r <= TL_D_ACCESS_ACK;
        d_size_r   <= TL_SIZE_WORD;
        d_source_r <= (others => '0');
        d_data_r   <= (others => '0');
      else
        if (a_fire = '1') then
          d_valid_r <= '1';
          if (is_write = '1') then
            d_opcode_r <= TL_D_ACCESS_ACK;
          else
            d_opcode_r <= TL_D_ACCESS_ACK_DATA;
          end if;
          d_size_r   <= tl_if_a_size;
          d_source_r <= tl_if_a_source;
          if (is_read = '1' and tl_if_a_address(4 downto 0) = "10100") then
            d_data_r <= (DATA_WIDTH - 1 downto 1 => '0') & done(to_integer(unsigned(if_valid_pos_sgn)));
          else
            d_data_r <= (others => '0');
          end if;
        elsif (d_valid_r = '1' and tl_if_d_ready = '1') then
          d_valid_r <= '0';
        end if;
      end if;
    end if;

  end process p_response_channel;

  -- This assumes, that mask and address match

  gen_write_select : for i in 0 to DMA_REQMASK_WIDTH - 1 generate
    if_write_select(i) <= to_stdlogic(tl_if_a_address(4 downto 2) = std_logic_vector(to_unsigned(i, 3)));
  end generate gen_write_select;

end rtl;
