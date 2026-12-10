set root [file normalize [lindex $argv 0]]
set strategy [lindex $argv 1]
set bitstream [expr {[lindex $argv 2] eq "Bitstream"}]
set a_sources [lrange $argv 3 end]
source [file join $root scripts ego1_b read_sources.tcl]
set synth_args [list -top ego1_b_top -part xc7a35tcsg324-1 -include_dirs $includes]
if {$strategy eq "Retiming"} {
    lappend synth_args -retiming
}
if {[llength $a_sources]} {
    lappend synth_args -generic USE_MOCK_A=0
}
synth_design {*}$synth_args
report_utilization -file utilization_synth.rpt
report_timing_summary -file timing_synth.rpt
write_checkpoint -force synth.dcp

opt_design
if {$strategy eq "Explore" || $strategy eq "Retiming"} {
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
set core_regs [get_cells -quiet -hierarchical -filter {IS_SEQUENTIAL == 1 && NAME =~ u_validation/u_banked/g_g31v_core.u_cpu/*}]
if {[llength $core_regs]} {
    report_timing -delay_type max -max_paths 3 -from $core_regs -to $core_regs -file paths_core_post_route.rpt
}
report_clock_interaction -file clocks_post_route.rpt
report_cdc -details -file cdc_post_route.rpt
report_drc -file drc_post_route.rpt
report_route_status -file route_status.rpt
source [file join $root scripts ego1_b audit_board.tcl]
write_checkpoint -force routed.dcp

set setup [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
puts "EGO1 IMPLEMENTATION SETUP_SLACK=$setup HOLD_SLACK=$hold"
if {$setup eq "" || $hold eq "" || $setup < 0 || $hold < 0} {
    error "100 MHz timing closure failed; inspect timing_post_route.rpt"
}
if {$bitstream} {
    report_drc -ruledeck bitstream_checks -file drc_bitstream.rpt
    write_bitstream -force ego1_b_top.bit
    puts "EGO1 BITSTREAM BYTES=[file size ego1_b_top.bit]"
}
puts "EGO1 IMPLEMENTATION PASSED"
