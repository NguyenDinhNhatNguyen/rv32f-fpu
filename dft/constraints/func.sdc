# Functional mode. 20 ns is a chosen demo period for the test-mode STA, not a signoff target.
create_clock -name clk -period 20.0 [get_ports clk_i]
set_input_delay 0 -clock clk [delete_from_list [all_inputs] [get_ports clk_i]]
set_output_delay 0 -clock clk [all_outputs]
