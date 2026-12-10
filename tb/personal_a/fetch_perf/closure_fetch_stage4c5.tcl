# Reuse Stage4C4 synthesis checkpoint; no RTL or constraint changes.
if {$argc != 4} {error "Usage: closure_fetch_stage4c5.tcl checkpoint fast mode part"}
set fast [lindex $argv 1]
set mode [lindex $argv 2]
set part [lindex $argv 3]
if {$fast ni {2 3} || $mode != 1 || $part ne "xc7a35tcsg324-1"} {error "Unexpected experiment configuration"}
set_param general.maxThreads 4
open_checkpoint [file normalize [lindex $argv 0]]
set c [get_clocks -quiet cpu_clk]
if {[llength $c] != 1 || [get_property PERIOD $c] != 10.000} {error "Missing or incorrect cpu_clk"}
proc slack_of {delay} {
    set c [get_clocks cpu_clk]
    set p [get_timing_paths -quiet -from $c -to $c -delay_type $delay -max_paths 1 -nworst 1]
    if {[llength $p] != 1} {error "No internal $delay timing path"}
    return [get_property SLACK [lindex $p 0]]
}
proc record_stage {stage mode part} {
    global fast
    report_utilization -file ${stage}_utilization.rpt
    report_utilization -hierarchical -file ${stage}_utilization_hier.rpt
    report_timing_summary -file ${stage}_timing_summary.rpt
    report_timing -from [get_clocks cpu_clk] -to [get_clocks cpu_clk] -delay_type max -max_paths 20 -file ${stage}_setup_paths.rpt
    report_timing -from [get_clocks cpu_clk] -to [get_clocks cpu_clk] -delay_type min -max_paths 20 -file ${stage}_hold_paths.rpt
    set lut [llength [get_cells -quiet -hierarchical -filter {REF_NAME =~ LUT*}]]
    set ff [llength [get_cells -quiet -hierarchical -filter {REF_NAME =~ FD*}]]
    set b18 [llength [get_cells -quiet -hierarchical -filter {REF_NAME =~ RAMB18*}]]
    set b36 [llength [get_cells -quiet -hierarchical -filter {REF_NAME =~ RAMB36*}]]
    set dsp [llength [get_cells -quiet -hierarchical -filter {REF_NAME =~ DSP48*}]]
    set setup [slack_of max]
    set hold [slack_of min]
    set f [open metrics.csv a]
    puts $f "$fast,$mode,$stage,$part,10.000,$lut,$ff,$b18,$b36,$dsp,$setup,$hold"
    close $f
    puts "FETCH4C5 METRICS FAST=$fast MODE=$mode STAGE=$stage LUT_PRIMITIVES=$lut FF_PRIMITIVES=$ff RAMB18=$b18 RAMB36=$b36 DSP48=$dsp INTERNAL_SETUP_SLACK=$setup INTERNAL_HOLD_SLACK=$hold"
}
set f [open metrics.csv w]
puts $f "Fast,Mode,Stage,Part,PeriodNs,LutPrimitives,FfPrimitives,Ramb18,Ramb36,Dsp48,InternalSetupSlackNs,InternalHoldSlackNs"
close $f
opt_design
place_design -directive Explore
phys_opt_design -directive Explore
route_design -directive Explore
report_route_status -file routed_route_status.rpt
report_drc -file routed_drc.rpt
record_stage routed $mode $part
write_checkpoint -force routed.dcp
phys_opt_design -directive Explore
report_route_status -file postroute_route_status.rpt
report_drc -file postroute_drc.rpt
record_stage postroute $mode $part
write_checkpoint -force postroute.dcp
puts "FETCH4C5 FLOW COMPLETE FAST=$fast MODE=$mode PART=$part"
