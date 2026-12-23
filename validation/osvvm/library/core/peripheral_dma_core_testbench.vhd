library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.env.all;
  use std.textio.all;
  use work.peripheral_dma_vector_pkg.all;

library osvvm;
  use osvvm.CoveragePkg.all;
  use work.peripheral_dma_coverage_pkg.all;

-- Check DMA core behavior against the configured vector suite.

entity peripheral_dma_core_testbench is
end peripheral_dma_core_testbench;

-- Track completion and comparison coverage for the vector run.

architecture rtl of peripheral_dma_core_testbench is

  -- Number of selectable cores in the vector fixture.
  constant UNITS_UNDER_TEST : positive := 4;

  -- Clock and control signals for packed vector stimulus.
  signal clk         : std_logic := '0';
  signal request     : vector_t  := (0, 1, (others => '0'), (others => '0'), (others => '0'));
  signal reset       : std_logic;
  signal unit_select : std_logic_vector(2 downto 0);
  signal response    : vector_bits_t;
  signal observed    : vector_sample_t;

begin

  reset       <= '1' when request.reset = 1 else '0';
  unit_select <= std_logic_vector(to_unsigned(request.unit_id, unit_select'length));
  observed    <= (to_integer(unsigned(unit_select)), reset, request.stimulus, response);

  -- Connect the selected vector fields to the DMA fixture.
  u_dut : entity work.peripheral_dma_suite_design
    port map (clk, reset, unit_select, request.stimulus, response);

  -- Read successive vectors, drive the selected unit and compare enabled bits.
  p_run_suite : process

    file config_file : text open read_mode is "system.vectors";
    file vector_file : text;
    -- Track the current vector and progress through the file.
    variable input       : line;
    variable count       : positive;
    variable row         : vector_t;
    variable resets      : CovBinType(1 to 4) := (others => ONE_BIN(ONE_BIN'low));
    variable comparisons : CovBinType(1 to 4) := (others => ONE_BIN(ONE_BIN'low));

  begin

    readline(config_file, input);
    file_open(vector_file, input.all, read_mode);
    readline(vector_file, input);
    read(input, count);

    for unit_index in 1 to 4 loop

      resets(unit_index).BinVal(1)      := (unit_index, unit_index);
      comparisons(unit_index).BinVal(1) := (unit_index, unit_index);

    end loop;

    for index in 1 to count loop

      readline(vector_file, input);
      read_vector(input, row);
      validate_vector(row, index, UNITS_UNDER_TEST);
      request <= row;
      wait for 5 ns;

      -- Check the vector and selected unit at the DUT boundary.
      a_vector_input : assert observed.selected = row.unit_id and observed.stimulus = row.stimulus
        report "Incorrect vector at DUT input" severity failure;
      -- Compare only the bits enabled by the expected response mask.
      a_masked_response : assert (observed.response and row.mask) = (row.expected and row.mask)
        report "Vector " & integer'image(index) & " unit " & integer'image(observed.selected) &
               " saw " & to_hstring(observed.response) & ", expected " & to_hstring(row.expected)
        severity failure;

      if observed.reset = '1' then
        mark_bin(resets, observed.selected + 1);
      end if;

      if row.mask /= (row.mask'range => '0') then
        mark_bin(comparisons, observed.selected + 1);
      end if;

      clk <= '1';
      wait for 5 ns;
      clk <= '0';

    end loop;

    -- Reject extra vector rows beyond the planned count.
    a_suite_length : assert endfile(vector_file) report "Extra vectors in suite" severity failure;
    file_close(vector_file);
    -- Require all expected coverage bins before completion.
    a_reset_coverage : assert all_bins_covered(resets) report "Incomplete DMA reset coverage" severity failure;
    -- Require all expected coverage bins before completion.
    a_unit_coverage : assert all_bins_covered(comparisons) report "Incomplete DMA unit coverage" severity failure;
    report "DMA vectors PASS (" & integer'image(count) & ")" severity note;
    report "DMA suite PASS" severity note;
    finish;
    wait;

  end process p_run_suite;

end rtl;
