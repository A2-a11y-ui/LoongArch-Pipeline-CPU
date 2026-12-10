set root [file normalize [lindex $argv 0]]
source [file join $root scripts ego1_b read_sources.tcl]

# Match the pin-level RTL bench exactly while keeping scan and button
# stimulus short. The bitstream uses default production parameters.
synth_design -top ego1_b_top -part xc7a35tcsg324-1 -include_dirs $includes \
    -generic {USE_MOCK_A=0 RESET_RELEASE_CYCLES=3 A_DEBOUNCE_CYCLES=3 SCAN_CYCLES=32}
write_verilog -force -mode funcsim ego1_b_top_funcsim.v
report_utilization -file utilization_funcsim.rpt
