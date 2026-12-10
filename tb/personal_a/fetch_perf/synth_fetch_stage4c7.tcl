# Non-project, out-of-context comparison. No board pin assignment or bitstream.
if {$argc != 4} {error "Usage: synth_fetch_stage4c7.tcl repo fast mode part"}
set repo [file normalize [lindex $argv 0]]
set fast [lindex $argv 1]
set mode [lindex $argv 2]
set part [lindex $argv 3]
if {$fast ni {2 3}} {error "FAST must be 2 or 3"}
if {$mode != 1} {error "EX forwarding must be enabled"}
set_param general.maxThreads 4
set files {
    rtl/common/pc_if_controller.v
    rtl/common/pipeline_control_unit.v
    rtl/memory_cache/icache_if_adapter.v
    rtl/memory_cache/icache_2way_latency.v
    rtl/fpga/imem_bram.v
    rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v
    rtl_test_only/icache_if_adapter_fast_a.v
    rtl_test_only/icache_if_adapter_credit_a.v
    tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v
    rtl/common/id_ex_reg.v
    rtl/common/ex_mem_reg.v
    rtl/common/mem_wb_reg.v
    rtl/common/decoder.v
    rtl/common/load_store_decode_b25.v
    rtl/common/regfile.v
    rtl/common/forwarding_unit.v
    rtl/common/load_use_hazard_unit.v
    rtl/memory_cache/imm_gen.v
    rtl/memory_cache/dmem_latency.v
    rtl/alu_branch/alu.v
    rtl/alu_branch/mdu_iterative.v
    rtl_test_only/branch_resolve_v04.v
    rtl_test_only/mdu_decode_v08.v
    rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v
}
foreach rel $files {read_verilog [file join $repo $rel]}
if {![file exists v09_isa45_full.mem]} {error "Local ROM missing"}
set xdc [open comparison_clock.xdc w]
puts $xdc {create_clock -name cpu_clk -period 10.000 [get_ports clk]}
close $xdc
read_xdc comparison_clock.xdc
set generics [list PROGRAM_WORDS=86 IMEM_FILE=v09_isa45_full.mem DMEM_READ_LATENCY=8 DMEM_WRITE_LATENCY=11 DMEM_WORDS=256 ENABLE_EX_FORWARDING=$mode ENABLE_FAST_FETCH=$fast]
synth_design -top pipeline_cpu_fpga_fetch_timing_a -part $part -mode out_of_context -flatten_hierarchy rebuilt \
    -include_dirs [list [file join $repo rtl common] [file join $repo rtl alu_branch] [file join $repo rtl_test_only]] -generic $generics
if {[llength [get_clocks -quiet cpu_clk]] != 1} {error "Missing comparison clock"}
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
    puts "FETCH4C7 METRICS FAST=$fast MODE=$mode STAGE=$stage LUT_PRIMITIVES=$lut FF_PRIMITIVES=$ff RAMB18=$b18 RAMB36=$b36 DSP48=$dsp INTERNAL_SETUP_SLACK=$setup INTERNAL_HOLD_SLACK=$hold"
}
set f [open metrics.csv w]
puts $f "Fast,Mode,Stage,Part,PeriodNs,LutPrimitives,FfPrimitives,Ramb18,Ramb36,Dsp48,InternalSetupSlackNs,InternalHoldSlackNs"
close $f
record_stage synth $mode $part
write_checkpoint -force synth.dcp
opt_design
place_design
route_design
report_route_status -file routed_route_status.rpt
report_drc -file routed_drc.rpt
record_stage routed $mode $part
write_checkpoint -force routed.dcp
# Same post-route directive for ALL configurations, starting from Default route.
phys_opt_design -directive Explore
report_route_status -file postroute_route_status.rpt
report_drc -file postroute_drc.rpt
record_stage postroute $mode $part
write_checkpoint -force postroute.dcp
puts "FETCH4C7 FLOW COMPLETE FAST=$fast MODE=$mode PART=$part"
