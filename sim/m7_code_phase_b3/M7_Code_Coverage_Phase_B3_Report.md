# M7 Code Coverage Phase-B3 Report

## Result

DUT-only VCS/URG merge used exactly 41 Phase-A PASS-only VDBs plus two validated B3 VDBs. The toggle denominator remained 5504.

| Metric | Phase-A | Phase-B3 |
|---|---:|---:|
| LINE | 283/283 (100.00%) | 283/283 (100.00%) |
| COND | 48/48 (100.00%) | 48/48 (100.00%) |
| BRANCH | 159/159 (100.00%) | 159/159 (100.00%) |
| TOGGLE | 1992/5504 (36.19%) | 2213/5504 (40.21%) |
| FSM | N/A (0/0) | N/A (0/0) |

B3 recovered 221 toggle directions. G01 (rdata_i/wdata_o/fifo_wdata) changed from 186 missing directions to 0, recovering all 186 G01 directions. Decision: **STOP_AND_MOVE_TO_EXCLUSION_REVIEW**. This phase makes no further stimulus change.

## Address partition

`address_toggle_partition.csv` corrects G02 semantics before execution: normal aperture candidates are separate from WR_DECERR candidates, while RD_DECERR remains DUT_BUG_BLOCKED. No DECERR address sweep was run in B3.

## Admitted tests

1. `tc_dma_fifo_wdata_pattern`: active filelist plumbing only. It overwrites every `src_mem` word in one simulation with four alternating/entropy pattern families, producing within-run 0→1 and 1→0 data transitions. The base test still uses the same memory-backed reference model and scoreboard; payload test result was FINAL PASS, UVM_ERROR=0, UVM_FATAL=0, with AR/AW/R/W/B = 64/64/1024/1024/64.
2. Existing `dma_b2b_test` with `+B3_NORMAL_SWEEP=1`: four CH0 normal transfers only. SRC/DST were 0x00000000/0x00002000, 0x00000aa8/0x00002aa8, 0x00001550/0x00003550, and 0x00001f80/0x00003f80; all use X=64, Y=1, stride=64 and complete with W1C. The log records matching actual AR/AW addresses. Result was FINAL PASS, UVM_ERROR=0, UVM_FATAL=0.

## Build/scope audit

The final accepted payload and sweep VDBs were separately clean-compiled with isolated binaries/csrc directories and the same Phase-A DUT scope: `dut_only_cm_hier.cfg` plus `-cm_report unencrypted_hierarchies`. Earlier B3 trial VDBs built with an obsolete hierarchy file were discarded and are not included. Single-VDB URG reports and the final merge report are synced beside this directory.

No DUT RTL, waiver, exclusion, partial-WSTRB stimulus, DECERR sweep, or CH1–3 campaign was added.

