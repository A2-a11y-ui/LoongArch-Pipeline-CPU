# EGO1 V2.2, manual sections 3, 5.1, 5.3 and 5.4.
set pin_groups {
    clk       {P17}
    sys_rst_n {P15}
    owner_raw {P5}
    btn_raw   {R11 R17 R15 V1 U4}
    led       {K3 M1 L1 K6 J5 H5 H6 K1 K2 J2 J3 H4 J4 G3 G4 F6}
    seg0      {B4 A4 A3 B1 A1 B3 B2 D5}
    seg1      {D4 E3 D3 F4 F3 E2 D2 H2}
    digit     {G2 C2 C1 H1 G1 F1 E1 G6}
}
set pin_audit [open pin_audit.csv w]
puts $pin_audit "Port,Expected,Actual,IOSTANDARD"
set seen_pins {}
foreach {port pins} $pin_groups {
    set index 0
    foreach expected $pins {
        set name $port
        if {[llength $pins] > 1} {
            set name [format {%s[%d]} $port $index]
        }
        set object [get_ports -quiet $name]
        if {[llength $object] != 1} {error "Missing board port $name"}
        set pin [get_property PACKAGE_PIN $object]
        set standard [get_property IOSTANDARD $object]
        puts $pin_audit "$name,$expected,$pin,$standard"
        if {$pin ne $expected || $standard ne "LVCMOS33"} {
            error "Board port $name has $pin/$standard, expected $expected/LVCMOS33"
        }
        lappend seen_pins $pin
        incr index
    }
}
close $pin_audit
if {[llength [lsort -unique $seen_pins]] != [llength [get_ports]]} {
    error "Missing or duplicate EGO1 pin assignments"
}
set sys_clock [get_clocks -of_objects [get_ports clk]]
if {[llength $sys_clock] != 1 || [llength [get_clocks]] != 1 ||
    [get_property PERIOD $sys_clock] != 10.0 ||
    [get_property CFGBVS [current_design]] ne "VCCO" ||
    [get_property CONFIG_VOLTAGE [current_design]] != 3.3} {
    error "Incorrect EGO1 clock or configuration voltage"
}
puts "EGO1 PIN AUDIT PASSED PORTS=[llength $seen_pins] CLOCK_NS=[get_property PERIOD $sys_clock]"
report_io -file io_post_route.rpt
