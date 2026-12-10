if {$argc != 1} { error "Supply one verified .bit file" }
set bitstream [file normalize [lindex $argv 0]]
if {![file isfile $bitstream]} { error "Bitstream not found: $bitstream" }
open_hw
connect_hw_server -url localhost:3121
set targets [get_hw_targets -quiet]
if {[llength $targets] != 1} { error "Connect a single EGO1 JTAG target" }
current_hw_target [lindex $targets 0]
open_hw_target
set devices [get_hw_devices -quiet xc7a35t*]
if {[llength $devices] != 1} { error "Expected one XC7A35T device on the EGO1 chain" }
set device [lindex $devices 0]
set_property PROGRAM.FILE $bitstream $device
program_hw_devices $device
refresh_hw_device -update_hw_probes false $device
foreach property [list_property $device] {
    if {[regexp {^REGISTER\.(JTAG_STATUS|CONFIG_STATUS)\.BIT\[[0-9]+\]_DONE$} $property] &&
        ![get_property $property $device]} {
        error "FPGA DONE did not assert ($property)"
    }
}
puts "EGO1 JTAG CONFIGURED $device"
close_hw_target
disconnect_hw_server
close_hw
