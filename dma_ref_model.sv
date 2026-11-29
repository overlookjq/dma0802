import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;
import axi_pkg::*;

`uvm_analysis_imp_decl(_apb_ref)
`uvm_analysis_imp_decl(_act_rd_ref)
`uvm_analysis_imp_decl(_act_wr_ref)

typedef enum bit [2:0] {
  NO_ERROR, AXI_RD_ERR, AXI_WR_ERR, ALIGN_ERR, CFG_ERR
} dma_err_code_e;

typedef enum bit { DMA_FAULT_READ, DMA_FAULT_WRITE } dma_fault_direction_e;

// Test-owned external AXI response intent.  It is deliberately independent
// of the observed response; both BFM and RM consume this same object.
class dma_runtime_fault_plan extends uvm_object;
  `uvm_object_utils(dma_runtime_fault_plan)
  bit enable;
  int unsigned channel, row_index, beat_or_b_index;
  dma_fault_direction_e direction;
  axi_resp_e resp;
  bit once;
  function new(string name="dma_runtime_fault_plan");
    super.new(name); enable=0; channel=0; row_index=0; beat_or_b_index=0;
    direction=DMA_FAULT_READ; resp=axi_pkg::AXI_RESP_SLVERR; once=1;
  endfunction
endclass

// APB-visible CH_STATUS error observation.  The RM owns timing/edge
// qualification; the scoreboard owns all pass/fail decisions.
class dma_status_err_observation extends uvm_object;
  `uvm_object_utils(dma_status_err_observation)
  int unsigned channel;
  dma_err_code_e actual_err_code;

  function new(string name = "dma_status_err_observation");
    super.new(name);
  endfunction
endclass

// 名称：dma_ref_model；功能：独立预测合法 2D DMA 的地址、burst 和数据；
// 用于：接收 APB monitor 的配置写入，向 scoreboard 提供按 channel/ID 的期望结果；类型：普通 UVM component。
class dma_ref_model extends uvm_component;
  `uvm_component_utils(dma_ref_model)
  localparam int BYTES_PER_BEAT = AXI_DW / 8;
  typedef axi_transaction #(AXI_IW, AXI_AW, AXI_DW) axi_tr_t;
  typedef struct {
    bit [AXI_DW-1:0] data;
    axi_resp_e        resp;
  } expected_beat_t;
  typedef struct {
    bit [31:0]  addr;
    int unsigned len;
    int unsigned row;
    int unsigned next_row;
    int unsigned next_row_bytes;
  } expected_burst_t;

  uvm_analysis_imp_apb_ref #(apb_transaction #(APB_AW, APB_DW), dma_ref_model) apb_imp;
  // RM 的输入是 agent 实际完成的读/写 burst；输出是对应的独立期望 burst。
  uvm_analysis_imp_act_rd_ref #(axi_tr_t, dma_ref_model) act_rd_imp;
  uvm_analysis_imp_act_wr_ref #(axi_tr_t, dma_ref_model) act_wr_imp;
  uvm_analysis_port #(axi_tr_t) exp_rd;
  uvm_analysis_port #(axi_tr_t) exp_wr;
  uvm_analysis_port #(dma_status_err_observation) status_err_ap;
  axi_memory_model #(AXI_AW, AXI_DW) memory;
  dma_runtime_fault_plan fault_plan;

  bit saw_glbl_en;
  bit [31:0] src_addr[NUM_CH], dst_addr[NUM_CH];
  int unsigned x_size[NUM_CH], y_size[NUM_CH], burst_len[NUM_CH];
  int signed src_stride[NUM_CH], dst_stride[NUM_CH];
  bit cfg_src[NUM_CH], cfg_dst[NUM_CH], cfg_x[NUM_CH], cfg_y[NUM_CH];
  bit cfg_ss[NUM_CH], cfg_ds[NUM_CH], started[NUM_CH], ch_en[NUM_CH];
  int unsigned start_count[NUM_CH], transfer_epoch[NUM_CH];
  dma_err_code_e expected_err_code[NUM_CH];
  bit err_code_valid[NUM_CH];
  bit setup_traffic_expected[NUM_CH];
  bit status_err_seen[NUM_CH];
  bit err_latched[NUM_CH];
  dma_err_code_e runtime_err_code[NUM_CH];
  int signed read_err_row[NUM_CH];
  int unsigned read_row[NUM_CH], read_bytes[NUM_CH];
  int unsigned write_row[NUM_CH], write_bytes[NUM_CH];
  int unsigned last_write_plan_row[NUM_CH];
  int unsigned expected_read_burst_count[NUM_CH];
  int unsigned expected_write_burst_count[NUM_CH];
  expected_beat_t expected_read_q[NUM_CH][$];
  expected_beat_t expected_write_q[NUM_CH][$];
  expected_burst_t expected_read_burst_q[NUM_CH][$];
  expected_burst_t expected_write_burst_q[NUM_CH][$];
  bit [AXI_DW-1:0] expected_final_mem[bit [31:0]];

  // Reset only accounting owned by one START.  Configuration remains APB CSR
  // state and is intentionally not reset here.
  function void reset_transfer_state(int unsigned ch);
    read_row[ch] = 0; read_bytes[ch] = 0;
    write_row[ch] = 0; write_bytes[ch] = 0;
    last_write_plan_row[ch] = 0;
    expected_read_burst_count[ch] = 0; expected_write_burst_count[ch] = 0;
    err_latched[ch] = 0; runtime_err_code[ch] = NO_ERROR; read_err_row[ch] = -1;
    expected_err_code[ch] = NO_ERROR; err_code_valid[ch] = 0;
    setup_traffic_expected[ch] = 0; status_err_seen[ch] = 0;
  endfunction

  function void abort_by_soft_reset(int unsigned ch);
    int unsigned drop_ar, drop_r, drop_aw, drop_w, drop_b;
    drop_ar = expected_read_burst_q[ch].size(); drop_r = expected_read_q[ch].size();
    drop_aw = expected_write_burst_q[ch].size(); drop_w = expected_write_q[ch].size();
    drop_b = expected_write_burst_q[ch].size();
    `uvm_info("DMA_RM_SRST_ABORT", $sformatf("ch=%0d epoch=%0d drop_ar=%0d drop_r=%0d drop_aw=%0d drop_w=%0d drop_b=%0d", ch, transfer_epoch[ch], drop_ar, drop_r, drop_aw, drop_w, drop_b), UVM_LOW)
    expected_read_q[ch].delete(); expected_write_q[ch].delete();
    expected_read_burst_q[ch].delete(); expected_write_burst_q[ch].delete();
    reset_transfer_state(ch); started[ch] = 1'b0;
  endfunction

  // 名称：构造函数；功能：创建 APB/实际 AXI 输入 imp 与预期期望输出 port；用于：UVM factory 创建 ref model 时调用；类型：UVM 固定构造入口。
  function new(string name = "dma_ref_model", uvm_component parent = null);
    super.new(name, parent);
    apb_imp = new("apb_imp", this);
    act_rd_imp = new("act_rd_imp", this);
    act_wr_imp = new("act_wr_imp", this);
    exp_rd = new("exp_rd", this);
    exp_wr = new("exp_wr", this);
    status_err_ap = new("status_err_ap", this);
  endfunction

  // 名称：channel_from_addr；功能：把 APB CSR 地址映射为 DMA channel；用于：write_apb_ref() 解码配置寄存器；类型：普通成员函数。
  function int channel_from_addr(bit [APB_AW-1:0] addr);
    for (int unsigned ch = 0; ch < NUM_CH; ch++)
      if (addr >= CH_BASE[ch] && addr < CH_BASE[ch] + 12'h40) return ch;
    return -1;
  endfunction

  // Widen before negating so the 32-bit minimum negative stride is handled
  // without overflow.
  function automatic longint unsigned abs_stride(int signed value);
    return (value < 0) ? -longint'(value) : longint'(value);
  endfunction

  function automatic dma_err_code_e decode_err_code(bit [3:0] raw_code);
    case (raw_code)
      4'd0: return NO_ERROR;
      4'd1: return AXI_RD_ERR;
      4'd2: return AXI_WR_ERR;
      4'd3: return ALIGN_ERR;
      4'd4: return CFG_ERR;
      default: return dma_err_code_e'(raw_code);
    endcase
  endfunction

  // Publish only a completed, APB-visible ERR observation.  Reset-on-START
  // and ERR=0 re-arm the edge detector for sticky CH_STATUS.ERR behavior.
  function void handle_status_read(int ch, bit [APB_DW-1:0] rdata);
    dma_status_err_observation observation;
    dma_err_code_e actual_err_code;
    if (!rdata[2]) begin
      status_err_seen[ch] = 1'b0;
      return;
    end
    actual_err_code = decode_err_code(rdata[7:4]);
    if (!status_err_seen[ch] && actual_err_code != NO_ERROR) begin
      observation = dma_status_err_observation::type_id::create("status_err_observation");
      observation.channel = ch;
      observation.actual_err_code = actual_err_code;
      status_err_ap.write(observation);
      status_err_seen[ch] = 1'b1;
    end
  endfunction

  // Mirror axi_memory_model's fixed-size access rules.  The RM only creates
  // INCR/8-byte bursts, so alignment and source/destination region are the
  // relevant runtime error classifications here.
  function axi_resp_e classify_beat_addr(bit [31:0] addr, bit is_write);
    if ((addr % BYTES_PER_BEAT) != 0) return axi_pkg::AXI_RESP_SLVERR;
    if (is_write) begin
      if (!memory.in_destination_region(addr)) return axi_pkg::AXI_RESP_DECERR;
    end else begin
      if (!memory.in_source_region(addr)) return axi_pkg::AXI_RESP_DECERR;
    end
    return axi_pkg::AXI_RESP_OKAY;
  endfunction

  function automatic axi_resp_e classify_write_response(
    axi_resp_e current_resp,
    axi_resp_e beat_resp
  );
    if (current_resp == axi_pkg::AXI_RESP_DECERR || beat_resp == axi_pkg::AXI_RESP_DECERR)
      return axi_pkg::AXI_RESP_DECERR;
    if (current_resp == axi_pkg::AXI_RESP_SLVERR || beat_resp == axi_pkg::AXI_RESP_SLVERR)
      return axi_pkg::AXI_RESP_SLVERR;
    return axi_pkg::AXI_RESP_OKAY;
  endfunction

  function bit fault_matches(int unsigned ch, dma_fault_direction_e direction,
                             int unsigned row, int unsigned index);
    return fault_plan != null && fault_plan.enable && fault_plan.channel == ch &&
      fault_plan.direction == direction && fault_plan.row_index == row &&
      fault_plan.beat_or_b_index == index;
  endfunction

  // Add reads for a row that may already have been accepted before a prior
  // write B error becomes visible.  No corresponding future write is planned.
  function void append_read_row(int unsigned ch, int unsigned row);
    longint signed row_src; bit [31:0] addr; bit [AXI_DW-1:0] word;
    axi_resp_e base_resp, resp; expected_burst_t burst_plan; expected_beat_t beat_plan;
    int unsigned row_bytes, beats_remaining, burst_beats, beats_to_4kb;
    row_src = $signed({1'b0,src_addr[ch]}) + row * src_stride[ch]; row_bytes = 0;
    while (row_bytes < x_size[ch]) begin
      addr = row_src + row_bytes; beats_remaining=(x_size[ch]-row_bytes)/BYTES_PER_BEAT;
      beats_to_4kb=(4096-addr[11:0])/BYTES_PER_BEAT; burst_beats=burst_len[ch]+1;
      if (burst_beats>beats_remaining) burst_beats=beats_remaining;
      if (burst_beats>beats_to_4kb) burst_beats=beats_to_4kb;
      burst_plan.addr=addr; burst_plan.len=burst_beats-1; burst_plan.row=row;
      burst_plan.next_row=row; burst_plan.next_row_bytes=row_bytes+burst_beats*BYTES_PER_BEAT;
      if (burst_plan.next_row_bytes==x_size[ch]) begin burst_plan.next_row++; burst_plan.next_row_bytes=0; end
      expected_read_burst_q[ch].push_back(burst_plan); expected_read_burst_count[ch]++;
      for (int unsigned beat=0; beat<burst_beats; beat++) begin
        addr=row_src+row_bytes+beat*BYTES_PER_BEAT; base_resp=classify_beat_addr(addr,0);
        word=(base_resp==axi_pkg::AXI_RESP_OKAY)?memory.read_source_word(addr):'0; resp=base_resp;
        if (fault_matches(ch,DMA_FAULT_READ,row,beat)) resp=fault_plan.resp;
        beat_plan.data=word; beat_plan.resp=resp; expected_read_q[ch].push_back(beat_plan);
      end
      row_bytes += burst_beats*BYTES_PER_BEAT;
    end
  endfunction

  // 名称：snapshot_channel；功能：在 START 时按行、按实际 burst 切分锁存
  // 读/写期望。读错误保留错误 burst 的所有 beat，但禁止该行写及后续流量。
  function void snapshot_channel(int unsigned ch);
    longint signed row_src, row_dst;
    bit [31:0] src_beat_addr, dst_beat_addr;
    bit [AXI_DW-1:0] word;
    axi_resp_e resp, base_resp;
    expected_burst_t burst_plan;
    expected_beat_t beat_plan;
    bit [AXI_DW-1:0] row_read_data[$];
    int unsigned row_bytes, beats_remaining, burst_beats, beats_to_4kb;
    bit burst_has_error;
    if (memory == null) begin
      `uvm_error("DMA_REF_MODEL", "AXI memory model was not connected")
      return;
    end
    expected_read_q[ch].delete();
    expected_write_q[ch].delete();
    expected_read_burst_q[ch].delete();
    expected_write_burst_q[ch].delete();
    reset_transfer_state(ch);
    // This path is reached only after START configuration was validated.
    // Preserve that lifecycle classification after runtime accounting reset.
    setup_traffic_expected[ch] = 1'b1;

    for (int unsigned row = 0; row < y_size[ch]; row++) begin
      row_src = $signed({1'b0, src_addr[ch]}) + row * src_stride[ch];
      row_dst = $signed({1'b0, dst_addr[ch]}) + row * dst_stride[ch];
      row_read_data.delete();
      row_bytes = 0;
      while (row_bytes < x_size[ch]) begin
        src_beat_addr = row_src + row_bytes;
        beats_remaining = (x_size[ch] - row_bytes) / BYTES_PER_BEAT;
        beats_to_4kb = (4096 - src_beat_addr[11:0]) / BYTES_PER_BEAT;
        burst_beats = burst_len[ch] + 1;
        if (burst_beats > beats_remaining) burst_beats = beats_remaining;
        if (burst_beats > beats_to_4kb) burst_beats = beats_to_4kb;
        burst_plan.addr = src_beat_addr;
        burst_plan.len = burst_beats - 1;
        burst_plan.row = row;
        burst_plan.next_row = row;
        burst_plan.next_row_bytes = row_bytes + burst_beats * BYTES_PER_BEAT;
        if (burst_plan.next_row_bytes == x_size[ch]) begin
          burst_plan.next_row++;
          burst_plan.next_row_bytes = 0;
        end
        expected_read_burst_q[ch].push_back(burst_plan);
        expected_read_burst_count[ch]++;
        burst_has_error = 1'b0;
        for (int unsigned beat = 0; beat < burst_beats; beat++) begin
          src_beat_addr = row_src + row_bytes + beat * BYTES_PER_BEAT;
          base_resp = classify_beat_addr(src_beat_addr, 1'b0);
          word = (base_resp == axi_pkg::AXI_RESP_OKAY) ? memory.read_source_word(src_beat_addr) : '0;
          resp = base_resp;
          if (fault_matches(ch, DMA_FAULT_READ, row, beat)) resp = fault_plan.resp;
          beat_plan.data = word;
          beat_plan.resp = resp;
          expected_read_q[ch].push_back(beat_plan);
          row_read_data.push_back(word);
          if (resp != axi_pkg::AXI_RESP_OKAY) burst_has_error = 1'b1;
        end
        row_bytes += burst_beats * BYTES_PER_BEAT;
        if (burst_has_error) begin
          read_err_row[ch] = row;
          err_latched[ch] = 1'b1;
          runtime_err_code[ch] = AXI_RD_ERR;
          expected_err_code[ch] = AXI_RD_ERR;
          err_code_valid[ch] = 1'b1;
          return;
        end
      end

      row_bytes = 0;
      while (row_bytes < x_size[ch]) begin
        dst_beat_addr = row_dst + row_bytes;
        beats_remaining = (x_size[ch] - row_bytes) / BYTES_PER_BEAT;
        beats_to_4kb = (4096 - dst_beat_addr[11:0]) / BYTES_PER_BEAT;
        burst_beats = burst_len[ch] + 1;
        if (burst_beats > beats_remaining) burst_beats = beats_remaining;
        if (burst_beats > beats_to_4kb) burst_beats = beats_to_4kb;
        burst_plan.addr = dst_beat_addr;
        burst_plan.len = burst_beats - 1;
        burst_plan.row = row;
        burst_plan.next_row = row;
        burst_plan.next_row_bytes = row_bytes + burst_beats * BYTES_PER_BEAT;
        if (burst_plan.next_row_bytes == x_size[ch]) begin
          burst_plan.next_row++;
          burst_plan.next_row_bytes = 0;
        end
        expected_write_burst_q[ch].push_back(burst_plan);
        expected_write_burst_count[ch]++;
        burst_has_error = 1'b0;
        for (int unsigned beat = 0; beat < burst_beats; beat++) begin
          dst_beat_addr = row_dst + row_bytes + beat * BYTES_PER_BEAT;
          resp = classify_beat_addr(dst_beat_addr, 1'b1);
          // A failed destination access still handshakes the DMA's original
          // WDATA.  Only the memory side effect is suppressed by the BFM;
          // data prediction must therefore remain independent of BRESP.
          beat_plan.data = row_read_data[(row_bytes / BYTES_PER_BEAT) + beat];
          beat_plan.resp = resp;
          expected_write_q[ch].push_back(beat_plan);
          if (resp == axi_pkg::AXI_RESP_OKAY) expected_final_mem[dst_beat_addr] = beat_plan.data;
          if (resp != axi_pkg::AXI_RESP_OKAY) burst_has_error = 1'b1;
        end
        row_bytes += burst_beats * BYTES_PER_BEAT;
        if (fault_matches(ch, DMA_FAULT_WRITE, row, 0)) begin
          // B error ends future writes, but AR/R for later rows may already
          // have legally occurred before the B handshake.
          for (int unsigned pending_row=row+1; pending_row<y_size[ch]; pending_row++)
            append_read_row(ch, pending_row);
          burst_has_error = 1'b1;
        end
        if (burst_has_error) begin
          err_latched[ch] = 1'b1;
          runtime_err_code[ch] = AXI_WR_ERR;
          expected_err_code[ch] = AXI_WR_ERR;
          err_code_valid[ch] = 1'b1;
          return;
        end
      end
    end
  endfunction

  // 名称：write_apb_ref；功能：接收 APB monitor 的已握手事务，更新配置快照并在 START 时建立 reference prediction；用于：由 uvm_analysis_imp_decl(_apb_ref) 生成的 APB analysis port 回调；类型：UVM analysis callback（名称由 imp 后缀固定）。
  virtual function void write_apb_ref(apb_transaction #(APB_AW, APB_DW) tr);
    int ch;
    bit align_src_bad, align_dst_bad, align_xsize_bad;
    bit cfg_xsize_zero, cfg_ysize_zero, cfg_stride_short;
    if (!tr.write) begin
      if (!tr.slverr) begin
        ch = channel_from_addr(tr.addr);
        if (ch >= 0 && tr.addr - CH_BASE[ch] == CH_STATUS_OFF) begin
          handle_status_read(ch, tr.rdata);
        end
      end
      return;
    end
    if (tr.slverr) return;
    if (tr.addr == DMA_CTRL_ADDR) begin
      saw_glbl_en = tr.data[0];
      if (tr.data[1]) for (int unsigned i=0; i<NUM_CH; i++)
        if (started[i]) abort_by_soft_reset(i);
      return;
    end
    ch = channel_from_addr(tr.addr);
    if (ch < 0) return;
    case (tr.addr - CH_BASE[ch])
      CH_SRC_ADDR_OFF:   begin src_addr[ch] = tr.data; cfg_src[ch] = 1'b1; end
      CH_DST_ADDR_OFF:   begin dst_addr[ch] = tr.data; cfg_dst[ch] = 1'b1; end
      CH_X_SIZE_OFF:     begin x_size[ch] = tr.data; cfg_x[ch] = 1'b1; end
      CH_Y_SIZE_OFF:     begin y_size[ch] = tr.data; cfg_y[ch] = 1'b1; end
      CH_SRC_STRIDE_OFF: begin src_stride[ch] = tr.data; cfg_ss[ch] = 1'b1; end
      CH_DST_STRIDE_OFF: begin dst_stride[ch] = tr.data; cfg_ds[ch] = 1'b1; end
      CH_CTRL_OFF: begin
        ch_en[ch] = tr.data[0];
        burst_len[ch] = tr.data[11:8];
        if (tr.data[1]) begin
          if (!ch_en[ch])
            `uvm_error("DMA_REF_MODEL", $sformatf("CH%0d_CTRL.CH_EN was not enabled", ch))
          if (!saw_glbl_en)
            `uvm_error("DMA_REF_MODEL", $sformatf("CH%0d START while DMA_CTRL.GLBL_EN=0", ch))
          if (!(cfg_src[ch] && cfg_dst[ch] && cfg_x[ch] && cfg_y[ch] && cfg_ss[ch] && cfg_ds[ch]))
            `uvm_error("DMA_REF_MODEL", $sformatf("CH%0d START before configuration completed", ch))
          if (!queues_empty(ch))
            `uvm_error("DMA_REF_MODEL", $sformatf("TB consistency: CH%0d START epoch %0d with unconsumed expected queues", ch, transfer_epoch[ch] + 1))
          started[ch] = 1'b1;
          start_count[ch]++; transfer_epoch[ch]++;
          reset_transfer_state(ch);
          align_src_bad = (src_addr[ch][2:0] != 0);
          align_dst_bad = (dst_addr[ch][2:0] != 0);
          align_xsize_bad = ((x_size[ch] % BYTES_PER_BEAT) != 0);
          cfg_xsize_zero = (x_size[ch] == 0);
          cfg_ysize_zero = (y_size[ch] == 0);
          cfg_stride_short = (y_size[ch] > 1) &&
            ((abs_stride(src_stride[ch]) < x_size[ch]) ||
             (abs_stride(dst_stride[ch]) < x_size[ch]));
        // FS 6.7: ALIGN_ERR has priority over every configuration error and
        // neither SETUP error is allowed to launch AXI traffic.
        if (align_src_bad || align_dst_bad || align_xsize_bad) begin
          expected_err_code[ch] = ALIGN_ERR;
          err_code_valid[ch] = 1'b1;
          setup_traffic_expected[ch] = 1'b0;
        end else if (cfg_xsize_zero || cfg_ysize_zero || cfg_stride_short) begin
          expected_err_code[ch] = CFG_ERR;
          err_code_valid[ch] = 1'b1;
          setup_traffic_expected[ch] = 1'b0;
        end else begin
          expected_err_code[ch] = NO_ERROR;
          err_code_valid[ch] = 1'b0;
          setup_traffic_expected[ch] = 1'b1;
          snapshot_channel(ch);
          end
        end
      end
      default: ;
    endcase
  endfunction

  // 名称：next_burst；功能：计算下一笔读/写 burst 的地址和 LEN。除行尾和
  // CHx_CTRL.BURST_LEN 外，还在 4KB 边界截断 burst，保证 AXI 请求不跨页；
  // 用于：scoreboard 比较完成的 AR/AW burst；类型：普通成员函数。
  function bit next_burst(int unsigned ch, bit is_write, output bit [31:0] addr, output int unsigned len);
    expected_burst_t burst_plan;
    addr = '0; len = 0;
    if (ch >= NUM_CH || !started[ch]) return 0;
    // snapshot_channel deliberately omits the error row's write burst and
    // every burst after the first runtime error.  Thus a missing plan is the
    // architectural "no traffic after error" condition, not a guessed LEN.
    if (is_write) begin
      if (expected_write_burst_q[ch].size() == 0) return 0;
      burst_plan = expected_write_burst_q[ch].pop_front();
      if (read_err_row[ch] >= 0 && burst_plan.row >= read_err_row[ch]) return 0;
      write_row[ch] = burst_plan.next_row;
      write_bytes[ch] = burst_plan.next_row_bytes;
      last_write_plan_row[ch] = burst_plan.row;
    end else begin
      if (expected_read_burst_q[ch].size() == 0) return 0;
      burst_plan = expected_read_burst_q[ch].pop_front();
      read_row[ch] = burst_plan.next_row;
      read_bytes[ch] = burst_plan.next_row_bytes;
    end
    addr = burst_plan.addr;
    len = burst_plan.len;
    return 1;
  endfunction

  // 名称：pop_expected_data；功能：弹出该 channel 下一拍期望 R 或 W 数据；用于：scoreboard 对比实际 beat；类型：普通成员函数。
  function bit pop_expected_data(int unsigned ch, bit is_write, output expected_beat_t beat_plan);
    beat_plan.data = '0;
    beat_plan.resp = axi_pkg::AXI_RESP_OKAY;
    if (ch >= NUM_CH) return 0;
    if (is_write) begin
      if (expected_write_q[ch].size() == 0) return 0;
      beat_plan = expected_write_q[ch].pop_front();
    end else begin
      if (expected_read_q[ch].size() == 0) return 0;
      beat_plan = expected_read_q[ch].pop_front();
    end
    return 1;
  endfunction

  // 名称：write_act_rd_ref；功能：接收实际读 burst，消耗二维预测并构造 exp_rd；用于：axi_agent.act_rd 的 analysis callback；类型：UVM analysis callback（名称由 imp 后缀固定）。
  function void write_act_rd_ref(axi_tr_t actual);
    axi_tr_t expected;
    bit [31:0] expected_addr;
    int unsigned expected_len;
    expected_beat_t expected_beat;
    expected = axi_tr_t::type_id::create("exp_rd");
    expected.is_write = 1'b0;
    expected.id = actual.id;
    expected.size = 3'b011;
    expected.burst = axi_pkg::AXI_BURST_INCR;
    if (!next_burst(actual.id, 1'b0, expected_addr, expected_len)) begin
      `uvm_error("DMA_REF_MODEL", $sformatf("Cannot predict read burst for CH%0d", actual.id))
      expected_addr = '0;
      expected_len = 0;
    end
    expected.addr = expected_addr;
    expected.len = expected_len;
    expected.allocate_beats();
    for (int unsigned beat = 0; beat <= expected_len; beat++) begin
      if (!pop_expected_data(actual.id, 1'b0, expected_beat)) begin
        `uvm_error("DMA_REF_MODEL", $sformatf("Missing expected read data for CH%0d beat=%0d", actual.id, beat))
        expected_beat.data = '0;
        expected_beat.resp = axi_pkg::AXI_RESP_OKAY;
      end
      expected.record_read_beat(expected_beat.data, expected_beat.resp, beat == expected_len);
    end
    exp_rd.write(expected);
  endfunction

  // 名称：write_act_wr_ref；功能：接收实际写 burst，消耗二维预测并构造 exp_wr；用于：axi_agent.act_wr 的 analysis callback；类型：UVM analysis callback（名称由 imp 后缀固定）。
  function void write_act_wr_ref(axi_tr_t actual);
    axi_tr_t expected;
    bit [31:0] expected_addr;
    int unsigned expected_len;
    expected_beat_t expected_beat;
    expected = axi_tr_t::type_id::create("exp_wr");
    expected.is_write = 1'b1;
    expected.id = actual.id;
    expected.size = 3'b011;
    expected.burst = axi_pkg::AXI_BURST_INCR;
    if (!next_burst(actual.id, 1'b1, expected_addr, expected_len)) begin
      `uvm_error("DMA_REF_MODEL", $sformatf("Cannot predict write burst for CH%0d", actual.id))
      expected_addr = '0;
      expected_len = 0;
    end
    expected.addr = expected_addr;
    expected.len = expected_len;
    expected.allocate_beats();
    for (int unsigned beat = 0; beat <= expected_len; beat++) begin
      if (!pop_expected_data(actual.id, 1'b1, expected_beat)) begin
        `uvm_error("DMA_REF_MODEL", $sformatf("Missing expected write data for CH%0d beat=%0d", actual.id, beat))
        expected_beat.data = '0;
        expected_beat.resp = axi_pkg::AXI_RESP_OKAY;
      end
      expected.data[beat] = expected_beat.data;
      expected.strb[beat] = '1;
      expected.bresp = classify_write_response(expected.bresp, expected_beat.resp);
    end
    if (fault_matches(actual.id, DMA_FAULT_WRITE, last_write_plan_row[actual.id], 0))
      expected.bresp = fault_plan.resp;
    exp_wr.write(expected);
  endfunction

  // 名称：queues_empty；功能：报告某 channel 的读写期望是否均已消费；用于：scoreboard 的 test-end 完成检查；类型：普通成员函数。
  function bit queues_empty(int unsigned ch);
    return ch < NUM_CH && expected_read_q[ch].size() == 0 && expected_write_q[ch].size() == 0;
  endfunction

  // 名称：transfer_accounted；功能：报告 reference model 的二维读写地址推进是否已到最后一行；用于：scoreboard 的 test-end 完成检查；类型：普通成员函数。
  function bit transfer_accounted(int unsigned ch);
    return ch < NUM_CH && read_row[ch] == y_size[ch] && write_row[ch] == y_size[ch] &&
           read_bytes[ch] == 0 && write_bytes[ch] == 0;
  endfunction

  // 名称：get_expected_final_data；功能：查询预测的目的地址最终数据；用于：scoreboard 比对 BFM memory；类型：普通成员函数。
  function bit get_expected_final_data(bit [31:0] addr, output bit [AXI_DW-1:0] data);
    data = '0;
    if (!expected_final_mem.exists(addr)) return 0;
    data = expected_final_mem[addr];
    return 1;
  endfunction
endclass
