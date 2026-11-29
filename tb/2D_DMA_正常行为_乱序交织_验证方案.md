# 2D DMA 验证方案：正常行为、乱序交织与 Outstanding（阶段 A）

> 本文是后续编写或改造原 UVM 验证工程的**实施主方案**。
>
> 输入：FS `2D_DMA_Functional_SPEC_v2_0`、原《验证方案.pdf》、原 `dmatest.xlsx`。
>
> 本阶段目标：在不验证 IRQ、异常/错误路径的前提下，完成正常 2D DMA 功能及 AXI **跨通道乱序返回、读数据交织、outstanding 和 FIFO 流控**验证。

---

## 1. 范围定义：本阶段做什么、不做什么

### 1.1 In scope（本阶段必须完成）

1. APB 对正常 DMA 配置所必需寄存器的读写：全局使能、通道使能、源/目的地址、X/Y、stride、burst length、START、BUSY/完成状态。
2. 合法配置下的 1D/2D copy：多行、正/负 stride、不同 burst 长度、尾 burst 缩短。
3. 四通道并行搬运，通道 ID 映射、通道之间的数据/状态/FIFO 隔离及固定优先级仲裁。
4. AXI 合法 backpressure：ARREADY、AWREADY、WREADY、RVALID、BVALID 可独立延迟或随机变化；所有 `RRESP/BRESP=OKAY`。
5. 跨通道 AXI read response 的**乱序和 beat 级交织**：不同 RID 的 R beat 可按任意合法顺序返回；同一 RID 内仍保持 burst 内顺序和 RLAST 规则。
6. 跨通道 write response 的乱序：不同 BID 的 B response 可按任意合法顺序返回；同一通道仅有一笔未完成写事务。
7. 每个 AXI ID 的 read/write outstanding 上限为 1、读 FIFO 满/空附近、读写节奏不匹配时的无丢失/无串扰/无死锁验证。
8. 4KB 边界附近的定向传输：记录并检查 AR/AW 不跨 4KB；不对 FS 尚未定义的内部拆分调度顺序作额外假设。
8. 常见、确定性的 AXI/APB SVA，作为协议和状态不变量的辅助防线。

### 1.2 Out of scope（明确不验证，也不作为 bug 判定）

- `irq_o`、DONE/ERR IRQ enable、DMA_INT_MSK、DMA_INT_STA、通道 INT_STA W1C 的功能验证。
- 所有错误与异常路径：非法 APB 地址、地址未对齐、X/Y/stride 非法、RRESP/BRESP 非 OKAY、软复位/传输中 reset、错误码、错误恢复。
- source/destination overlap，以及 FS 未定义的 4KB 内部拆分调度顺序等事项。
- 性能指标 signoff；本阶段仅记录传输周期、stall 周期供定位，不以吞吐数值判定通过。

**固定配置约定**：所有正常 test 都写入合法、8-byte 对齐的 src/dst 地址，`X_SIZE` 为 8 的倍数，`Y_SIZE>=1`；当 `Y_SIZE>1` 时，两个 stride 的绝对值均不小于 X_SIZE。IRQ enable 始终为 0，AXI response 始终为 OKAY。

---

## 2. 关键 AXI 解释：这里的“乱序交织”究竟是什么

### 2.1 DUT 能支持的并发上限

根据 FS：每通道同时最多 1 笔 read outstanding 和 1 笔 write outstanding。因此，在 4 个通道同时活动时，验证环境应能观察并驱动：

| 类型 | 每通道 | 全局理论上限 | 事务标签 |
|---|---:|---:|---|
| Read outstanding | 1 | 4 | `ARID/RID = channel_id` |
| Write outstanding | 1 | 4 | `AWID/BID = channel_id` |

这里的重点不是让**同一通道**堆积多笔 AR/AW（这违反 FS 约束），而是让 CH0–CH3 的事务并存，并利用不同 AXI ID 验证返回路径不会错误地假定“先发先回”。

### 2.2 合法读数据交织模型

当 CH0、CH1、CH2、CH3 的 AR 都已握手后，AXI memory model 可以按下列合法方式在 R 通道返回：

```text
AR accepted: CH0(ID0), CH1(ID1), CH2(ID2), CH3(ID3)

R beats: ID2[0], ID0[0], ID2[1], ID1[0], ID3[0], ID0[1], ...
                         ^
                         不同 RID 的 beat 可以穿插
```

约束（必须始终满足）：

- 同一 RID 的 beat 数据和顺序必须与该 RID 对应 AR burst 一致。
- 每个 RID 的 `RLAST` 仅出现在其第 `ARLEN+1` 个 beat。
- `RID` 必须对应一笔尚未结束的 AR；不得凭空生成 response。
- 若 DUT 把 `RREADY` 拉低，memory model 必须保持当前 `RID/RDATA/RRESP/RLAST` 不变直到握手。

### 2.3 合法写响应乱序模型

当多个通道的 AW/W 均已完成后，memory model 可返回：`BID=CH3`、`BID=CH1`、`BID=CH0`、`BID=CH2`。这用于确认 DUT 根据 BID 归属完成事件，而非按 AW 发出次序匹配 B。

限制：同一 BID 的 response 顺序不逆序；本 DUT 每通道 write outstanding=1，因此每个 BID 在任一时刻最多有一笔 B 待返回。

---

## 3. 保持原方案框架的环境改造

原方案的基本结构正确，本阶段不重建环境，只做以下范围收敛和能力增强。

```text
virtual_sqr
  ├─ apb_agent (active)           保留：合法配置、START、状态轮询
  └─ axi_slave_agent (reactive)   强化：乱序/交织/背压调度

tb_top / base_test
  └─ pclk、aclk、initial reset    直接产生；不是 UVM agent，也不参与随机激励

DUT
  ├─ APB monitor                  → ref_model（配置快照）
  ├─ AXI monitor                  → scoreboard / outstanding tracker / coverage
  └─ AXI memory model             ↔ AXI reactive driver

ref_model                          只预测正常 2D 数据、地址和 burst
scoreboard                         按 channel/ID 校验，不按全局时间顺序比较
protocol SVA                       次要防线，绑定接口级确定规则
irq_agent                          本阶段不实例化或置 passive/disable
error injection                    本阶段编译可保留，所有 sequence 禁止调用
```

### 3.1 组件职责与改造要求

| 原组件 | 阶段 A 处理 | 必须具备的能力 |
|---|---|---|
| `virtual_sqr` | 保留 | 原子地启动 1–4 个通道；控制 AXI slave 的调度模式与 seed |
| `tb_top` / `base_test` 的时钟复位逻辑 | 保留为基础设施 | 直接产生 pclk、aclk 和 initial reset；可由 test 配置固定时钟比，不建立时钟复位 UVM agent，也不在传输中插 reset |
| `apb_agent` | 保留 | 合法 CSR 配置、START、自清检查、BUSY/完成状态轮询；不配置/检查中断寄存器 |
| `axi_agent` | 保留并强化 monitor | 采集 AR/R/AW/W/B handshake，输出带时间戳、ID、burst 序号、beat 序号的 transaction |
| `axi_mem_model` | 本阶段核心改造 | memory array、独立 AR/AW/W ready、R scheduler、B scheduler、OKAY-only response |
| `ref_model` | 收敛 | 仅生成每通道/每行/每 burst 的期望地址和 data；不产生 IRQ/error 预测 |
| `scoreboard` | 本阶段核心改造 | 按 `channel_id/RID/BID` 建队列或关联数组；禁止按“全局 R 到达顺序”出队 |
| `irq_agent` | 删除连接或 `enable_irq_agent=0` | 不采样、不比较、不作为 test 完成条件 |
| `coverage` | 重构重点 | 优先采样交织深度、返回乱序、outstanding 峰值、FIFO/backpressure 组合 |
| `SVA` | 保留为辅助 | 覆盖 valid 稳定、LEN/LAST、ID、outstanding 上限；不替代数据 scoreboard |

---

## 4. Transaction、参考模型与 scoreboard 的关键设计

### 4.1 必须携带的关联键

为避免乱序环境下“比对错队”，AXI monitor 记录至少应含：

```systemverilog
typedef struct {
  int unsigned channel_id;     // 从 AXI ID 或配置上下文得到，0..3
  bit [3:0]    axi_id;
  int unsigned row_idx;
  int unsigned burst_idx;
  int unsigned beat_idx;
  bit [31:0]   addr;
  bit [63:0]   data;
  bit          last;
  longint      accept_cycle;
} dma_axi_beat_t;
```

推荐关联键：`{channel_id, row_idx, burst_idx}`。`RID/BID` 仅区分通道，无法在未来扩展为“同 ID 多笔 outstanding”时独立区分事务；但本阶段可利用 FS 的每通道 outstanding=1 约束，在同一 ID 上唯一定位当前 transaction。

### 4.1.1 AXI transaction 的逐 beat 收集约定

读、写 transaction 均以自身的 `beat_index` 记录当前 burst 内的进度；不同 transaction（包括并行的读、写）各自保存该状态，不能共享全局计数器。

- R handshake 调用 `record_read_beat(rdata, rresp, rlast)`，将每拍的 `RDATA/RRESP/RLAST` 作为不可拆分记录追加到 `r_beat_q`。
- W handshake 在确认 `beat_index` 未越界后调用 `record_write_beat(wdata, wstrb)`；该函数仅按 transaction 的 `beat_index` 写入 `data[]/strb[]`。monitor 集中检查数组边界与 `WLAST == (beat_index == AWLEN)`，并据此判定观测到的 burst 是否结束；driver 仅在条件保护后按正常协议推进自身 B-response 调度状态。

因此 AXI driver 与 monitor 都不得直接写 `data[]/strb[]`；transaction 不承担协议报错职责，所有写 burst 的协议错误均由 monitor 报告。monitor 将完整实际 transaction 转入等待 B response 的队列；driver 则维护独立的 BFM 内部队列。

### 4.2 Reference model（正常行为）

对每一个已接受的合法 APB START，reference model 应在启动时**锁存配置快照**，并生成：

```text
for row = 0 .. Y_SIZE-1:
  src_row = SRC_ADDR + row * SRC_STRIDE
  dst_row = DST_ADDR + row * DST_STRIDE
  将 X_SIZE 按 min(剩余 beats, BURST_LEN+1) 切分为 burst
  对每个 beat，从 initial memory[src_addr] 取期望数据
  期望写入 final memory[dst_addr]
```

本阶段不让 reference model 依赖 R 返回的时间顺序；它只计算“每个通道应该最终写什么、每个 burst 应该请求什么”。

### 4.3 Scoreboard 的三层检查

1. **请求层（AR/AW）**：按通道比较地址、ID、size、burst type、LEN、行/ burst 顺序；允许不同通道彼此穿插。
2. **数据层（R/W）**：R 按 RID 找回该通道当前 read burst，再按该 ID 的 beat index 比较 `RDATA/RLAST`；W 按通道当前 write burst 比较地址隐含顺序、`WDATA/WSTRB/WLAST`。最终再比较 destination memory。
3. **完成层（B/状态）**：B 按 BID 归属到对应通道；只有该通道最后一个 B handshake 后才允许其任务完成。全局 test 结束条件是所有启动通道均完成且所有期望队列为空。

禁止的实现：一个全局 FIFO 收集 expected R，再与实际 R 逐拍 FIFO 比较。这在合法跨 RID 交织时必然产生假错。

---

## 5. AXI Memory Model：本阶段最重要的实现规范

### 5.1 四个独立可配置通道

| 接口通道 | 控制参数 | 正常行为约束 |
|---|---|---|
| AR | `arready_delay/min/max` | 可随机 delay；握手后建入 read pending 表 |
| R | `r_start_delay`, `r_gap`, `r_schedule_mode` | 只返回 OKAY；支持 cross-ID beat interleave；RVALID 受 RREADY 正确保持 |
| AW/W | `awready_delay`, `wready_delay` | 可独立 stall；完整 W burst 才建入 B pending 表并更新 memory |
| B | `b_delay`, `b_schedule_mode` | 只返回 OKAY；支持 cross-BID reorder；BVALID 受 BREADY 正确保持 |

### 5.2 建议的调度模式

| Mode | R scheduler | B scheduler | 用途 |
|---|---|---|---|
| `IN_ORDER` | 依 AR 接收次序完整返回 burst | 依 AW 接收次序 | smoke、定位基础问题 |
| `ROUND_ROBIN` | 对所有 active RID 轮转，每次 1 beat | 对 pending BID 轮转 | 稳定覆盖交织 |
| `REVERSE_READY` | 优先最新进入 pending 的 RID | 最新完成 W 的 BID 优先 | 可重复的乱序压力 |
| `RANDOM_LEGAL` | 每次从 active RID 中随机选一个，保持每 ID 顺序 | 随机选择 pending BID | regression 主力 |
| `CHANNEL_STALL` | 指定一个通道的 R 或 B 长 delay，其余正常 | 同左 | 验证隔离、避免 HOL 假设 |

所有 mode 都只能产生合法协议：不可修改已置位的 valid payload，不可返回错误 response，不可让同一 ID 的 data 逆序。

### 5.3 Outstanding tracker（独立于 scoreboard）

实现一个轻量 `dma_outstanding_tracker`，在 AXI monitor 中按 ID 维护：

```text
rd_outstanding[id] : AR handshake +1；该 ID 的 RLAST && RREADY handshake -1
wr_outstanding[id] : AW handshake +1；对应 BID 的 BVALID && BREADY handshake -1
```

必须报告并覆盖：

- 任一 ID 的 read/write outstanding 大于 1（FS 违例）。
- 同一 ID 在前一事务未 RLAST/B handshake 前再次 AR/AW。
- 全局读/写 outstanding 峰值为 1、2、3、4；关键覆盖 bin 为 4。
- 在 R/W/B 背压下 outstanding 长时间维持，再正确释放。

---

## 6. 测试清单与通过条件

每个 test 使用唯一且可复现 seed；数据 pattern 必须包含 `{channel,row,burst,beat}` 信息，不能只用全 0 或递增地址，避免通道串扰被掩盖。

| Test | 优先级 | 场景 | 核心通过条件 |
|---|---:|---|---|
| `dma_norm_smoke_1ch` | P0 | CH0，Y=1，单 burst，IN_ORDER | 数据/地址/LEN/LAST 正确；无 SVA/scoreboard 错误 |
| `dma_norm_2d_stride` | P0 | 1 通道，多行，正 stride、负 stride、padding | 每行 src/dst 地址、最终 memory 正确 |
| `dma_norm_tail_burst` | P0 | X 覆盖 1/2/15/16 beats 和尾 burst | ARLEN=AWLEN，尾 burst 不多/不少 beat，LAST 正确 |
| `dma_mc_inorder` | P0 | CH0–CH3 同时启动，IN_ORDER | ID=channel，数据隔离，固定优先级可观察 |
| `dma_rd_interleave_rr` | P0 | 4 个通道、多个 burst，R=`ROUND_ROBIN` | 不同 RID 的 R beat 实际交织；各 ID 数据顺序/last 正确；最终 memory 正确 |
| `dma_rd_interleave_random` | P1 | 4 通道，R=`RANDOM_LEGAL`，随机 AR/R delay | 覆盖多种 RID 切换；无 global-FIFO 假错；scoreboard 全部清空 |
| `dma_b_reorder` | P1 | 4 通道，B=`REVERSE_READY`/`RANDOM_LEGAL` | B 返回顺序与 AW 发出顺序不同；各通道完成不串扰 |
| `dma_rw_independent_stall` | P1 | 分别给 AR、R、AW、W、B 单独/组合 backpressure | 传输无丢失、payload 稳定、完成只在最后 B 后 |
| `dma_outstanding_saturate` | P1 | 四通道、大于一 burst/行、R/B 延迟使各 ID 的请求保持未完成 | 每个 active ID 均发生 read/write；任一 ID 的 outstanding 始终不超过 1；全局并发仅记录、不作 pass/fail |
| `dma_4kb_boundary` | P1 | CH0 从 source 0x0FF0 搬至 destination 0x2FF0，64-byte、16-beat 配置 | AR/AW 都实际到达页尾窗口；任何单笔 INCR burst 均不跨 4KB；不约束 FS 未定义的拆分调度顺序 |
| `dma_fifo_near_full_resume` | P1 | 写侧慢、读侧可用；填充某通道 read FIFO 后恢复 | RREADY 节流（如 DUT 可见）、无 overflow/数据丢失，恢复后完成 |
| `dma_channel_isolation_stall` | P1 | 仅一个通道的 R 或 B 被长 delay，其他通道正常 | 其他通道仍正确服务/完成；被阻塞通道恢复后正确完成 |
| `dma_random_legal_interleave` | P2 | 1–4 通道，合法随机 cfg，随机 R/B 调度与反压 | 所有启动通道数据正确；交织/outstanding 覆盖收敛 |

### 6.1 乱序交织 test 的准入条件

以下三个条件全部成立才允许把 test 标为“真正覆盖乱序/交织”，而不是只跑了多通道：

1. 同一时刻或重叠窗口内，至少 2 个不同 ID 的 read outstanding 存在。
2. 实际 R handshake 序列中存在 `RID` 切换（例如 `0,1,0`），且至少有一次在某 RID 的 burst 未完成时切换到另一个 RID。
3. 对 B reorder test，至少出现一对 AW 接收顺序 `A→B`，但 B handshake 顺序为 `B→A`。

上述条件应由 coverage 或 test-end checker 量化，不能只看波形主观判断。

---

## 7. Coverage 计划：以并发与交织为第一优先级

### 7.1 必须达到 100% 的关键 bins

| Coverpoint / Cross | bins |
|---|---|
| 每 ID `rd_outstanding` | 观察到 1；任何时刻不得大于 **1** |
| 每 ID `wr_outstanding` | 观察到 1；任何时刻不得大于 **1** |
| 活动通道数 | 1, 2, 3, 4 |
| R interleave depth | 0（无交织）, 2 IDs, 3 IDs, 4 IDs |
| R schedule mode | IN_ORDER, ROUND_ROBIN, REVERSE_READY, RANDOM_LEGAL |
| B response order | in-order, reordered-2-ID, reordered-3+-ID |
| 每个 channel 的 RID/BID 映射 | CH0–CH3 全覆盖 |
| stall 位置 | AR, R, AW, W, B, R+W, R+B |
| `channel × r_interleave_depth` | 每个 CH 均参与至少一次 2-ID+ 交织 |
| `active_channel_count × per-ID outstanding` | 4 通道时每个 active ID 均完成读、写活动，且全程不超过 1 |

### 7.2 辅助功能覆盖

- `X_SIZE`：1 beat、短 burst、满 burst、尾 burst。
- `Y_SIZE`：1、2、>2；stride：正、负、padding。
- 每通道发生 `RREADY` backpressure / 长 R gap / 长 B gap 的组合。
- 多通道竞争时的首个 AR/AW 服务通道，检查固定优先级。

覆盖率 closure 的顺序：先清空关键并发/交织 bins，再补数据尺寸和 stride 边界；不是反过来。

---

## 8. SVA：协议常规检查为辅，不代替主验证

断言只检查 DUT 可观测、具有确定性定义的行为。memory model 的错误 response 或非法 AXI stimulus 在本阶段不产生。

| ID | 断言/检查 | 目的 |
|---|---|---|
| SVA-APB-01 | APB access phase 中 `PREADY==1`（若 RTL/FS 固定定义） | 基本 APB 时序 |
| SVA-AXI-01 | ARVALID && !ARREADY 时 ARADDR/ARID/ARLEN/ARSIZE/ARBURST 稳定 | 请求稳定性 |
| SVA-AXI-02 | AWVALID && !AWREADY 时 AW payload 稳定 | 请求稳定性 |
| SVA-AXI-03 | WVALID && !WREADY 时 WDATA/WSTRB/WLAST 稳定 | 写数据稳定性 |
| SVA-AXI-04 | AR/AW：ID 为 0..3，SIZE=3，BURST=INCR，LEN<=15 | FS 协议约束 |
| SVA-AXI-05 | 每个 AW burst 的 W handshake 次数为 AWLEN+1，WLAST 仅在最后一拍 | W burst 完整性 |
| SVA-AXI-06 | 每 ID read outstanding<=1，RLAST handshake 前不再接受该 ID 新 AR | FS 微架构约束 |
| SVA-AXI-07 | 每 ID write outstanding<=1，B handshake 前不再接受该 ID 新 AW | FS 微架构约束 |
| SVA-AXI-08 | 合法 DMA 写的 WSTRB=8'hFF | 无 partial write |
| SVA-CTRL-01 | START 写入后自清；合法启动后 BUSY 置位，最后 B 后才能退出 busy | 正常控制闭环 |

注意：`RDATA/RID/RLAST` 和 `BID/BRESP` 由 memory model 驱动，针对它们的协议稳定性可在 AXI slave BFM 自检或 interface assertion 中检查；它们不应被误记为 DUT 驱动错误。

---

## 9. 实施顺序（后续改造工程必须按此推进）

| Step | 要改/要写的内容 | 验收证据 |
|---|---|---|
| A0 | 审计原工程：确认 top、interface、DUT port、已有 agent 的实际名称和连接 | compile 通过；输出差异清单，不猜接口 |
| A1 | 用配置开关禁用 irq_agent、error injection、mid-transfer reset test | 旧 smoke 可跑，IRQ/error 相关 analysis port 不再阻塞 scoreboard |
| A2 | 整理正常 reference model：配置快照、2D 地址、burst/beat 期望 | `dma_norm_smoke_1ch` 通过；故意篡改 memory 可被抓到 |
| A3 | 改写 scoreboard 为 per-channel/per-ID 队列 | `dma_mc_inorder` 通过；不同通道 AR/R 不因全局顺序产生假错 |
| A4 | 在 axi_mem_model 增加 IN_ORDER 与可控 R/B delay | `dma_rw_independent_stall` 通过；波形可见 valid 保持 |
| A5 | 增加 ROUND_ROBIN/REVERSE_READY 调度、outstanding tracker 和 coverage | `dma_rd_interleave_rr`、`dma_b_reorder` 满足准入条件 |
| A6 | 增加 RANDOM_LEGAL、FIFO 近满和单通道长 stall | peak=4、关键交织 bins 全中；无死锁/漏数 |
| A7 | 完成 SVA、回归脚本、seed/replay、覆盖率报告 | P0/P1 全绿；无未解释 assertion/scoreboard error |

每步完成后再进行下一步。若实际 RTL 不支持 FS 所述的某个并发能力，先保存最小复现并标为“FS/RTL 差异”，不要通过弱化 test 或 scoreboard 让其静默通过。

---

## 10. Test 完成、失败分类与报告格式

### 10.1 正常 test 的完成判定

所有已启动通道同时满足以下条件：

- 该通道的最后一个期望 write burst 已完成对应 B handshake。
- reference model / scoreboard 中该通道的 AR、R、AW、W、B 期望队列均为空。
- 目的 memory 与 reference final memory 一致。
- 全部启用的 SVA 通过；outstanding tracker 回到 0。

不以 `irq_o` 为 test 完成条件。

### 10.2 失败分类（每次回归必须标注）

| 类别 | 例子 | 首先检查 |
|---|---|---|
| `DUT_DATA` | memory 最终值错误、W data 串通道 | 配置快照、RID 到 FIFO/写路径归属 |
| `DUT_PROTOCOL` | valid payload 改变、LAST/ID/LEN 错误、outstanding 超限 | 对应 SVA、第一个 handshake |
| `TB_MODEL` | memory model 发出非法 RID/RLAST、错误的交织调度 | pending 表、valid 保持规则 |
| `TB_SCOREBOARD` | 仅在交织模式假错，global FIFO 假设 | per-ID key、队列出队条件 |
| `FS_RTL_GAP` | RTL 与 FS 并发/优先级描述不一致 | 最小 testcase、波形、FS 条目 |

### 10.3 每轮回归最低报告

```text
Commit / simulator / seed set:
Tests: pass / fail / not-run
R interleave observed: <RID sequence sample, depth>
B reorder observed: <AW order vs B order sample>
Outstanding peak: read=<n>, write=<n>
Scoreboard / SVA errors: <count>
Coverage: key bins <hit/total>
Open issues: <ID, owner, next action>
```

---

## 11. 后续助手执行约束

在依据本方案创建或修改验证工程时，助手必须：

1. 先读取真实 RTL、interface、filelist 和已有 UVM 类；只在确认命名和连线后修改代码。
2. 保持原方案的框架和已有可用组件，优先最小改造；新增能力集中在 `axi_mem_model`、AXI monitor、scoreboard、coverage 和 test/sequence。
3. 先实现 `IN_ORDER` 正常闭环，再实现可重复的 `ROUND_ROBIN`/`REVERSE_READY`，最后开启 `RANDOM_LEGAL`；不得一开始就随机化全部通道。
4. 所有 R/B response 保持 OKAY；不得为了验证“乱序”注入异常或违反 AXI 同 ID 顺序。
5. 每次代码改动后运行最小相关 test，附上命令、seed、结果和关联的本方案 test/SVA ID。
6. 发现 IRQ、错误、reset 中断传输的已有代码时，不删除用户资产；以 config/编译开关隔离，并记录为后续阶段。
