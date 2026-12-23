`timescale 1ns / 1ps

// Connect the vector runner to the DMA core suite and report completion.
module peripheral_dma_core_testbench;

  // Share the packed stimulus and response vectors with the test.
  peripheral_dma_vector_interface u_vectors ();
  // Connect the design under test to the stimulus and response paths.
  peripheral_dma_suite_design u_dut (
    .clk     (u_vectors.clk),
    .rst     (u_vectors.rst),
    .unit_id (u_vectors.unit_id),
    .stimulus(u_vectors.stimulus),
    .response(u_vectors.response)
  );

  import uvm_pkg::*;
  import peripheral_dma_uvm_vector_pkg::*;

  // Start the test once the simulation begins.
  initial begin : p_run_test
    // Factory handle used to select the core test by name.
    uvm_object_wrapper test_type;
    test_type = peripheral_dma_core_test::get_type();
    uvm_config_db#(virtual peripheral_dma_vector_interface)::set(null, "uvm_test_top.*", "vif", u_vectors);
    run_test(test_type.get_type_name());
  end
endmodule
