# M7 Code Coverage Phase-B2.5 — Capability-gap triage and ROI review

Static analysis only. No test/regression ran and no DUT, testcase, file list, waiver, exclusion, or coverage instrumentation changed.

## Payload factory diagnosis


Check                   Result                                                                                             Evidence
-----                   ------                                                                                             --------
SOURCE_EXISTS           Yes                                                                                                tb/tc_dma_fifo_wdata_pattern.sv exists.
FILELIST_COMPILED       No (active); Yes (B2 probe)                                                                        Active tb/dma_smoke.f omits file. B2 temporary compile log parsed tc_dma_fifo_wdata_pattern.sv.
CLASS_DECLARED          Yes                                                                                                class tc_dma_fifo_wdata_pattern extends dma_base_test; source line 5.
EXTENDS_UVM_TEST        Indirectly yes                                                                                     dma_base_test is the existing UVM test base used by registered tests.
FACTORY_REGISTERED      Source-level yes; runtime absent in B2 executable                                                  uvm_component_utils(tc_dma_fifo_wdata_pattern) at source line 6; B2 temporary build parsed source
                                                                                                                            but link reported dma_simv up to date.
UVM_TESTNAME_MATCHES    Yes                                                                                                Requested tc_dma_fifo_wdata_pattern exactly matches class declaration.
IFDEF_GUARDS            None                                                                                               Source contains no conditional compilation guard.
PACKAGE_INCLUDE_CONTEXT Compilation-unit class with import uvm_pkg and uvm_macros include; same style as tc_dma_fifo_full. 
ROOT_CAUSE_CLASS        F. OTHER_PROVEN_CAUSE                                                                              Stale/incremental executable linkage: source parsed in temporary probe, but linker retained dma_s
                                                                                                                           imv up to date; active file list also omits the asset. No source/class/macro mismatch found.



The source is complete and unguarded. The active file list omits it. During B2's temporary listing probe the compiler parsed it, while the link step retained dma_simv up to date; the runtime executable therefore lacked its factory wrapper. This is OTHER_PROVEN_CAUSE (stale incremental executable linkage) plus inactive file-list plumbing, not a class-name or registration-source defect.

## Address and capability finding

The BFM supports normal 8-byte aligned source addresses 0x0000_0000..0x0000_1FF8 and destination addresses 0x0000_2000..0x0000_3FF8. Source [12:3] and destination [12:3] may vary legally; source [31:13] and destination [31:14] are BFM-unmodelled and produce DECERR, so they are TB_CAPABILITY_BLOCKED rather than architectural exclusions.

Existing dma_b2b_sequence and dma_stride_coverage_sequence can perform completion/W1C and later starts in one simulation. A small parameter mode could vary legal addresses, channels, and configuration fields together, addressing the large G02/G05/G07 overlap without three separate tests.

## ROI


Root_Stimulus                                                   Raw_Directions_Affected Change_Size              Functional_Verification_Value Risk   Recommendation
-------------                                                   ----------------------- -----------              ----------------------------- ----   --------------
Legal multi-transfer address/config/channel sweep (G02+G05+G07)                    3039 SMALL_PARAMETERIZATION   High                          Medium DO_NOW
Repair existing payload asset plumbing                                              186 TRIVIAL_PLUMBING         Medium                        Low    DO_NOW
Other-channel FIFO/write-error stress                                                12 MODERATE_TB_CHANGE       High                          Medium OPTIONAL
Response/normal residuals                                                            15 SMALL_PARAMETERIZATION   Low                           Medium DO_NOT_CHASE
FS conflict WSTRB                                                                    16 NEEDS_SPEC_CLARIFICATION Unknown                       High   NEEDS_SPEC_CLARIFICATION



## Theoretical buckets


Bucket                 Directions Basis
------                 ---------- -----
MEANINGFUL_REACHABLE         1706 G01 payload 186 + G03 12 + G05 792 + G07 716; programmable/legal but not pursued in B…
LEGAL_BUT_LOW_VALUE            18 G06 2 + residual normal 13 + reset lifecycle 3.
SPEC_CONFLICT                  16 WSTRB FS_CONFLICT_WSTRB.
DUT_BUG_BLOCKED                 4 B2 ledger class.
PARAM_ARCH_UNREACHABLE         97 PARAMETER_UNREACHABLE 24 + ARCH_UNREACHABLE 73.
DEFENSIVE_ILLEGAL             124 B2 defensive/illegal class, including APB low bits.
TOOL_CONSTANT                   8 B2 tool/coverage artifact class.
TB_CAPABILITY_BLOCKED        1531 G02 root dimension: legal BFM aperture exists only for source/destination bits [12:3]…
UNKNOWN                         8 Encrypted rd_err internal causality remains unproven.



The buckets total 3512 directions. They are semantic planning estimates, not an adjusted URG percentage.

## Decision

Recommend OPTION B: one minimal high-value campaign, limited to (1) repair/rebuild existing payload asset plumbing and (2) add a legal multi-transfer parameter mode to the existing stride or back-to-back sequence. The optional third item is channel-parameterizing FIFO/write-error assets; its coverage return is small (12 directions) but its functional value may justify separate review. Do not chase response residuals or WSTRB until their prerequisites are resolved.
