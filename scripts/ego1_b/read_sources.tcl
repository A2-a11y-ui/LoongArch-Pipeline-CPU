# The caller supplies root and may supply extra sources from the checkout.
set manifest [open [file join $root scripts ego1_b sources.txt] r]
foreach relpath [split [string trim [read $manifest]] "\n"] {
    read_verilog [file join $root [string trim $relpath]]
}
close $manifest
if {[info exists a_sources]} {
    foreach path $a_sources {
        read_verilog $path
    }
}
set includes [list [file join $root rtl common] [file join $root rtl fpga ego1_b]]
read_xdc [file join $root rtl fpga ego1_b ego1_b_pins.xdc]
set_param general.maxThreads 4
