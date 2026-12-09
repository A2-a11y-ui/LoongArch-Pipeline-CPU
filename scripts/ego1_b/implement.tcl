set root [file normalize [lindex $argv 0]]
set retiming [expr {[lindex $argv 1] eq "Retiming"}]
set manifest [open [file join $root scripts ego1_b sources.txt] r]
foreach relpath [split [string trim [read $manifest]] "\n"] {
    read_verilog [file join $root [string trim $relpath]]
}
close $manifest
set includes [list [file join $root rtl common] [file join $root rtl fpga ego1_b]]
read_xdc [file join $root rtl fpga ego1_b ego1_b_pins.xdc]
set_param general.maxThreads 4
set synth_args [list -top ego1_b_top -part xc7a35tcsg324-1 -include_dirs $includes]
if {$retiming} {
    lappend synth_args -retiming
}
synth_design {*}$synth_args
report_utilization -file utilization_synth.rpt
report_timing_summary -file timing_synth.rpt
write_checkpoint -force synth.dcp

opt_design
if {$retiming} {
    place_design -directive Explore
    phys_opt_design -directive AggressiveExplore
    route_design -directive Explore
} else {
    place_design
    phys_opt_design
    route_design
}
set routed_setup [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
if {$routed_setup ne "" && $routed_setup < 0} {
    phys_opt_design -directive AggressiveExplore
}
report_utilization -file utilization_post_route.rpt
report_timing_summary -delay_type min_max -check_timing_verbose -report_unconstrained -file timing_post_route.rpt
report_timing -delay_type min_max -max_paths 5 -file paths_post_route.rpt
set core_regs [get_cells -quiet -hierarchical -filter {IS_SEQUENTIAL == 1 && NAME =~ u_validation/u_banked/u_cpu/*}]
if {[llength $core_regs]} {
    report_timing -delay_type max -max_paths 3 -from $core_regs -to $core_regs -file paths_core_post_route.rpt
}
report_clock_interaction -file clocks_post_route.rpt
report_cdc -details -file cdc_post_route.rpt
report_drc -file drc_post_route.rpt
write_checkpoint -force routed.dcp

set setup [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
puts "EGO1 IMPLEMENTATION SETUP_SLACK=$setup HOLD_SLACK=$hold"
if {$setup eq "" || $hold eq "" || $setup < 0 || $hold < 0} {
    error "100 MHz timing closure failed; inspect timing_post_route.rpt"
}
puts "EGO1 IMPLEMENTATION PASSED"
