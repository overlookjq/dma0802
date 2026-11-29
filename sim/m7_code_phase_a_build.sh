#!/bin/bash
set -u
cd /home/jjt/axi/sim
if test -e build/m7_code_dut_only/dma_simv; then
  echo "Existing Phase-A build retained. Use a new build/VDB directory for another schema." >&2
  exit 2
fi
make build COV=1 DUMP_WAVE=0 DEBUG=1 COV_SCOPE=dut BUILD_DIR=build/m7_code_dut_only LOG_DIR=m7_code_phase_a/logs COV_DIR=cov/m7_code_dut_only/schema COV_TAG=phase_a_build seed=1 'CM_HIER_FLAGS=-cm_hier ../sim/dut_only_cm_hier.cfg' 'VCS=/home/jjt/install/synopsys/vcs/vcs/T-2022.06/bin/vcs -Mdir=../sim/build/m7_code_dut_only/csrc -cm_report unencrypted_hierarchies' > m7_code_phase_a/logs/build.console 2>&1
rc=$?
printf '%s\n' "$rc" > m7_code_phase_a/build_exit_status.txt
exit "$rc"
