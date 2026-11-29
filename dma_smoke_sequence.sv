import uvm_pkg::*;
`include "uvm_macros.svh"
import apb_pkg::*;

// 合法正常模式的 APB 配置 sequence。它先完成所有 channel 的寄存器配置和
// START，再统一轮询状态，因此多个 DMA 通道可并发运行，并为 AXI reactive
// slave 产生地址并发、读数据交织及写响应重排的测试窗口。
class dma_smoke_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_smoke_sequence)
  // 以下参数由 test 在启动 sequence 前覆盖，用于形成不同规模、burst 和
  // stride 的 DMA 场景；默认值对应一个小型、正向地址递增的 smoke test。
  int unsigned active_channel_count = 1;
  int unsigned x_bytes = 40;
  int unsigned y_rows = 2;
  int unsigned burst_len_value = 3;
  int signed stride_value = 64;
  int unsigned terminal_poll_budget = 8192;
  bit negative_source_stride = 1'b0;
  bit force_4kb_boundary = 1'b0;
  // 每通道的软件观测状态。轮询到 DONE 或 ERROR 后置位，避免重复读取并
  // 使最终报告能区分硬件报错与轮询超时。
  bit active[dma_pkg::NUM_CH], completed[dma_pkg::NUM_CH], errored[dma_pkg::NUM_CH];

  // 名称：构造函数；功能：建立合法正常模式 DMA 配置 sequence；用于：dma_smoke_test run_phase；类型：UVM object 构造函数。
  function new(string name = "dma_smoke_sequence"); super.new(name); endfunction

  // 名称：body；功能：验证参数后，经 APB 依次配置 1~NUM_CH 个 DMA channel，
  // 再统一启动、轮询 DONE/ERROR 并报告未完成通道；用于：sequence.start 后
  // 执行；类型：UVM sequence body task。
  task body();
    bit [31:0] src, dst;
    bit [31:0] ctrl;
    bit err_code_stabilization_timed_out[dma_pkg::NUM_CH];

    if (active_channel_count == 0 || active_channel_count > dma_pkg::NUM_CH)
      `uvm_fatal("DMA_SEQUENCE", "active_channel_count must be 1..NUM_CH")
    if ((x_bytes % 8) != 0 || y_rows == 0 || burst_len_value > 15)
      `uvm_fatal("DMA_SEQUENCE", "Sequence generated a non-normal DMA configuration")
    if (force_4kb_boundary && active_channel_count != 1)
      `uvm_fatal("DMA_SEQUENCE", "4KB boundary sequence uses one channel so both regions are unambiguous")

    // 先使能 DMA 全局模块；CH_CTRL 先写配置+CH_EN，再保持配置写 START。
    ral_write(ral.dma_ctrl, 32'h0000_0001);
    ctrl = (burst_len_value << 8) | 32'h1; // CH_EN; START is asserted by the helper's second write.
    for (int unsigned ch = 0; ch < active_channel_count; ch++) begin
      // Source (0x0000-0x1fff) and destination (0x2000-0x3fff) are separate
      // BFM regions.  This prevents a flat-memory alias from hiding a wrong
      // DMA direction.  The directed 4KB case starts at xxF0 on both sides.
      if (force_4kb_boundary) begin
        src = 32'h0000_0ff0;
        dst = 32'h0000_2ff0;
      end else begin
        src = negative_source_stride && ch == 0 ? 32'h0000_0200 : ch * 32'h400;
        dst = 32'h0000_2000 + ch * 32'h400;
      end
      active[ch] = 1'b1;
      // 一次写齐源/目的地址、二维传输尺寸和行间 stride；仅 channel 0
      // 可选择负源 stride，以覆盖反向行地址计算。
      ral_write(ral.src_addr[ch], src); ral_write(ral.dst_addr[ch], dst);
      ral_write(ral.x_size[ch], x_bytes); ral_write(ral.y_size[ch], y_rows);
      ral_write(ral.src_stride[ch],
        negative_source_stride && ch == 0 ? -stride_value : stride_value);
      ral_write(ral.dst_stride[ch], stride_value);
    end
    for (int unsigned ch = 0; ch < active_channel_count; ch++) begin
      check_idle(ch);
      // 两笔均携带完整 CH_CTRL 配置，保证第二笔 START 不会清除 BURST_LEN/IRQ。
      configure_and_start(ch, ctrl);
    end

    // Sticky terminal status permits a shared, per-channel poll after all
    // STARTs have been issued, preserving transfer concurrency.
    for (int unsigned ch = 0; ch < active_channel_count; ch++)
      wait_terminal(ch, completed[ch], errored[ch], terminal_poll_budget);
    for (int unsigned ch = 0; ch < active_channel_count; ch++)
      if (completed[ch])
        clear_channel_status(ch);
  endtask
endclass
