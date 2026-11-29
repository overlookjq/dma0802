# M7 Code Coverage Phase-B1.5

Static ARCH_UNREACHABLE sanity check and stimulus-equivalence clustering only. No testcase/regression was run. No DUT/TB, waiver, exclusion, cm_hier, or toggle-setting change was made.

## Classification result

B1 classified 27 records / 127 missing directions as ARCH_UNREACHABLE. B1.5 retains 15 records / 73 directions: fixed AXI SIZE/BURST, LEN upper nibbles, and low bits of issued AXI/arbiter addresses. WSTRB moves to H with FS_CONFLICT_WSTRB. Configuration/shadow address records, external PADDR observations, and nonconstant reg_off[7:6] move to REACHABLE_NOT_HIT.

The 13 B1 H records are resolved as 12 REACHABLE_NOT_HIT X_SIZE configuration/shadow copies, backed by the defined CFG_ALIGN setup-error behavior. Encrypted rd_err remains H. WSTRB adds one H record because partial-final-beat FS language conflicts with a formal fixed-FF exclusion.

`

Class                     B1_Records B1_Directions B15_Records B15_Directions Delta_Records Delta_Directions
-----                     ---------- ------------- ----------- -------------- ------------- ----------------
REACHABLE_NOT_HIT                363          3156         386           3260            23              104
PARAMETER_UNREACHABLE              6            24           6             24             0                0
ARCH_UNREACHABLE                  27           127          15             73           -12              -54
DEFENSIVE_OR_ILLEGAL_PATH          2           116           2            116             0                0
DUT_BUG_BLOCKED                    1             4           1              4             0                0
TOOL_OR_COVERAGE_ARTIFACT          3             8           3              8             0                0
RESET_CDC_NOT_HIT                  3             3           3              3             0                0
REACHABLE_NEEDS_REVIEW            13            74           2             24           -11              -50


`

## All B1 ARCH_UNREACHABLE records audited individually

`

ID      Signal                      Bits  Source                B15_Class              B15_Decision
--      ------                      ----  ------                ---------              ------------
TGL-002 paddr_i[1:0]                [1:0] rtl/dma_top.sv:15     REACHABLE_NOT_HIT      External-versus-internal APB alignment correction.
TGL-003 paddr_i[7:6]                [7:6] rtl/dma_top.sv:15     REACHABLE_NOT_HIT      External-versus-internal APB alignment correction.
TGL-007 araddr_o[2:0]               [2:0] rtl/dma_top.sv:26     ARCH_UNREACHABLE       Retained from B1.
TGL-010 arlen_o[7:4]                [7:4] rtl/dma_top.sv:27     ARCH_UNREACHABLE       Retained from B1.
TGL-011 arsize_o[2:0]               [2:0] rtl/dma_top.sv:28     ARCH_UNREACHABLE       Retained from B1.
TGL-012 arburst_o[1:0]              [1:0] rtl/dma_top.sv:29     ARCH_UNREACHABLE       Retained from B1.
TGL-034 awaddr_o[2:0]               [2:0] rtl/dma_top.sv:41     ARCH_UNREACHABLE       Retained from B1.
TGL-039 awlen_o[7:4]                [7:4] rtl/dma_top.sv:42     ARCH_UNREACHABLE       Retained from B1.
TGL-040 awsize_o[2:0]               [2:0] rtl/dma_top.sv:43     ARCH_UNREACHABLE       Retained from B1.
TGL-041 awburst_o[1:0]              [1:0] rtl/dma_top.sv:44     ARCH_UNREACHABLE       Retained from B1.
TGL-044 wstrb_o[7:0]                [7:0] rtl/dma_top.sv:49     REACHABLE_NEEDS_REVIEW FS_CONFLICT_WSTRB: moved from ARCH_UNREACHABLE.
TGL-066 csr_ch_cfg[0].dst_addr[1:0] [0]   rtl/dma_top.sv:69     REACHABLE_NOT_HIT      Configuration/shadow address correction.
TGL-073 csr_ch_cfg[0].src_addr[1]   [0]   rtl/dma_top.sv:69     REACHABLE_NOT_HIT      Configuration/shadow address correction.
TGL-176 cfg_aclk[0].dst_addr[1:0]   [0]   rtl/dma_top.sv:79     REACHABLE_NOT_HIT      Configuration/shadow address correction.
TGL-183 cfg_aclk[0].src_addr[1]     [0]   rtl/dma_top.sv:79     REACHABLE_NOT_HIT      Configuration/shadow address correction.
TGL-267 arb_rd_addr[0]              [0]   rtl/dma_top.sv:108    ARCH_UNREACHABLE       Retained from B1.
TGL-268 arb_rd_addr[1]              [1]   rtl/dma_top.sv:108    ARCH_UNREACHABLE       Retained from B1.
TGL-269 arb_rd_addr[2]              [2]   rtl/dma_top.sv:108    ARCH_UNREACHABLE       Retained from B1.
TGL-272 arb_wr_addr[1:0]            [1:0] rtl/dma_top.sv:108    ARCH_UNREACHABLE       Retained from B1.
TGL-273 arb_wr_addr[2]              [2]   rtl/dma_top.sv:108    ARCH_UNREACHABLE       Retained from B1.
TGL-276 arb_rd_len[7:4]             [7:4] rtl/dma_top.sv:109    ARCH_UNREACHABLE       Retained from B1.
TGL-277 arb_wr_len[7:4]             [7:4] rtl/dma_top.sv:109    ARCH_UNREACHABLE       Retained from B1.
TGL-300 paddr_i[1:0]                [1:0] rtl/dma_apb_csr.sv:13 REACHABLE_NOT_HIT      External-versus-internal APB alignment correction.
TGL-301 paddr_i[7:6]                [7:6] rtl/dma_apb_csr.sv:13 REACHABLE_NOT_HIT      External-versus-internal APB alignment correction.
TGL-322 ch_cfg_o[0].dst_addr[1:0]   [0]   rtl/dma_apb_csr.sv:19 REACHABLE_NOT_HIT      Configuration/shadow address correction.
TGL-329 ch_cfg_o[0].src_addr[1]     [0]   rtl/dma_apb_csr.sv:19 REACHABLE_NOT_HIT      Configuration/shadow address correction.
TGL-415 reg_off[7:6]                [7:6] rtl/dma_apb_csr.sv:42 REACHABLE_NOT_HIT      External-versus-internal APB alignment correction.


`

## Remaining H records

`

ID      Signal       Bits  Missing_0to1 Missing_1to0 B15_Conclusion
--      ------       ----  ------------ ------------ --------------
TGL-044 wstrb_o[7:0] [7:0]            8            8 FS_CONFLICT_WSTRB: moved from ARCH_UNREACHABLE.
TGL-297 rd_err[3:0]  [3:0]            4            4 Retained from B1.


`

## Stimulus-equivalence result

The revised ledger has 386 REACHABLE_NOT_HIT records / 3260 raw missing directions, clustered into 7 root stimulus dimensions. The clustering is planning-only; it does not deduplicate the URG denominator.

`

Group_ID Root_Stimulus                      Affected_Record_Count Affected_Missing_Directions Priority
-------- -------------                      --------------------- --------------------------- --------
G02      Address-value diversity                              127                        1531 P1
G01      Payload diversity                                     38                         186 P1
G03      Per-channel stress                                     2                          12 P1
G05      Channel/ID mapping                                    69                         792 P2
G07      Legal config lifecycle                               143                         716 P2
G06      Legal response diversity                               1                           2 P2
G09      Existing normal-transfer variation                     6                          21 P3


`

See stimulus_equivalence_groups.csv and minimal_toggle_closure_plan.csv for exact signal membership, calculated counts, priorities, and reusable existing tests.

## Evidence

- 	b/axi_if.sv:96-114: fixed legal DMA AXI SIZE/BURST and normal-domain WSTRB checks.
- 	b/dma_ref_model.sv:399-412: misaligned SRC/DST/X_SIZE produces ALIGN_ERR and zero issued AXI traffic.
- 	b/dma_coverage_tests.sv:675-690 and 	b/regress_cfg.py:61-72: existing CFG_ALIGN and related defined error parameters.
- tl/dma_apb_csr.sv: internal eg_off={paddr_i[7:2],2'b00} construction; only its low two internal bits are structural constants.
