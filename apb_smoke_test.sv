class apb_smoke_test extends apb_base_test;
  `uvm_component_utils(apb_smoke_test)

  function new(string name = "apb_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    apb_smoke_sequence #(12, 32) seq;
    phase.raise_objection(this);
    seq = apb_smoke_sequence #(12, 32)::type_id::create("seq");
    seq.start(env.agent.sequencer);
    phase.drop_objection(this);
  endtask
endclass
