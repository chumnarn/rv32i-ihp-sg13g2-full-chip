current_design $::env(DESIGN_NAME)
set_units -time ns

set clock_port [lindex $::env(CLOCK_PORT) 0]
set clock_pin [get_pins [lindex $::env(CLOCK_NET) 0]]
create_clock $clock_pin -name $clock_port -period $::env(CLOCK_PERIOD)

set input_delay_value [expr $::env(CLOCK_PERIOD) * $::env(IO_DELAY_CONSTRAINT) / 100]
set output_delay_value [expr $::env(CLOCK_PERIOD) * $::env(IO_DELAY_CONSTRAINT) / 100]
set clocks [get_clocks $clock_port]

set input_ports [get_ports {rst_n_PAD input_PAD[*]}]
set_input_delay -min 0 -clock $clocks $input_ports
set_input_delay -max $input_delay_value -clock $clocks $input_ports

set output_ports [get_ports {output_PAD[*]}]
set_output_delay $output_delay_value -clock $clocks $output_ports

set inout_ports [get_ports {bidir_PAD[*]}]
set_input_delay -min 0 -clock $clocks $inout_ports
set_input_delay -max $input_delay_value -clock $clocks $inout_ports
set_output_delay $output_delay_value -clock $clocks $inout_ports

set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
set cap_load [expr $::env(OUTPUT_CAP_LOAD) / 1000.0]
set_load $cap_load [all_outputs]
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) $clocks
set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) $clocks
set_propagated_clock $clocks
