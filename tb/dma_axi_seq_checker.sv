import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;

`uvm_analysis_imp_decl(_apb_axiseq)

// Passive AXI4 lifecycle checker.  It has per-ID R contexts and deliberately
// no global R/B return ordering prediction; only W follows global AW order.
class dma_axi_seq_checker extends uvm_component;
  `uvm_component_utils(dma_axi_seq_checker)
  typedef apb_transaction #(APB_AW, APB_DW) apb_tr_t;
  typedef struct { bit [7:0] len; int unsigned beats; } ctx_t;
  virtual axi_if #(AXI_IW, AXI_AW, AXI_DW) vif;
  uvm_analysis_imp_apb_axiseq #(apb_tr_t, dma_axi_seq_checker) apb_imp;
  ctx_t rd_ctx[bit [AXI_IW-1:0]], wr_ctx[bit [AXI_IW-1:0]];
  bit [AXI_IW-1:0] aw_fifo[$]; int unsigned discard_r[bit [AXI_IW-1:0]];
  int unsigned aw_accept_count, wlast_count;
  function new(string name="dma_axi_seq_checker", uvm_component parent=null); super.new(name,parent); apb_imp=new("apb_imp",this); endfunction
  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::get(this,"","axi_vif",vif) &&
        !uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::get(this,"","vif",vif)) `uvm_fatal("DMA_AXI_SEQ","Cannot get AXI virtual interface")
  endfunction
  function void clear_all(); rd_ctx.delete(); wr_ctx.delete(); aw_fifo.delete(); discard_r.delete(); endfunction
  virtual function void write_apb_axiseq(apb_tr_t tr);
    bit [AXI_IW-1:0] id;
    if (tr.write && !tr.slverr && tr.addr==DMA_CTRL_ADDR && tr.data[1]) begin
      foreach (rd_ctx[id]) begin discard_r[id]=rd_ctx[id].len+1; end
      rd_ctx.delete();
      `uvm_info("DMA_AXI_SEQ", "soft-reset aborts pre-SRST read contexts", UVM_MEDIUM)
    end
  endfunction
  task run_phase(uvm_phase phase);
    bit [AXI_IW-1:0] id; ctx_t c;
    forever begin
      @(vif.monitor_cb);
      if (vif.aresetn !== 1'b1) begin clear_all(); continue; end
      if (vif.monitor_cb.arvalid && vif.monitor_cb.arready) begin
        id=vif.monitor_cb.arid;
        if (rd_ctx.exists(id)) `uvm_error("DMA_AXI_SEQ",$sformatf("new AR before prior RLAST, ID=%0d",id));
        // FS 6.x defines only one outstanding read (AR through RLAST) and
        // one outstanding write (AW through B) per channel.  It does not
        // require an independent pending B to block a new AR after RLAST.
        c.len=vif.monitor_cb.arlen; c.beats=0; rd_ctx[id]=c;
      end
      if (vif.monitor_cb.awvalid && vif.monitor_cb.awready) begin
        id=vif.monitor_cb.awid;
        if (wr_ctx.exists(id)) `uvm_error("DMA_AXI_SEQ",$sformatf("new AW before prior B, ID=%0d",id));
        c.len=vif.monitor_cb.awlen; c.beats=0; wr_ctx[id]=c; aw_fifo.push_back(id); aw_accept_count++;
        `uvm_info("DMA_AXI_SEQ",$sformatf("AW_FIFO_PUSH id=%0d depth=%0d",id,aw_fifo.size()),UVM_MEDIUM)
      end
      if (vif.monitor_cb.wvalid && vif.monitor_cb.wready) begin
        if (aw_fifo.size()==0) begin
          `uvm_error("DMA_AXI_SEQ","W handshake without accepted AW")
        end
        else begin
          id=aw_fifo[0]; c=wr_ctx[id]; c.beats++;
          if (vif.monitor_cb.wlast != (c.beats==c.len+1)) `uvm_error("DMA_AXI_SEQ",$sformatf("WLAST mismatch ID=%0d beat=%0d len=%0d",id,c.beats,c.len));
          if (c.beats > c.len+1) `uvm_error("DMA_AXI_SEQ",$sformatf("too many W beats ID=%0d",id));
          wr_ctx[id]=c;
          if (vif.monitor_cb.wlast || c.beats==c.len+1) begin void'(aw_fifo.pop_front()); wlast_count++; `uvm_info("DMA_AXI_SEQ",$sformatf("AW_FIFO_POP id=%0d WLAST",id),UVM_MEDIUM); end
        end
      end
      if (vif.monitor_cb.rvalid && vif.monitor_cb.rready) begin
        id=vif.monitor_cb.rid;
        if (discard_r.exists(id) && discard_r[id]!=0) begin discard_r[id]--; if(discard_r[id]==0) discard_r.delete(id); end
        else if (!rd_ctx.exists(id)) begin
          `uvm_error("DMA_AXI_SEQ",$sformatf("R handshake without accepted AR, ID=%0d",id))
        end
        else begin c=rd_ctx[id]; c.beats++; if (vif.monitor_cb.rlast != (c.beats==c.len+1)) `uvm_error("DMA_AXI_SEQ",$sformatf("RLAST mismatch ID=%0d beat=%0d len=%0d",id,c.beats,c.len)); if(c.beats>c.len+1) `uvm_error("DMA_AXI_SEQ",$sformatf("too many R beats ID=%0d",id)); if(vif.monitor_cb.rlast || c.beats==c.len+1) rd_ctx.delete(id); else rd_ctx[id]=c; end
      end
      if (vif.monitor_cb.bvalid && vif.monitor_cb.bready) begin
        id=vif.monitor_cb.bid;
        if (!wr_ctx.exists(id)) begin
          `uvm_error("DMA_AXI_SEQ",$sformatf("B handshake without AW/WLAST context, ID=%0d",id))
        end else if (wr_ctx[id].beats != wr_ctx[id].len+1) begin
          `uvm_error("DMA_AXI_SEQ",$sformatf("B before WLAST, ID=%0d",id))
        end
        else wr_ctx.delete(id);
      end
    end
  endtask
endclass
