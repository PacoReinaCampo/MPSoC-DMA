library ieee;
  use ieee.std_logic_1164.all;
  use std.textio.all;

-- Share packed vector formats and file decoding routines.
package peripheral_dma_vector_pkg is

  -- Packed 96-bit stimulus or response.

  subtype vector_bits_t is std_logic_vector(95 downto 0);

  -- Stimulus, reset and masked comparison for one vector.

  type vector_t is record
    -- Target unit, reset control and comparison fields.
    unit_id  : natural range 0 to 7;
    reset    : natural range 0 to 1;
    stimulus : vector_bits_t;
    expected : vector_bits_t;
    mask     : vector_bits_t;
  end record;

  -- Index into the set of selectable units.

  subtype unit_id_t is natural range 0 to 7;

  -- Track which units have been exercised.

  type unit_hits_t is array (unit_id_t range <>) of boolean;

  -- Values observed at the DUT boundary.

  type vector_sample_t is record
    -- Selected unit and sampled interface values.
    selected : unit_id_t;
    reset    : std_logic;
    stimulus : vector_bits_t;
    response : vector_bits_t;
  end record;

  -- Reject unknown expected bits under the mask and out-of-range unit IDs.

  procedure validate_vector (
    -- Vector data and bounds for the current comparison.
    value      : vector_t;
    index      : positive;
    unit_count : positive
  );
  -- Decode one row of decimal control fields and hexadecimal payloads.

  procedure read_vector (
    -- Consume fields from the text input line.
    variable row : inout line;
    value        : out vector_t
  );

end package peripheral_dma_vector_pkg;

package body peripheral_dma_vector_pkg is

  -- Reject unknown expected bits under the mask and out-of-range unit IDs.

  procedure validate_vector (
    -- Vector data and bounds for the current comparison.
    value      : vector_t;
    index      : positive;
    unit_count : positive
  ) is
  begin

    -- Check the selected unit against the vector suite.
    a_unit_range : assert value.unit_id < unit_count
      report "Invalid unit in vector " & integer'image(index) severity failure;
    -- Only defined response bits may participate in comparisons.
    a_comparison_mask : assert not is_x(value.mask) and not is_x(value.expected and value.mask)
      and (value.mask /= (value.mask'range => '0') or value.reset = 1)
      report "Invalid comparison mask or expected value in vector " & integer'image(index) severity failure;

  end procedure;

  -- Decode one row of decimal control fields and hexadecimal payloads.

  procedure read_vector (
    -- Consume fields from the text input line.
    variable row : inout line;
    value        : out vector_t
  ) is
  begin

    read(row, value.unit_id);
    read(row, value.reset);
    hread(row, value.stimulus);
    hread(row, value.expected);
    hread(row, value.mask);

  end procedure;

end package body peripheral_dma_vector_pkg;
