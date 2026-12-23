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
--              AMBA4 APB4 Bus Interface                                      --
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
  use work.peripheral_apb4_pkg.all;

-- Provide the APB4 reference interface and test support.
package peripheral_types_model_pkg is

  component peripheral_types_model is
    generic (
      -- Number of addressable memory words.
      MEM_DEPTH : positive := 64
    );
    port (
      -- Clock, reset and APB4 interface signals.
      pclk    : in    std_logic;
      presetn : in    std_logic;

      -- APB4 request address, attributes and data.
      paddr   : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
      pprot   : in    std_logic_vector(2 downto 0);
      psel    : in    std_logic;
      penable : in    std_logic;
      pwrite  : in    std_logic;
      pwdata  : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
      pstrb   : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);

      -- APB4 response and completion signals.
      pready  : out   std_logic;
      prdata  : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
      pslverr : out   std_logic
    );
  end component peripheral_types_model;

  -- Compare the APB4 DUT and reference outputs against the expected values.

  procedure check_apb4_word (
    -- Diagnostic context, observed responses and expected values.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant REF_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant EXP_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant DUT_ERR : in std_logic;
    constant REF_ERR : in std_logic;
    constant EXP_ERR : in std_logic
  );

end package peripheral_types_model_pkg;

package body peripheral_types_model_pkg is

  -- Compare the APB4 DUT and reference outputs against the expected values.

  procedure check_apb4_word (
    -- Diagnostic context, observed responses and expected values.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant REF_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant EXP_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant DUT_ERR : in std_logic;
    constant REF_ERR : in std_logic;
    constant EXP_ERR : in std_logic
  ) is
  begin

    -- Compare PSLVERR against the expected transfer status.
    a_apb4_pslverr : assert DUT_ERR = EXP_ERR and REF_ERR = EXP_ERR
      report "APB4 pslverr mismatch in " & LABEL_S severity failure;

    if EXP_ERR = PSLVERR_OKAY then
      -- Compare APB read data on both targets.
      a_apb4_prdata : assert DUT_VAL = EXP_VAL and REF_VAL = EXP_VAL
        report "APB4 prdata mismatch in " & LABEL_S &
               " dut=" & to_hstring(DUT_VAL) & " exp=" & to_hstring(EXP_VAL)
        severity failure;
    end if;

  end procedure;

end package body peripheral_types_model_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_apb4_pkg.all;

-- Provide the APB4 reference target for bus comparisons.

entity peripheral_types_model is
  generic (
    -- Number of addressable memory words.
    MEM_DEPTH : positive := 64
  );
  port (
    -- Clock, reset and APB4 interface signals.
    pclk    : in    std_logic;
    presetn : in    std_logic;

    -- APB4 request address, attributes and data.
    paddr   : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
    pprot   : in    std_logic_vector(2 downto 0);
    psel    : in    std_logic;
    penable : in    std_logic;
    pwrite  : in    std_logic;
    pwdata  : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
    pstrb   : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);

    -- APB4 response and completion signals.
    pready  : out   std_logic;
    prdata  : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
    pslverr : out   std_logic
  );
end entity peripheral_types_model;

-- Model the APB4 target with word storage and protocol responses.

architecture behavioral of peripheral_types_model is

  -- Words indexed by the decoded bus address.

  type mem_t is array (0 to MEM_DEPTH - 1) of std_logic_vector(PDATA_SIZE - 1 downto 0);

  -- Word storage and registered bus responses.
  signal memory    : mem_t                                     := (others => (others => '0'));
  signal pready_q  : std_logic                                 := '0';
  signal prdata_q  : std_logic_vector(PDATA_SIZE - 1 downto 0) := (others => '0');
  signal pslverr_q : std_logic                                 := PSLVERR_OKAY;

begin

  pready  <= pready_q;
  prdata  <= prdata_q;
  pslverr <= pslverr_q;

  -- Decode bus accesses and update the memory and response registers.
  p_bus_memory : process (pclk, presetn)

    -- Decode the word index and assemble the selected byte lanes.
    variable idx      : integer range 0 to MEM_DEPTH - 1;
    variable addr_oob : boolean;
    variable word_v   : std_logic_vector(PDATA_SIZE - 1 downto 0);

  begin

    if presetn = '0' then
      memory    <= (others => (others => '0'));
      pready_q  <= '0';
      prdata_q  <= (others => '0');
      pslverr_q <= PSLVERR_OKAY;
    elsif rising_edge(pclk) then
      addr_oob := (paddr(PADDR_SIZE - 1 downto 8) /= x"000000");
      idx      := to_integer(unsigned(paddr(7 downto 2)));
      if psel = '1' and penable = '0' then
        -- APB4 SETUP phase
        pready_q <= '1';
        if addr_oob then
          pslverr_q <= PSLVERR_ERROR;
          if pwrite = '0' then
            prdata_q <= (others => '0');
          end if;
        else
          pslverr_q <= PSLVERR_OKAY;
          if pwrite = '0' then
            prdata_q <= memory(idx);
          end if;
        end if;
      elsif psel = '1' and penable = '1' and pready_q = '1' then
        -- APB4 ACCESS phase
        if pwrite = '1' and not addr_oob then
          word_v := memory(idx);

          for b in 0 to PSTRB_SIZE - 1 loop

            if pstrb(b) = '1' then
              word_v(8 * b + 7 downto 8 * b) := pwdata(8 * b + 7 downto 8 * b);
            end if;

          end loop;

          memory(idx) <= word_v;
        end if;
        pready_q  <= '0';
        pslverr_q <= PSLVERR_OKAY;
      else
        pready_q  <= '0';
        pslverr_q <= PSLVERR_OKAY;
      end if;
    end if;

  end process p_bus_memory;

end architecture behavioral;
