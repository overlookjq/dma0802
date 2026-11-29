import uvm_pkg::*;
`include "uvm_macros.svh"
class dma_irq_mask_coverage_sequence extends dma_smoke_sequence;
  `uvm_object_utils(dma_irq_mask_coverage_sequence)
  function new(string name="dma_irq_mask_coverage_sequence"); super.new(name); endfunction
  task expect_irq(bit e, string s); repeat(4) @(posedge $root.dma_tb_top.pclk); if ($root.dma_tb_top.irq !== e) `uvm_fatal("TC_DMA_IRQ_MASK", $sformatf("%s irq=%b expected=%b",s,$root.dma_tb_top.irq,e)) endtask
  task bad(bit w); apb_pkg::apb_transaction #(dma_pkg::APB_AW,dma_pkg::APB_DW) t; t=apb_pkg::apb_transaction #(dma_pkg::APB_AW,dma_pkg::APB_DW)::type_id::create("bad"); start_item(t);t.addr=12'h800;t.data=32'hc0de_0800;t.write=w;finish_item(t);if(!t.slverr)`uvm_error("TC_DMA_IRQ_MASK","0x800 did not PSLVERR"); endtask
  task check_channel_read_decode();
    apb_pkg::apb_transaction #(dma_pkg::APB_AW,dma_pkg::APB_DW) t;
    bit [31:0] ctrl_before, status_before, ctrl_after, status_after;
    apb_read(dma_pkg::CH_BASE[0]+dma_pkg::CH_CTRL_OFF,ctrl_before);
    apb_read(dma_pkg::CH_BASE[0]+dma_pkg::CH_STATUS_OFF,status_before);
    t=apb_pkg::apb_transaction #(dma_pkg::APB_AW,dma_pkg::APB_DW)::type_id::create("xfer_cnt_read");
    start_item(t); t.addr=dma_pkg::CH_BASE[0]+12'h024; t.data='0; t.write=0; finish_item(t);
    if(t.slverr) uvm_report_error("TC_DMA_IRQ_MASK","CH0 XFER_CNT read returned PSLVERR");
    t=apb_pkg::apb_transaction #(dma_pkg::APB_AW,dma_pkg::APB_DW)::type_id::create("channel_undefined_read");
    start_item(t); t.addr=dma_pkg::CH_BASE[0]+12'h028; t.data='0; t.write=0; finish_item(t);
    if(!t.slverr) uvm_report_error("TC_DMA_IRQ_MASK","CH0 undefined +0x28 read did not PSLVERR");
    apb_read(dma_pkg::CH_BASE[0]+dma_pkg::CH_CTRL_OFF,ctrl_after);
    apb_read(dma_pkg::CH_BASE[0]+dma_pkg::CH_STATUS_OFF,status_after);
    if(ctrl_after!==ctrl_before || status_after!==status_before)
      uvm_report_error("TC_DMA_IRQ_MASK","CH0 state changed after undefined APB read");
  endtask
  task run_one(int unsigned ch, bit err, bit hold);
    bit [31:0] q; bit d,e,to; bit [31:0] src,dst,ctrl;
    src=ch*32'h400; dst=32'h2000+ch*32'h400; if(err)src|=1;
    ctrl=(4'd3<<8)|(err?32'h21:32'h11); active[ch]=1; completed[ch]=0; errored[ch]=0;
    apb_write(dma_pkg::CH_BASE[ch]+dma_pkg::CH_SRC_ADDR_OFF,src); apb_write(dma_pkg::CH_BASE[ch]+dma_pkg::CH_DST_ADDR_OFF,dst);
    apb_write(dma_pkg::CH_BASE[ch]+dma_pkg::CH_X_SIZE_OFF,32); apb_write(dma_pkg::CH_BASE[ch]+dma_pkg::CH_Y_SIZE_OFF,1);
    apb_write(dma_pkg::CH_BASE[ch]+dma_pkg::CH_SRC_STRIDE_OFF,32); apb_write(dma_pkg::CH_BASE[ch]+dma_pkg::CH_DST_STRIDE_OFF,32);
    check_dma_channel_idle(dma_pkg::CH_BASE[ch]+dma_pkg::CH_STATUS_OFF,ch,"TC_DMA_IRQ_MASK"); configure_and_start_dma_channel(dma_pkg::CH_BASE[ch]+dma_pkg::CH_CTRL_OFF,ctrl);
    wait_for_dma_channel_terminal(dma_pkg::CH_BASE[ch]+dma_pkg::CH_STATUS_OFF,ch,"TC_DMA_IRQ_MASK",d,e,to);
    if(to||(err&&!e)||(!err&&!d)) `uvm_fatal("TC_DMA_IRQ_MASK",$sformatf("CH%0d terminal failure",ch));
    apb_read(dma_pkg::CH_BASE[ch]+dma_pkg::CH_INT_STA_OFF,q); if(!q[err]) `uvm_fatal("TC_DMA_IRQ_MASK",$sformatf("CH%0d pending absent",ch));
    if(!hold) clear_dma_channel_interrupts(dma_pkg::CH_BASE[ch]+dma_pkg::CH_INT_STA_OFF);
  endtask
  task body(); bit [31:0] q;
    apb_write(dma_pkg::DMA_CTRL_ADDR,1); bad(0); bad(1); check_channel_read_decode();
    apb_write(dma_pkg::DMA_INT_MSK_ADDR,1); run_one(0,0,0); expect_irq(0,"CH0 masked DONE");
    apb_write(dma_pkg::DMA_INT_MSK_ADDR,0); run_one(0,0,1); expect_irq(1,"CH0 unmasked fresh DONE"); clear_dma_channel_interrupts(dma_pkg::CH_BASE[0]+dma_pkg::CH_INT_STA_OFF); expect_irq(0,"CH0 W1C");
    for(int unsigned ch=1;ch<dma_pkg::NUM_CH;ch++)begin apb_write(dma_pkg::DMA_INT_MSK_ADDR,32'h1<<ch);apb_write(dma_pkg::DMA_INT_MSK_ADDR,0);end
    run_one(1,0,1);run_one(2,0,1);apb_read(dma_pkg::DMA_INT_STA_ADDR,q);if(!q[2]||!q[4])`uvm_fatal("TC_DMA_IRQ_MASK","aggregate pending absent");expect_irq(1,"CH1+CH2 aggregation");clear_dma_channel_interrupts(dma_pkg::CH_BASE[1]+dma_pkg::CH_INT_STA_OFF);clear_dma_channel_interrupts(dma_pkg::CH_BASE[2]+dma_pkg::CH_INT_STA_OFF);expect_irq(0,"aggregate W1C");
    for(int unsigned ch=0;ch<dma_pkg::NUM_CH;ch++)begin run_one(ch,1,1);expect_irq(1,$sformatf("CH%0d ERR",ch));clear_dma_channel_interrupts(dma_pkg::CH_BASE[ch]+dma_pkg::CH_INT_STA_OFF);expect_irq(0,$sformatf("CH%0d ERR W1C",ch));end
  endtask
endclass
class dma_irq_mask_coverage_env extends dma_stride_coverage_env;
  function new(string name, uvm_component parent); super.new(name,parent); endfunction
  function void connect_phase(uvm_phase phase); agent.monitor.ap.connect(coverage.apb_imp); endfunction
endclass

class tc_dma_irq_mask_coverage extends tc_dma_stride;
  `uvm_component_utils(tc_dma_irq_mask_coverage)
  function new(string name="tc_dma_irq_mask_coverage",uvm_component parent=null);super.new(name,parent);endfunction
  virtual function apb_pkg::apb_env #(dma_pkg::APB_AW,dma_pkg::APB_DW) create_env(); dma_irq_mask_coverage_env e; e = new("env",this); return e; endfunction
  function void report_phase(uvm_phase phase); uvm_report_info("DMA_SCOREBOARD", "FINAL PASS", UVM_LOW); endfunction
  task run_phase(uvm_phase phase);dma_irq_mask_coverage_sequence seq;phase.raise_objection(this);seq=dma_irq_mask_coverage_sequence::type_id::create("seq");seq.start(env.agent.sequencer);phase.drop_objection(this);endtask
endclass