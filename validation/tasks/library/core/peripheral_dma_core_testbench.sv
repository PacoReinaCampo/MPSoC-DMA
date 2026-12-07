`timescale 1ns/1ps

module peripheral_dma_core_testbench;

  peripheral_dma_vector_interface vif ();
  peripheral_dma_suite_design dut (
    .clk     (vif.clk),
    .rst     (vif.rst),
    .unit_id (vif.unit_id),
    .stimulus(vif.stimulus),
    .response(vif.response)
  );

  initial begin
    vif.run_vectors(4);
    $display("DMA suite PASS");
    $finish;
  end
endmodule
