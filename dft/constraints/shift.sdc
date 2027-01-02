# Scan shift mode. 100 ns (10 MHz) shift clock is an assumed tester rate, not from a tester spec.
create_clock -name tck_shift -period 100.0 [get_ports clk_i]
set_case_analysis 1 [get_ports scan_enable_0]
# Async reset held inactive so the 10 reset flops in the chains keep their shifted values.
set_case_analysis 1 [get_ports rst_ni]
set_input_delay 0 -clock tck_shift [get_ports {scan_in_0 scan_in_1}]
set_output_delay 0 -clock tck_shift [get_ports {scan_out_0 scan_out_1}]
