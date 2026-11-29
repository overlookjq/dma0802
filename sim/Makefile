PROJECT_NAME := dma
TOP_MODULE   := dma_tb_top

DUMP_WAVE ?= 0
COV       ?= 0
COV_SCOPE ?= dut
DEBUG     ?= 1

tc   ?= dma_smoke_test
seed ?= 1
pl   ?= UVM_MEDIUM
COV_TAG ?= $(tc)
COV_NAME = $(PROJECT_NAME)_$(COV_TAG)_$(seed)

TB_DIR    := ../tb
BUILD_DIR := build
LOG_DIR   := log
WAVE_DIR  := wave
COV_DIR   := cov
WAVE_FILE := $(WAVE_DIR)/$(tc)_$(seed).fsdb

VCS ?= /home/jjt/install/synopsys/vcs/vcs/T-2022.06/bin/vcs
SIM_ENV ?= RES_OPTIONS='attempts:1 timeout:1'

VCS_FLAGS = \
	-full64 \
	-sverilog \
	-timescale=1ns/1ps \
	-ntb_opts uvm-1.2 \
	-assert svaext \
	+vcs+lic+wait \
	+incdir+. \
	-top $(TOP_MODULE) \
	-f dma_smoke.f \
	-o ../sim/$(SIM) \
	-l ../sim/$(LOG_DIR)/dma_compile.log

ifeq ($(DEBUG),1)
VCS_FLAGS += -debug_access+all -debug_region+cell
endif

ifeq ($(DUMP_WAVE),1)
SIM := $(BUILD_DIR)/dma_simv_wave
VCS_FLAGS += \
	+define+DUMP_WAVE \
	-debug_access+pp -kdb \
	-P $(VERDI_HOME)/share/PLI/VCS/LINUX64/novas.tab \
    $(VERDI_HOME)/share/PLI/VCS/LINUX64/pli.a
else
SIM := $(BUILD_DIR)/dma_simv
endif

ifeq ($(COV),1)
ifeq ($(COV_SCOPE),dut)
CM_HIER_FLAGS := -cm_hier ../sim/dma_dut_coverage_scope.hier
else
CM_HIER_FLAGS :=
endif
VCS_FLAGS += \
	-cm line+cond+fsm+branch+tgl+assert \
	-cm_dir ../sim/$(COV_DIR)/$(COV_NAME) \
	-cm_name $(COV_NAME) \
	$(CM_HIER_FLAGS)
SIM_COV_FLAGS := \
	-cm line+cond+fsm+branch+tgl+assert \
	-cm_dir $(COV_DIR)/$(COV_NAME) \
	-cm_name $(COV_NAME)
endif

SIM_FLAGS := \
	+UVM_TESTNAME=$(tc) \
	+UVM_VERBOSITY=$(pl) \
	+UVM_MAX_QUIT_COUNT=2 \
	+ntb_random_seed=$(seed) \
	-l $(LOG_DIR)/simulation_$(tc)_$(seed).log \
	$(SIM_COV_FLAGS) \
	$(EXTRA_SIM_ARGS)

ifeq ($(DUMP_WAVE),1)
SIM_FLAGS += +WAVE_FILE=$(WAVE_FILE)
endif

.PHONY: all build sim smoke check log wave clean help

all: smoke

build:
	@mkdir -p $(BUILD_DIR) $(LOG_DIR) $(WAVE_DIR) $(COV_DIR)
	cd $(TB_DIR) && $(VCS) $(VCS_FLAGS)

sim:
	$(SIM_ENV) ./$(SIM) $(SIM_FLAGS)

smoke: build sim check

check:
	@grep -q "DMA_SCOREBOARD] FINAL PASS" $(LOG_DIR)/simulation_$(tc)_$(seed).log || (echo "DMA scoreboard did not report PASS"; exit 1)
	@! grep -Eq "UVM_(ERROR|FATAL)[[:space:]]*:[[:space:]]*[1-9]" $(LOG_DIR)/simulation_$(tc)_$(seed).log || (echo "DMA smoke has UVM errors or fatals"; exit 1)

log:
	@tail -n 60 $(LOG_DIR)/simulation_$(tc)_$(seed).log

wave:
	@test -f $(WAVE_FILE) || (echo "Wave file not found: $(WAVE_FILE)"; exit 1)
	verdi -dbdir $(SIM).daidir -ssf $(WAVE_FILE) -autoalias &

clean:
	rm -rf $(BUILD_DIR) $(LOG_DIR) $(WAVE_DIR) $(COV_DIR)

help:
	@echo "Smoke:   cd /home/jjt/axi/sim && make smoke DUMP_WAVE=0 tc=dma_smoke_test seed=1"
	@echo "Build:   make build DUMP_WAVE=0"
	@echo "Run:     make sim DUMP_WAVE=0 tc=dma_smoke_test seed=1"
	@echo "Check:   make check tc=dma_smoke_test seed=1"
	@echo "Log:     make log tc=dma_smoke_test seed=1"
	@echo "FSDB:    cd /home/jjt/axi/sim && make build DUMP_WAVE=1 && make sim DUMP_WAVE=1"
	@echo "View:    make wave DUMP_WAVE=1"
