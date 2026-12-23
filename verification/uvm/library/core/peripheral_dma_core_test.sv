`include "uvm_macros.svh"

// Run the DMA vector suite through the UVM sequence, driver, monitor and scoreboard.
package peripheral_dma_uvm_vector_pkg;
  import uvm_pkg::*;
  import peripheral_dma_vector_data_pkg::*;

  `uvm_analysis_imp_decl(_expected)
  `uvm_analysis_imp_decl(_observed)

  // Carry packed vector data through the UVM transaction path.
  class peripheral_vector_item extends uvm_sequence_item;
    `uvm_object_utils(peripheral_vector_item)
    // Stimulus and sampled result carried by a vector item.
    dma_vector_t vector_data;
    dma_vector_sample_t sampled_data;

    // Initialize the vector item instance.
    function new(
    // Object name passed to the UVM base class.
                 string name = "peripheral_vector_item");
      super.new(name);
    endfunction
  endclass

  // Supply the ordered transactions for the test scenario.
  class peripheral_vector_sequence extends uvm_sequence #(peripheral_vector_item);
    `uvm_object_utils(peripheral_vector_sequence)
    // Number of addressable units and vector accounting information.
    int available_units;
    int count;

    // Initialize the vector sequence instance.
    function new(
    // Object name passed to the UVM base class.
                 string name = "peripheral_vector_sequence");
      super.new(name);
    endfunction

    // Issue the ordered stimulus items for this sequence.
    task body();
      // Vector file processing and row accounting.
      int                    file_id;
      peripheral_vector_item item;
      dma_vector_t           row;

      open_vectors(file_id, count);
      for (int index = 1; index <= count; index++) begin
        read_vector(file_id, index, available_units, row);
        item = peripheral_vector_item::type_id::create("item");
        start_item(item);
        item.vector_data = row;
        finish_item(item);
      end
      close_vectors(file_id, count);
    endtask
  endclass

  // Arbitrate sequence items for the driver.
  class peripheral_vector_sequencer extends uvm_sequencer #(peripheral_vector_item);
    `uvm_component_utils(peripheral_vector_sequencer)

    // Initialize the vector sequencer instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
    endfunction
  endclass

  // Apply transactions to the test interface and collect the resulting responses.
  class peripheral_vector_driver extends uvm_driver #(peripheral_vector_item);
    `uvm_component_utils(peripheral_vector_driver)
    // Virtual interface used to access the test signals.
    virtual peripheral_dma_vector_interface vif;
    uvm_analysis_port #(peripheral_vector_item) expected;

    // Initialize the vector driver instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
      expected = new("expected", this);
    endfunction

    // Construct components and obtain the configuration needed by this component.
    function void build_phase(
    // Current UVM phase supplied by the scheduler.
                              uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual peripheral_dma_vector_interface)::get(this, "", "vif", vif))
        `uvm_fatal("DMA", "Vector driver interface is missing")
    endfunction

    // Drive each transaction on the bus interface.
    task run_phase(
    // Current UVM phase supplied by the scheduler.
                   uvm_phase phase);
      // Transaction used for this step of the test.
      peripheral_vector_item item;
      forever begin
        seq_item_port.get_next_item(item);
        expected.write(item);
        vif.present(item.vector_data);
        vif.sample = 1;
        #1ps;
        vif.sample = 0;
        vif.next_cycle();
        seq_item_port.item_done();
      end
    endtask
  endclass

  // Pass observed transactions to the checking path.
  class peripheral_vector_monitor extends uvm_monitor;
    `uvm_component_utils(peripheral_vector_monitor)
    // Virtual interface used to access the test signals.
    virtual peripheral_dma_vector_interface vif;
    uvm_analysis_port #(peripheral_vector_item) observed;

    // Initialize the vector monitor instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
      observed = new("observed", this);
    endfunction

    // Construct components and obtain the configuration needed by this component.
    function void build_phase(
    // Current UVM phase supplied by the scheduler.
                              uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual peripheral_dma_vector_interface)::get(this, "", "vif", vif))
        `uvm_fatal("DMA", "Vector monitor interface is missing")
    endfunction

    // Forward completed transactions for checking.
    task run_phase(
    // Current UVM phase supplied by the scheduler.
                   uvm_phase phase);
      // Transaction used for this step of the test.
      peripheral_vector_item item;
      forever begin
        @(posedge vif.sample);
        item              = peripheral_vector_item::type_id::create("observed_item");
        item.sampled_data = vif.snapshot();
        observed.write(item);
      end
    endtask
  endclass

  // Check completed transactions against expected results.
  class peripheral_vector_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(peripheral_vector_scoreboard)
    // State used to check completed transactions.
    uvm_analysis_imp_expected #(peripheral_vector_item, peripheral_vector_scoreboard) expected;
    uvm_analysis_imp_observed #(peripheral_vector_item, peripheral_vector_scoreboard) observed;
    dma_vector_t pending;
    bit awaiting_sample;
    bit [7:0] compared;
    int checked;
    int available_units;
    int planned;

    // Initialize the vector scoreboard instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
      expected = new("expected", this);
      observed = new("observed", this);
    endfunction

    // Record the expected vector for comparison.
    function void write_expected(
    // Vector item delivered by the analysis port.
                                 peripheral_vector_item item);
      if (awaiting_sample) `uvm_fatal("DMA", "Previous vector was not observed")
      pending         = item.vector_data;
      awaiting_sample = 1;
    endfunction

    // Accept an observed vector from the monitor.
    function void write_observed(
    // Vector item delivered by the analysis port.
                                 peripheral_vector_item item);
      // Response sample captured by the monitor.
      dma_vector_sample_t actual;

      actual = item.sampled_data;
      if (!awaiting_sample || pending.index != actual.index || pending.unit_id != actual.unit_id ||
          pending.reset != actual.reset || pending.stimulus !== actual.stimulus)
        `uvm_fatal("DMA", "Unexpected vector on the DUT interface")
      if ((actual.response & pending.mask) !== (pending.expected & pending.mask))
        `uvm_fatal("DMA", $sformatf(
                   "Vector %0d unit %0d saw %h, expected %h, mask %h",
                   pending.index,
                   pending.unit_id,
                   actual.response,
                   pending.expected,
                   pending.mask
                   ))
      if (pending.mask != '0) compared[pending.unit_id] = 1;
      checked++;
      awaiting_sample = 0;
    endfunction

    // Check the transaction totals at the end of the run.
    function void check_phase(
    // Current UVM phase supplied by the scheduler.
                              uvm_phase phase);
      super.check_phase(phase);
      if (awaiting_sample || planned == 0 || checked != planned)
        `uvm_fatal("DMA", $sformatf("Expected %0d vectors, got %0d", planned, checked))
      for (int unit_id = 0; unit_id < available_units; unit_id++)
      if (!compared[unit_id]) `uvm_fatal("DMA", $sformatf("No comparison for unit %0d", unit_id))
    endfunction
  endclass

  // Combine the driver, monitor and stimulus source for one verification interface.
  class peripheral_vector_agent extends uvm_agent;
    `uvm_component_utils(peripheral_vector_agent)
    // Verification components and their connections.
    peripheral_vector_sequencer sequencer;
    peripheral_vector_driver driver;
    peripheral_vector_monitor monitor;

    // Initialize the vector agent instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
    endfunction

    // Construct components and obtain the configuration needed by this component.
    function void build_phase(
    // Current UVM phase supplied by the scheduler.
                              uvm_phase phase);
      super.build_phase(phase);
      sequencer = peripheral_vector_sequencer::type_id::create("sequencer", this);
      driver    = peripheral_vector_driver::type_id::create("driver", this);
      monitor   = peripheral_vector_monitor::type_id::create("monitor", this);
    endfunction

    // Connect the verification components before transactions start.
    function void connect_phase(
    // Current UVM phase supplied by the scheduler.
                                uvm_phase phase);
      super.connect_phase(phase);
      driver.seq_item_port.connect(sequencer.seq_item_export);
    endfunction
  endclass

  // Connect the transaction agent to its scoreboard.
  class peripheral_vector_environment extends uvm_env;
    `uvm_component_utils(peripheral_vector_environment)
    // Verification components and their connections.
    peripheral_vector_agent agent;
    peripheral_vector_scoreboard scoreboard;

    // Initialize the vector environment instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
    endfunction

    // Construct components and obtain the configuration needed by this component.
    function void build_phase(
    // Current UVM phase supplied by the scheduler.
                              uvm_phase phase);
      super.build_phase(phase);
      agent      = peripheral_vector_agent::type_id::create("agent", this);
      scoreboard = peripheral_vector_scoreboard::type_id::create("scoreboard", this);
    endfunction

    // Connect the verification components before transactions start.
    function void connect_phase(
    // Current UVM phase supplied by the scheduler.
                                uvm_phase phase);
      super.connect_phase(phase);
      agent.driver.expected.connect(scoreboard.expected);
      agent.monitor.observed.connect(scoreboard.observed);
    endfunction
  endclass

  // Configure and run the test scenario.
  virtual class peripheral_vector_test extends uvm_test;
    // Verification components and their connections.
    peripheral_vector_environment environment;
    // Return the number of units addressable by the vector suite.
    pure virtual function int unit_count();

    // Initialize the vector test instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
    endfunction

    // Construct components and obtain the configuration needed by this component.
    function void build_phase(
    // Current UVM phase supplied by the scheduler.
                              uvm_phase phase);
      super.build_phase(phase);
      environment = peripheral_vector_environment::type_id::create("environment", this);
    endfunction

    // Run the test scenario through the verification environment.
    task run_phase(
    // Current UVM phase supplied by the scheduler.
                   uvm_phase phase);
      // Stimulus sequence for the vector run.
      peripheral_vector_sequence stimulus;
      phase.raise_objection(this);
      stimulus                               = peripheral_vector_sequence::type_id::create("stimulus");
      stimulus.available_units               = unit_count();
      environment.scoreboard.available_units = stimulus.available_units;
      stimulus.start(environment.agent.sequencer);
      environment.scoreboard.planned = stimulus.count;
      phase.drop_objection(this);
    endtask

    // Report the final result of the transaction checks.
    function void report_phase(
    // Current UVM phase supplied by the scheduler.
                               uvm_phase phase);
      super.report_phase(phase);
      $display("DMA vectors PASS (%0d)", environment.scoreboard.checked);
      $display("DMA suite PASS");
    endfunction
  endclass

  // Configure and run the test scenario.
  class peripheral_dma_core_test extends peripheral_vector_test;
    `uvm_component_utils(peripheral_dma_core_test)

    // Initialize the DMA core test instance.
    function new(input string name,  // UVM instance name.
                 input uvm_component parent  // Parent component in the UVM hierarchy.
                   );
      super.new(name, parent);
    endfunction

    // Return the number of units addressable by the vector suite.
    function int unit_count();
      return 4;
    endfunction
  endclass
endpackage
