# rv32f_fpu DFT flow on sky130hd. Runs INSIDE the ORFS container: use ./run.sh <target>.
SHELL := /bin/bash
W          := /work
INSTALL    := /OpenROAD-flow-scripts/tools/install
YOSYS      := $(INSTALL)/yosys/bin/yosys
OPENROAD   := $(INSTALL)/OpenROAD/bin/openroad
PLATFORM   := /OpenROAD-flow-scripts/flow/platforms/sky130hd
export LIB := $(PLATFORM)/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
export PLATFORM

RTL     := /repo/rtl
# Same order as rv32f-fpu scripts/synth_ecp5.sh (package first).
export RTL_FILES := $(addprefix $(RTL)/,fpu_pkg.sv fpu_classify.sv fpu_direct.sv fpu_fma_special.sv \
                      fpu_norm_ctrl.sv fpu_norm_shift.sv fpu_divsqrt.sv rv32f_fpu.sv)
B := $(W)/build
R := $(W)/reports

.PHONY: all src lint synth scan sta lec clean
all: src lint synth scan sta lec

# RTL comes from the repository (../rtl), mounted at /repo by run.sh.
src:
	@test -f $(RTL)/rv32f_fpu.sv || { echo "rtl/ not found at /repo: run through ./run.sh from dft/"; exit 1; }

# Testability lint on the RTL: Yosys elaborates, scripts/dft_rules.py checks the rules.
lint: src
	mkdir -p $(B) $(R)
	$(YOSYS) -q -l $(B)/lint_yosys.log -c $(W)/scripts/lint_dft.tcl
	python3 $(W)/scripts/dft_rules.py $(B)/lint.json $(B)/lint_check.log > $(R)/lint_dft.rpt
	cat $(R)/lint_dft.rpt

# Synthesis to sky130hd (tt). Scan cells, probe and lpflow cells are marked dont_use for mapping.
synth: src
	mkdir -p $(B) $(R)
	python3 $(W)/scripts/dont_use.py $(LIB) $(B)/synth.lib
	$(YOSYS) -q -l $(B)/synth.log -c $(W)/scripts/synth.tcl
	cp $(B)/synth_stat.rpt $(R)/

# Scan insertion with OpenROAD DFT.
scan:
	$(OPENROAD) -no_init -exit $(W)/scripts/scan.tcl 2>&1 | tee $(B)/scan.log
	grep -v "^\[INFO ODB" $(B)/scan.log > $(R)/scan.rpt

# Test-mode STA on the scan netlist (ideal clocks, no wires, pre-layout).
sta:
	for m in shift capture; do MODE=$$m $(OPENROAD) -no_init -exit $(W)/scripts/sta.tcl > $(R)/sta_$$m.rpt 2>&1 || exit 1; done
	# Reference: pre-scan netlist, functional mode, same 20 ns clock (shows the scan mux cost).
	MODE=func NETLIST=fpu_syn.v $(OPENROAD) -no_init -exit $(W)/scripts/sta.tcl > $(R)/sta_func_prescan.rpt 2>&1
	grep -h "=== mode\|WNS" $(R)/sta_shift.rpt $(R)/sta_capture.rpt $(R)/sta_func_prescan.rpt

# Functional-mode equivalence, pre-scan vs post-scan netlist with scan_enable tied to 0.
lec:
	$(YOSYS) -q -l $(B)/lec.log -c $(W)/scripts/lec.tcl
	{ grep -m1 "^Yosys" $(B)/lec.log; grep -E 'Found [0-9]+ .equiv cells|are proven and|Equivalence successfully proven|unproven .equiv|End of script' $(B)/lec.log; } > $(R)/lec.rpt
	cat $(R)/lec.rpt

clean:
	rm -rf $(B)
