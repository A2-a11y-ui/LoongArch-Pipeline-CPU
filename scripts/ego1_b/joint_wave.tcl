open_vcd joint.vcd
foreach signal {
    clk sys_rst_n rst owner_raw owner_stable owner_ready btn_raw key_pulse
    sel_case_id active_case_id result_case_id result_valid result_pass result_reason
    cpu_rst run_enable case_req case_ready case_available check_init
    program_done check_finish check_done check_pass busy
    u_validation/bank_case_id u_validation/case_words
    u_validation/wb_valid u_validation/wb_pc u_validation/wb_rd u_validation/wb_data
    u_validation/store_valid u_validation/store_addr u_validation/store_data
    u_validation/dmem_req u_validation/dmem_resp u_validation/stop_pc
    u_validation/u_banked/redirect_q u_validation/u_banked/rom_req
} {
    set signal_object [get_objects /tb_ego1_b_top/dut/$signal]
    if {[llength $signal_object] != 1} {error "Missing joint waveform signal $signal"}
    log_vcd $signal_object
}
foreach signal {credit_pending credit_draining credit_count} {
    set signal_object [get_objects /tb_ego1_b_top/$signal]
    if {[llength $signal_object] != 1} {error "Missing joint waveform signal $signal"}
    log_vcd $signal_object
}
run all
close_vcd
quit
