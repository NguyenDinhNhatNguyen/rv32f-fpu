# Scan capture mode (stuck-at, slow capture through the functional logic). Same period as func.sdc.
create_clock -name clk -period 20.0 [get_ports clk_i]
set_case_analysis 0 [get_ports scan_enable_0]
set_case_analysis 1 [get_ports rst_ni]
set_input_delay 0 -clock clk [delete_from_list [all_inputs] [get_ports {clk_i scan_enable_0 rst_ni}]]
set_output_delay 0 -clock clk [all_outputs]
