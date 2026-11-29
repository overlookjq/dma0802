import uvm_pkg::*;
`include "uvm_macros.svh"
class dma_reset_defaults_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_reset_defaults_sequence)
  function new(string n="dma_reset_defaults_sequence"); super.new(n); endfunction
  task check(uvm_reg r, uvm_reg_data_t exp); uvm_reg_data_t got; ral_read(r,got,"TC18"); if(got!==exp) `uvm_error("TC18",$sformatf("reset mismatch addr=0x%0h reg=%s expected=0x%08h actual=0x%08h",r.get_address(),r.get_name(),exp,got)); endtask
  task body();
    check(ral.dma_ver,32'h0002_0000); check(ral.dma_ctrl,0); check(ral.dma_int_sta,0); check(ral.dma_int_msk,0);
    for(int ch=0;ch<4;ch++) begin check(ral.ch_ctrl[ch],0);check(ral.src_addr[ch],0);check(ral.dst_addr[ch],0);check(ral.x_size[ch],0);check(ral.y_size[ch],1);check(ral.src_stride[ch],0);check(ral.dst_stride[ch],0);check(ral.status[ch],0);check(ral.int_sta[ch],0);check(ral.xfer_cnt[ch],0); end
  endtask
endclass
class dma_zero_ysize_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_zero_ysize_sequence)
  function new(string n="dma_zero_ysize_sequence"); super.new(n); endfunction
  task body();
    uvm_reg_data_t v; bit done,err;
    ral_write(ral.dma_ctrl,1); check_idle(0); ral_write(ral.src_addr[0],32'h1000); ral_write(ral.dst_addr[0],32'h2000); ral_write(ral.x_size[0],40); ral_write(ral.y_size[0],0); ral_write(ral.src_stride[0],40); ral_write(ral.dst_stride[0],40); configure_and_start(0,32'h301);
    wait_terminal(0,done,err); ral_read(ral.status[0],v,"TC15");
    if(v[0]||!v[2]||v[1]||v[7:4]!=4) `uvm_error("TC15",$sformatf("expected BUSY=0 ERR=1 DONE=0 CFG_ERR(4), got 0x%08h",v));
    clear_channel_status(0); ral_read(ral.status[0],v,"TC15"); if(v[2]) `uvm_error("TC15",$sformatf("ERR did not clear after W1C: 0x%08h",v));
  endtask
endclass
class dma_reset_defaults_test extends dma_base_test;
  `uvm_component_utils(dma_reset_defaults_test)
  function new(string n="dma_reset_defaults_test",uvm_component p=null);super.new(n,p);endfunction
  task run_phase(uvm_phase phase); dma_reset_defaults_sequence s; phase.raise_objection(this); dma_env_h.dma_sb.expect_dma_traffic=0; s=dma_reset_defaults_sequence::type_id::create("tc18");s.ral=dma_env_h.ral;s.start(dma_env_h.agent.sequencer);phase.drop_objection(this);endtask
endclass
class dma_zero_ysize_test extends dma_base_test;
  `uvm_component_utils(dma_zero_ysize_test)
  function new(string n="dma_zero_ysize_test",uvm_component p=null);super.new(n,p);endfunction
  task run_phase(uvm_phase phase); dma_zero_ysize_sequence s; phase.raise_objection(this); dma_env_h.dma_sb.expect_dma_traffic=0; s=dma_zero_ysize_sequence::type_id::create("tc15");s.ral=dma_env_h.ral;s.start(dma_env_h.agent.sequencer);phase.drop_objection(this);endtask
endclass
class dma_ral_mirror_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_ral_mirror_sequence)
  function new(string n="dma_ral_mirror_sequence"); super.new(n); endfunction
  task body();
    uvm_reg_data_t actual, mirror;
    bit done, err;

    // Test 1: no DUT read is permitted between this write and mirror sample.
    ral_write(ral.dma_int_msk, 32'h1, "RAL_MIRROR_RW");
    mirror = ral.dma_int_msk.mask.get_mirrored_value();
    `uvm_info("RAL_MIRROR_RW", $sformatf("after_write mirror=0x%08h", mirror), UVM_LOW)
    if (mirror != 32'h1) `uvm_error("RAL_MIRROR_RW", $sformatf("after_write mirror expected 1 got 0x%08h", mirror))
    ral_read(ral.dma_int_msk, actual, "RAL_MIRROR_RW");
    mirror = ral.dma_int_msk.mask.get_mirrored_value();
    `uvm_info("RAL_MIRROR_RW", $sformatf("after_read actual=0x%08h mirror=0x%08h", actual, mirror), UVM_LOW)
    if (actual != 32'h1 || mirror != 32'h1) `uvm_error("RAL_MIRROR_RW", $sformatf("read/mirror expected 1 actual=0x%08h mirror=0x%08h", actual, mirror))
    ral_write(ral.dma_int_msk, 32'h0, "RAL_MIRROR_RW");

    // Test 2: induce CFG_ERR, sample the hardware-updated W1C state, then
    // inspect predictor state immediately after the write and before any read.
    ral_write(ral.dma_ctrl, 32'h1); check_idle(0);
    ral_write(ral.src_addr[0], 32'h1000); ral_write(ral.dst_addr[0], 32'h2000);
    ral_write(ral.x_size[0], 40); ral_write(ral.y_size[0], 0);
    ral_write(ral.src_stride[0], 40); ral_write(ral.dst_stride[0], 40);
    configure_and_start(0, 32'h301); wait_terminal(0, done, err);
    // Preserve the existing setup-error status-observation contract before
    // beginning the INT_STA W1C mirror portion of this self-test.
    ral_read(ral.status[0], actual, "RAL_MIRROR_W1C");
    if (actual[0] || !actual[2] || actual[1] || actual[7:4] != 4)
      `uvm_error("RAL_MIRROR_W1C", $sformatf("expected CFG_ERR status, got 0x%08h", actual))
    ral_read(ral.int_sta[0], actual, "RAL_MIRROR_W1C");
    mirror = ral.int_sta[0].get_mirrored_value();
    `uvm_info("RAL_MIRROR_W1C", $sformatf("before_w1c mirror=0x%08h", mirror), UVM_LOW)
    if (!actual[1] || !mirror[1]) `uvm_error("RAL_MIRROR_W1C", $sformatf("ERR_INT must be 1 before W1C actual=0x%08h mirror=0x%08h", actual, mirror))
    `uvm_info("RAL_MIRROR_W1C", "write_data=0x00000003", UVM_LOW)
    ral_write(ral.int_sta[0], 32'h3, "RAL_MIRROR_W1C");
    mirror = ral.int_sta[0].get_mirrored_value();
    `uvm_info("RAL_MIRROR_W1C", $sformatf("immediately_after_w1c mirror=0x%08h", mirror), UVM_LOW)
    if (mirror[1:0] != 2'b00) `uvm_error("RAL_MIRROR_W1C", $sformatf("W1C predictor incorrectly retained/wrote bits: mirror=0x%08h", mirror))
    ral_read(ral.int_sta[0], actual, "RAL_MIRROR_W1C");
    mirror = ral.int_sta[0].get_mirrored_value();
    `uvm_info("RAL_MIRROR_W1C", $sformatf("after_read actual=0x%08h mirror=0x%08h", actual, mirror), UVM_LOW)
    if (actual[1:0] != 2'b00 || mirror[1:0] != 2'b00) `uvm_error("RAL_MIRROR_W1C", $sformatf("W1C clear mismatch actual=0x%08h mirror=0x%08h", actual, mirror))
  endtask
endclass

class dma_ral_mirror_test extends dma_base_test;
  `uvm_component_utils(dma_ral_mirror_test)
  function new(string n="dma_ral_mirror_test", uvm_component p=null); super.new(n,p); endfunction
  task run_phase(uvm_phase phase);
    dma_ral_mirror_sequence s;
    phase.raise_objection(this); dma_env_h.dma_sb.expect_dma_traffic=0;
    s=dma_ral_mirror_sequence::type_id::create("ral_mirror"); s.ral=dma_env_h.ral;
    s.start(dma_env_h.agent.sequencer); phase.drop_objection(this);
  endtask
endclass
