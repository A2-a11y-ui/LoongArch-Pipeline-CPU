# Reopen only a completed post-route checkpoint after a nonzero process exit.
if {$argc != 1} {error "Expected postroute checkpoint"}
set_param general.maxThreads 4
open_checkpoint [file normalize [lindex $argv 0]]
set c [get_clocks -quiet cpu_clk]
if {[llength $c] != 1 || [get_property PERIOD $c] != 10.000} {error "Missing or incorrect cpu_clk"}
report_timing_summary -file audit_timing_summary.rpt
report_utilization -file audit_utilization.rpt
report_route_status -file audit_route_status.rpt
report_drc -file audit_drc.rpt
set values {}
foreach delay {max min} {
    set p [get_timing_paths -quiet -from $c -to $c -delay_type $delay -max_paths 1 -nworst 1]
    if {[llength $p] != 1} {error "Missing internal timing path"}
    lappend values [get_property SLACK [lindex $p 0]]
}
puts "FETCH4C5 REOPEN VERIFIED SETUP=[lindex $values 0] HOLD=[lindex $values 1]"
