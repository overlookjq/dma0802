// One passive observation of the delay from a completed W burst to BVALID.
class axi_wresp_latency_observation extends uvm_object;
  `uvm_object_utils(axi_wresp_latency_observation)
  int unsigned latency_cycles;
  int unsigned outstanding;
  axi_resp_e  response;

  function new(string name = "axi_wresp_latency_observation");
    super.new(name);
  endfunction
endclass
