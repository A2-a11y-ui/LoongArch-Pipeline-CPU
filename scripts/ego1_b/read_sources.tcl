# The caller supplies root and may supply extra sources from the checkout.
set manifest [open [file join $root scripts ego1_b sources.txt] r]
set sources_read {}
foreach relpath [split [string trim [read $manifest]] "\n"] {
    set path [file normalize [file join $root [string trim $relpath]]]
    read_verilog $path
    lappend sources_read $path
}
close $manifest
if {[info exists a_sources]} {
    foreach path $a_sources {
        set path [file normalize $path]
        if {[lsearch -exact $sources_read $path] < 0} {
            read_verilog $path
            lappend sources_read $path
        }
    }
}
set includes [list [file join $root rtl common] [file join $root rtl fpga ego1_b]]
foreach asset {program golden_wb golden_store golden_branch golden_fault golden_mdu} {
    file copy -force [file join $root rtl fpga ego1_b g31v_${asset}.mem] [pwd]
}
read_xdc [file join $root rtl fpga ego1_b ego1_b_pins.xdc]
set_param general.maxThreads 4
