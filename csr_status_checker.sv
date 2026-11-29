import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;

`uvm_analysis_imp_decl(_apb_csr_status)

// Passive checker for architectural CSR status and W1C behavior.  DMA data
// and ERR_CODE-vs-AXI-response checking remain in dma_smoke_scoreboard.
class csr_status_checker extends uvm_component;
  `uvm_component_utils(csr_status_checker)

  uvm_analysis_imp_apb_csr_status #(apb_transaction #(APB_AW, APB_DW),
                                    csr_status_checker) apb_imp;
  bit [31:0] src_addr[NUM_CH], dst_addr[NUM_CH];
  int unsigned x_size[NUM_CH], y_size[NUM_CH];
  int signed src_stride[NUM_CH], dst_stride[NUM_CH];
  bit err_irq_en[NUM_CH], err_seen[NUM_CH], err_code_valid[NUM_CH];
  bit err_w1c_seen[NUM_CH];
  bit mask_nonzero;

  function new(string name = "csr_status_checker", uvm_component parent = null);
    super.new(name, parent);
    apb_imp = new("apb_imp", this);
  endfunction

  function int channel_from_addr(bit [APB_AW-1:0] addr);
    for (int unsigned ch = 0; ch < NUM_CH; ch++)
      if (addr >= CH_BASE[ch] && addr < CH_BASE[ch] + 12'h40) return ch;
    return -1;
  endfunction

  function automatic longint unsigned abs_stride(int signed value);
    return (value < 0) ? -longint'(value) : longint'(value);
  endfunction

  function void check_align_over_cfg_priority(int ch, bit [3:0] err_code);
    bit align_error;
    bit cfg_error;
    align_error = (src_addr[ch][2:0] != 0) || (dst_addr[ch][2:0] != 0) ||
                  ((x_size[ch] % (AXI_DW / 8)) != 0);
    cfg_error = (x_size[ch] == 0) || (y_size[ch] == 0) ||
                ((y_size[ch] > 1) &&
                 ((abs_stride(src_stride[ch]) < x_size[ch]) ||
                  (abs_stride(dst_stride[ch]) < x_size[ch])));
    if (align_error && cfg_error && err_code != 4'd3)
      `uvm_error("CSR_STATUS_CHECKER", $sformatf(
        "CH%0d requires ALIGN_ERR(3) over CFG_ERR, got ERR_CODE=%0d", ch, err_code))
  endfunction

  // The sequence keeps issuing status reads as a liveness guard.  This
  // passive state machine recognizes the first valid ERR_CODE while sticky
  // ERR remains asserted; no same-read ERR/ERR_CODE ordering is assumed.
  function void wait_for_valid_err_code(int ch, bit [APB_DW-1:0] status);
    if (!status[2]) return;
    err_seen[ch] = 1'b1;
    if (status[7:4] != '0 && !err_code_valid[ch]) begin
      err_code_valid[ch] = 1'b1;
      check_align_over_cfg_priority(ch, status[7:4]);
    end
  endfunction

  function void write_apb_csr_status(apb_transaction #(APB_AW, APB_DW) tr);
    int ch;
    bit [11:0] offset;
    ch = channel_from_addr(tr.addr);
    if (!tr.write) begin
      if (tr.slverr) return;
      if (ch >= 0) begin
        offset = tr.addr - CH_BASE[ch];
        if (offset == CH_STATUS_OFF) begin
          wait_for_valid_err_code(ch, tr.rdata);
          if (err_w1c_seen[ch] && tr.rdata[2])
            `uvm_error("CSR_STATUS_CHECKER", $sformatf(
              "CH%0d CH_STATUS.ERR did not clear after ERR_INT W1C", ch))
        end else if (offset == CH_INT_STA_OFF) begin
          if (err_w1c_seen[ch] && tr.rdata[1])
            `uvm_error("CSR_STATUS_CHECKER", $sformatf(
              "CH%0d CH_INT_STA.ERR_INT W1C clear failed", ch))
          else if (err_seen[ch] && !err_w1c_seen[ch] && !tr.rdata[1])
            `uvm_error("CSR_STATUS_CHECKER", $sformatf(
              "CH%0d CH_INT_STA.ERR_INT was not pending", ch))
        end else if (offset == CH_CTRL_OFF) begin
          if (tr.rdata[5] != err_irq_en[ch])
            `uvm_error("CSR_STATUS_CHECKER", $sformatf(
              "CH%0d CH_CTRL.ERR_IRQ_EN mismatch exp=%0b got=%0b",
              ch, err_irq_en[ch], tr.rdata[5]))
        end
      end else if (tr.addr == DMA_INT_STA_ADDR) begin
        if (err_w1c_seen[0] && tr.rdata[1])
          `uvm_error("CSR_STATUS_CHECKER", "DMA_INT_STA.CH0 ERR pending did not clear")
        else if (err_seen[0] && !err_w1c_seen[0] && !tr.rdata[1])
          `uvm_error("CSR_STATUS_CHECKER", "DMA_INT_STA.CH0 ERR pending bit was not set")
      end else if (tr.addr == DMA_INT_MSK_ADDR) begin
        if ((tr.rdata != '0) != mask_nonzero)
          `uvm_error("CSR_STATUS_CHECKER", $sformatf(
            "DMA_INT_MSK mismatch exp_nonzero=%0b got=0x%0h", mask_nonzero, tr.rdata))
      end
      return;
    end
    if (tr.slverr) return;
    if (tr.addr == DMA_INT_MSK_ADDR) begin
      mask_nonzero = (tr.data != '0);
      return;
    end
    if (ch < 0) return;
    offset = tr.addr - CH_BASE[ch];
    case (offset)
      CH_SRC_ADDR_OFF:   src_addr[ch] = tr.data;
      CH_DST_ADDR_OFF:   dst_addr[ch] = tr.data;
      CH_X_SIZE_OFF:     x_size[ch] = tr.data;
      CH_Y_SIZE_OFF:     y_size[ch] = tr.data;
      CH_SRC_STRIDE_OFF: src_stride[ch] = tr.data;
      CH_DST_STRIDE_OFF: dst_stride[ch] = tr.data;
      CH_CTRL_OFF: begin
        err_irq_en[ch] = tr.data[5];
        if (tr.data[1]) begin
          err_seen[ch] = 1'b0;
          err_code_valid[ch] = 1'b0;
          err_w1c_seen[ch] = 1'b0;
        end
      end
      CH_INT_STA_OFF: if (tr.data[1]) err_w1c_seen[ch] = 1'b1;
      default: ;
    endcase
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    for (int unsigned ch = 0; ch < NUM_CH; ch++)
      if (err_seen[ch] && !err_code_valid[ch])
        `uvm_error("CSR_STATUS_CHECKER", $sformatf(
          "CH%0d ERR_CODE did not become valid while CH_STATUS.ERR was sticky", ch))
  endfunction
endclass
