# M7 Code Coverage Phase-A Report

状态：**PASS-only baseline 已建立；按用户确认跳过加密模块。完成后停止，不执行 code-hole closure。**

本报告的 DUT-only 指当前 VCS 可监测的 `dma_tb_top.u_dut` RTL。实际有分母的模块只有 `dma_top`、`dma_apb_csr`。8 类、47 个加密 RTL 实例按用户“没有，加密模块跳过”的确认不统计；因此以下数值不能代表全部 DUT 内部逻辑或 FSM 的覆盖程度。

## A. Scope audit

```text
HISTORICAL_SCOPE_STATUS = TB_CONTAMINATED
DUT_ONLY_SCOPE_VALID = 1
CODE_COVERAGE_SCOPE = DUT RTL ONLY (observable RTL; encrypted modules skipped)
TB_CODE_DENOMINATOR = 0
DUT_ALL_RTL_INSTRUMENTED = 0
FUNCTIONAL_COVERAGE_CLOSURE = PAUSED
```

### 历史污染的实证

历史报告：`/home/jjt/axi/sim/urg_code_unique_20260825_config_toggle_final3`。以下分母直接来自 `modinfo.txt` 的模块自身统计，并非 hierarchy parent 汇总：

| 历史模块 | LINE 命中/分母 | TOGGLE 命中/分母 | BRANCH 命中/分母 |
|---|---:|---:|---:|
| dma_tb_top | 22/25 | 16/18 | 0/2 |
| axi_if | 2/2 | 232/520 | 无分母 |
| apb_if | 无分母 | 157/166 | 无分母 |

A. 当前 Makefile **有** `-cm_hier`：当 `COV=1 COV_SCOPE=dut` 时传入 `../sim/dma_dut_coverage_scope.hier`；`COV` 默认值为 0。代表性历史 smoke VDB 的 `vcmArguments.xml` 只有六个 `-cm` metric、没有 `-cm_hier`。已保存原始 XML，而非依据文件时间推测历史参数。

B. 当前历史 scope 文件内容为 `begin / line+cond+fsm+branch+tgl / -tree dma_tb_top.u_dut / end`，是减号排除 DUT，不是 DUT 正向包含规则。旧 backup 使用 `-module dma_tb_top/axi_if/apb_if/uvm_custom_install_verdi_recording`，也不是包含 DUT 子树的独立白名单。不能把这些不同日期的配置混为同一已验证 baseline。

C. 未发现当前 scope 用 `+file` 或 `+module` 意外包含 TB 的证据。filelist 包含 TB 是正常仿真依赖；历史全局 instrumentation 未限定到 DUT，导致 interface 进入分母。历史 merge 命令也没有通过 report hierarchy 做 DUT 过滤。

D. 上述 TB 自身分母已经证明污染。历史 exact URG command、原始 Makefile/scope、脚本逐行参数索引保存在 [audit](m7_code_phase_a/audit/)。

### 本轮 cm_hier 与 sentinel

文件：`/home/jjt/axi/sim/dut_only_cm_hier.cfg`。

```text
begin
  line+cond+fsm+branch+tgl+assert
  +tree dma_tb_top.u_dut
  -module dma_arb_bind_checker
  -module dma_srst_bind_checker
end
```

`+tree` 包含 DUT 子树；`-module` 只去除验证 bind checker，不排除任何可见 DUT RTL。VCS T-2022.06 实际接受该语法。安装目录的 working example 也使用 `+tree`，但本轮范围判据以编译结果、静态 shape 和 URG 自身分母为准。

- INCLUDED：`dma_tb_top.u_dut`（dma_top）、`dma_tb_top.u_dut.u_csr`（dma_apb_csr）。其余 RTL descendants 被正向规则选中，但加密实例无可监测分母。
- EXCLUDED FROM CODE DENOMINATOR：`dma_tb_top` 自身、`axi_vif`、`apb_vif`、`irq_vif`、两个 bind checker、UVM classes、agents/drivers/monitors、scoreboard、RM、memory model、coverage collector、test classes。
- sentinel：已有 `dma_smoke_test`，seed=1，无场景额外 plusargs；进程=0，UVM_ERROR=0，UVM_FATAL=0，`FINAL PASS AR=4 AW=4 R=10 W=10 B=4 compares=10`。
- 单 VDB URG 显示：LINE 分母 283，COND 48，BRANCH 159，TOGGLE 5504。所有非 DUT 模块自身分母均为 0。最终 merge 保持相同分母。
- 使用 `-show fullhier`，所以 TB/interface、加密模块仍可作为名称出现。`dma_tb_top` 的 hierarchy 行汇总后代 DUT 数据，其 **module 自身** 五个 code metric 都为 `--`；这不是 TB 分母贡献。

首次 sentinel runtime VDB 只有 testdata/common，URG 虽 exit=0 但报告 `Design not yet loaded`。已补入本次 build 的 design/shape/auxiliary 后重做单 VDB URG；保留首次失败日志。此后每个 run 都先复制同一 build 的 21 个静态 schema 文件，再生成新的运行数据；最终 41×21 文件哈希检查全部一致。未从历史 VDB 借用 schema。

[单 VDB URG](urg_m7_code_dut_only_sentinel/dashboard.html) · [最终模块分母](urg_m7_code_dut_only/modlist.txt) · [最终 scope 搜索证据](m7_code_phase_a/audit/final_scope_search.txt)

## B. Build、run 和 baseline

原有 active 路径为 `sim/Makefile → ../tb/dma_smoke.f`，默认 binary 是 `sim/build/dma_simv`。本轮采用独立 binary、csrc、VDB、日志目录，保留旧功能覆盖率资产。本轮通过命令行 `CM_HIER_FLAGS` 选择新 scope；默认 Makefile 和旧 scope 文件未改，普通旧命令仍可能使用原有错误范围，应以本轮记录的命令为准。

```text
cd ../tb && /home/jjt/install/synopsys/vcs/vcs/T-2022.06/bin/vcs -Mdir=../sim/build/m7_code_dut_only/csrc -cm_report unencrypted_hierarchies -full64 -sverilog -timescale=1ns/1ps -ntb_opts uvm-1.2 -assert svaext +vcs+lic+wait +incdir+. -top dma_tb_top -f dma_smoke.f -o ../sim/build/m7_code_dut_only/dma_simv -l ../sim/m7_code_phase_a/logs/dma_compile.log -debug_access+all -debug_region+cell -cm line+cond+fsm+branch+tgl+assert -cm_dir ../sim/cov/m7_code_dut_only/schema/dma_phase_a_build_1 -cm_name dma_phase_a_build_1 -cm_hier ../sim/dut_only_cm_hier.cfg

BUILD_EXIT_STATUS = 0
BINARY_PATH = /home/jjt/axi/sim/build/m7_code_dut_only/dma_simv
BINARY_MTIME_UTC = 2026-09-06T06:13:25.320392+00:00
BINARY_SHA256 = e85516ceadbabb1ee672dcba033a6ed60e6db7abfc6f8e139da4b60bebd40daa
```

实际 compile/run metrics 均为 `line+cond+fsm+branch+tgl+assert`。没有 PATH metric。ASSERT 仍为编译启用项，但 code 报告通过 `-metric line+cond+branch+tgl+fsm` 排除 ASSERT 和 functional GROUP，未把 functional 百分比混入 code baseline。

`-cm_report unencrypted_hierarchies` 是根据本机 `vcs -full64 -help` 验证的选项。实际编译指出其功能已默认开启、未来弃用；它**没有**让加密 RTL 获得内部覆盖率。旧编译 `VCM-NOCOV-ENC` 和本轮加密模块零分母共同证明该限制。没有使用 `-cm_noconst`、`-elfile`、`-line nocasedef`、waiver 或 DUT line exclusion。

本轮没有启用 `-cm_tgl mda`（MDA_TOGGLE=NOT_ENABLED）。本机帮助说明其用于 unpacked multidimensional arrays；例如 CSR 内部 `ch_ctrl_r` 等数组不出现在本轮 toggle 信号明细，而 `ch_cfg_o`/顶层结构体连接有统计。baseline 保留当前实际 extraction 方式，不声称覆盖全部 RTL 信号存储位。

sentinel exact run command：

```text
RES_OPTIONS="attempts:1 timeout:1" /home/jjt/axi/sim/build/m7_code_dut_only/dma_simv +UVM_TESTNAME=dma_smoke_test +UVM_VERBOSITY=UVM_LOW +UVM_MAX_QUIT_COUNT=2 +ntb_random_seed=1 -l /home/jjt/axi/sim/m7_code_phase_a/logs/sentinel.log -cm line+cond+fsm+branch+tgl+assert -cm_dir /home/jjt/axi/sim/cov/m7_code_dut_only/runs/sentinel -cm_name phase_a_sentinel_smoke_1
```

每个 run 的完整额外 plusargs、seed、命令和判断依据见 [manifest](m7_code_dut_only_manifest.txt)、[run_records.json](m7_code_phase_a/run_records.json)、[回归计划](m7_code_phase_a/regression_plan.json)。

40 个已有场景，加上 sentinel，共 **41 runs、31 个现有 testcase class**；全部 FUNCTIONAL PASS、UVM_ERROR=0、UVM_FATAL=0。seed 全为 1，backpressure 补充已有 seed=3 场景。覆盖 config/burst、正常和定向 stride、backpressure、response latency、multi-channel/outstanding、重排/仲裁、IRQ/mask/W1C、CDC、soft reset、FIFO full、setup errors、production B_SLVERR/WR_DECERR、APB PSLVERR。

通常要求标准 `DMA_SCOREBOARD FINAL PASS` 和正常 UVM 收尾；`tc_dma_stride` 是既有 APB+coverage 环境，没有数据 scoreboard FINAL PASS。本轮针对它检查正常完成、APB mismatches=0、序列已有 terminal/error 检查未报错及 UVM_ERROR/FATAL=0；该 PASS 仅代表该现有测试具备的检查，不额外声称完整数据比较。另运行 `dma_norm_2d_stride` 作为已有带数据 scoreboard 的正常 stride 场景。

已知 R_SLVERR、CFG_ALIGN_OVER_CFG、RD_DECERR scenes 没有运行/merge 进本轮 baseline，也没有生成 supplemental FAIL merge。未选择故意执行 START-while-BUSY 等 FS_UNDEFINED 行为的 `tc_dma_config_closure`，未新建任何 testcase。

### DUT-only code baseline（仅可监测 RTL）

| Metric | DUT-only % | 命中 / 分母 | uncovered |
|---|---:|---:|---:|
| LINE | 100.00% | 283 / 283 | 0 |
| COND | 100.00% | 48 / 48 | 0 |
| BRANCH | 100.00% | 159 / 159 | 0 |
| TOGGLE | 36.19% | 1992 / 5504 | 3512 个 bit-direction |
| FSM | N/A | 0 / 0 | UNKNOWN / 无可报告 FSM |

FSM 是 **ENABLED_NO_EXTRACTED_FSM**，不能写成 NOT_ENABLED、0% 或 100%。VCS fsm shape 的 `count=0`，URG 提示 FSM shape 无可报告内容。

正式 exact URG command：

```text
urg -full64 -f /home/jjt/axi/sim/m7_code_phase_a/pass_vdbs.txt -metric line+cond+branch+tgl+fsm -report /home/jjt/axi/sim/urg_m7_code_dut_only -dbname /home/jjt/axi/sim/cov/m7_code_dut_only/official_pass_merge -format both -show ratios -show fullhier -show constvalues -show history -show tests
```

URG_EXIT_STATUS=0。输入文件 [pass_vdbs.txt](m7_code_phase_a/pass_vdbs.txt) 是从显式 manifest 的 eligible PASS/current build/scope-valid 条目生成的 41 条确切 VDB 路径；没有 `find *.vdb` 全目录 merge。合并数据库是 `cov/m7_code_dut_only/official_pass_merge.vdb`。

[最终 URG dashboard](urg_m7_code_dut_only/dashboard.html) · [静态 schema 同源核验](m7_code_phase_a/audit/run_schema_verification.json)

## C. Lowest modules

按各模块已存在 code metrics 中最低百分比升序；无分母项不参与排序。

| Module | LINE | COND | BRANCH | TOGGLE | FSM |
|---|---:|---:|---:|---:|---|
| dma_apb_csr | 100.00% (277/277) | 100.00% (48/48) | 100.00% (155/155) | 36.12% (622/1722) | N/A |
| dma_top | 100.00% (6/6) | N/A | 100.00% (4/4) | 36.22% (1370/3782) | N/A |

## D. Hole ledger

[完整 toggle ledger CSV](m7_code_phase_a/toggle_hole_ledger.csv) 有 **418 条模块/信号位段记录**，含 source file/line、0→1 和 1→0 hit state、缺失方向数、classification、依据、未来候选动作以及原始 URG 行号。按位段宽度展开后恰为 **3512**，与 5504−1992 一致；同一连接在两个模块中的分母保留工具原有计数，不擅自去重。

[LINE](m7_code_phase_a/line_holes.csv)、[COND](m7_code_phase_a/cond_holes.csv)、[BRANCH](m7_code_phase_a/branch_holes.csv) ledger 均只有表头：这些 metric 实际没有 uncovered，未伪造条目。

主要 hole 分类如下。A–H 是证据分级，不是 waiver 批准；所有 future action 仅记录，不执行。

| 代表 ID / metric | Module / source | 信号与 hit state (0→1 / 1→0) | 分类 | 证据 / 潜在后续动作 |
|---|---|---|---|---|
| TGL-004 / TOGGLE | dma_top, rtl/dma_top.sv:18 | pready_o, No / No | F TOOL_OR_COVERAGE_ARTIFACT | CSR:40 固定接 1；不应为翻转制造等待行为。CSR 自身 TGL-302 同一结构。 |
| TGL-414 / TOGGLE | dma_apb_csr, rtl/dma_apb_csr.sv:42 | reg_off[1:0], No / No | F | CSR:43 明确拼接 2'b00；本轮保留分母。 |
| TGL-006 / TOGGLE | dma_top, rtl/dma_top.sv:25 | arid_o[3:2], No / No | B PARAMETER_UNREACHABLE | 固定 4 通道，现有 ID checker:71 要求 ID<NUM_CH；request/response 和 arbiter 同类共 6 条。正式 waiver 前仍需 FS 确认，不发非法 ID。 |
| TGL-417 / TOGGLE | dma_apb_csr, rtl/dma_apb_csr.sv:56 | dma_ctrl_r[31:2], No / No | D DEFENSIVE_OR_ILLEGAL_PATH | RAL:11 明确定义为 RESERVED；RTL 可存储写值不等于合法软件应翻这些位。 |
| TGL-418 / TOGGLE | dma_apb_csr, rtl/dma_apb_csr.sv:57 | dma_int_msk_r[31:4], No / No | D | RAL:16 只有 MASK[3:0]；禁止为 percentage 翻保留位。 |
| TGL-001,005,299 / TOGGLE | dma_top:11,23 / dma_apb_csr:9 | presetn/aresetn, Yes / No | G RESET_CDC_NOT_HIT | 外部 reset 在初始化拉低后释放，未在其后重新拉低；不得与内部 soft-reset 已命中混淆。 |
| TGL-296 / TOGGLE | dma_top, rtl/dma_top.sv:116 | fifo_full[3:1], No / No | A REACHABLE_NOT_HIT | 同结构 CH0 的 full 双向已命中，已有 full 场景主要作用于 CH0；后续评估其他通道。 |
| TGL-298 / TOGGLE | dma_top, rtl/dma_top.sv:123 | wr_err[3:1], No / No | A | production error runs 作用于 CH0，wr_err[0] 双向已命中。 |
| TGL-157 / TOGGLE | dma_top, rtl/dma_top.sv:75 | glbl_en, Yes / No | A | 可写 GLBL_EN 在现有 runs 置 1，未在同一 run 合法 idle 阶段清 0；不是常量。 |
| 数据总线 / TOGGLE | dma_top:34,48,115 | rdata_i/wdata_o/fifo_wdata 的逐位缺口见 CSV | A | memory model:37–39 使用固定数据模式；这些是有效 payload 位，不是 reserved。 |
| 配置单向位 / TOGGLE | dma_top:69,80 / dma_apb_csr:19 | 具体位见 CSV，Yes / No | A | 已命中置 1，但一次 run 内无回到 0；不同 run 的 merge 不创造跨 run transition。仅考虑合法 idle 配置生命周期。 |
| TGL-032 / TOGGLE | dma_top, rtl/dma_top.sv:35 | rresp_i[1:0], No / No | E DUT_BUG_BLOCKED | 合法 read-error scenes 目前 FAIL，未进入 PASS-only baseline；引脚电气上可被驱动，不代表硬件不可达。 |
| TGL-297 / TOGGLE | dma_top, rtl/dma_top.sv:122 | rd_err[3:0], No / No | H REACHABLE_NEEDS_REVIEW | 加密 u_axi_rd 的内部因果尚未证明；不能把全部通道位自动认定为 bug-blocked。 |
| TGL-011,044 / TOGGLE | dma_top:28,49 | arsize_o / wstrb_o, No / No | H | 很可能与固定传输模式有关，但驱动逻辑加密；仅凭 constant observation 不能批准架构豁免。 |
| TGL-065 等 / TOGGLE | dma_top:69 | 配置高位/地址范围等缺口 | H | FS 合法组合、访问窗口、参数和下游影响尚未逐位证明，不自动判不可达。 |

分类统计（位段条目 / 缺失 bit-direction）：

| 分类 | 条目 | 缺失方向 |
|---|---:|---:|
| A REACHABLE_NOT_HIT | 208 | 864 |
| B PARAMETER_UNREACHABLE | 6 | 24 |
| C ARCH_UNREACHABLE | 0 | 0 |
| D DEFENSIVE_OR_ILLEGAL_PATH | 2 | 116 |
| E DUT_BUG_BLOCKED | 1 | 4 |
| F TOOL_OR_COVERAGE_ARTIFACT | 3 | 8 |
| G RESET_CDC_NOT_HIT | 3 | 3 |
| H REACHABLE_NEEDS_REVIEW | 195 | 2493 |

没有条目被强行归入 C：现有证据不足以逐位证明完整架构不可达。parameter-disabled feature 与 state-encoding-bit 也没有被凭空识别；可见模块没有提取出 FSM，加密模块的这类位无法审计。

### FSM / reset / CDC 特别审计

[组件级 FSM 审计](m7_code_phase_a/fsm_audit.csv) 记录每类模块的实例数、states hit/missed、transitions hit/missed 的可用状态。

| 模块 | 实例数 | states hit/missed | transitions hit/missed | 原因 |
|---|---:|---|---|---|
| dma_top | 1 | N/A | N/A | 没有自动提取到 FSM |
| dma_apb_csr | 1 | N/A | N/A | 没有自动提取到 FSM |
| dma_channel | 4 | UNKNOWN | UNKNOWN | 加密跳过 |
| dma_axi_rd / dma_axi_wr | 各 1 | UNKNOWN | UNKNOWN | 加密跳过 |
| dma_arb / dma_fifo | 1 / 4 | UNKNOWN | UNKNOWN | 加密跳过 |
| dma_cdc_ctrl | 4 | UNKNOWN | UNKNOWN | 加密跳过 |
| dma_pulse_sync / dma_sync_2ff | 14 / 18 | UNKNOWN | UNKNOWN | 加密跳过；不推断其一定含 FSM |

因此不能声称 ERROR/DONE/FIFO-stall/soft-reset-abort 的内部 FSM 状态或转换已经覆盖。可见边界证据是：`srst_pulse`、`srst_pulse_aclk`、`srst_cnt_r[3:0]`、`srst_aclk_n`、两域 ACK、`aresetn_int`、`rd_done/wr_done[3:0]` 均双向命中，CH0 FIFO full 也双向命中。这些是 line/toggle 行为证据，不替代 FSM coverage。

## E. Defect interaction

| 已知 scene | 保存的历史失败证据 | 对本 baseline 的含义 |
|---|---|---|
| R_SLVERR | m7_gate3_r_slverr_final.log：UVM_ERROR=2，预期 runtime ERR 未在 CH_STATUS 出现，FINAL FAIL | 排除；read-error 输入/边界的缺失可能受此限制，内部路径加密不可量化。 |
| CFG_ALIGN_OVER_CFG | m7e_CFG_ALIGN_OVER_CFG.console：checker 要求 ALIGN_ERR(3)，实得 CFG_ERR(4)，UVM_ERROR=2 | 排除；其他单一 setup-error PASS 场景不证明组合优先级正确。可见 line/branch 100% 也不能说明 defect 已修复。 |
| RD_DECERR | m7e_rd_decerr.console：outstanding 未 drain (wr=1)，CH_STATUS 无预期 ERR，UVM_ERROR=2 | 排除；read-error 后续状态路径需缺陷/波形分析。 |

这些日志只作为既有 defect 证据，不属于本轮新 build 的 coverage 输入，也未被包装为 supplemental percentage。[历史缺陷日志](m7_code_phase_a/audit/)。

## F. Remaining uncertainty 与交付核验

1. 8 类加密 RTL 无 line/cond/branch/toggle/FSM 内部分母，尤其 channel/AXI FSM 不能给出 state/transition hole。
2. 默认 toggle extraction 未启用 MDA 模式，不能把分母当作所有 RTL storage bits 的普查。
3. 195 条 H（2493 个缺失方向）仍需 FS、波形或加密源码可见性。特别是 AXI SIZE/BURST/WSTRB 常量候选、地址高低位、burst 上界、rd_err 因果。未执行 waiver。
4. B 类依据固定通道实例和现有 checker 合同；由于模块加密，正式 exclusion 仍需下一阶段 FS/设计方确认。
5. stride PASS 保留原有测试的检查边界；未改 RM/scoreboard/coverage collector 来提高通过率。
6. 本轮 95 个 RTL/TB 源文件 SHA-256 前后完全相同。新文件仅为 scope、构建/回归/分析脚本、manifest 和结果。无新增 testcase，无 RTL/验证语义改动，无 functional coverage closure。
7. 本机同步路径为 `C:\Users\10484\Desktop\verilog_project\uvm\dma0802`。本机旧 `tb/dma_smoke.f` 少了已有的 `tc_dma_irq_mask_coverage.sv` 条目：同步时备份后按虚拟机当前 filelist 对齐。同步文件和 SHA-256 结果见随附 `m7_code_phase_a/sync_verification.json`（同步完成后生成）。

本阶段到此停止。baseline、逐项 ledger、已有 defect 限制均已记录；任何新的 testcase、coverage instrumentation 扩展、RTL 修复或 exclusion/waiver 都留待下一轮决定。
