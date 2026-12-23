`timescale 1ns / 1ps

// Define packed vector records and validate rows read from the test files.
package peripheral_dma_vector_data_pkg;
  // Input vector with expected response and comparison mask.
  typedef struct packed {
    // Vector position and selected unit.
    int index;
    int unit_id;
    bit reset;
    logic [95:0] stimulus;
    logic [95:0] expected;
    logic [95:0] mask;
  } dma_vector_t;

  // Captured stimulus and response for one selected unit.
  typedef struct packed {
    // Vector position and selected unit.
    int index;
    int unit_id;
    bit reset;
    logic [95:0] stimulus;
    logic [95:0] response;
  } dma_vector_sample_t;

  // Read the vector path and validate the declared row count.
  task automatic open_vectors(output int vector_file,  // Handle for the vector input file.
                              output int count  // Number of transfers to process.
                                );
    // Vector file processing and row accounting.
    int    config_file;
    int    fields;
    string vector_path;

    config_file = $fopen("system.vectors", "r");
    if (config_file == 0) $fatal(1, "Cannot open system.vectors");
    fields = $fscanf(config_file, "%s", vector_path);
    $fclose(config_file);
    if (fields != 1) $fatal(1, "Missing vector file path");

    vector_file = $fopen(vector_path, "r");
    if (vector_file == 0) $fatal(1, "Cannot open %s", vector_path);
    fields = $fscanf(vector_file, "%d", count);
    if (fields != 1 || count <= 0) $fatal(1, "Invalid vector count in %s", vector_path);
  endtask

  // Parse a stimulus row and validate the unit, reset and comparison fields.
  task automatic read_vector(input int file_id,  // Open vector file handle.
                             input int index,  // Position in the vector stream.
                             input int available_units,  // Number of addressable test units.
                             output dma_vector_t row  // Parsed vector fields.
                               );
    // Vector file processing and row accounting.
    int          fields;
    int          unit_id;
    int          reset;
    logic [95:0] stimulus;
    logic [95:0] expected;
    logic [95:0] mask;

    fields = $fscanf(file_id, "%d %d %h %h %h", unit_id, reset, stimulus, expected, mask);
    if (fields != 5 || unit_id < 0 || unit_id >= available_units || reset < 0 || reset > 1)
      $fatal(1, "Invalid vector %0d", index);
    if ($isunknown(mask) || $isunknown(expected & mask) || (mask == '0 && reset == 0))
      $fatal(1, "Invalid comparison mask or expected value in vector %0d", index);
    row = {index, unit_id, reset[0], stimulus, expected, mask};
  endtask

  // Reject non-whitespace data after the final vector and close the input file.
  task automatic close_vectors(input int file_id,  // Open vector file handle.
                               input int count  // Number of transfers to process.
                                 );
    // Character used to check for extra data after the last row.
    int trailing;

    trailing = $fgetc(file_id);
    while (trailing == 9 || trailing == 10 || trailing == 13 || trailing == 32) trailing = $fgetc(file_id);
    if (trailing != -1) $fatal(1, "Extra vectors after %0d rows", count);
    $fclose(file_id);
  endtask
endpackage

// Coordinate clock edges, vector stimulus and observation of the selected unit.
interface peripheral_dma_vector_interface;
  import peripheral_dma_vector_data_pkg::*;

  // Clock and reset for synchronous transfers.
  bit          clk;
  bit          rst = 1;
  bit          sample;
  int          index;
  logic [ 2:0] unit_id = 0;
  logic [95:0] stimulus = 0;
  // Packed result returned by the selected unit.
  wire  [95:0] response;

  // Apply the selected vector to the test interface.
  task automatic present(
  // Vector row containing the stimulus and unit index.
                         input dma_vector_t row);
    index    = row.index;
    unit_id  = row.unit_id[2:0];
    rst      = row.reset;
    stimulus = row.stimulus;
    #5;
  endtask

  // Pack the current stimulus and response into a sample for the scoreboard.
  function automatic dma_vector_sample_t snapshot();
    return {index, 29'b0, unit_id, rst, stimulus, response};
  endfunction

  // Advance the test clock to the next vector boundary.
  task automatic next_cycle;
    clk = 1;
    #5;
    clk = 0;
  endtask

  // Read the vector stream, drive each unit and check the masked responses.
  task automatic run_vectors(
  // Number of units available to the vector runner.
                             input int available_units);
    // Vector file processing and row accounting.
    int                vector_file;
    int                count;
    dma_vector_t       row;
    bit          [7:0] compared;

    compared = '0;
    open_vectors(vector_file, count);
    for (int row_index = 1; row_index <= count; row_index++) begin
      read_vector(vector_file, row_index, available_units, row);
      present(row);
      if ((response & row.mask) !== (row.expected & row.mask))
        $fatal(
          1,
          "Vector %0d unit %0d saw %h, expected %h, mask %h",
          row.index,
          row.unit_id,
          response,
          row.expected,
          row.mask
        );
      if (row.mask != '0) compared[row.unit_id] = 1;
      next_cycle();
    end
    close_vectors(vector_file, count);
    for (int unit_index = 0; unit_index < available_units; unit_index++)
      if (!compared[unit_index]) $fatal(1, "No comparison for unit %0d", unit_index);
    $display("DMA vectors PASS (%0d)", count);
  endtask
endinterface
