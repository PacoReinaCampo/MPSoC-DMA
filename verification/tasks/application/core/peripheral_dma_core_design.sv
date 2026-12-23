// Route the selected unit and its stimulus to the core vector harness.
module peripheral_dma_suite_design (
  // Clock and reset for synchronous transfers.
  input  wire        clk,
  input  wire        rst,
  input  wire [ 2:0] unit_id,
  input  wire [95:0] stimulus,
  output wire [95:0] response
);
  // Connect the design under test to the stimulus and response paths.
  peripheral_dma_vector_design u_dut (
    .clk     (clk),
    .rst     (rst),
    .unit_id (unit_id),
    .stimulus(stimulus),
    .response(response)
  );
endmodule
