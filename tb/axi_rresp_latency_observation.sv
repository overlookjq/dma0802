// Passive monitor observation of read-response timing.  The monitor computes
// timing and publishes one first-response or inter-beat sample at a time.
class axi_rresp_latency_observation extends uvm_object;
  `uvm_object_utils(axi_rresp_latency_observation)
  int unsigned first_latency_cycles;
  int unsigned interbeat_gap_cycles;
  int unsigned outstanding;
  bit          is_multi_beat;
  bit          sample_first_latency;
  bit          sample_interbeat_gap;

  function new(string name = "axi_rresp_latency_observation");
    super.new(name);
  endfunction
endclass
