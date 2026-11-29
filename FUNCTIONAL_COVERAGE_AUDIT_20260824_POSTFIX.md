# Functional Coverage Audit — 2026-08-24 (post collector fix)

## Method and evidence

This audit uses the sorted union of `[DMA_FCOV_BIN]` records from the 31
passing instances of the 32-instance regression completed at 2026-08-24
18:52.  The collector's explicit non-ignored bins in `dma_axi_coverage.sv`
remain the denominator (257 bins).  `ignore_bins` and `illegal_bins` are not
counted.  This is the same static-manifest method as
`FUNCTIONAL_COVERAGE_AUDIT_20260824.md`, not an URG weighted score.

`tc_dma_axi_response_latency` is deliberately excluded from the formal union:
it has two UVM errors (`CH0 did not complete normally` and final scoreboard
fail).  Its diagnostic-only coverage is reported separately below.

## Regression result

| Instances | PASS | FAIL |
|---|---:|---:|
| Full configured regression | 31 | 1 (`tc_dma_axi_response_latency`) |

## Before vs. after (PASS-only union)

| Collector group | Before | After | Delta |
|---|---:|---:|---:|
| CG_CONFIG | 35 / 43 (81.40%) | 43 / 43 (100.00%) | +8 |
| CG_STRIDE | 25 / 27 (92.59%) | 27 / 27 (100.00%) | +2 |
| CG_BURST | 30 / 30 (100.00%) | 30 / 30 (100.00%) | 0 |
| CG_ERROR | 15 / 15 (100.00%) | 15 / 15 (100.00%) | 0 |
| CG_AXI_BP | 31 / 31 (100.00%) | 31 / 31 (100.00%) | 0 |
| CG_UNDEFINED | 1 / 4 (25.00%) | 4 / 4 (100.00%) | +3 |
| CG_APB_ACCESS | 5 / 8 (62.50%) | 8 / 8 (100.00%) | +3 |
| CG_WRESP_LATENCY | 23 / 29 (79.31%) | 23 / 29 (79.31%) | 0 |
| CG_RRESP_LATENCY | 18 / 18 (100.00%) | 18 / 18 (100.00%) | 0 |
| CG_SETUP_ERROR | 8 / 52 (15.38%) | 12 / 52 (23.08%) | +4 |
| **Total** | **191 / 257 (74.32%)** | **211 / 257 (82.10%)** | **+20** |

The newly observed bins include all prior CG_CONFIG and CG_STRIDE holes,
both APB SLVERR direction crosses, all CG_UNDEFINED bins, and these
CG_SETUP_ERROR items: `err_code|no_error`, `align_src|bad`,
`align_combo|bad:ok:ok`, and `priority_check|cfg_err:ok:ok:ok`.

## CG_SETUP_ERROR closure detail

| Metric | Hit / total | Remaining |
|---|---:|---:|
| err_code | 5 / 5 | none |
| align_src, align_dst, align_xsize points | 4 / 6 | `align_dst|bad`, `align_xsize|bad` |
| align_combo | 2 / 8 | six combinations other than `ok:ok:ok` and `bad:ok:ok` |
| priority_check | 1 / 33 | 32 combinations |
| **CG_SETUP_ERROR** | **12 / 52** | **40** |

The 33-bin `priority_check` denominator warrants review before adding
stimulus.  `AXI_RD_ERR` and `AXI_WR_ERR` priority-cross combinations require
both an AXI response error and a setup-priority condition (zero size or short
stride).  Under the intended setup-error behavior the latter prevents AXI
traffic, so those combinations are physically non-coexistent candidates for
`ignore_bins`, rather than stimulus gaps.  The same review is needed for
`NO_ERROR` with a setup-priority condition.  The remaining ALIGN_ERR and legal
CFG_ERR combinations are closure candidates; the current DUT returns CFG_ERR
instead of the required ALIGN_ERR for the tested ALIGN-over-CFG case, so that
path cannot be counted as passing coverage.

## Remaining non-setup holes

The only non-setup PASS-only holes are the six CG_WRESP_LATENCY 64+ bins:

- `latency|sixty4_plus`
- `latency_x_outstanding|sixty4_plus:one`
- `latency_x_outstanding|sixty4_plus:two_to_four`
- `latency_x_response|sixty4_plus:okay`
- `latency_x_response|sixty4_plus:slverr`
- `latency_x_response|sixty4_plus:decerr`

The failing `tc_dma_axi_response_latency` diagnostic log does hit the first
four (the base bin, both outstanding crosses, and `...:okay`), yielding an
all-run diagnostic union of 215 / 257 (83.66%).  They are intentionally not
credited to the formal result until that test's completion timeout is fixed.

