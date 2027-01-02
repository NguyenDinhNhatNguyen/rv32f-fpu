# Test-mode STA on the scan netlist, tt corner, ideal clocks, no wire load (pre-layout).
set P $::env(PLATFORM)
read_lef $P/lef/sky130_fd_sc_hd.tlef
read_lef $P/lef/sky130_fd_sc_hd_merged.lef
read_liberty $::env(LIB)
read_verilog /work/build/[expr {[info exists ::env(NETLIST)] ? $::env(NETLIST) : "fpu_scan.v"}]
link_design rv32f_fpu
set mode $::env(MODE)
read_sdc /work/constraints/$mode.sdc
puts "=== mode $mode ([file tail /work/constraints/$mode.sdc]) ==="
report_checks -path_delay max -format full -digits 3
report_checks -path_delay min -format full -digits 3
puts "setup WNS [format %.3f [sta::worst_slack -max]] ns  TNS [format %.3f [sta::total_negative_slack -max]] ns"
puts "hold  WNS [format %.3f [sta::worst_slack -min]] ns  TNS [format %.3f [sta::total_negative_slack -min]] ns"
