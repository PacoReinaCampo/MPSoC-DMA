// Drive the DMA vector suite and check samples using class-based components.
package peripheral_dma_classes_vector_pkg;
  import peripheral_dma_vector_data_pkg::*;

  // Apply transactions to the test interface and collect the resulting responses.
  class peripheral_vector_driver;
    // Virtual interface used to access the test signals.
    virtual peripheral_dma_vector_interface vif;

    // Initialize the vector driver instance.
    function new(
    // Virtual interface for access to the test signals.
                 virtual peripheral_dma_vector_interface vif);
      this.vif = vif;
    endfunction

    // Apply the selected vector to the test interface.
    task present(
    // Stimulus row for the next cycle.
                 dma_vector_t request);
      vif.present(request);
    endtask

    // Advance the vector interface to the next cycle.
    task advance();
      vif.next_cycle();
    endtask
  endclass

  // Pass observed transactions to the checking path.
  class peripheral_vector_monitor;
    // Virtual interface used to access the test signals.
    virtual peripheral_dma_vector_interface vif;

    // Initialize the vector monitor instance.
    function new(
    // Virtual interface for access to the test signals.
                 virtual peripheral_dma_vector_interface vif);
      this.vif = vif;
    endfunction

    // Sample the current interface response for checking.
    function dma_vector_sample_t observe();
      return vif.snapshot();
    endfunction
  endclass

  // Check completed transactions against expected results.
  class peripheral_vector_scoreboard;
    // State used to check completed transactions.
    int checked;
    bit [7:0] compared;

    // Check the sampled response against the expected vector under its comparison mask.
    function void compare(dma_vector_t request,  // Stimulus and expected result.
                          dma_vector_sample_t actual  // Observed vector response.
                            );
      if (request.index != actual.index || request.unit_id != actual.unit_id || request.reset != actual.reset ||
          request.stimulus !== actual.stimulus)
        $fatal(
          1,
          "Vector inputs differ: got %0d/%0d/%b/%h, expected %0d/%0d/%b/%h",
          actual.index,
          actual.unit_id,
          actual.reset,
          actual.stimulus,
          request.index,
          request.unit_id,
          request.reset,
          request.stimulus
        );
      if ((actual.response & request.mask) !== (request.expected & request.mask))
        $fatal(
          1,
          "Vector %0d unit %0d saw %h, expected %h, mask %h",
          request.index,
          request.unit_id,
          actual.response,
          request.expected,
          request.mask
        );
      if (request.mask != '0) compared[request.unit_id] = 1;
      checked++;
    endfunction

    // Verify the observed transaction count and coverage of the available units.
    function void verify(int count,  // Number of transfers to process.
                         int available_units  // Number of addressable test units.
                           );
      if (checked != count) $fatal(1, "Expected %0d vectors, got %0d", count, checked);
      for (int unit_id = 0; unit_id < available_units; unit_id++)
      if (!compared[unit_id]) $fatal(1, "No comparison for unit %0d", unit_id);
    endfunction
  endclass

  // Configure and run the test scenario.
  class peripheral_vector_test;
    // Verification components and their connections.
    peripheral_vector_driver driver;
    peripheral_vector_monitor monitor;
    peripheral_vector_scoreboard scoreboard;
    int available_units;

    // Initialize the vector test instance.
    function new(virtual peripheral_dma_vector_interface vif,  // Virtual interface to the design under test.
                 int available_units  // Number of addressable test units.
                   );
      this.available_units = available_units;
      driver               = new(vif);
      monitor              = new(vif);
      scoreboard           = new();
    endfunction

    // Run the test scenario through the verification environment.
    task run();
      // Vector file processing and row accounting.
      int          file_id;
      int          count;
      dma_vector_t request;

      open_vectors(file_id, count);
      for (int index = 1; index <= count; index++) begin
        read_vector(file_id, index, available_units, request);
        driver.present(request);
        scoreboard.compare(request, monitor.observe());
        driver.advance();
      end
      close_vectors(file_id, count);
      scoreboard.verify(count, available_units);
      $display("DMA vectors PASS (%0d)", count);
    endtask
  endclass

  // Configure and run the test scenario.
  class peripheral_dma_core_test extends peripheral_vector_test;
    // Initialize the DMA core test instance.
    function new(
    // Virtual interface for access to the test signals.
                 virtual peripheral_dma_vector_interface vif);
      super.new(vif, 4);
    endfunction
  endclass
endpackage
