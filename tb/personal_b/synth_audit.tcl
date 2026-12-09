# Run in an empty build directory with Vivado 2019.1 -mode batch.
# Optional -tclargs parameter: an extracted RTL tree for the baseline run.
set b25_root [file normalize [file join [file dirname [info script]] .. ..]]
if {$argc > 1} {
    error "Usage: synth_audit.tcl ?source-root?"
}
set source_root $b25_root
if {$argc == 1} {
    set source_root [file normalize [lindex $argv 0]]
}

set_param general.maxThreads 4
set manifest_path [file join $source_root scripts v09 add_v09_fpga_sources.tcl]
set manifest [open $manifest_path r]
set contents [read $manifest]
close $manifest
if {![regexp {set design_relpaths \[list([^\]]+)\]} $contents -> file_list]} {
    error "No V0.9 source list in $manifest_path"
}
foreach entry [split [string map [list "\\" " "] $file_list]] {
    if {[file extension $entry] eq ".v"} {
        read_verilog [file join $source_root $entry]
    }
}
foreach xdc {ego1_v09_clock.xdc ego1_v09_pins.xdc} {
    read_xdc [file join $source_root rtl fpga $xdc]
}

# Use the same ROM and word count for both RTL snapshots.
set image [file join $b25_root tb personal_b programs personal_b25.mem]
synth_design -top ego1_top -part xc7a35tcsg324-1 \
    -include_dirs [list [file join $source_root rtl common]] \
    -generic [list IMEM_FILE=$image PROGRAM_WORDS=97]
report_utilization -file utilization.rpt
puts "SYNTH_AUDIT_COMPLETE top=ego1_top part=xc7a35tcsg324-1 words=97"
