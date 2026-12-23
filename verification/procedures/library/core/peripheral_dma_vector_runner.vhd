library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.textio.all;
  use work.peripheral_dma_vector_pkg.all;

-- Expose vector progress and completion to the testbench.

entity peripheral_dma_vector_runner is
  generic (
    -- Number of selectable units in the vector file.
    UNIT_COUNT : positive range 1 to 8
  );
  port (
    -- Vector counts and completion status.
    planned : out   natural := 0;
    checked : out   natural := 0;
    done    : out   boolean := false
  );
end peripheral_dma_vector_runner;

-- Drive the packed interface from the vector file selected by system.vectors.

architecture rtl of peripheral_dma_vector_runner is

  -- Clock and control signals for packed vector stimulus.
  signal clk      : std_logic                    := '0';
  signal rst      : std_logic                    := '1';
  signal unit_id  : std_logic_vector(2 downto 0) := "000";
  signal stimulus : vector_bits_t                := (others => '0');
  signal response : vector_bits_t;

begin

  -- Connect the selected vector fields to the DMA fixture.
  u_dut : entity work.peripheral_dma_suite_design
    port map (clk, rst, unit_id, stimulus, response);

  -- Read the configured suite and count the checked vectors.
  p_apply_vectors : process

    file config_file : text open read_mode is "system.vectors";
    file vector_file : text;
    -- Track the current vector and progress through the file.
    variable row      : line;
    variable count    : positive;
    variable current  : vector_t;
    variable compared : std_logic_vector(UNIT_COUNT - 1 downto 0) := (others => '0');

    -- Drive one vector and check the masked response before the clock edge.

    procedure apply_vector (
      -- Vector data and bounds for the current comparison.
      value : vector_t;
      index : positive
    ) is
    begin

      validate_vector(value, index, UNIT_COUNT);
      unit_id  <= std_logic_vector(to_unsigned(value.unit_id, unit_id'length));
      rst <= '1' when value.reset = 1 else '0';
      stimulus <= value.stimulus;
      wait for 5 ns;
      -- Compare only the bits enabled by the expected response mask.
      a_masked_response : assert (response and value.mask) = (value.expected and value.mask)
        report "Vector " & integer'image(index) & " unit " & integer'image(value.unit_id) &
               " saw " & to_hstring(response) & ", expected " & to_hstring(value.expected) &
               ", mask " & to_hstring(value.mask)
        severity failure;
      clk <= '1';
      wait for 5 ns;
      clk <= '0';

    end procedure;

  begin

    readline(config_file, row);
    file_open(vector_file, row.all, read_mode);
    readline(vector_file, row);
    read(row, count);
    planned <= count;

    for index in 1 to count loop

      readline(vector_file, row);
      read_vector(row, current);
      apply_vector(current, index);

      if current.mask /= (current.mask'range => '0') then
        compared(current.unit_id) := '1';
      end if;

      checked <= index;

    end loop;

    -- Reject extra vector rows beyond the planned count.
    a_suite_length : assert endfile(vector_file) report "Extra vectors in suite" severity failure;
    file_close(vector_file);

    for unit_index in compared'range loop

      -- Check the selected unit against the vector suite.
      a_unit_checked : assert compared(unit_index) = '1'
        report "No comparison for unit " & integer'image(unit_index) severity failure;

    end loop;

    report "DMA vectors PASS (" & integer'image(count) & ")" severity note;
    done <= true;
    wait;

  end process p_apply_vectors;

end rtl;
