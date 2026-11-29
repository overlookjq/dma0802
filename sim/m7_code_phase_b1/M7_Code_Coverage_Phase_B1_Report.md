# M7 Code Coverage Phase-B1 — Toggle-hole semantic classification

## Scope

This is a ledger-only semantic reclassification of the trusted Phase-A DUT-only baseline. No DUT, TB, functional-coverage, toggle-instrumentation, cm_hier, waiver, exclusion, or test change was made. No regression was run.

Phase-A evidence remains the sole regression basis: 41 PASS-only runs, UVM_ERROR=0, UVM_FATAL=0; line/condition/branch were 100%, and toggle was 1992/5504 (36.19%). Encrypted modules remain outside the observable DUT code-coverage denominator by the approved scope decision.

## Result

REACHABLE_NEEDS_REVIEW changes from 195 records to 13 records. Reclassification is limited to items proven fixed by the documented legal AXI/CSR/address-alignment contract. Legal but unvaried fields move to REACHABLE_NOT_HIT; encrypted d_err remains REACHABLE_NEEDS_REVIEW.

## Classification impact

`

Classification            Old_Records New_Records Delta_Records Old_Missing_Directions New_Missing_Directions
--------------            ----------- ----------- ------------- ---------------------- ----------------------
REACHABLE_NOT_HIT                 208         363           155                    864                   3156
PARAMETER_UNREACHABLE               6           6             0                     24                     24
ARCH_UNREACHABLE                    0          27            27                      0                    127
DEFENSIVE_OR_ILLEGAL_PATH           2           2             0                    116                    116
DUT_BUG_BLOCKED                     1           1             0                      4                      4
TOOL_OR_COVERAGE_ARTIFACT           3           3             0                      8                      8
RESET_CDC_NOT_HIT                   3           3             0                      3                      3
REACHABLE_NEEDS_REVIEW            195          13          -182                   2493                     74

`

## Semantic families from old H

`

Family                              Records Missing_Directions Revised_Classes
------                              ------- ------------------ ---------------
Fixed AXI protocol fields                 5                 36 ARCH_UNREACHABLE:5
AXI LEN upper nibble                      4                 32 ARCH_UNREACHABLE:4
CSR map and APB alignment                 5                 20 ARCH_UNREACHABLE:5
DMA address alignment                     7                 21 ARCH_UNREACHABLE:7
Legal but unvaried address/response      11                150 REACHABLE_NOT_HIT:11
Config bus legal space                  162               2226 ARCH_UNREACHABLE:6; REACHABLE_NEEDS_REVIEW:12; REACHABLE…
Encrypted read-error internal             1                  8 REACHABLE_NEEDS_REVIEW:1

`

## Evidence used

- 2D_DMA_正常行为_乱序交织_验证方案.md: legal AXI ID/LEN/SIZE/BURST and normal-transfer alignment rules.
- 	b/axi_if.sv:96-114: SVA protocol constraints for SIZE=3, BURST=INCR, WSTRB=8'hFF, ID<=3 and LEN<=15.
- tl/dma_apb_csr.sv: word-aligned APB offset formation, decoded CSR map through XFER_CNT at 0x24, and configuration storage/forwarding.
- Phase-A PASS-only regression manifest and the original 	oggle_hole_ledger.csv.

## Future existing-test parameterization candidates

See uture_existing_test_parameterization_candidates.csv. These are candidate directions only; B1 executed none of them.




