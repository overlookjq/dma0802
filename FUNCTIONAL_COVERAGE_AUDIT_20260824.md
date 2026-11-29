# Functional Coverage Audit — 2026-08-24

## Scope and evidence

This audit uses the union of `[DMA_FCOV_BIN]` records emitted by the passive
`dma_axi_coverage_collector` across the 30 passing regression instances.
The evidence is in `/home/jjt/axi/sim/log/` on the VM.  The ten error-path
instances were re-run with unique seeds `940001` through `940010`, because the
standard regression Makefile does not include `COV_TAG` in the VDB name.

The denominator is the collector's explicit `bins` and non-ignored cross
items in `dma_axi_coverage.sv`.  `ignore_bins` and `illegal_bins` are excluded.
This is a static manifest-bin metric, not URG's weighted covergroup score.
URG could not be used because VCS T-2022.06 crashes in `libsnpsmalloc/libucapi`
while reading the VDBs.

## Result

| Collector group | Hit | Total | Static manifest-bin coverage |
|---|---:|---:|---:|
| CG_CONFIG | 35 | 43 | 81.40% |
| CG_STRIDE | 25 | 27 | 92.59% |
| CG_BURST | 30 | 30 | 100.00% |
| CG_ERROR | 15 | 15 | 100.00% |
| CG_AXI_BP | 31 | 31 | 100.00% |
| CG_UNDEFINED | 1 | 4 | 25.00% |
| CG_APB_ACCESS | 5 | 8 | 62.50% |
| CG_WRESP_LATENCY | 23 | 29 | 79.31% |
| CG_RRESP_LATENCY | 18 | 18 | 100.00% |
| CG_SETUP_ERROR | 8 | 52 | 15.38% |
| **Total** | **191** | **257** | **74.32%** |

`CG_SETUP_ERROR.priority_check` has an `iff` condition.  Its 33 static
non-ignored combinations are retained in this audit denominator for closure
planning, even though the current regression did not activate that condition.

## Unhit bins

### CG_CONFIG (8)

- `alignment|misaligned`
- `x_beats|short`
- `channel_x_blen|ch0:long`
- `channel_x_blen|ch1:one`, `channel_x_blen|ch1:long`
- `channel_x_blen|ch2:one`
- `channel_x_blen|ch3:one`, `channel_x_blen|ch3:long`

### CG_STRIDE (2)

- `relation|too_short`
- `relation_x_y|too_short:multi`

### CG_UNDEFINED (3)

- `busy_action|config_write`
- `busy_action|start_write`
- `start_without_ch_en|observed`

### CG_APB_ACCESS (3)

- `response|slverr`
- `direction_x_response|read:slverr`
- `direction_x_response|write:slverr`

### CG_WRESP_LATENCY (6)

- `latency|sixty4_plus`
- `latency_x_outstanding|sixty4_plus:one`
- `latency_x_outstanding|sixty4_plus:two_to_four`
- `latency_x_response|sixty4_plus:okay`
- `latency_x_response|sixty4_plus:slverr`
- `latency_x_response|sixty4_plus:decerr`

### CG_SETUP_ERROR (44)

- `err_code|no_error`
- `align_src|bad`, `align_dst|bad`, `align_xsize|bad`
- The seven `align_combo` items other than `ok:ok:ok`
- All 33 non-ignored `priority_check` combinations.  These require an active
  CFG condition (`x/y size zero` or short stride); the current `CFG_ALIGN`
  and `CFG_STRIDE_SHORT` runs do not create the required priority-cross
  combinations.

All other static non-ignored bins in the table were observed at least once.

## Reproduction

The evidence can be reconstructed without URG by taking the sorted union of
`[DMA_FCOV_BIN]` lines from the 20 normal/closure logs (seeds `512399`,
`650138`, `1`, `3`) and the ten `simulation_tc_dma_error_94000*.log` files,
then comparing the keys `GROUP|METRIC|BIN` with the explicit definitions in
`dma_axi_coverage.sv`.
