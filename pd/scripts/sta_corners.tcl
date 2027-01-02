# Signoff STA with OpenSTA (inside openroad) on the routed netlist and the OpenRCX SPEF.
# Env: RESULTS (ORFS results dir), OUT (report dir), TT_LIB, SS_LIB, FF_LIB.
set R $::env(RESULTS)
set O $::env(OUT)
file mkdir $O

foreach c {ss tt ff} {
  read_liberty $::env([string toupper $c]_LIB)
}
# openroad's link_design needs the LEFs (cell masters), timing still comes from the libs.
set P /OpenROAD-flow-scripts/flow/platforms/sky130hd/lef
read_lef $P/sky130_fd_sc_hd.tlef
read_lef $P/sky130_fd_sc_hd_merged.lef
read_verilog $R/6_final.v
link_design rv32f_fpu
read_sdc $R/6_final.sdc
set_propagated_clock [get_clocks clk]
read_spef -name rcx $R/6_final.spef
foreach c {ss tt ff} {
  define_scene $c -liberty $::env([string toupper $c]_LIB) -spef rcx
}

foreach c {ss tt ff} {
  set_scene $c
  set f $O/sta_$c.rpt
  puts "== corner $c -> $f"
  # report_worst_slack/report_tns take no -scene and report all scenes at once,
  # so use the sta:: procs that accept -scene.
  set fh [open $f w]
  foreach mm {max min} {
    puts $fh [format "%s %s wns %.3f tns %.3f" $c $mm \
      [sta::worst_slack -scene $c -$mm] [sta::total_negative_slack -scene $c -$mm]]
  }
  close $fh
  report_check_types -scene $c -max_slew -max_capacitance -max_fanout -violators >> $f
  report_checks -scenes $c -path_delay max -group_path_count 3 -sort_by_slack -fields {slew capacitance fanout} -digits 3 > $O/sta_${c}_setup_paths.rpt
  report_checks -scenes $c -path_delay min -group_path_count 3 -sort_by_slack -fields {slew capacitance fanout} -digits 3 > $O/sta_${c}_hold_paths.rpt
  report_power -scene $c -digits 4 > $O/power_$c.rpt
}
report_parasitic_annotation -report_unannotated > $O/sta_spef_annotation.rpt
