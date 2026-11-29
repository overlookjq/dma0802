#!/bin/bash
set -e
cd /home/jjt/axi
cp tb/dma_coverage_tests.sv tb/dma_coverage_tests.sv.bak_recovery_gate_20260825
python3 - <<'PY'
from pathlib import Path
p = Path("tb/dma_coverage_tests.sv")
s = p.read_text()
old = "  bit [3:0] expected_error_code;\n\n  // }ÿnew"
new = "  bit [3:0] expected_error_code;\n  bit is_setup_error_path;\n\n  // }ÿnew"
assert s.count(old) == 1
s = s.replace(old, new)
old = "    for (int unsigned poll = 0; poll < post_error_settle_polls; poll++)\n      apb_read(dma_pkg::CH_BASE[error_channel] + dma_pkg::CH_STATUS_OFF, status);\n    apb_write(dma_pkg::CH_BASE[error_channel] + dma_pkg::CH_SRC_ADDR_OFF, 32'h0000_0000);"
new = "    for (int unsigned poll = 0; poll < post_error_settle_polls; poll++)\n      apb_read(dma_pkg::CH_BASE[error_channel] + dma_pkg::CH_STATUS_OFF, status);\n    if (is_setup_error_path) begin\n      apb_write(dma_pkg::CH_BASE[error_channel] + dma_pkg::CH_SRC_ADDR_OFF, 32'h0000_0000);"
assert s.count(old) == 1
s = s.replace(old, new)
old = '    wait_for_dma_channel_terminal(dma_pkg::CH_BASE[error_channel] + dma_pkg::CH_STATUS_OFF,\n      error_channel, "TC_DMA_ERROR_RECOVERY", completed[error_channel], errored[error_channel], err_code_stabilization_timed_out);\n  endtask'
new = '    wait_for_dma_channel_terminal(dma_pkg::CH_BASE[error_channel] + dma_pkg::CH_STATUS_OFF,\n      error_channel, "TC_DMA_ERROR_RECOVERY", completed[error_channel], errored[error_channel], err_code_stabilization_timed_out);\n    end\n  endtask'
assert s.count(old) == 1
s = s.replace(old, new)
old = "    seq.expected_error_code = expected_error_code;\n    seq.error_channel = error_channel;"
new = '    seq.expected_error_code = expected_error_code;\n    seq.error_channel = error_channel;\n    seq.is_setup_error_path = (error_path.len() >= 4 && error_path.substr(0, 3) == "CFG_");'
assert s.count(old) == 1
s = s.replace(old, new)
p.write_text(s)
PY
cd sim
make build DUMP_WAVE=0 DEBUG=1 > log/recovery_gate_build.console 2>&1
