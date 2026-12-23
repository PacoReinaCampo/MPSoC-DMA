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
--              WishBone Bus Interface                                        --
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

-- Buffer network flits until a complete packet is available.

entity peripheral_dma_packet_buffer is
  generic (
    -- Data path widths and transfer configuration.
    DATA_WIDTH : integer   := 32;
    FLIT_WIDTH : integer   := DATA_WIDTH + 2;
    FIFO_DEPTH : integer   := 16;
    SIZE_WIDTH : integer   := integer(ceil(log2(real(17))));
    READY      : std_logic := '0';
    BUSY       : std_logic := '1'
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- Input flit with ready and valid flow control.
    in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    in_valid : in    std_logic;
    in_ready : out   std_logic;

    -- Buffered flit and output handshake.
    out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
    out_valid : out   std_logic;
    out_ready : in    std_logic;

    -- Buffered packet length.
    out_size : out   std_logic_vector(SIZE_WIDTH - 1 downto 0)
  );
end peripheral_dma_packet_buffer;

-- Track occupied slots and packet boundaries alongside the payload.

architecture rtl of peripheral_dma_packet_buffer is

  -- Flit storage indexed by buffer position.

  type flit_buffer_t is array (FIFO_DEPTH - 1 downto 0) of std_logic_vector(FLIT_WIDTH - 1 downto 0);

  -- Signals for fifo
  signal fifo_data      : flit_buffer_t;  -- actual fifo
  signal fifo_write_ptr : std_logic_vector(FIFO_DEPTH downto 0);

  -- Packet boundaries stored alongside the flits.
  signal last_flits : std_logic_vector(FIFO_DEPTH downto 0);

  -- Packet availability after a terminal flit has arrived.
  signal full_packet : std_logic;
  signal pop         : std_logic;
  signal push        : std_logic;

  -- Type bits from the incoming flit.
  signal in_flit_type : std_logic_vector(1 downto 0);

  -- End marker for single-flit and multi-flit packets.
  signal in_is_last : std_logic;

  -- Mask of flit slots currently occupied.
  signal valid_flits : std_logic_vector(FIFO_DEPTH - 1 downto 0);

  -- Packet length reported at the buffer output.
  signal s     : std_logic_vector(SIZE_WIDTH - 1 downto 0);
  signal found : std_logic;

  -- Reduce the input vector to a single OR result.

  function reduce_or (
    -- Vector to reduce over its declared range.
    reduce_or_in : std_logic_vector
  ) return std_logic is

    -- Accumulate the reduction over the input range.
    variable reduce_or_out : std_logic := '0';

  begin

    for i in reduce_or_in'range loop

      reduce_or_out := reduce_or_out or reduce_or_in(i);

    end loop;

    return reduce_or_out;

  end reduce_or;

begin

  in_flit_type <= in_flit(FLIT_WIDTH - 1 downto FLIT_WIDTH - 2);

  in_is_last <= to_stdlogic(in_flit_type = FLIT_TYPE_LAST) or
                to_stdlogic(in_flit_type = FLIT_TYPE_SINGLE);

  -- Convert the write pointer into a mask of occupied flit slots.
  p_valid_flits : process (fifo_write_ptr)

    -- Occupied slots derived from the one-hot pointer.
    variable valid_flits_v : std_logic_vector(FIFO_DEPTH - 1 downto 0);

  begin

    -- Set first element
    valid_flits_v(FIFO_DEPTH - 1) := fifo_write_ptr(FIFO_DEPTH);

    for i in FIFO_DEPTH - 2 downto 0 loop

      valid_flits_v(i) := fifo_write_ptr(i + 1) or valid_flits_v(i + 1);

    end loop;

    valid_flits <= valid_flits_v;

  end process p_valid_flits;

  full_packet <= reduce_or(last_flits(FIFO_DEPTH - 1 downto 0) and valid_flits);

  pop  <= full_packet and out_ready;
  push <= in_valid and not fifo_write_ptr(FIFO_DEPTH);

  out_flit  <= fifo_data(0);
  out_valid <= full_packet;

  in_ready <= not fifo_write_ptr(FIFO_DEPTH);

  -- Locate the first packet boundary in the buffered flits.
  p_packet_length : process (last_flits)

    -- Position of the first matching packet terminator.
    variable s_v     : std_logic_vector(SIZE_WIDTH - 1 downto 0);
    variable found_v : std_logic;

  begin

    s_v     := (others => '0');
    found_v := '0';

    for k in 0 to FIFO_DEPTH - 1 loop

      if (last_flits(k) = '1' and found_v = '0') then
        s_v     := std_logic_vector(to_unsigned(1 + k, SIZE_WIDTH));
        found_v := '1';
      end if;

    end loop;

    s        <= s_v;
    found    <= found_v;
    out_size <= s_v;

  end process p_packet_length;

  -- Track occupied slots on pushes and pops, returning to empty on reset.
  p_write_pointer : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        fifo_write_ptr <= std_logic_vector(to_unsigned(1, FIFO_DEPTH + 1));
      elsif (push = '1' and pop = '0') then
        fifo_write_ptr <= std_logic_vector(unsigned(fifo_write_ptr) sll 1);
      elsif (push = '0' and pop = '1') then
        fifo_write_ptr <= std_logic_vector(unsigned(fifo_write_ptr) srl 1);
      end if;
    end if;

  end process p_write_pointer;

  -- Shift consumed flits out and track packet boundaries on accepted input.
  p_shift_flits : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        last_flits <= (others => '0');
      else

        for i in 0 to FIFO_DEPTH - 2 loop

          if (pop = '1') then
            if (push = '1' and fifo_write_ptr(i + 1) = '1') then
              fifo_data(i)  <= in_flit;
              last_flits(i) <= in_is_last;
            else
              fifo_data(i)  <= fifo_data(i + 1);
              last_flits(i) <= last_flits(i + 1);
            end if;
          elsif (push = '1' and fifo_write_ptr(i) = '1') then
            fifo_data(i)  <= in_flit;
            last_flits(i) <= in_is_last;
          end if;

        end loop;

        -- for (i=0;i<FIFO_DEPTH-1;i=i+1)
        -- Handle last element
        if (pop = '1' and push = '1' and fifo_write_ptr(FIFO_DEPTH) = '1') then
          fifo_data(FIFO_DEPTH - 1)  <= in_flit;
          last_flits(FIFO_DEPTH - 1) <= in_is_last;
        elsif (push = '1' and fifo_write_ptr(FIFO_DEPTH - 1) = '1') then
          fifo_data(FIFO_DEPTH - 1)  <= in_flit;
          last_flits(FIFO_DEPTH - 1) <= in_is_last;
        end if;
      end if;
    end if;

  end process p_shift_flits;

end rtl;
