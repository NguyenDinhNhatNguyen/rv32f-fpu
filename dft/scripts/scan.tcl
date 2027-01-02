# Scan insertion on the synthesized netlist with OpenROAD DFT (scan_replace + execute_dft_plan).
set P $::env(PLATFORM)
read_lef $P/lef/sky130_fd_sc_hd.tlef
read_lef $P/lef/sky130_fd_sc_hd_merged.lef
read_liberty $::env(LIB)
read_verilog /work/build/fpu_syn.v
link_design rv32f_fpu
# The DFT plan needs clocks: without an SDC every flop gets DFT-0005 "no valid clock".
read_sdc /work/constraints/func.sdc
# 2 chains: a demo choice (no tester pin budget given), keeps each chain near 344 bits.
set_dft_config -max_chains 2
report_dft_config
scan_replace
report_dft_plan -verbose
execute_dft_plan
puts "ports after scan insertion:"
foreach p [get_ports *scan*] { puts "  [get_full_name $p] [get_property $p direction]" }
set n 0
foreach c [get_cells *] { if {[string match *sdf* [get_property [get_lib_cells -of_objects $c] name]]} { incr n } }
puts "scan cells in netlist: $n"
write_verilog /work/build/fpu_scan.v
