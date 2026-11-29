import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;

// Runtime-address-error directed sequence.  It deliberately keeps the normal
// configuration legality checks satisfied, so the failure originates from an
// AXI beat after START rather than from the setup-error path.
class dma_runtime_error_sequence extends apb_base_sequence #(APB_AW, APB_DW);
  `uvm_object_utils(dma_runtime_error_sequence)

  bit [31:0] src_addr_value;
  bit [31:0] dst_addr_value;
  int unsigned x_bytes_value;
  int unsigned y_rows_value;
  int signed src_stride_value;
  int signed dst_stride_value;
  int unsigned burst_len_value;
  bit active[NUM_CH], completed[NUM_CH], errored[NUM_CH];

  function new(string name = "dma_runtime_error_sequence");
    super.new(name);
  endfunction

  task body();
    bit [31:0] ctrl;
    bit err_code_stabilization_timed_out;
    bit src_align_bad, dst_align_bad, x_align_bad, stride_short_bad;

    if ((x_bytes_value % 8) != 0 || x_bytes_value == 0 || y_rows_value == 0 ||
        burst_len_value > 15)
      `uvm_fatal("DMA_RUNTIME_SEQUENCE", "Invalid runtime-error scenario configuration")

    apb_write(DMA_CTRL_ADDR, 32'h1);
    active[0] = 1'b1;
    ctrl = (burst_len_value << 8) | 32'h1;
    apb_write(CH_BASE[0] + CH_SRC_ADDR_OFF, src_addr_value);
    apb_write(CH_BASE[0] + CH_DST_ADDR_OFF, dst_addr_value);
    apb_write(CH_BASE[0] + CH_X_SIZE_OFF, x_bytes_value);
    apb_write(CH_BASE[0] + CH_Y_SIZE_OFF, y_rows_value);
    apb_write(CH_BASE[0] + CH_SRC_STRIDE_OFF, src_stride_value);
    apb_write(CH_BASE[0] + CH_DST_STRIDE_OFF, dst_stride_value);
    src_align_bad = (src_addr_value[2:0] != 0);
    dst_align_bad = (dst_addr_value[2:0] != 0);
    x_align_bad = ((x_bytes_value % 8) != 0);
    stride_short_bad = (y_rows_value > 1) &&
      ((src_stride_value < $signed(x_bytes_value)) || (dst_stride_value < $signed(x_bytes_value)));
    `uvm_info("DMA_RUNTIME_CONFIG", $sformatf(
      "SRC=0x%08h DST=0x%08h X=%0d Y=%0d SSTRIDE=%0d DSTRIDE=%0d BLEN=%0d src_align_bad=%0b dst_align_bad=%0b x_align_bad=%0b stride_short_bad=%0b",
      src_addr_value, dst_addr_value, x_bytes_value, y_rows_value,
      src_stride_value, dst_stride_value, burst_len_value, src_align_bad,
      dst_align_bad, x_align_bad, stride_short_bad), UVM_LOW)
    if (src_align_bad || dst_align_bad || x_align_bad || stride_short_bad)
      `uvm_error("DMA_RUNTIME_CONFIG", "runtime SLVERR sentinel has invalid setup")
    check_dma_channel_idle(CH_BASE[0] + CH_STATUS_OFF, 0, "DMA_RUNTIME_SEQUENCE");
    configure_and_start_dma_channel(CH_BASE[0] + CH_CTRL_OFF, ctrl);

    wait_for_dma_channel_terminal(CH_BASE[0] + CH_STATUS_OFF, 0,
      "DMA_RUNTIME_SEQUENCE", completed[0], errored[0], err_code_stabilization_timed_out);
    if (err_code_stabilization_timed_out) return;
  endtask
endclass

// One normal dma_env test selects an address-error branch.  The normal
// environment is intentional: each case exercises the production RM/SCB and
// passive functional-coverage connections, not the coverage-only error env.
class tc_dma_runtime_error extends dma_base_test;
  `uvm_component_utils(tc_dma_runtime_error)

  string runtime_error_path;
  bit [31:0] src_addr_value, dst_addr_value;
  int unsigned x_bytes_value, y_rows_value, burst_len_value;
  int signed src_stride_value, dst_stride_value;
  dma_runtime_fault_plan fault_plan;

  function new(string name = "tc_dma_runtime_error", uvm_component parent = null);
    super.new(name, parent); fault_plan = dma_runtime_fault_plan::type_id::create("fault_plan");
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_cmdline_processor clp;
    super.build_phase(phase);
    clp = uvm_cmdline_processor::get_inst();
    if (!clp.get_arg_value("+RUNTIME_ERROR_PATH=", runtime_error_path))
      runtime_error_path = "R_SLVERR";

    // 0x0000_0000..0x0000_1fff is source and 0x0000_2000..0x0000_3fff
    // is destination for the standard 4K-word memory model.
    case (runtime_error_path)
      "R_SLVERR", "RD_SLVERR_STRIDE": begin
        src_addr_value = 32'h0000_0000; dst_addr_value = 32'h0000_2000;
        x_bytes_value = 64; y_rows_value = 2; src_stride_value = 64; dst_stride_value = 64; burst_len_value = 7;
      end
      "RD_DECERR_REGION": begin
        src_addr_value = 32'h0000_1fc0; dst_addr_value = 32'h0000_2000;
        x_bytes_value = 64; y_rows_value = 2; src_stride_value = 64; dst_stride_value = 64; burst_len_value = 3;
      end
      "B_SLVERR", "WR_SLVERR_STRIDE": begin
        src_addr_value = 32'h0000_0000; dst_addr_value = 32'h0000_2000;
        x_bytes_value = 64; y_rows_value = 2; src_stride_value = 64; dst_stride_value = 64; burst_len_value = 7;
      end
      "WR_DECERR_REGION": begin
        src_addr_value = 32'h0000_0000; dst_addr_value = 32'h0000_3fc0;
        x_bytes_value = 64; y_rows_value = 2; src_stride_value = 64; dst_stride_value = 64; burst_len_value = 3;
      end
      "WR_DECERR_SECOND_BURST": begin
        src_addr_value = 32'h0000_0000; dst_addr_value = 32'h0000_3fe0;
        x_bytes_value = 64; y_rows_value = 1; src_stride_value = 64; dst_stride_value = 64; burst_len_value = 3;
      end
      default: `uvm_fatal("TC_DMA_RUNTIME_ERROR",
        $sformatf("Unsupported +RUNTIME_ERROR_PATH=%s", runtime_error_path))
    endcase
  endfunction

  virtual function void configure_axi();
    uvm_cmdline_processor clp;
    string path;
    clp = uvm_cmdline_processor::get_inst();
    if (!clp.get_arg_value("+RUNTIME_ERROR_PATH=", path)) path = "R_SLVERR";
    if (path == "R_SLVERR" || path == "RD_SLVERR_STRIDE") begin
      axi_cfg.inject_rresp_enable = 1'b1;
      axi_cfg.inject_rresp = axi_pkg::AXI_RESP_SLVERR;
      axi_cfg.inject_rresp_id = 0;
      axi_cfg.inject_rresp_beat = 1;
      axi_cfg.inject_rresp_once = 1'b1;
      fault_plan.enable=1; fault_plan.channel=0; fault_plan.direction=DMA_FAULT_READ;
      fault_plan.resp=axi_pkg::AXI_RESP_SLVERR; fault_plan.row_index=0; fault_plan.beat_or_b_index=1; fault_plan.once=1;
    end else if (path == "B_SLVERR" || path == "WR_SLVERR_STRIDE") begin
      axi_cfg.inject_bresp_enable = 1'b1;
      axi_cfg.inject_bresp = axi_pkg::AXI_RESP_SLVERR;
      axi_cfg.inject_bresp_id = 0;
      axi_cfg.inject_bresp_index = 0;
      axi_cfg.inject_bresp_once = 1'b1;
      fault_plan.enable=1; fault_plan.channel=0; fault_plan.direction=DMA_FAULT_WRITE;
      fault_plan.resp=axi_pkg::AXI_RESP_SLVERR; fault_plan.row_index=0; fault_plan.beat_or_b_index=0; fault_plan.once=1;
    end
  endfunction

  task run_phase(uvm_phase phase);
    dma_runtime_error_sequence seq;
    phase.raise_objection(this);
    dma_env_h.ref_model.fault_plan = fault_plan;
    `uvm_info("DMA_RUNTIME_FAULT_PLAN", $sformatf("enable=%0b ch=%0d direction=%s resp=%0d row=%0d index=%0d once=%0b",
      fault_plan.enable, fault_plan.channel,
      (fault_plan.direction==DMA_FAULT_READ)?"READ":"WRITE", fault_plan.resp,
      fault_plan.row_index, fault_plan.beat_or_b_index, fault_plan.once), UVM_LOW)
    seq = dma_runtime_error_sequence::type_id::create("seq");
    seq.src_addr_value = src_addr_value;
    seq.dst_addr_value = dst_addr_value;
    seq.x_bytes_value = x_bytes_value;
    seq.y_rows_value = y_rows_value;
    seq.src_stride_value = src_stride_value;
    seq.dst_stride_value = dst_stride_value;
    seq.burst_len_value = burst_len_value;
    seq.start(dma_env_h.agent.sequencer);
    dma_env_h.dma_sb.set_dma_results(seq.active, seq.completed, seq.errored);
    phase.drop_objection(this);
  endtask
endclass
