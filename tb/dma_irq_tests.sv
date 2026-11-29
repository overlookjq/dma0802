import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;

class dma_error_cleanup_sequence extends apb_base_sequence #(APB_AW, APB_DW);
  `uvm_object_utils(dma_error_cleanup_sequence)
  bit [31:0] status_after_cleanup;
  function new(string name="dma_error_cleanup_sequence"); super.new(name); endfunction
  task body();
    apb_write(12'h120,32'h3);
    apb_read(12'h11c,status_after_cleanup);
  endtask
endclass

class dma_irq_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_irq_sequence)
  dma_irq_monitor irq_mon;
  axi_monitor #(AXI_IW,AXI_AW,AXI_DW) axi_mon;
  string mode;
  bit active[NUM_CH], completed[NUM_CH], errored[NUM_CH];
  function new(string name="dma_irq_sequence"); super.new(name); endfunction

  task configure_start(bit error_irq, bit masked);
    uvm_reg_data_t ctrl;
    ral_write(ral.dma_ctrl,32'h1,"IRQ_TEST");
    ral_write(ral.dma_int_msk,masked ? 32'h1 : 32'h0,"IRQ_TEST");
    ral_write(ral.src_addr[0],32'h0,"IRQ_TEST"); ral_write(ral.dst_addr[0],32'h2000,"IRQ_TEST");
    ral_write(ral.x_size[0],64,"IRQ_TEST"); ral_write(ral.y_size[0],2,"IRQ_TEST");
    ral_write(ral.src_stride[0],64,"IRQ_TEST"); ral_write(ral.dst_stride[0],64,"IRQ_TEST");
    ctrl = 32'h701 | (error_irq ? 32'h20 : 32'h10);
    ral_write(ral.ch_ctrl[0],ctrl,"IRQ_TEST");
    `uvm_info("IRQ_TEST",$sformatf("START time=%0t ctrl=0x%08h",$time,ctrl|32'h2),UVM_LOW)
    ral_write(ral.ch_ctrl[0],ctrl|32'h2,"IRQ_TEST");
    active[0] = 1;
  endtask

  task wait_irq(bit expect_ch, bit expect_top, string id);
    for (int i=0;i<64;i++) begin
      @(irq_mon.vif.monitor_cb);
      if (irq_mon.ch_irq_last[0] == expect_ch && irq_mon.irq_last == expect_top) begin
        `uvm_info("IRQ_TEST",$sformatf("%s irq observed time=%0t ch_irq=0x%0h irq=%0b",id,$time,irq_mon.ch_irq_last,irq_mon.irq_last),UVM_LOW)
        return;
      end
    end
    `uvm_error("IRQ_TEST",$sformatf("%s IRQ timeout expected ch0=%0b top=%0b last ch_irq=0x%0h irq=%0b",id,expect_ch,expect_top,irq_mon.ch_irq_last,irq_mon.irq_last))
  endtask

  task assert_no_new_requests(string id, int unsigned ar_before, int unsigned aw_before);
    repeat (8) @(irq_mon.vif.monitor_cb);
    if (axi_mon.ar_handshake_count != ar_before || axi_mon.aw_handshake_count != aw_before)
      `uvm_error("IRQ_TEST",$sformatf("%s saw post-terminal AR/AW: before=%0d/%0d after=%0d/%0d",id,ar_before,aw_before,axi_mon.ar_handshake_count,axi_mon.aw_handshake_count))
  endtask

  task check_terminal(bit is_error, string id);
    uvm_reg_data_t status, int_sta;
    bit done,err;
    wait_terminal(0,done,err);
    ral_read(ral.status[0],status,id); ral_read(ral.int_sta[0],int_sta,id);
    if (is_error) begin
      if (!err || done || status[7:4] != ((mode=="rd_error") ? 4'd1 : 4'd2) || !int_sta[1])
        `uvm_error("IRQ_TEST",$sformatf("%s bad error terminal status=0x%08h int_sta=0x%08h",id,status,int_sta));
      errored[0]=1;
    end else begin
      if (!done || err || !int_sta[0]) `uvm_error("IRQ_TEST",$sformatf("%s bad done terminal status=0x%08h int_sta=0x%08h",id,status,int_sta));
      completed[0]=1;
    end
  endtask

  task clear_and_check(string id, bit check_no_traffic);
    uvm_reg_data_t status;
    int unsigned ar_before,aw_before;
    ar_before=axi_mon.ar_handshake_count; aw_before=axi_mon.aw_handshake_count;
    ral_write(ral.int_sta[0],32'h3,id);
    wait_irq(0,0,$sformatf("%s_CLEAR",id));
    ral_read(ral.status[0],status,id);
    if (status[2:1] != 0) `uvm_error("IRQ_TEST",$sformatf("%s W1C did not clear STATUS, value=0x%08h",id,status));
    if (check_no_traffic) assert_no_new_requests(id,ar_before,aw_before);
  endtask

  task body();
    if (mode=="done" || mode=="clear") begin
      configure_start(0,0); check_terminal(0,mode); wait_irq(1,1,mode); clear_and_check(mode,(mode=="clear"));
    end else if (mode=="mask") begin
      configure_start(0,1); check_terminal(0,mode); wait_irq(1,0,mode);
      if (irq_mon.irq_ever_asserted) `uvm_error("IRQ_TEST","TC09 irq asserted despite DMA_INT_MSK[0]=1");
      clear_and_check(mode,0);
    end else if (mode=="rd_error" || mode=="wr_error") begin
      configure_start(1,0); check_terminal(1,mode); wait_irq(1,1,mode); clear_and_check(mode,1);
    end else `uvm_fatal("IRQ_TEST",$sformatf("Unsupported mode %s",mode))
  endtask
endclass

class dma_irq_test_base extends dma_base_test;
  string irq_mode;
  `uvm_component_utils(dma_irq_test_base)
  function new(string name="dma_irq_test_base",uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    dma_irq_sequence seq;
    phase.raise_objection(this);
    seq=dma_irq_sequence::type_id::create("irq_seq"); seq.ral=dma_env_h.ral;
    seq.irq_mon=dma_env_h.irq_monitor; seq.axi_mon=dma_env_h.axi_ag.monitor; seq.mode=irq_mode;
    seq.start(dma_env_h.agent.sequencer);
    dma_env_h.dma_sb.set_dma_results(seq.active,seq.completed,seq.errored);
    phase.drop_objection(this);
  endtask
endclass

class tc06_irq_done extends dma_irq_test_base;
  `uvm_component_utils(tc06_irq_done)
  function new(string name="tc06_irq_done",uvm_component parent=null); super.new(name,parent); irq_mode="done"; endfunction
endclass
class tc09_irq_mask extends dma_irq_test_base;
  `uvm_component_utils(tc09_irq_mask)
  function new(string name="tc09_irq_mask",uvm_component parent=null); super.new(name,parent); irq_mode="mask"; endfunction
endclass
class tc10_irq_clear extends dma_irq_test_base;
  `uvm_component_utils(tc10_irq_clear)
  function new(string name="tc10_irq_clear",uvm_component parent=null); super.new(name,parent); irq_mode="clear"; endfunction
endclass

class dma_irq_error_test_base extends tc_dma_error;
  string irq_kind;
  typedef axi_transaction #(AXI_IW, AXI_AW, AXI_DW) axi_tr_t;
  // Test-local passive copies of completed monitor observations.  These do
  // not feed a checker or alter BFM scheduling; they make TC07/08 evidence
  // inspectable after the deferred-W1C sequence returns.
  uvm_tlm_analysis_fifo #(axi_tr_t) observed_rd_fifo;
  uvm_tlm_analysis_fifo #(axi_tr_t) observed_wr_fifo;
  `uvm_component_utils(dma_irq_error_test_base)
  function new(string n="dma_irq_error_test_base",uvm_component p=null); super.new(n,p); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    err_irq_enable=1; mask_nonzero=0; config_stride_short=0; config_src_misaligned=0; config_dst_misaligned=0; config_xsize_misaligned=0; config_xsize_zero=0;
    axi_cfg.enable_memory_model=1;
    axi_cfg.inject_rresp_enable=(irq_kind=="read"); axi_cfg.inject_bresp_enable=(irq_kind=="write");
    axi_cfg.inject_rresp=axi_pkg::AXI_RESP_SLVERR; axi_cfg.inject_bresp=axi_pkg::AXI_RESP_SLVERR;
    axi_cfg.inject_rresp_id=0; axi_cfg.inject_rresp_beat=1; axi_cfg.inject_rresp_once=1;
    axi_cfg.inject_bresp_id=0; axi_cfg.inject_bresp_index=0; axi_cfg.inject_bresp_once=1;
    expected_error_code=(irq_kind=="read")?4'd1:4'd2;
    observed_rd_fifo = new("observed_rd_fifo", this);
    observed_wr_fifo = new("observed_wr_fifo", this);
  endfunction
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    axi_ag.act_rd.connect(observed_rd_fifo.analysis_export);
    axi_ag.act_wr.connect(observed_wr_fifo.analysis_export);
  endfunction
  task run_phase(uvm_phase phase);
    dma_expected_error_coverage_sequence s; dma_error_cleanup_sequence c; axi_tr_t tr;
    bit [31:0] ista,st; int unsigned ar,aw,slverr_count;
    phase.raise_objection(this); s=dma_expected_error_coverage_sequence::type_id::create("irq_err_seq");
    s.err_irq_enable=1; s.mask_nonzero=0; s.expected_error_code=expected_error_code; s.defer_w1c=1;
    s.transfer_x_size=64; s.transfer_burst_len=7;
    // Same RM/scoreboard lifecycle handoff as tc_dma_error.  The deferred
    // W1C changes only software observation timing, not error expectation.
    fork
      begin
        wait (error_env.setup_ref_model.started[0]);
        error_env.setup_ref_model.expected_err_code[0] = dma_err_code_e'(expected_error_code);
        error_env.setup_ref_model.err_code_valid[0] = 1'b1;
      end
    join_none
    s.start(error_env.agent.sequencer);
    error_env.setup_sb.set_dma_results(s.active, s.completed, s.errored);
    if(!s.error_observed || s.observed_err_code!=expected_error_code) `uvm_error("IRQ_ERROR",$sformatf("terminal mismatch observed=%0b code=%0d",s.error_observed,s.observed_err_code));
    ista=s.observed_int_status;
    if(!ista[1]) `uvm_error("IRQ_ERROR",$sformatf("pre-W1C INT_STA.ERR_INT not set: 0x%08h",ista));
    if(!error_env.irq_monitor.ch_irq_last[0] || !error_env.irq_monitor.irq_last)
      `uvm_error("IRQ_ERROR",$sformatf("pre-W1C IRQ absent: ch_irq=0x%0h irq=%0b",error_env.irq_monitor.ch_irq_last,error_env.irq_monitor.irq_last));
    `uvm_info("IRQ_ERROR",$sformatf("PRE_W1C status=0x%08h int_sta=0x%08h ch_irq=0x%0h irq=%0b",s.observed_status,ista,error_env.irq_monitor.ch_irq_last,error_env.irq_monitor.irq_last),UVM_LOW)
    if (irq_kind == "read") begin
      if (!observed_rd_fifo.try_get(tr)) begin
        `uvm_error("IRQ_ERROR", "TC07 has no completed monitored read burst before W1C")
      end else begin
        slverr_count = 0;
        foreach (tr.r_beat_q[i]) begin
          `uvm_info("IRQ_R_BEAT", $sformatf("beat=%0d rid=0x%0h data=0x%016h resp=%0d last=%0b", i, tr.id, tr.r_beat_q[i].rdata, tr.r_beat_q[i].rresp, tr.r_beat_q[i].rlast), UVM_LOW)
          if (tr.r_beat_q[i].rresp == axi_pkg::AXI_RESP_SLVERR) slverr_count++;
        end
        if (tr.r_beat_q.size() < 2 || tr.r_beat_q[0].rdata == '0 || tr.r_beat_q[0].rresp != axi_pkg::AXI_RESP_OKAY ||
            tr.r_beat_q[1].rdata == '0 || tr.r_beat_q[1].rresp != axi_pkg::AXI_RESP_SLVERR || slverr_count != 1)
          `uvm_error("IRQ_ERROR", $sformatf("TC07 R response evidence mismatch beats=%0d SLVERRs=%0d",tr.r_beat_q.size(),slverr_count))
      end
    end else begin
      if (!observed_wr_fifo.try_get(tr)) begin
        `uvm_error("IRQ_ERROR", "TC08 has no completed monitored write burst before W1C")
      end else begin
        `uvm_info("IRQ_B_RESP", $sformatf("aw_addr=0x%08h bid=0x%0h wbeats=%0d bresp=%0d",tr.addr,tr.id,tr.data.size(),tr.bresp), UVM_LOW)
        if (tr.bresp != axi_pkg::AXI_RESP_SLVERR)
          `uvm_error("IRQ_ERROR", $sformatf("TC08 expected one injected SLVERR, got BRESP=%0d",tr.bresp))
      end
    end
    ar=axi_ag.monitor.ar_handshake_count; aw=axi_ag.monitor.aw_handshake_count;
    `uvm_info("IRQ_ERROR",$sformatf("REQUEST_COUNT_AT_ERROR ar=%0d aw=%0d",ar,aw),UVM_LOW)
    repeat(4) @(error_env.irq_monitor.vif.monitor_cb);
    `uvm_info("IRQ_ERROR",$sformatf("REQUEST_COUNT_AFTER_WINDOW ar=%0d aw=%0d",axi_ag.monitor.ar_handshake_count,axi_ag.monitor.aw_handshake_count),UVM_LOW)
    if(ar!=axi_ag.monitor.ar_handshake_count || aw!=axi_ag.monitor.aw_handshake_count) `uvm_error("IRQ_ERROR","post-error AR/AW request observed");
    c=dma_error_cleanup_sequence::type_id::create("cleanup"); c.start(error_env.agent.sequencer);
    `uvm_info("IRQ_ERROR",$sformatf("W1C completed @%0t",$time),UVM_LOW)
    repeat(4) @(error_env.irq_monitor.vif.monitor_cb);
    `uvm_info("IRQ_ERROR",$sformatf("POST_W1C status=0x%08h ch_irq=0x%0h irq=%0b ar=%0d aw=%0d",c.status_after_cleanup,error_env.irq_monitor.ch_irq_last,error_env.irq_monitor.irq_last,axi_ag.monitor.ar_handshake_count,axi_ag.monitor.aw_handshake_count),UVM_LOW)
    if(c.status_after_cleanup[2] || error_env.irq_monitor.ch_irq_last[0] || error_env.irq_monitor.irq_last) `uvm_error("IRQ_ERROR","cleanup did not clear ERR/IRQ");
    phase.drop_objection(this);
  endtask
endclass
class tc07_irq_error_read extends dma_irq_error_test_base;
 `uvm_component_utils(tc07_irq_error_read)
 function new(string n="tc07_irq_error_read",uvm_component p=null);super.new(n,p);irq_kind="read";endfunction
endclass
class tc08_irq_error_write extends dma_irq_error_test_base;
 `uvm_component_utils(tc08_irq_error_write)
 function new(string n="tc08_irq_error_write",uvm_component p=null);super.new(n,p);irq_kind="write";endfunction
endclass
