# Generic synthesis of rv32f_fpu to sky130_fd_sc_hd (tt corner), flat netlist.
yosys -import
set B /work/build
read_liberty -lib $::env(LIB)
read_verilog -sv {*}$::env(RTL_FILES)
synth -top rv32f_fpu -flatten
dfflibmap -liberty $B/synth.lib
abc -liberty $B/synth.lib
opt_clean -purge
hilomap -singleton -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO
setundef -zero
opt_clean -purge
check -assert
tee -o $B/synth_stat.rpt stat -liberty $::env(LIB)
write_verilog -noattr -noexpr -nohex -nodec $B/fpu_syn.v
