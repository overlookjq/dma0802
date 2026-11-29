#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
回归测试配置文件
"""

# ============================================
# 编译配置
# ============================================
COMPILE_CMD = "make COV=1 COV_DIR=./cov/fcov_regression DUMP_WAVE=0 DEBUG=0 build"

# ============================================
# 测试用例配置
# 格式: (UVM_TESTNAME, 回归次数, 额外仿真 plusarg, 日志/报告显示名[, 固定 seed])
# 仅列当前工程实际存在、并用于 functional/code coverage 的 testcase。
# ============================================
TEST_CASES = [
    ("tc05_channel_priority", 1, "+PCLK_PERIOD_NS=5.0 +ACLK_PERIOD_NS=20.0 +ACLK_PHASE_NS=1.0", "tc05_channel_priority"),
    ("dma_id_mapping_single_test", 1, "", "m5_id_mapping_single"),
    ("dma_id_mapping_test", 1, "", "m5_id_mapping_concurrent"),
    ("tc11_cdc_slow_apb", 1, "+PCLK_PERIOD_NS=20.0 +ACLK_PERIOD_NS=2.5 +ACLK_PHASE_NS=0.7 +CDC_ITER=1000 +SIM_TIMEOUT_NS=2000000", "tc11_cdc_slow_apb"),
    ("tc12_cdc_fast_apb", 1, "+PCLK_PERIOD_NS=5.0 +ACLK_PERIOD_NS=10.0 +ACLK_PHASE_NS=1.3 +CDC_ITER=1000 +SIM_TIMEOUT_NS=2000000", "tc12_cdc_fast_apb"),
    ("tc13_soft_reset", 1, "+SIM_TIMEOUT_NS=2000000", "tc13_soft_reset"),
    ("tc06_irq_done", 1, "", "tc06_irq_done"),
    ("tc07_irq_error_read", 1, "", "tc07_irq_error_read"),
    ("tc08_irq_error_write", 1, "", "tc08_irq_error_write"),
    ("tc09_irq_mask", 1, "", "tc09_irq_mask"),
    ("tc10_irq_clear", 1, "", "tc10_irq_clear"),
    ("dma_b2b_test", 1, "", "m2_b2b"),
    ("dma_xfer_cnt_test", 1, "", "m2_xfer_cnt"),
    ("dma_ral_mirror_test", 1, "", "m1_ral_mirror"),
    ("dma_reset_defaults_test", 1, "", "tc18_reset_defaults"),
    ("dma_zero_ysize_test", 1, "", "tc15_zero_ysize"),
    # 原 15 项 regression
    ("dma_smoke_test", 1, "", "dma_smoke_test"),
    ("dma_norm_smoke_1ch", 1, "", "dma_norm_smoke_1ch"),
    ("dma_norm_2d_stride", 1, "", "dma_norm_2d_stride"),
    ("dma_norm_tail_burst", 1, "", "dma_norm_tail_burst"),
    ("dma_4kb_boundary", 1, "", "dma_4kb_boundary"),
    ("dma_mc_inorder", 1, "", "dma_mc_inorder"),
    ("dma_rd_interleave_rr", 1, "", "dma_rd_interleave_rr"),
    ("dma_rd_interleave_random", 1, "", "dma_rd_interleave_random"),
    ("dma_b_reorder", 1, "", "dma_b_reorder"),
    ("dma_rw_independent_stall", 1, "", "dma_rw_independent_stall"),
    ("dma_outstanding_saturate", 1, "", "dma_outstanding_saturate"),
    ("dma_channel_isolation_stall", 1, "", "dma_channel_isolation_stall"),
    ("dma_fifo_near_full_resume", 1, "", "dma_fifo_near_full_resume"),
    ("dma_random_legal_interleave", 1, "", "dma_random_legal_interleave"),
    ("dma_axi_backpressure_test", 1, "", "dma_axi_backpressure_test"),

    # Functional coverage-oriented testcase
    ("tc_dma_config_burst", 1, "", "tc_dma_config_burst"),
    ("tc_dma_stride", 1, "", "tc_dma_stride"),
    # AXI_BP closure: baseline covers medium/zero; fixed-stall seed 1 and 3
    # cover the complementary sixteen_plus outstanding classes.
    ("tc_dma_axi_backpressure_baseline", 1, "", "tc_dma_axi_backpressure_baseline", 1),
    ("tc_dma_axi_backpressure", 1, "", "tc_dma_axi_backpressure_seed1", 1),
    ("tc_dma_axi_backpressure", 1, "", "tc_dma_axi_backpressure_seed3", 3),

    # tc_dma_error 的每种功能覆盖错误路径均必须单独执行。
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=R_SLVERR", "tc_dma_error_R_SLVERR"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=R_DECERR", "tc_dma_error_R_DECERR"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=B_SLVERR", "tc_dma_error_B_SLVERR"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=B_DECERR", "tc_dma_error_B_DECERR"),
    # Write-response latency/error crosses: 8 cycles maps to four_to_fifteen,
    # while 32 cycles maps to sixteen_to_63.
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=B_SLVERR_DELAY8", "tc_dma_error_B_SLVERR_DELAY8"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=B_DECERR_DELAY8", "tc_dma_error_B_DECERR_DELAY8"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=B_SLVERR_DELAY32", "tc_dma_error_B_SLVERR_DELAY32"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=B_DECERR_DELAY32", "tc_dma_error_B_DECERR_DELAY32"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=CFG_ALIGN", "tc_dma_error_CFG_ALIGN"),
    ("tc_dma_error", 1, "+FCOV_ERROR_PATH=CFG_STRIDE_SHORT", "tc_dma_error_CFG_STRIDE_SHORT"),
]

# ============================================
# 仿真配置
# ============================================
SIM_CMD_TEMPLATE = "make sim COV=1 COV_DIR=./cov/fcov_regression DUMP_WAVE=0 DEBUG=0 pl=UVM_LOW tc={test} COV_TAG={label} seed={seed} EXTRA_SIM_ARGS='{sim_args}'"

# ============================================
# 日志配置
# ============================================
LOG_DIR = "log"

# ============================================
# 随机种子配置
# ============================================
RANDOM_SEED_RANGE = (1, 999999)  # 随机种子范围

# ============================================
# 超时配置
# ============================================
COMPILE_TIMEOUT = 3600  # 编译超时时间（秒）
SIM_TIMEOUT = 3600      # 仿真超时时间（秒）

# ============================================
# 并行配置
# ============================================
MAX_PARALLEL = 1  # 最大并行仿真数（1表示串行）
