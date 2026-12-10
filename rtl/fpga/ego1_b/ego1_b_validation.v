`timescale 1ns/1ps
// B endpoint of the V1.1 controller contract. Board inputs and the A FSM
// remain outside this module.
module ego1_b_validation #(
    parameter ENABLE_A_ADDW = 1,
    parameter integer SCAN_CYCLES = 12500
) (
    input  wire        clk, rst, sel_owner,
    input  wire [7:0]  sel_case_id, active_case_id,
    input  wire        case_req, cpu_rst, check_init, run_enable, check_finish,
    output wire        case_ready, case_available, program_done, check_done, check_pass,
    input  wire        busy, result_valid, result_pass,
    input  wire [7:0]  result_case_id,
    input  wire [2:0]  result_reason,
    input  wire [1:0]  display_page,
    input  wire [31:0] run_cycles,
    input  wire [1:0]  test_inject,
    output wire [15:0] led,
    output wire [7:0]  seg0, seg1, digit
);
    `include "ego1_b_layout.vh"
    wire bank_valid;
    wire [7:0] bank_case_id;
    wire [8:0] case_words, rom_words, golden_retired;
    wire [15:0] rom_base_word;
    wire [44:0] golden_counts;
    wire [31:0] golden_value, golden_end_pc;
    wire [4:0] golden_rd;
    ego1_b_case_bank #(.ENABLE_A_ADDW(ENABLE_A_ADDW)) u_bank (
        .clk(clk), .rst(rst), .cpu_rst(cpu_rst), .case_req(case_req),
        .active_case_id(active_case_id), .case_ready(case_ready),
        .case_available(case_available), .bank_valid(bank_valid),
        .bank_case_id(bank_case_id), .case_words(case_words), .rom_base_word(rom_base_word),
        .rom_words(rom_words), .golden_counts(golden_counts), .golden_value(golden_value),
        .golden_end_pc(golden_end_pc), .golden_retired(golden_retired), .golden_rd(golden_rd)
    );

    // Test-only selection is latched in ARM, never during a fetch. The
    // default board image uses constant zero and synthesizes no injection.
    reg wrong_bank;
    always @(posedge clk) begin
        if (rst)
            wrong_bank <= 0;
        else if (check_init)
            wrong_bank <= test_inject == 2;
    end
    wire cpu_reset = rst || cpu_rst || !bank_valid;
    wire [15:0] fetch_base = wrong_bank ?
                             (bank_case_id == A_ADDW_ID ? B_AND_BASE : A_ADDW_BASE) :
                             rom_base_word;
    wire [8:0] fetch_words = wrong_bank ?
                             (bank_case_id == A_ADDW_ID ? B_AND_ROM_WORDS : A_ADDW_ROM_WORDS) :
                             rom_words;
    wire wb_valid, store_valid, branch_valid, branch_taken;
    wire [31:0] wb_pc, wb_data, store_pc, store_addr, store_data, branch_target;
    wire [4:0] wb_rd;
    wire retire_valid;
    wire [31:0] event_ex_pc, mdu_a, mdu_b, mdu_data;
    wire [2:0] mdu_op;
    wire dmem_req, dmem_resp, mdu_start, mdu_result;
    wire fault_valid, fault_sticky, execution_idle;
    wire [2:0] fault_kind;
    wire [31:0] fault_pc, fault_addr, stop_pc;
    pipeline_cpu_fpga_banked u_banked (
        .clk(clk), .rst(cpu_reset), .case_words(case_words),
        .rom_base_word(fetch_base), .rom_words(fetch_words),
        .wb_valid(wb_valid), .wb_pc(wb_pc), .wb_rd(wb_rd), .wb_data(wb_data),
        .store_valid(store_valid), .store_pc(store_pc), .store_addr(store_addr),
        .store_data(store_data), .branch_valid(branch_valid),
        .branch_taken(branch_taken), .branch_target(branch_target),
        .event_ex_pc(event_ex_pc), .retire_valid(retire_valid),
        .mdu_op(mdu_op), .mdu_a(mdu_a), .mdu_b(mdu_b), .mdu_data(mdu_data),
        .dmem_req(dmem_req), .dmem_resp(dmem_resp), .mdu_start(mdu_start),
        .mdu_result(mdu_result), .fault_valid(fault_valid), .fault_kind(fault_kind),
        .fault_pc(fault_pc), .fault_addr(fault_addr), .fault_sticky(fault_sticky),
        .program_done(program_done), .stop_pc(stop_pc), .execution_idle(execution_idle)
    );

    wire [7:0] snapshot_id, snapshot_error;
    wire [31:0] snapshot_pc, snapshot_actual, snapshot_expected;
    ego1_b_checker u_checker (
        .clk(clk), .rst(rst), .cpu_rst(cpu_reset), .check_init(check_init),
        .check_finish(check_finish), .run_enable(run_enable),
        .bank_valid(bank_valid), .bank_case_id(bank_case_id), .active_case_id(active_case_id),
        .case_words(case_words), .golden_counts(golden_counts), .golden_value(golden_value),
        .golden_end_pc(golden_end_pc), .golden_retired(golden_retired), .golden_rd(golden_rd),
        .inject_bad_golden(test_inject == 1),
        .program_done(program_done), .execution_idle(execution_idle),
        .fault_sticky(fault_sticky), .stop_pc(stop_pc),
        .wb_valid(wb_valid), .wb_pc(wb_pc), .wb_rd(wb_rd), .wb_data(wb_data),
        .store_valid(store_valid), .store_pc(store_pc), .store_addr(store_addr),
        .store_data(store_data), .branch_valid(branch_valid), .branch_taken(branch_taken),
        .branch_target(branch_target), .dmem_req(dmem_req), .dmem_resp(dmem_resp),
        .event_ex_pc(event_ex_pc), .retire_valid(retire_valid),
        .mdu_start(mdu_start), .mdu_result(mdu_result),
        .mdu_op(mdu_op), .mdu_a(mdu_a), .mdu_b(mdu_b), .mdu_data(mdu_data),
        .fault_valid(fault_valid), .fault_kind(fault_kind),
        .fault_pc(fault_pc), .fault_addr(fault_addr),
        .check_done(check_done), .check_pass(check_pass),
        .snapshot_id(snapshot_id), .snapshot_error(snapshot_error), .snapshot_pc(snapshot_pc),
        .snapshot_actual(snapshot_actual), .snapshot_expected(snapshot_expected)
    );
    ego1_b_display #(.SCAN_CYCLES(SCAN_CYCLES)) u_display (
        .clk(clk), .rst(rst), .sel_owner(sel_owner), .sel_case_id(sel_case_id), .active_case_id(active_case_id),
        .result_case_id(result_case_id), .busy(busy), .result_valid(result_valid),
        .result_pass(result_pass), .result_reason(result_reason), .display_page(display_page),
        .run_cycles_low(run_cycles[15:0]), .check_done(check_done), .snapshot_id(snapshot_id),
        .snapshot_error(snapshot_error), .snapshot_pc_low(snapshot_pc[15:0]),
        .snapshot_actual(snapshot_actual), .snapshot_expected(snapshot_expected),
        .led(led), .seg0(seg0), .seg1(seg1), .digit(digit)
    );
endmodule
