import uvm_pkg::*;
`include "uvm_macros.svh"

class dma_lifecycle_base_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_lifecycle_base_sequence)
  function new(string n="dma_lifecycle_base_sequence"); super.new(n); endfunction
  task start_ch0(uvm_reg_data_t src, uvm_reg_data_t dst, uvm_reg_data_t rows);
    ral_write(ral.src_addr[0],src); ral_write(ral.dst_addr[0],dst);
    ral_write(ral.x_size[0],64); ral_write(ral.y_size[0],rows);
    ral_write(ral.src_stride[0],64); ral_write(ral.dst_stride[0],64);
    check_idle(0); configure_and_start(0,32'h701); // CH_EN, both IRQ enables, BLEN=7
  endtask
  task expect_done(string id);
    bit done,err; wait_terminal(0,done,err);
    if (!done || err) `uvm_error(id,$sformatf("expected CH0 DONE, done=%0b err=%0b",done,err))
  endtask
  task expect_cleared(string id);
    uvm_reg_data_t s; clear_channel_status(0); ral_read(ral.status[0],s,id);
    if (s[2:0] != 0) `uvm_error(id,$sformatf("W1C did not clear CH0 status: 0x%08h",s))
  endtask
  task wait_busy_high(string id);
    uvm_reg_data_t s;
    for (int i=0;i<128;i++) begin ral_read(ral.status[0],s,id); if(s[0]) return; end
    `uvm_error(id,"CH0 BUSY never became visible after START")
  endtask
  task sample_xfer(string tag, uvm_reg_data_t expected);
    uvm_reg_data_t v; ral_read(ral.xfer_cnt[0],v,"XFER_CNT");
    `uvm_info("XFER_CNT",$sformatf("%s time=%0t value=%0d",tag,$time,v[15:0]),UVM_LOW)
    if(v[15:0] != expected[15:0]) `uvm_error("XFER_CNT",$sformatf("%s expected=%0d actual=%0d",tag,expected[15:0],v[15:0]))
  endtask
  // Directed observability helper only: resp_delay_cycles in this testcase
  // creates sufficient B-response spacing to sample every software-visible
  // completed-row count without making an adjacent-read timing rule global.
  task observe_xfer_progress(int unsigned transfer, int unsigned final_count);
    uvm_reg_data_t count_value, status_value;
    int unsigned previous;
    bit seen[5];
    previous = 0;
    for (int i = 0; i <= 4; i++) seen[i] = 1'b0;
    seen[0] = 1'b1;
    forever begin
      ral_read(ral.xfer_cnt[0], count_value, "DMA_XFER_CNT_PROGRESS");
      ral_read(ral.status[0], status_value, "DMA_XFER_CNT_PROGRESS");
      if (count_value[15:0] != previous) begin
        `uvm_info("DMA_XFER_CNT_PROGRESS", $sformatf(
          "transfer=%0d time=%0t old=%0d new=%0d", transfer, $time,
          previous, count_value[15:0]), UVM_LOW)
        previous = count_value[15:0];
      end
      if (count_value[15:0] <= final_count) seen[count_value[15:0]] = 1'b1;
      if (!status_value[0]) break;
    end
    // One final APB-visible sample covers the terminal value if BUSY
    // deasserted between the preceding count and status reads.
    ral_read(ral.xfer_cnt[0], count_value, "DMA_XFER_CNT_PROGRESS");
    if (count_value[15:0] != previous) begin
      `uvm_info("DMA_XFER_CNT_PROGRESS", $sformatf(
        "transfer=%0d time=%0t old=%0d new=%0d", transfer, $time,
        previous, count_value[15:0]), UVM_LOW)
    end
    if (count_value[15:0] <= final_count) seen[count_value[15:0]] = 1'b1;
    for (int i = 0; i <= final_count; i++)
      if (!seen[i]) `uvm_error("DMA_XFER_CNT_PROGRESS", $sformatf(
        "transfer=%0d did not observe software-visible XFER_CNT=%0d", transfer, i))
  endtask
endclass

class dma_b2b_sequence extends dma_lifecycle_base_sequence;
  `uvm_object_utils(dma_b2b_sequence)
  bit b3_normal_sweep;
  function new(string n="dma_b2b_sequence");super.new(n);endfunction

  // TC14 uses one retained CH0 configuration.  This task is deliberately
  // called only before the first START; the second transfer must not create
  // an APB safety window by touching data/configuration CSRs.
  task configure_tc14_ch0();
    ral_write(ral.src_addr[0],32'h0000_0000,"B2B_TC14");
    ral_write(ral.dst_addr[0],32'h0000_2000,"B2B_TC14");
    ral_write(ral.x_size[0],64,"B2B_TC14");
    ral_write(ral.y_size[0],2,"B2B_TC14");
    ral_write(ral.src_stride[0],64,"B2B_TC14");
    ral_write(ral.dst_stride[0],64,"B2B_TC14");
    check_idle(0);
    // CH_EN, DONE_IRQ_EN, ERR_IRQ_EN and BLEN=7; START is clear.
    ral_write(ral.ch_ctrl[0],32'h0000_0701,"B2B_TC14");
  endtask

  task start_tc14(int unsigned transfer);
    `uvm_info("B2B_TC14",$sformatf("transfer=%0d START_APB_BEGIN time=%0t",transfer,$time),UVM_LOW)
    ral_write(ral.ch_ctrl[0],32'h0000_0703,"B2B_TC14");
    `uvm_info("B2B_TC14",$sformatf("transfer=%0d START_APB_END time=%0t",transfer,$time),UVM_LOW)
  endtask

  task wait_tc14_done(int unsigned transfer);
    uvm_reg_data_t s;
    bit saw_busy;
    saw_busy = 0;
    for (int i=0; i<8192; i++) begin
      ral_read(ral.status[0],s,"B2B_TC14");
      if (s[0] && !saw_busy) begin
        saw_busy = 1;
        `uvm_info("B2B_TC14",$sformatf("transfer=%0d STATUS BUSY=1 time=%0t",transfer,$time),UVM_LOW)
      end
      if (!s[0] && (s[1] || s[2])) begin
        `uvm_info("B2B_TC14",$sformatf("transfer=%0d STATUS BUSY=0 DONE=%0b ERR=%0b time=%0t",transfer,s[1],s[2],$time),UVM_LOW)
        if (!saw_busy) `uvm_error("B2B_TC14",$sformatf("transfer=%0d completed without an APB-visible BUSY=1",transfer))
        if (!s[1] || s[2]) `uvm_error("B2B_TC14",$sformatf("transfer=%0d expected DONE without ERR, status=0x%08h",transfer,s))
        return;
      end
    end
    `uvm_error("B2B_TC14",$sformatf("transfer=%0d terminal poll timeout",transfer))
  endtask

  // B3 is a separate, normal-aperture mode of the existing B2B sequence.
  // Each transfer is fully complete and W1C-cleared before the next one is
  // configured.  The selected bases exercise legal address bits [12:3]
  // while keeping an eight-byte, 64-byte transfer inside both apertures.
  task run_b3_normal_transfer(
    int unsigned transfer,
    uvm_reg_data_t src,
    uvm_reg_data_t dst,
    uvm_reg_data_t ctrl
  );
    `uvm_info("B3_SWEEP_CFG", $sformatf(
      "transfer=%0d ch=0 src=0x%08h dst=0x%08h x=64 y=1 src_stride=64 dst_stride=64 blen=%0d done_irq=%0b err_irq=%0b",
      transfer, src, dst, ctrl[11:8], ctrl[4], ctrl[5]), UVM_LOW)
    ral_write(ral.src_addr[0],src,"B3_SWEEP");
    ral_write(ral.dst_addr[0],dst,"B3_SWEEP");
    ral_write(ral.x_size[0],64,"B3_SWEEP");
    ral_write(ral.y_size[0],1,"B3_SWEEP");
    ral_write(ral.src_stride[0],64,"B3_SWEEP");
    ral_write(ral.dst_stride[0],64,"B3_SWEEP");
    check_idle(0);
    ral_write(ral.ch_ctrl[0],ctrl,"B3_SWEEP");
    ral_write(ral.ch_ctrl[0],ctrl | 32'h2,"B3_SWEEP");
    wait_tc14_done(transfer);
    clear_channel_status(0);
    `uvm_info("B3_SWEEP_CFG", $sformatf(
      "transfer=%0d complete_w1c src_end=0x%08h dst_end=0x%08h",
      transfer, src + 32'd56, dst + 32'd56), UVM_LOW)
  endtask

  task body();
    time w1c_end_time;
    ral_write(ral.dma_ctrl,1,"B2B_TC14");
    if (b3_normal_sweep) begin
      // A -> B -> C -> D produces both directions on the selected legal
      // address/configuration bits without touching a DECERR scene.
      run_b3_normal_transfer(1,32'h0000_0000,32'h0000_2000,32'h0000_0711);
      run_b3_normal_transfer(2,32'h0000_0aa8,32'h0000_2aa8,32'h0000_0721);
      run_b3_normal_transfer(3,32'h0000_1550,32'h0000_3550,32'h0000_0731);
      run_b3_normal_transfer(4,32'h0000_1f80,32'h0000_3f80,32'h0000_0701);
      return;
    end
    configure_tc14_ch0();
    start_tc14(1);
    wait_tc14_done(1);

    `uvm_info("B2B_TC14",$sformatf("transfer=1 W1C_APB_BEGIN time=%0t",$time),UVM_LOW)
    clear_channel_status(0);
    w1c_end_time = $time;
    `uvm_info("B2B_TC14",$sformatf("transfer=1 W1C_APB_END time=%0t",w1c_end_time),UVM_LOW)

    // No STATUS read, data/configuration write, delay, or unrelated APB
    // transaction is permitted here.  The next APB transaction is START.
    `uvm_info("B2B_TC14",$sformatf("between_W1C_and_START other_APB_transactions=0 w1c_end=%0t next_start_begin=%0t",w1c_end_time,$time),UVM_LOW)
    start_tc14(2);
    wait_tc14_done(2);
    `uvm_info("B2B_TC14",$sformatf("transfer=2 W1C_APB_BEGIN time=%0t",$time),UVM_LOW)
    clear_channel_status(0);
    `uvm_info("B2B_TC14",$sformatf("transfer=2 W1C_APB_END time=%0t",$time),UVM_LOW)
  endtask
endclass

class dma_xfer_cnt_sequence extends dma_lifecycle_base_sequence;
  `uvm_object_utils(dma_xfer_cnt_sequence)
  function new(string n="dma_xfer_cnt_sequence");super.new(n);endfunction
  task body();
    ral_write(ral.dma_ctrl,1); sample_xfer("initial",0);
    start_ch0(32'h0,32'h2000,4); wait_busy_high("XFER_CNT"); sample_xfer("first_busy_before_first_B",0);
    observe_xfer_progress(1,4);
    expect_done("XFER_CNT_1"); sample_xfer("first_done",4); expect_cleared("XFER_CNT_1"); sample_xfer("first_after_w1c",4);
    start_ch0(32'h400,32'h2400,2); wait_busy_high("XFER_CNT"); sample_xfer("second_busy_reset",0);
    observe_xfer_progress(2,2);
    expect_done("XFER_CNT_2"); sample_xfer("second_done",2); expect_cleared("XFER_CNT_2");
  endtask
endclass

class dma_b2b_test extends dma_base_test;
 `uvm_component_utils(dma_b2b_test)
 function new(string n="dma_b2b_test",uvm_component p=null);super.new(n,p);endfunction
 task run_phase(uvm_phase phase);
   dma_b2b_sequence s;
   uvm_cmdline_processor clp;
   string value;
   int unsigned arq0,awq0;
   clp=uvm_cmdline_processor::get_inst();
   phase.raise_objection(this);
   s=dma_b2b_sequence::type_id::create("b2b");
   s.ral=dma_env_h.ral;
   s.b3_normal_sweep=clp.get_arg_value("+B3_NORMAL_SWEEP=",value) && (value=="1");
   arq0=dma_env_h.axi_ag.monitor.ar_addr_q.size();
   awq0=dma_env_h.axi_ag.monitor.aw_addr_q.size();
   s.start(dma_env_h.agent.sequencer);
   if (s.b3_normal_sweep) begin
     if ((dma_env_h.axi_ag.monitor.ar_addr_q.size()-arq0)!=4 ||
         (dma_env_h.axi_ag.monitor.aw_addr_q.size()-awq0)!=4)
       `uvm_error("B3_SWEEP_AXI","expected one AR and one AW for each of four legal transfers")
     for (int unsigned i=0;i<4;i++)
       `uvm_info("B3_SWEEP_AXI",$sformatf("transfer=%0d actual_AR=0x%08h actual_AW=0x%08h",i+1,dma_env_h.axi_ag.monitor.ar_addr_q[arq0+i],dma_env_h.axi_ag.monitor.aw_addr_q[awq0+i]),UVM_LOW)
   end
   phase.drop_objection(this);
 endtask
endclass
class dma_xfer_cnt_test extends dma_base_test;
 `uvm_component_utils(dma_xfer_cnt_test)
 function new(string n="dma_xfer_cnt_test",uvm_component p=null);super.new(n,p);endfunction
 virtual function void configure_axi(); axi_cfg.resp_delay_cycles=64; endfunction
 task run_phase(uvm_phase phase); dma_xfer_cnt_sequence s; phase.raise_objection(this);s=dma_xfer_cnt_sequence::type_id::create("xfer_cnt");s.ral=dma_env_h.ral;s.start(dma_env_h.agent.sequencer);phase.drop_objection(this);endtask
endclass
