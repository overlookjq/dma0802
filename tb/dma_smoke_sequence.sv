import uvm_pkg::*;
`include "uvm_macros.svh"
import apb_pkg::*;
import axi_pkg::*;

class dma_smoke_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_smoke_sequence)
  int unsigned active_channel_count=1, x_bytes=40, y_rows=2, burst_len_value=3, terminal_poll_budget=8192;
  int signed stride_value=64, src_stride_value=64, dst_stride_value=64;
  bit use_independent_strides=0;
  bit [31:0] src_base=32'h0, dst_base=32'h2000;
  bit done_irq_enable=0, err_irq_enable=0, defer_w1c=0, tc01_acceptance=0, tc03_acceptance=0;
  bit negative_source_stride=0, force_4kb_boundary=0;
  bit active[dma_pkg::NUM_CH], completed[dma_pkg::NUM_CH], errored[dma_pkg::NUM_CH];
  axi_monitor #(AXI_IW,AXI_AW,AXI_DW) axi_mon;
  dma_irq_monitor irq_mon;
  function new(string name="dma_smoke_sequence"); super.new(name); endfunction
  task tc01_err(string m); `uvm_error("TC01",m) endtask
  task wait_tc01_irq(bit ch, bit top, string stage);
    for(int i=0;i<64;i++) begin
      @(irq_mon.vif.monitor_cb);
      if(irq_mon.ch_irq_last[0]==ch && irq_mon.irq_last==top) begin
        `uvm_info("TC01_IRQ",$sformatf("%s ch_irq=0x%0h irq=%0b",stage,irq_mon.ch_irq_last,irq_mon.irq_last),UVM_LOW)
        return;
      end
    end
    tc01_err($sformatf("%s IRQ timeout ch_irq=0x%0h irq=%0b",stage,irq_mon.ch_irq_last,irq_mon.irq_last));
  endtask
  task tc01_terminal(int unsigned ar0,aw0,r0,w0,b0);
    uvm_reg_data_t st,ista;
    int unsigned ar,aw,r,w,b;
    wait_tc01_irq(1,1,"PRE_W1C");
    ral_read(ral.status[0],st,"TC01"); ral_read(ral.int_sta[0],ista,"TC01");
    ar=axi_mon.ar_handshake_count-ar0; aw=axi_mon.aw_handshake_count-aw0;
    r=axi_mon.r_handshake_count-r0; w=axi_mon.w_handshake_count-w0; b=axi_mon.b_handshake_count-b0;
    `uvm_info("TC01_AXI",$sformatf("delta AR/AW/R/W/B=%0d/%0d/%0d/%0d/%0d AR(id=%0d addr=0x%08h len=%0d) AW(id=%0d addr=0x%08h len=%0d)",ar,aw,r,w,b,axi_mon.last_arid,axi_mon.last_araddr,axi_mon.last_arlen,axi_mon.last_awid,axi_mon.last_awaddr,axi_mon.last_awlen),UVM_LOW)
    `uvm_info("TC01_STATUS",$sformatf("PRE_W1C status=0x%08h int_sta=0x%08h ch_irq=0x%0h irq=%0b",st,ista,irq_mon.ch_irq_last,irq_mon.irq_last),UVM_LOW)
    if(ar!=1||aw!=1||r!=8||w!=8||b!=1) tc01_err("handshake delta expected 1/1/8/8/1");
    if(axi_mon.last_arid!=0||axi_mon.last_araddr!=32'h1000||axi_mon.last_arlen!=7) tc01_err("AR expected ID=0 ADDR=0x1000 LEN=7");
    if(axi_mon.last_awid!=0||axi_mon.last_awaddr!=32'h2000||axi_mon.last_awlen!=7) tc01_err("AW expected ID=0 ADDR=0x2000 LEN=7");
    if(st[2:0]!=3'b010) tc01_err($sformatf("bad terminal STATUS=0x%08h",st));
    if(!ista[0]||!irq_mon.ch_irq_last[0]||!irq_mon.irq_last) tc01_err("DONE_INT/ch_irq_o[0]/irq_o absent before W1C");
  endtask
  task tc01_w1c();
    uvm_reg_data_t st,ista;
    clear_channel_status(0); wait_tc01_irq(0,0,"POST_W1C");
    ral_read(ral.status[0],st,"TC01"); ral_read(ral.int_sta[0],ista,"TC01");
    `uvm_info("TC01_STATUS",$sformatf("POST_W1C status=0x%08h int_sta=0x%08h ch_irq=0x%0h irq=%0b",st,ista,irq_mon.ch_irq_last,irq_mon.irq_last),UVM_LOW)
    if(st[2:1]!=0||ista[1:0]!=0||irq_mon.ch_irq_last[0]||irq_mon.irq_last) tc01_err("W1C did not clear STATUS/INT_STA/ch_irq_o/irq_o");
  endtask
  task tc03_terminal(int unsigned ar0,aw0,r0,w0,b0,arq0,awq0,rl0,wl0,ws0);
    uvm_reg_data_t st,xcnt;
    bit [31:0] ar_addr[4] = '{32'h0,32'h80,32'h100,32'h180};
    bit [31:0] aw_addr[4] = '{32'h2000,32'h2080,32'h2100,32'h2180};
    `uvm_info("TC03_AXI",$sformatf("delta AR/AW/R/W/B=%0d/%0d/%0d/%0d/%0d",axi_mon.ar_handshake_count-ar0,axi_mon.aw_handshake_count-aw0,axi_mon.r_handshake_count-r0,axi_mon.w_handshake_count-w0,axi_mon.b_handshake_count-b0),UVM_LOW)
    if(axi_mon.ar_handshake_count-ar0!=4||axi_mon.aw_handshake_count-aw0!=4||axi_mon.r_handshake_count-r0!=64||axi_mon.w_handshake_count-w0!=64||axi_mon.b_handshake_count-b0!=4) tc01_err("TC03 incorrect AR/AW/R/W/B handshake counts");
    if(axi_mon.r_last_handshake_count-rl0!=4||axi_mon.w_last_handshake_count-wl0!=4||axi_mon.w_nonfull_strb_count-ws0!=0) tc01_err("TC03 RLAST/WLAST/WSTRB acceptance failed");
    for(int i=0;i<4;i++) begin
      `uvm_info("TC03_AXI",$sformatf("AR#%0d id=%0d addr=0x%08h len=%0d size=%0d burst=%0d; AW#%0d id=%0d addr=0x%08h len=%0d size=%0d burst=%0d",i+1,axi_mon.ar_id_q[arq0+i],axi_mon.ar_addr_q[arq0+i],axi_mon.ar_len_q[arq0+i],axi_mon.ar_size_q[arq0+i],axi_mon.ar_burst_q[arq0+i],i+1,axi_mon.aw_id_q[awq0+i],axi_mon.aw_addr_q[awq0+i],axi_mon.aw_len_q[awq0+i],axi_mon.aw_size_q[awq0+i],axi_mon.aw_burst_q[awq0+i]),UVM_LOW)
      if(axi_mon.ar_id_q[arq0+i]!=0||axi_mon.ar_addr_q[arq0+i]!=ar_addr[i]||axi_mon.ar_len_q[arq0+i]!=15||axi_mon.ar_size_q[arq0+i]!=3||axi_mon.ar_burst_q[arq0+i]!=1) tc01_err($sformatf("TC03 bad AR burst %0d",i+1));
      if(axi_mon.aw_id_q[awq0+i]!=0||axi_mon.aw_addr_q[awq0+i]!=aw_addr[i]||axi_mon.aw_len_q[awq0+i]!=15||axi_mon.aw_size_q[awq0+i]!=3||axi_mon.aw_burst_q[awq0+i]!=1) tc01_err($sformatf("TC03 bad AW burst %0d",i+1));
    end
    ral_read(ral.status[0],st,"TC03"); ral_read(ral.xfer_cnt[0],xcnt,"TC03");

    `uvm_info("TC03_STATUS",$sformatf("terminal status=0x%08h xfer_cnt=0x%08h",st,xcnt),UVM_LOW)
    if(st[7:0]!=8'h02||xcnt[15:0]!=1) tc01_err("TC03 terminal STATUS/XFER_CNT failed");
  endtask
  task body();
    bit[31:0] src,dst,ctrl;
    int unsigned ar0,aw0,r0,w0,b0,arq0,awq0,rl0,wl0,ws0;
    if(active_channel_count==0||active_channel_count>dma_pkg::NUM_CH) `uvm_fatal("DMA_SEQUENCE","active_channel_count must be 1..NUM_CH")
    if((x_bytes%8)!=0||y_rows==0||burst_len_value>15) `uvm_fatal("DMA_SEQUENCE","bad normal configuration")
    if(tc01_acceptance&&(axi_mon==null||irq_mon==null)) `uvm_fatal("TC01","missing passive monitor")
    ral_write(ral.dma_ctrl,32'h1);
    ctrl=(burst_len_value<<8)|(done_irq_enable?32'h10:0)|(err_irq_enable?32'h20:0)|32'h1;
    for(int unsigned ch=0;ch<active_channel_count;ch++) begin
      if(force_4kb_boundary) begin src=32'hff0;dst=32'h2ff0;end
      else begin src=(negative_source_stride&&ch==0)?32'h200:src_base+ch*32'h400;dst=dst_base+ch*32'h400;end
      active[ch]=1;
      ral_write(ral.src_addr[ch],src); ral_write(ral.dst_addr[ch],dst);
      ral_write(ral.x_size[ch],x_bytes); ral_write(ral.y_size[ch],y_rows);
      ral_write(ral.src_stride[ch],(negative_source_stride&&ch==0)?-stride_value:(use_independent_strides?src_stride_value:stride_value));
      ral_write(ral.dst_stride[ch],use_independent_strides?dst_stride_value:stride_value);
    end
    if(tc01_acceptance||tc03_acceptance) begin ar0=axi_mon.ar_handshake_count;aw0=axi_mon.aw_handshake_count;r0=axi_mon.r_handshake_count;w0=axi_mon.w_handshake_count;b0=axi_mon.b_handshake_count; arq0=axi_mon.ar_id_q.size();awq0=axi_mon.aw_id_q.size();rl0=axi_mon.r_last_handshake_count;wl0=axi_mon.w_last_handshake_count;ws0=axi_mon.w_nonfull_strb_count;end
    for(int unsigned ch=0;ch<active_channel_count;ch++) begin check_idle(ch);configure_and_start(ch,ctrl);end
    for(int unsigned ch=0;ch<active_channel_count;ch++) wait_terminal(ch,completed[ch],errored[ch],terminal_poll_budget);
    if(tc01_acceptance) tc01_terminal(ar0,aw0,r0,w0,b0);
    if(tc03_acceptance) tc03_terminal(ar0,aw0,r0,w0,b0,arq0,awq0,rl0,wl0,ws0);
    for(int unsigned ch=0;ch<active_channel_count;ch++) if(completed[ch]&&!defer_w1c) clear_channel_status(ch);
    if(tc01_acceptance) begin if(!defer_w1c) tc01_err("TC01 requires deferred W1C");tc01_w1c();end
    if(tc03_acceptance) begin
      uvm_reg_data_t cleanup_st,cleanup_ista;
      ral_read(ral.status[0],cleanup_st,"TC03"); ral_read(ral.int_sta[0],cleanup_ista,"TC03");
      `uvm_info("TC03_STATUS",$sformatf("POST_W1C status=0x%08h int_sta=0x%08h",cleanup_st,cleanup_ista),UVM_LOW)
      if(cleanup_st[2:1]!=0||cleanup_ista[1:0]!=0) tc01_err("TC03 cleanup failed");
    end
  endtask
endclass
