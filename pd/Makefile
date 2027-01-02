# rv32f_fpu RTL -> GDS on sky130hd. Runs INSIDE the ORFS container: use ./run.sh <target>.
#   ./run.sh all FPU_CLK_PERIOD=15      full flow + signoff STA + DRC/LVS + summary
SHELL := /bin/bash
W          := /work
ORFS_FLOW  := /OpenROAD-flow-scripts/flow
CIEL_PDK   := 354ca965b3ea7bc881dc849e27f00d1e1d7a2376

FPU_CLK_PERIOD ?= 20.0
export FPU_CLK_PERIOD
VARIANT ?= p$(FPU_CLK_PERIOD)
ORFS    := $(MAKE) -C $(ORFS_FLOW) DESIGN_CONFIG=$(W)/design/config.mk WORK_HOME=$(W)/build/orfs FLOW_VARIANT=$(VARIANT)
RESULTS := $(W)/build/orfs/results/sky130hd/rv32f_fpu/$(VARIANT)
OUT     := $(W)/reports/$(VARIANT)
LOGS    := $(W)/build/orfs/logs/sky130hd/rv32f_fpu/$(VARIANT)
PDK_LIB := $(W)/build/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib
SRC_OK  := /repo/rtl/rv32f_fpu.sv
PDK_OK  := $(PDK_LIB)/sky130_fd_sc_hd__ss_100C_1v60.lib

.PHONY: all src pdk pnr drc lvs sta report clean
all: pnr sta drc lvs report

# RTL comes from the repository (../rtl), mounted at /repo by run.sh.
src:
	@test -f $(SRC_OK) || { echo "rtl/ not found at /repo: run through ./run.sh from pd/"; exit 1; }

$(PDK_OK):
	python3 -m venv $(W)/build/ciel-venv && $(W)/build/ciel-venv/bin/pip install -q ciel
	$(W)/build/ciel-venv/bin/ciel enable --pdk-family sky130 --pdk-root $(W)/build/pdk -l sky130_fd_sc_hd $(CIEL_PDK)
pdk: $(PDK_OK)

# ORFS default target: synth .. route, finish (6_report, RCX SPEF, IR drop) and GDS.
pnr: src pdk
	$(ORFS)
	mkdir -p $(OUT) && cp $(W)/build/orfs/reports/sky130hd/rv32f_fpu/$(VARIANT)/*.rpt $(OUT)/ 2>/dev/null || true
	cp $(W)/build/orfs/logs/sky130hd/rv32f_fpu/$(VARIANT)/6_report.log $(OUT)/orfs_6_report.log

drc: pnr
	$(ORFS) drc
	cp $(W)/build/orfs/reports/sky130hd/rv32f_fpu/$(VARIANT)/6_drc_count.rpt $(OUT)/

lvs: pnr
	$(ORFS) lvs
	cp $(W)/build/orfs/logs/sky130hd/rv32f_fpu/$(VARIANT)/6_lvs.log $(OUT)/

sta: pnr
	rm -f $(OUT)/sta_* $(OUT)/power_*
	RESULTS=$(RESULTS) OUT=$(OUT) \
	TT_LIB=$(ORFS_FLOW)/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib \
	SS_LIB=$(PDK_LIB)/sky130_fd_sc_hd__ss_100C_1v60.lib \
	FF_LIB=$(PDK_LIB)/sky130_fd_sc_hd__ff_n40C_1v95.lib \
	openroad -no_init -exit $(W)/scripts/sta_corners.tcl 2>&1 | tee $(OUT)/sta.log

report:
	python3 $(W)/scripts/summarize.py $(OUT) $(LOGS) $(RESULTS) $(FPU_CLK_PERIOD) > $(OUT)/summary.md
	cat $(OUT)/summary.md

clean:
	$(ORFS) clean_all
