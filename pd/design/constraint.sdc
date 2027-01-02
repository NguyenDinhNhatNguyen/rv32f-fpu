# rv32f_fpu timing constraints. Every number below is an assumption, not a measured budget:
# the FPU is a block inside a core that is not built yet.

# Clock: one clock, period from FPU_CLK_PERIOD (ns). Required, no silent default.
set clk_period $::env(FPU_CLK_PERIOD)
create_clock -name clk -period $clk_period [get_ports clk_i]

# Assumption: 0.25 ns for jitter and margin on an on-chip PLL clock.
set_clock_uncertainty 0.25 [get_clocks clk]

# I/O: the core's register file and issue logic are assumed to use 20% of the period
# on each side (same split as ORFS designs/sky130hd/riscv32i/constraint.sdc).
# rst_ni is timed like any input, so recovery/removal checks stay on; the core is
# assumed to deassert it synchronously.
create_clock -name vclk -period $clk_period
set io_delay [expr {$clk_period * 0.2}]
set_input_delay  $io_delay -clock vclk [delete_from_list [all_inputs] [get_ports clk_i]]
set_output_delay $io_delay -clock vclk [all_outputs]

# Assumption: inputs are driven by a buf_2; each output drives one buf_2 input.
# 0.001727 pF is pin A capacitance of sky130_fd_sc_hd__buf_2 in the ORFS tt lib.
set_driving_cell -lib_cell sky130_fd_sc_hd__buf_2 -pin X [delete_from_list [all_inputs] [get_ports clk_i]]
set_load 0.001727 [all_outputs]
