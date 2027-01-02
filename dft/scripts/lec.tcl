# Functional-mode equivalence: pre-scan netlist (gold) vs post-scan netlist (gate) with scan_enable_0 = 0.
# Cell behaviour comes from the Liberty functions (read_liberty without -lib), flattened into each netlist.
yosys -import
set B /work/build
read_liberty -ignore_miss_func $::env(LIB)
read_verilog $B/fpu_syn.v
yosys rename rv32f_fpu gold
read_verilog $B/fpu_scan.v
yosys rename rv32f_fpu gate
# Functional mode: scan ports become plain wires, scan_enable_0 and scan_in_* tied to 0.
delete -port gate/scan_enable_0 gate/scan_in_0 gate/scan_in_1 gate/scan_out_0 gate/scan_out_1
yosys cd gate
connect -set scan_enable_0 1'b0
connect -set scan_in_0 1'b0
connect -set scan_in_1 1'b0
yosys cd ..
flatten gold gate
async2sync
opt_clean
equiv_make gold gate equiv
hierarchy -top equiv
equiv_simple -seq 2
equiv_induct -seq 2
equiv_status -assert
