`timescale 1ns/1ps
module ego1_b_top #(
    parameter USE_MOCK_A = 0,
    parameter ENABLE_A_ADDW = 1,
    parameter integer RESET_RELEASE_CYCLES = 1000000,
    parameter integer MOCK_DEBOUNCE_CYCLES = 1000000,
    parameter integer SCAN_CYCLES = 12500,
    parameter [1:0] TEST_INJECT = 0,
    parameter integer A_DEBOUNCE_CYCLES = 1000000
) (
    input  wire        clk, sys_rst_n,
    input  wire [4:0]  btn_raw,
    input  wire        owner_raw,
    output wire [15:0] led,
    output wire [7:0]  seg0, seg1, digit
);
    wire rst;
    ego1_b_reset #(.RELEASE_CYCLES(RESET_RELEASE_CYCLES)) u_reset (
        .clk(clk), .sys_rst_n(sys_rst_n), .rst(rst)
    );

    wire [4:0] key_pulse;
    wire owner_stable, owner_ready, sel_owner;
    wire [4:0] sel_opcode_idx;
    wire [1:0] sel_variant, display_page;
    wire [7:0] sel_case_id, active_case_id, result_case_id;
    wire case_req, case_ready, case_available, cpu_rst, check_init, run_enable;
    wire program_done, check_finish, check_done, check_pass, busy, result_valid, result_pass;
    wire [2:0] result_reason;
    wire [31:0] run_cycles;
    genvar key;
    generate if (USE_MOCK_A) begin : g_mock_a
        for (key = 0; key < 5; key = key + 1) begin : g_key
            ego1_b_mock_filter #(.STABLE_CYCLES(MOCK_DEBOUNCE_CYCLES)) u_button (
                .clk(clk), .rst(rst), .raw(btn_raw[key]), .level(), .ready(),
                .press_pulse(key_pulse[key])
            );
        end
        ego1_b_mock_filter #(.STABLE_CYCLES(MOCK_DEBOUNCE_CYCLES)) u_owner (
            .clk(clk), .rst(rst), .raw(owner_raw), .level(owner_stable),
            .ready(owner_ready), .press_pulse()
        );
        ego1_b_mock_controller u_controller (
            .clk(clk), .rst(rst), .key_pulse(key_pulse),
            .owner_stable(owner_stable), .owner_ready(owner_ready),
            .case_ready(case_ready), .case_available(case_available),
            .program_done(program_done), .check_done(check_done), .check_pass(check_pass),
            .sel_owner(sel_owner), .sel_opcode_idx(sel_opcode_idx), .sel_variant(sel_variant),
            .sel_case_id(sel_case_id), .active_case_id(active_case_id), .case_req(case_req),
            .cpu_rst(cpu_rst), .check_init(check_init), .run_enable(run_enable),
            .check_finish(check_finish), .busy(busy), .result_valid(result_valid),
            .result_pass(result_pass), .result_case_id(result_case_id), .result_reason(result_reason),
            .display_page(display_page), .run_cycles(run_cycles)
        );
    end else begin : g_real_a
        for (key = 0; key < 5; key = key + 1) begin : g_key
            button_conditioner #(.DEBOUNCE_CYCLES(A_DEBOUNCE_CYCLES)) u_button (
                .clk(clk), .rst(rst), .btn_raw(btn_raw[key]),
                .btn_level(), .press_pulse(key_pulse[key])
            );
        end
        owner_switch_conditioner #(.STABLE_CYCLES(A_DEBOUNCE_CYCLES)) u_owner (
            .clk(clk), .rst(rst), .owner_raw(owner_raw),
            .owner_stable(owner_stable), .owner_ready(owner_ready)
        );
        ego1_test_controller u_controller (
            .clk(clk), .rst(rst), .key_pulse(key_pulse),
            .owner_stable(owner_stable), .owner_ready(owner_ready),
            .case_ready(case_ready), .case_available(case_available),
            .program_done(program_done), .check_done(check_done), .check_pass(check_pass),
            .sel_owner(sel_owner), .sel_opcode_idx(sel_opcode_idx), .sel_variant(sel_variant),
            .sel_case_id(sel_case_id), .active_case_id(active_case_id), .case_req(case_req),
            .cpu_rst(cpu_rst), .check_init(check_init), .run_enable(run_enable),
            .check_finish(check_finish), .busy(busy), .result_valid(result_valid),
            .result_pass(result_pass), .result_case_id(result_case_id), .result_reason(result_reason),
            .display_page(display_page), .run_cycles(run_cycles)
        );
    end endgenerate

    ego1_b_validation #(.ENABLE_A_ADDW(ENABLE_A_ADDW), .SCAN_CYCLES(SCAN_CYCLES)) u_validation (
        .clk(clk), .rst(rst), .sel_owner(sel_owner), .sel_case_id(sel_case_id), .active_case_id(active_case_id),
        .case_req(case_req), .cpu_rst(cpu_rst), .check_init(check_init), .run_enable(run_enable),
        .check_finish(check_finish), .case_ready(case_ready), .case_available(case_available),
        .program_done(program_done), .check_done(check_done), .check_pass(check_pass),
        .busy(busy), .result_valid(result_valid), .result_pass(result_pass),
        .result_case_id(result_case_id), .result_reason(result_reason),
        .display_page(display_page), .run_cycles(run_cycles), .test_inject(TEST_INJECT),
        .led(led), .seg0(seg0), .seg1(seg1), .digit(digit)
    );
endmodule
