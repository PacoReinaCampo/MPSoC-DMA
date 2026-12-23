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
--              MPSoC-DMA Verification                                        --
--              Types Peripheral Model                        --
--              TileLink Bus Interface                        --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2018-2025 by the author(s)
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

-- Define DMA test data and transfer settings.
package peripheral_types_model_pkg is

  -- Reference data indexed by transfer position.

  type dma_word_array_t is array (0 to 3) of std_logic_vector(31 downto 0);

  -- Source data for the four-word transfer.
  constant DMA_TEST_WORDS : dma_word_array_t := ( 0 => x"11110001", 1 => x"22220002", 2 => x"33330003", 3 => x"44440004");

  -- Local and remote transfer parameters.

  type dma_transfer_cfg_t is record
    -- Local address, length, remote endpoint and transfer direction.
    laddr : std_logic_vector(31 downto 0);
    size  : std_logic_vector(31 downto 0);
    rtile : std_logic_vector(31 downto 0);
    raddr : std_logic_vector(31 downto 0);
    dir   : std_logic_vector(31 downto 0);
  end record;

  -- Transfer four words from local address zero to tile 1.
  constant DMA_DEFAULT_CFG : dma_transfer_cfg_t := (laddr => x"00000000", size  => x"00000004", rtile => x"00000001", raddr => x"00000020", dir   => x"00000000");

end package peripheral_types_model_pkg;
