# ORFS design config for rv32f_fpu on sky130hd. Paths are inside the container (/work = proj-fpu-pd).
export PLATFORM        = sky130hd
export DESIGN_NAME     = rv32f_fpu
export DESIGN_NICKNAME = rv32f_fpu

# The repository's own rtl/, mounted read-only by run.sh.
FPU_RTL = /repo/rtl
# Same order as rv32f-fpu scripts/synth_ecp5.sh (package first).
export VERILOG_FILES = $(addprefix $(FPU_RTL)/,fpu_pkg.sv fpu_classify.sv fpu_direct.sv fpu_fma_special.sv \
                         fpu_norm_ctrl.sv fpu_norm_shift.sv fpu_divsqrt.sv rv32f_fpu.sv)
export SDC_FILE      = /work/design/constraint.sdc

# Clock period in ns, read by constraint.sdc. Set by the Makefile.
export FPU_CLK_PERIOD ?= 20.0

# Floorplan and placement: starting values from ORFS designs/sky130hd/riscv32i/config.mk.
export CORE_UTILIZATION       ?= 40
export PLACE_DENSITY_LB_ADDON ?= 0.2

# Multi-corner timing (ORFS scripts/read_liberty.tcl: <CORNER>_LIB_FILES per name in CORNERS).
# tt is the ORFS platform lib (the one synthesis maps to); ff and ss come from the ciel sky130A build.
PDK_LIB = /work/build/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib
export CORNERS      = ss tt ff
export TT_LIB_FILES = $(PLATFORM_DIR)/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
export SS_LIB_FILES = $(PDK_LIB)/sky130_fd_sc_hd__ss_100C_1v60.lib
export FF_LIB_FILES = $(PDK_LIB)/sky130_fd_sc_hd__ff_n40C_1v95.lib

# Timing repair margins (ORFS scripts/variables.yaml). Trial 1 at 20 ns left ff hold at -0.001 ns
# and two ss max-slew violations (1.53 vs 1.50 ns), so repair with some overfix:
export HOLD_SLACK_MARGIN ?= 0.05
# repair_design -slew_margin (percent of the limit).
export SLEW_MARGIN       ?= 20
