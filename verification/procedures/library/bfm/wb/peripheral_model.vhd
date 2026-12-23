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
--              MPSoC-NoC Verification Template                               --
--              Procedures BFM Model Package & Reference                      --
--              WishBone B4 Bus Interface                                     --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2022-2025 by the author(s)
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
  use work.peripheral_wb_pkg.all;

-- Provide the Wishbone reference interface and test support.
package peripheral_types_model_pkg is

  component peripheral_types_model is
    generic (
      -- Number of addressable memory words.
      MEM_DEPTH : positive := 64
    );
    port (
      -- Clock, reset and Wishbone interface signals.
      wb_clk_i : in    std_logic;
      wb_rst_i : in    std_logic;

      -- Wishbone address, data and transfer qualifiers.
      wb_adr_i : in    std_logic_vector(WB_ADDR_WIDTH - 1 downto 0);
      wb_dat_i : in    std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
      wb_sel_i : in    std_logic_vector(WB_SEL_WIDTH - 1 downto 0);
      wb_we_i  : in    std_logic;
      wb_cyc_i : in    std_logic;
      wb_stb_i : in    std_logic;
      wb_cti_i : in    std_logic_vector(2 downto 0);
      wb_bte_i : in    std_logic_vector(1 downto 0);

      -- Wishbone read data, acknowledgment and error indications.
      wb_dat_o : out   std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
      wb_ack_o : out   std_logic;
      wb_err_o : out   std_logic;
      wb_rty_o : out   std_logic
    );
  end component peripheral_types_model;

  -- Compare the Wishbone DUT and reference outputs against the expected values.

  procedure check_wb_resp (
    -- Diagnostic context, observed responses and expected values.
    constant LABEL_S    : in string;
    constant DUT_ACK    : in std_logic;
    constant REF_ACK    : in std_logic;
    constant EXP_ACK    : in std_logic;
    constant DUT_ERR    : in std_logic;
    constant REF_ERR    : in std_logic;
    constant EXP_ERR    : in std_logic;
    constant CHECK_DATA : in boolean;
    constant DUT_DATA   : in std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    constant REF_DATA   : in std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    constant EXP_DATA   : in std_logic_vector(WB_DATA_WIDTH - 1 downto 0)
  );

end package peripheral_types_model_pkg;

package body peripheral_types_model_pkg is

  -- Compare the Wishbone DUT and reference outputs against the expected values.

  procedure check_wb_resp (
    -- Diagnostic context, observed responses and expected values.
    constant LABEL_S    : in string;
    constant DUT_ACK    : in std_logic;
    constant REF_ACK    : in std_logic;
    constant EXP_ACK    : in std_logic;
    constant DUT_ERR    : in std_logic;
    constant REF_ERR    : in std_logic;
    constant EXP_ERR    : in std_logic;
    constant CHECK_DATA : in boolean;
    constant DUT_DATA   : in std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    constant REF_DATA   : in std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    constant EXP_DATA   : in std_logic_vector(WB_DATA_WIDTH - 1 downto 0)
  ) is
  begin

    -- Compare ACK with the expected termination status.
    a_wb_ack_o : assert DUT_ACK = EXP_ACK and REF_ACK = EXP_ACK
      report "WB ack_o mismatch in " & LABEL_S severity failure;
    -- Check that the bus error indication matches the expected outcome.
    a_wb_err_o : assert DUT_ERR = EXP_ERR and REF_ERR = EXP_ERR
      report "WB err_o mismatch in " & LABEL_S severity failure;

    if CHECK_DATA and EXP_ERR = '0' then
      -- Compare the returned data when the transfer calls for a read.
      a_wb_dat_o : assert DUT_DATA = EXP_DATA and REF_DATA = EXP_DATA
        report "WB dat_o mismatch in " & LABEL_S &
               " dut=" & to_hstring(DUT_DATA) & " exp=" & to_hstring(EXP_DATA)
        severity failure;
    end if;

  end procedure;

end package body peripheral_types_model_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_wb_pkg.all;

-- Provide the Wishbone reference target for bus comparisons.

entity peripheral_types_model is
  generic (
    -- Number of addressable memory words.
    MEM_DEPTH : positive := 64
  );
  port (
    -- Clock, reset and Wishbone interface signals.
    wb_clk_i : in    std_logic;
    wb_rst_i : in    std_logic;

    -- Wishbone address, data and transfer qualifiers.
    wb_adr_i : in    std_logic_vector(WB_ADDR_WIDTH - 1 downto 0);
    wb_dat_i : in    std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    wb_sel_i : in    std_logic_vector(WB_SEL_WIDTH - 1 downto 0);
    wb_we_i  : in    std_logic;
    wb_cyc_i : in    std_logic;
    wb_stb_i : in    std_logic;
    wb_cti_i : in    std_logic_vector(2 downto 0);
    wb_bte_i : in    std_logic_vector(1 downto 0);

    -- Wishbone read data, acknowledgment and error indications.
    wb_dat_o : out   std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    wb_ack_o : out   std_logic;
    wb_err_o : out   std_logic;
    wb_rty_o : out   std_logic
  );
end entity peripheral_types_model;

-- Model the Wishbone target with word storage and protocol responses.

architecture behavioral of peripheral_types_model is

  -- Words indexed by the decoded bus address.

  type mem_t is array (0 to MEM_DEPTH - 1) of std_logic_vector(WB_DATA_WIDTH - 1 downto 0);

  -- Word storage and registered bus responses.
  signal memory  : mem_t                                        := (others => (others => '0'));
  signal dat_o_q : std_logic_vector(WB_DATA_WIDTH - 1 downto 0) := (others => '0');
  signal ack_o_q : std_logic                                    := '0';
  signal err_o_q : std_logic                                    := '0';

begin

  wb_dat_o <= dat_o_q;
  wb_ack_o <= ack_o_q;
  wb_err_o <= err_o_q;
  wb_rty_o <= '0';

  -- Decode bus accesses and update the memory and response registers.
  p_bus_memory : process (wb_clk_i, wb_rst_i)

    -- Decode the word index and assemble the selected byte lanes.
    variable idx      : integer range 0 to MEM_DEPTH - 1;
    variable addr_oob : boolean;
    variable word_v   : std_logic_vector(WB_DATA_WIDTH - 1 downto 0);

  begin

    if wb_rst_i = '1' then
      memory  <= (others => (others => '0'));
      dat_o_q <= (others => '0');
      ack_o_q <= '0';
      err_o_q <= '0';
    elsif rising_edge(wb_clk_i) then
      ack_o_q <= '0';
      err_o_q <= '0';
      if wb_cyc_i = '1' and wb_stb_i = '1' and ack_o_q = '0' and err_o_q = '0' then
        addr_oob := (wb_adr_i(WB_ADDR_WIDTH - 1 downto 8) /= x"000000");
        idx      := to_integer(unsigned(wb_adr_i(7 downto 2)));
        if addr_oob then
          err_o_q <= '1';
          dat_o_q <= (others => '0');
        else
          ack_o_q <= '1';
          if wb_we_i = '1' then
            word_v := memory(idx);

            for b in 0 to WB_SEL_WIDTH - 1 loop

              if wb_sel_i(b) = '1' then
                word_v(8 * b + 7 downto 8 * b) := wb_dat_i(8 * b + 7 downto 8 * b);
              end if;

            end loop;

            memory(idx) <= word_v;
          else
            dat_o_q <= memory(idx);
          end if;
        end if;
      end if;
    end if;

  end process p_bus_memory;

end architecture behavioral;
