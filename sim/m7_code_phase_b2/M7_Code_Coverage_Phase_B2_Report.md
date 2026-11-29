# M7 Code Coverage Phase-B2 — P1 legal toggle recovery

Only G02/G01/G03 were assessed. No DUT change, no waiver/exclusion, no partial-WSTRB stimulus, and no P2/P3 execution occurred.

## P1 result

One independent VDB was admitted: cov/m7_code_phase_b2/dma_tc_dma_fifo_full_ch0_probe_20260906.vdb. It passed with RVALID&&!RREADY=60483, DMA scoreboard FINAL PASS, UVM_ERROR=0, and UVM_FATAL=0.

Single-VDB URG was generated at urg_m7_code_phase_b2_p1_single_fifo. The incremental merge used the 41 explicit Phase-A PASS-only VDBs from m7_code_dut_only_manifest.txt plus this one VDB, without find/glob. Merged metrics remain LINE=100%, COND=100%, BRANCH=100%, TOGGLE=1992/5504=36.19%, FSM=N/A. The denominator is unchanged.

The admitted run is equivalent to the existing Phase-A CH0 FIFO-full scene; it recovered zero directions. No G02/G01 run was admitted because the needed existing test capabilities are unavailable. The test source tc_dma_fifo_wdata_pattern.sv was not left in the file list after its factory-registration probe failed.

## APB low-bit correction

TGL-002 and TGL-300 move from REACHABLE_NOT_HIT to DEFENSIVE_OR_ILLEGAL_PATH. Legal CSR software accesses are word aligned; no misaligned APB traffic was generated. paddr_i[7:6] and reg_off[7:6] remain separately reachable/unmapped-range considerations.

## Classification


Class                     B15_Records B15_Directions AfterP1_Records AfterP1_Directions Delta_Records Delta_Directions
-----                     ----------- -------------- --------------- ------------------ ------------- ----------------
REACHABLE_NOT_HIT                 386           3260             384               3252            -2               -8
PARAMETER_UNREACHABLE               6             24               6                 24             0                0
ARCH_UNREACHABLE                   15             73              15                 73             0                0
DEFENSIVE_OR_ILLEGAL_PATH           2            116               4                124             2                8
DUT_BUG_BLOCKED                     1              4               1                  4             0                0
TOOL_OR_COVERAGE_ARTIFACT           3              8               3                  8             0                0
RESET_CDC_NOT_HIT                   3              3               3                  3             0                0
REACHABLE_NEEDS_REVIEW              2             24               2                 24             0                0



## P1 group recovery and efficiency


Group                       Before_Directions After_Directions Recovered P1_Run_Count Status
-----                       ----------------- ---------------- --------- ------------ ------
G02 Address-value diversity              1531             1531         0            0 TB_CAPABILITY_GAP: no registered existing single-simulation address-pattern scenario in current file list.
G01 Payload diversity                     186              186         0            0 TB_CAPABILITY_GAP: tc_dma_fifo_wdata_pattern source exists but UVM factory cannot resolve it when compiled; excluded from PASS-only ba
                                                                                      seline.
G03 Per-channel stress                     12               12         0            1 CH0 tc_dma_fifo_full PASS probe is equivalent to Phase-A run; CH1-3 parameter interface absent, so target directions remain unhit.



The only admitted run recovered 0 directions (0 directions/run). B2 stops here rather than chasing percentage with an equivalent run.

## Capability gaps

See tb_capability_gaps.csv. Address/payload multi-pattern execution and CH1-3 FIFO/error parameterization require future infrastructure work, which B2 forbids.
