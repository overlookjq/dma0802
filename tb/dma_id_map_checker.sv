import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;

`uvm_analysis_imp_decl(_apb_idmap)

// Independent CH-to-AXI-ID oracle.  The plan is constructed solely from APB
// configuration/START writes; actual ARID/AWID is never used to select it.
class dma_id_map_checker extends uvm_component;
  `uvm_component_utils(dma_id_map_checker)
  typedef apb_transaction #(APB_AW, APB_DW) apb_tr_t;
  typedef struct { bit is_write; bit [31:0] addr; bit [7:0] len; int ch; } plan_t;
  virtual axi_if #(AXI_IW, AXI_AW, AXI_DW) vif;
  uvm_analysis_imp_apb_idmap #(apb_tr_t, dma_id_map_checker) apb_imp;
  bit [31:0] src[NUM_CH], dst[NUM_CH], x_size[NUM_CH], y_size[NUM_CH];
  bit [31:0] src_stride[NUM_CH], dst_stride[NUM_CH];
  bit ch_en[NUM_CH]; bit [3:0] blen[NUM_CH];
  plan_t plans[$];
  int unsigned seen_ar[NUM_CH], seen_aw[NUM_CH], map_checks, ambiguous_count;

  function new(string name="dma_id_map_checker", uvm_component parent=null);
    super.new(name,parent); apb_imp = new("apb_imp",this);
  endfunction
  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::get(this,"","axi_vif",vif) &&
        !uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::get(this,"","vif",vif))
      `uvm_fatal("DMA_ID_MAP", "Cannot get AXI virtual interface")
  endfunction
  function int channel_from_addr(bit [APB_AW-1:0] addr);
    for (int i=0;i<NUM_CH;i++) if (addr >= CH_BASE[i] && addr < CH_BASE[i]+8'h28) return i;
    return -1;
  endfunction
  function void add_plans(int ch);
    plan_t p; int unsigned left, beats, row, offset, beats_to_4kb;
    for (row=0; row<y_size[ch]; row++) begin
      left=x_size[ch]/8; offset=0;
      while (left != 0) begin
        p.is_write=0; p.addr=src[ch]+row*src_stride[ch]+offset;
        beats=(left > (blen[ch]+1)) ? (blen[ch]+1) : left;
        beats_to_4kb=(4096-p.addr[11:0])/8; if (beats > beats_to_4kb) beats=beats_to_4kb;
        p.len=beats-1; p.ch=ch; plans.push_back(p);
        p.is_write=1; p.addr=dst[ch]+row*dst_stride[ch]+offset;
        beats=(left > (blen[ch]+1)) ? (blen[ch]+1) : left;
        beats_to_4kb=(4096-p.addr[11:0])/8; if (beats > beats_to_4kb) beats=beats_to_4kb;
        p.len=beats-1; p.ch=ch; plans.push_back(p);
        left-=beats; offset+=beats*8;
      end
    end
  endfunction
  virtual function void write_apb_idmap(apb_tr_t tr);
    int ch;
    if (!tr.write || tr.slverr) return;
    if (tr.addr == DMA_CTRL_ADDR) begin if (tr.data[1]) plans.delete(); return; end
    ch=channel_from_addr(tr.addr); if (ch<0) return;
    case (tr.addr-CH_BASE[ch])
      CH_SRC_ADDR_OFF: src[ch]=tr.data;
      CH_DST_ADDR_OFF: dst[ch]=tr.data;
      CH_X_SIZE_OFF: x_size[ch]=tr.data;
      CH_Y_SIZE_OFF: y_size[ch]=tr.data;
      CH_SRC_STRIDE_OFF: src_stride[ch]=tr.data;
      CH_DST_STRIDE_OFF: dst_stride[ch]=tr.data;
      CH_CTRL_OFF: begin ch_en[ch]=tr.data[0]; blen[ch]=tr.data[11:8]; if (tr.data[1] && tr.data[0]) add_plans(ch); end
      default: ;
    endcase
  endfunction
  function void check_request(bit is_write, bit [AXI_IW-1:0] actual_id, bit [31:0] addr, bit [7:0] len);
    int unsigned match_count, found; bit candidate_id; string typ;
    match_count=0; found=0; typ=is_write ? "AW" : "AR";
    foreach (plans[i]) if (plans[i].is_write==is_write && plans[i].addr==addr && plans[i].len==len) begin match_count++; found=i; end
    if (actual_id >= NUM_CH) `uvm_error("DMA_ID_MAP", $sformatf("%s ID outside CH0..CH3: id=%0d addr=0x%08h len=%0d",typ,actual_id,addr,len))
    if (match_count==0) begin
      `uvm_error("DMA_ID_MAP", $sformatf("%s has no APB-derived plan: id=%0d addr=0x%08h len=%0d",typ,actual_id,addr,len)); return;
    end
    if (match_count!=1) begin
      ambiguous_count++;
      candidate_id=0;
      foreach (plans[i]) if (plans[i].is_write==is_write && plans[i].addr==addr && plans[i].len==len && plans[i].ch==actual_id) begin candidate_id=1; found=i; end
      if (!candidate_id) begin
        `uvm_error("DMA_ID_MAP", $sformatf("%s ID=%0d is outside ambiguous candidate channel set addr=0x%08h len=%0d",typ,actual_id,addr,len));
      end else begin
        `uvm_info("DMA_ID_MAP", $sformatf("INCONCLUSIVE_AMBIGUOUS type=%s matches=%0d id=%0d addr=0x%08h len=%0d",typ,match_count,actual_id,addr,len),UVM_LOW);
        plans.delete(found);
      end
      return;
    end
    map_checks++;
    `uvm_info("DMA_ID_MAP", $sformatf("type=%s channel=%0d expected_id=%0d actual_id=%0d addr=0x%08h len=%0d",typ,plans[found].ch,plans[found].ch,actual_id,addr,len),UVM_MEDIUM)
    if (actual_id != plans[found].ch) `uvm_error("DMA_ID_MAP", $sformatf("%s CH%0d expected ID=%0d actual ID=%0d addr=0x%08h len=%0d",typ,plans[found].ch,plans[found].ch,actual_id,addr,len));
    if (is_write) seen_aw[plans[found].ch]++; else seen_ar[plans[found].ch]++;
    plans.delete(found);
  endfunction
  task run_phase(uvm_phase phase);
    forever begin
      @(vif.monitor_cb);
      if (vif.aresetn !== 1'b1) begin plans.delete(); continue; end
      if (vif.monitor_cb.arvalid && vif.monitor_cb.arready) check_request(0,vif.monitor_cb.arid,vif.monitor_cb.araddr,vif.monitor_cb.arlen);
      if (vif.monitor_cb.awvalid && vif.monitor_cb.awready) check_request(1,vif.monitor_cb.awid,vif.monitor_cb.awaddr,vif.monitor_cb.awlen);
    end
  endtask
endclass
