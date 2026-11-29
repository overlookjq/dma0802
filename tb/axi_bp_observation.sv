typedef enum int unsigned {
  AXI_BP_AR,
  AXI_BP_AW,
  AXI_BP_W,
  AXI_BP_R,
  AXI_BP_B
} axi_bp_channel_e;

// One completed valid/ready stall episode observed passively by axi_monitor.
class axi_bp_observation extends uvm_object;
  `uvm_object_utils(axi_bp_observation)
  axi_bp_channel_e channel;
  int unsigned     stall_cycles;
  int unsigned     outstanding;

  function new(string name = "axi_bp_observation");
    super.new(name);
  endfunction
endclass
