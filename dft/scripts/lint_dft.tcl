# Elaborate the RTL (no optimisation that could hide structure) and dump it for dft_rules.py.
yosys -import
read_verilog -sv {*}$::env(RTL_FILES)
hierarchy -check -top rv32f_fpu
yosys proc
flatten
opt_clean
tee -o /work/build/lint_check.log check
write_json /work/build/lint.json
