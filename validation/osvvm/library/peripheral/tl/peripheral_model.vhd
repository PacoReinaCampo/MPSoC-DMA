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
--              OSVVM Peripheral Model                        --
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

library osvvm;
  use osvvm.CoveragePkg.all;

-- Define the DMA bus coverage model and sampling routines.
package peripheral_osvvm_model_pkg is

  -- Coverage bin indices for the test sequence.
  constant COV_BIN_MEM_INIT   : natural := 0;
  constant COV_BIN_DMA_CFG    : natural := 1;
  constant COV_BIN_DMA_DONE   : natural := 2;
  constant COV_BIN_MEM_VERIFY : natural := 3;

  -- OSVVM bins for the exercised bus operations.

  subtype bus_cov_bins_t is CovBinType(0 to 3);

  -- Initialize the target count and clear the hit count for each bin.

  function init_bus_cov return bus_cov_bins_t;
  -- Record a hit for the selected bus scenario.

  procedure mark_bus_bin (
    -- Update the hit count in the supplied coverage array.
    variable bins : inout bus_cov_bins_t;
    -- Coverage state or sample index for this operation.
    constant IDX : in natural
  );
  -- Check whether every required bus scenario has run.

  function all_bus_bins_covered (
    -- Coverage state or sample index for this operation.
    bins : bus_cov_bins_t
  ) return boolean;

end package peripheral_osvvm_model_pkg;

package body peripheral_osvvm_model_pkg is

  -- Initialize the target count and clear the hit count for each bin.

  function init_bus_cov return bus_cov_bins_t is

    -- Set up the initial bin contents before returning the array.
    variable res : bus_cov_bins_t;

  begin

    for i in res'range loop

      res(i) := (
                  BinVal  => (1 => (i, i)),
                  Action  => COV_COUNT,
                  Count   => 0,
                  AtLeast => 1,
                  Weight  => 1
                );

    end loop;

    return res;

  end function;

  -- Record a hit for the selected bus scenario.

  procedure mark_bus_bin (
    -- Update the hit count in the supplied coverage array.
    variable bins : inout bus_cov_bins_t;
    -- Coverage state or sample index for this operation.
    constant IDX : in natural
  ) is
  begin

    bins(IDX).Count := bins(IDX).Count + 1;

  end procedure;

  -- Check whether every required bus scenario has run.

  function all_bus_bins_covered (
    -- Coverage state or sample index for this operation.
    bins : bus_cov_bins_t
  ) return boolean is
  begin

    for i in bins'range loop

      if bins(i).Count < bins(i).AtLeast then
        return false;
      end if;

    end loop;

    return true;

  end function;

end package body peripheral_osvvm_model_pkg;
