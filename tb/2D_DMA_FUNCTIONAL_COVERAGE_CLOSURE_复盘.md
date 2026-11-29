# 2D-DMA Functional Coverage Closure：调试复盘与面试速记

> 当前代码/日志快照：`C:\Users\10484\Desktop\verilog_project\uvm\dma0802` 与 `/home/jjt/axi/sim/log/final_closure`。本文件只记录已用 bin manifest 和代码核实过的结论。

## 1. 问题出现：coverage 低，不能立刻等同于 testcase 少

目标是在不改 RTL、driver、monitor、scoreboard、reference model 和既有 testcase 行为的条件下补 functional coverage。第一步是增加被动 collector，而非改 DUT 行为：collector 只消费 APB monitor transaction、已完成 AXI transaction 与 monitor 发布的 backpressure observation。

```systemverilog
// dma_env.sv:43-51 -- 原功能链路保留，仅增加 coverage fan-out
agent.monitor.ap.connect(ref_model.apb_imp);
agent.monitor.ap.connect(coverage.apb_imp);
axi_ag.act_rd.connect(dma_sb.act_rd_imp);
axi_ag.act_wr.connect(dma_sb.act_wr_imp);
axi_ag.act_rd.connect(coverage.analysis_export);
axi_ag.act_wr.connect(coverage.analysis_export);
axi_ag.bp.connect(coverage.bp_imp);
```

首轮 merged regression 为：CG_CONFIG 49.52%、CG_STRIDE 52.04%、CG_BURST 85.00%、CG_AXI_BP 58.67%、CG_ERROR 53.33%、CG_UNDEFINED 50.00%。

关键转变不是“多写 test”，而是逐 bin 判断：是否有 stimulus、规格是否允许、架构是否可达、TB 是否能产生、monitor 是否能观察，以及 coverage model 是否定义了不可达 cross。

## 2. 第一轮补测：按语义集中覆盖，而非堆 testcase

使用少量 coverage-oriented test：

- `tc_dma_config_burst`：扫 channel / BLEN / X_SIZE / Y_SIZE / full-partial burst。
- `tc_dma_stride`：扫正、负、零 stride 和 `Y=1` / `Y>1`。
- `tc_dma_axi_backpressure`：复用已有 AR/AW/W ready-stall 与 outstanding knob。
- `tc_dma_error`：复用 AXI response injection 和 APB 配置错误路径。

例如 CONFIG/BURST test 在一次 sequence 中配置四通道的不同 X/Y/BLEN，而不是为每个 bin 建一个 test：

```systemverilog
// dma_coverage_tests.sv:18-22, 39-40
int unsigned x_bytes[dma_pkg::NUM_CH] = '{8, 56, 104, 136};
int unsigned y_rows[dma_pkg::NUM_CH] = '{1, 2, 5, 3};
int unsigned burst_len[dma_pkg::NUM_CH] = '{0, 4, 8, 15};
bit done_irq[dma_pkg::NUM_CH] = '{0, 1, 0, 1};
bit err_irq[dma_pkg::NUM_CH] = '{0, 0, 1, 1};
...
ctrl = (burst_len[ch] << 8) | (err_irq[ch] << 5) |
       (done_irq[ch] << 4) | 32'h3;
```

所有结果按所有 regression 和 coverage test 的 `DMA_FCOV_BIN` 集合并集计算，不能只看单 testcase 的 instance coverage。

## 3. 案例一：AXI_BP 加了 testcase，为什么数值仍没有上涨

`tc_dma_axi_backpressure` 加入后，CG_AXI_BP 仍显示 58.67%。查看 `DMA_FCOV_BIN` 后发现 test 确实命中了 AR/AW/W、1~3 cycle、4~15 cycle，以及 outstanding `0/1/2~4/5~8`。未命中的是 R、B、`sixteen_plus`、`>8` 和关联 cross。

三者看起来都是“未命中 coverage bin”，但工程处理完全不同：

| 未命中项 | 根因 | 工程结论/处理 |
|---|---|---|
| R/B backpressure | coverage 观察条件是 `VALID && !READY`；现有 slave knob 只能延后 RVALID/BVALID，不能把 DUT 的 RREADY/BREADY 拉低 | **BLOCKED BY TB CAPABILITY**；不改 driver/monitor，不伪造 sample |
| `>=16` cycle stall | 协议上可达，但当前 ready-stall knob 是随机的，不能确定性控制 READY low N cycle | **REACHABLE_NOT_HIT** / not deterministically controllable；不能因难命中而 ignore |
| outstanding `>8` | 全局统计为 RD+WR outstanding；4 ID × 每 ID 最多 1 RD + 1 WR | **ARCHITECTURE UNREACHABLE**；从有效 denominator 排除，保留 per-ID checker |

outstanding 的真实采样语义来自 monitor：

```systemverilog
// axi_monitor.sv:93-98, 103-110
function automatic int unsigned outstanding_total();
  foreach (rd_outstanding[id]) total += rd_outstanding[id];
  foreach (wr_outstanding[id]) total += wr_outstanding[id];
  return total;
endfunction
...
observation.outstanding = outstanding_total();
bp_ap.write(observation);
```

coverage 对应只 ignore 由架构上限证明的 `>8`：

```systemverilog
// dma_axi_coverage.sv:176-186
cp_outstanding: coverpoint cov_bp_outstanding {
  bins zero = {0}; bins one = {1}; bins two_to_four = {[2:4]};
  bins five_to_eight = {[5:8]};
  ignore_bins over_eight = {[9:$]};
}
bp_x_outstanding: cross cp_cycles, cp_outstanding {
  ignore_bins over_eight = binsof(cp_outstanding) intersect {[9:$]};
}
```

结论：CG_AXI_BP 是 **CLOSED WITH EXPLICIT WAIVER / BLOCKER**，不是简单的“coverage 未完成”。

## 4. 案例二：CG_STRIDE 上不去，根因是 cross 的有效空间定义错误

relation 有 `SINGLE_ROW/CONTIGUOUS/PADDING/NEGATIVE_LEGAL/TOO_SHORT`，Y 有 `one/multi`。变量笛卡尔积得到十个 cell，但 classification 规定：`Y<=1` 时直接返回 `SINGLE_ROW`；只有 `Y>1` 才会继续判断 stride relation。

```systemverilog
// dma_axi_coverage.sv:229-234
function automatic stride_relation_e classify_relation(int ch);
  if (cfg_y_size[ch] <= 1) return STRIDE_SINGLE_ROW;
  if (abs_stride(cfg_src_stride[ch]) < cfg_x_size[ch] ||
      abs_stride(cfg_dst_stride[ch]) < cfg_x_size[ch])
    return STRIDE_TOO_SHORT;
  ...
endfunction
```

所以 `single_row×multi` 与其余四个 `non-single-row×one` 组合逻辑不可达，属于 coverage-model 问题而非 stimulus gap；用有证明依据的 `ignore_bins` 修正 denominator。

```systemverilog
// dma_axi_coverage.sv:99-117（节选）
relation_x_y: cross cp_relation, cp_y_size {
  ignore_bins single_row_multi =
    binsof(cp_relation) intersect {STRIDE_SINGLE_ROW} &&
    binsof(cp_y_size) intersect {[2:$]};
  ignore_bins contiguous_one = ...;
  ignore_bins padding_one = ...;
  ignore_bins negative_legal_one = ...;
  ignore_bins too_short_one = ...;
}
```

方法论：**coverage cross 的有效空间不能只看变量笛卡尔积，还必须结合分类函数/协议约束分析联合可达空间。**

## 5. 案例三：BURST 的 `partial × max16` 不是没测到，而是不可达

AXI `LEN=15` 表示 16 beat；partial burst 必须小于配置 BLEN；而 BLEN 是 4 bit，最大为 15。因此不可能同时有“实际 16 beat”与“实际长度小于最大配置 BLEN”。

```systemverilog
// dma_axi_coverage.sv:136-142
full_partial_x_length: cross cp_full_partial, cp_length {
  // A maximum-length burst has 16 beats and is necessarily full.
  ignore_bins partial_max16 =
    binsof(cp_full_partial) intersect {0} &&
    binsof(cp_length) intersect {15};
}
```

这是由协议/参数关系证明的 `ARCHITECTURE UNREACHABLE`，不是看到 coverage 不满后主观 waiver。

## 6. 案例四：CG_ERROR=100% 不等于错误功能已验证完整

coverage 只能证明 error scenario 发生，不能证明错误后的 CSR 与恢复行为正确。error test 后续对实际可见的架构状态检查 `ERR_CODE`、`ERR_INT`、`DMA_INT_STA` 和 W1C 恢复；没有虚构顶层 `irq_o` 的直接采样。

```systemverilog
// dma_coverage_tests.sv:291-317（节选）
apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_STATUS_OFF, status);
if (!status[2]) `uvm_error("TC_DMA_ERROR", "CH_STATUS.ERR was not sticky after error")
if (status[7:4] != expected_error_code)
  `uvm_error("TC_DMA_ERROR", $sformatf("ERR_CODE mismatch exp=%0d got=%0d",
                                       expected_error_code, status[7:4]))
apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_INT_STA_OFF, int_status);
if (!int_status[1]) `uvm_error("TC_DMA_ERROR", "CH_INT_STA.ERR_INT was not pending")
apb_read(dma_pkg::DMA_INT_STA_ADDR, dma_int_status);
if (!dma_int_status[1]) `uvm_error("TC_DMA_ERROR", "DMA_INT_STA.CH0 ERR pending bit was not set")
...
apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_INT_STA_OFF, 32'h2);
... // 校验 ERR pending 与 CH_STATUS.ERR 的 W1C 清除
```

结论必须保留：

```text
functional coverage 100% != functional correctness 100%
```

## 7. 最后 STRIDE hole 的关闭：进入 error path，而非污染正常 stride test

修正 denominator 后，CG_STRIDE 仍为 93.33%，仅剩：

```text
relation.too_short
relation_x_y.too_short:multi
```

它们由同一非法条件触发：`Y_SIZE>1 && abs(src_stride)<X_SIZE`（或 dst stride 过短）。正确归属是 CFG_ERR，而非正常 stride transfer。

因此在 `tc_dma_error` 增加 `CFG_STRIDE_SHORT`：

```systemverilog
// dma_coverage_tests.sv:271-278, 358
apb_write(...CH_X_SIZE_OFF,     config_stride_short ? 32'd64 : 32'd40);
apb_write(...CH_Y_SIZE_OFF,     config_stride_short ? 32'd3  : 32'd2);
apb_write(...CH_SRC_STRIDE_OFF, config_stride_short ? 32'd32 : 32'd64);
apb_write(...CH_DST_STRIDE_OFF, 32'd64);
...
"CFG_STRIDE_SHORT": begin
  config_stride_short = 1'b1; expected_error_code = 4'd4;
  err_irq_enable = 1; mask_nonzero = 1;
end
```

`+UVM_TESTNAME=tc_dma_error +FCOV_ERROR_PATH=CFG_STRIDE_SHORT` 通过 VCS 编译和仿真，`UVM_ERROR=0`、`UVM_FATAL=0`，同时命中：

```text
CG_STRIDE|relation|too_short
CG_STRIDE|relation_x_y|too_short:multi
```

CG_STRIDE 因此从 93.33% 到 100%。

## 8. 当前最终结果：以最新 final-closure bin 并集为准

| Coverage group | 最新 merged 结果 | 工程结论 |
|---|---:|---|
| CG_CONFIG | **92.86%** | 尚未闭环；仍缺 `x_beats.short`，以及 `ch0:long`、`ch1:one/long`、`ch2:one`、`ch3:one/long`。当前日志和代码均未证明 100%，不能写成已完成。若继续 closure，应只在 `tc_dma_config_burst` 增加少量 directed transaction。 |
| CG_STRIDE | **100%** | 合法 stride 与 `CFG_STRIDE_SHORT` error path 已闭环。 |
| CG_BURST | **100%** | 合法 burst 已覆盖；`partial×max16` 已证明不可达。 |
| CG_AXI_BP | **66.67%** | **CLOSED WITH EXPLICIT WAIVER / BLOCKER**：R/B 为 TB capability blocker；`>=16` 为 reachable-not-hit；`>8` 为 architecture unreachable。 |
| CG_ERROR | **100%** | 覆盖与 ERR_CODE / ERR_INT / DMA_INT_STA / W1C 的功能检查配套。 |
| CG_UNDEFINED | **100%** | 仅包含当前代码实际定义的 **4KB**（page-safe/illegal）与 **BUSY 时 APB config-write/START-write** 观察项。 |

## 9. 面试口述版本（约 2 分钟）

我做过一次二维 DMA 的 functional coverage closure。难点不是写 coverpoint，而是区分 coverage hole 的来源。第一轮回归后，AXI backpressure test 加了但 coverage 没涨。我通过 bin manifest 证明 testcase 已经命中 AR/AW/W，只是 R/B backpressure 需要 DUT 的 RREADY/BREADY 拉低，而当前 TB 只能延后 response VALID，所以这是 TB capability blocker；`>=16` stall 是可达但没有确定性 knob；`>8` 则是四个 ID、每 ID 一读一写约束下的架构不可达。这三类未命中 bin 的处理完全不同。

另一个问题是 stride cross 无法收口。检查分类函数后发现 Y=1 时 relation 必然是 single-row，原 cross 包含五个逻辑不可能的组合，属于 coverage model 问题。修正有效 denominator 后，剩下的两项是多行且 stride 小于 X_SIZE 的 CFG_ERR。我没有把它混进正常 stride test，而是在已有 error test 中增加 CFG_STRIDE_SHORT，同时检查错误码、中断状态和 W1C 恢复，也一次命中两个 stride bin，把 CG_STRIDE 从 93.33% 提升到 100%。

这次我学到：coverage closure 不是追 100% 数字，而是对每一个 hole 区分 testcase gap、coverage modeling error、TB capability blocker 和 architecture unreachable，并让每个 ignore、waiver 或新增 test 都有代码、规格和日志依据。
