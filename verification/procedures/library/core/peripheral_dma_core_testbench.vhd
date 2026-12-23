use std.env.all;

-- Check DMA core behavior against the configured vector suite.

entity peripheral_dma_core_testbench is
end peripheral_dma_core_testbench;

-- Track completion and comparison coverage for the vector run.

architecture rtl of peripheral_dma_core_testbench is

  -- Vector counts and completion status.
  signal planned : natural;
  signal checked : natural;
  signal done    : boolean;

begin

  -- Report suite progress to the completion monitor.
  u_runner : entity work.peripheral_dma_vector_runner
    generic map (UNIT_COUNT => 4)
    port map (planned, checked, done);

  -- Check the final comparison count when the runner completes.
  p_monitor : process
  begin

    wait until done;
    -- Require every planned vector to have run.
    a_vector_count : assert checked = planned report "Incomplete DMA vector suite" severity failure;
    report "DMA suite PASS" severity note;
    finish;
    wait;

  end process p_monitor;

end rtl;
