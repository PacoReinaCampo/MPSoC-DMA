use std.env.all;

entity peripheral_dma_core_testbench is
end peripheral_dma_core_testbench;

architecture rtl of peripheral_dma_core_testbench is
  signal planned, checked : natural;
  signal done : boolean;
begin
  runner : entity work.peripheral_dma_vector_runner
    generic map (unit_count => 4)
    port map (planned, checked, done);

  monitor : process
  begin
    wait until done;
    assert checked = planned report "Incomplete DMA vector suite" severity failure;
    report "DMA suite PASS" severity note;
    finish;
    wait;
  end process;
end rtl;
