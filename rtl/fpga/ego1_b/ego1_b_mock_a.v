`timescale 1ns/1ps
// Temporary A fixture for the B board image. The production A source can
// replace this fixture through the unmodified V1.1 ports in ego1_b_top.
module ego1_b_mock_filter #(
    parameter integer STABLE_CYCLES = 1000000
) (
    input wire clk, rst, raw,
    output reg level, ready, press_pulse
);
    `include "ego1_b_counter.vh"
    localparam integer STABLE = STABLE_CYCLES < 1 ? 1 : STABLE_CYCLES;
    localparam integer BITS = count_width(STABLE - 1);
    localparam [BITS-1:0] LAST_SAMPLE = STABLE - 1;
    (* ASYNC_REG = "TRUE" *) reg [1:0] sync_ff;
    reg [1:0] primed;
    reg candidate, armed;
    reg [BITS-1:0] count;
    always @(posedge clk) begin
        sync_ff <= {sync_ff[0], raw};
        if (rst) begin
            primed <= 0;
            level <= 0;
            ready <= 0;
            press_pulse <= 0;
            armed <= 0;
            candidate <= 0;
            count <= 0;
        end else begin
            primed <= {primed[0], 1'b1};
            press_pulse <= 0;
            if (!primed[1] || (ready && sync_ff[1] == level)) begin
                candidate <= sync_ff[1];
                count <= 0;
            end else if (STABLE == 1 || (sync_ff[1] == candidate && count == LAST_SAMPLE)) begin
                level <= sync_ff[1];
                ready <= 1;
                press_pulse <= sync_ff[1] && armed;
                if (!sync_ff[1])
                    armed <= 1;
                count <= 0;
            end else begin
                candidate <= sync_ff[1];
                count <= sync_ff[1] == candidate ? count + 1'b1 : 1;
            end
        end
    end
endmodule

module ego1_b_mock_controller #(
    parameter integer PREP_TIMEOUT = 4096,
    parameter integer ARM_CYCLES = 4,
    parameter integer RUN_TIMEOUT = 100000,
    parameter integer CHECK_TIMEOUT = 4096
) (
    input  wire        clk, rst,
    input  wire [4:0]  key_pulse,
    input  wire        owner_stable, owner_ready,
    input  wire        case_ready, case_available, program_done, check_done, check_pass,
    output reg         sel_owner,
    output reg  [4:0]  sel_opcode_idx,
    output reg  [1:0]  sel_variant,
    output wire [7:0]  sel_case_id,
    output reg  [7:0]  active_case_id,
    output wire        case_req, cpu_rst, check_init, run_enable, check_finish, busy,
    output reg         result_valid, result_pass,
    output reg  [7:0]  result_case_id,
    output reg  [2:0]  result_reason,
    output reg  [1:0]  display_page,
    output wire [31:0] run_cycles
);
    `include "ego1_b_counter.vh"
    localparam [2:0] IDLE = 0, PREP = 1, ARM = 2, RUN = 3, CHECK = 4, RESULT = 5;
    localparam integer PREP_LIMIT = PREP_TIMEOUT < 1 ? 1 : PREP_TIMEOUT;
    localparam integer ARM_LIMIT = ARM_CYCLES < 4 ? 4 : ARM_CYCLES;
    localparam integer RUN_LIMIT = RUN_TIMEOUT < 1 ? 1 : RUN_TIMEOUT;
    localparam integer CHECK_LIMIT = CHECK_TIMEOUT < 2 ? 2 : CHECK_TIMEOUT;
    localparam integer LIMIT_1 = PREP_LIMIT > CHECK_LIMIT ? PREP_LIMIT : CHECK_LIMIT;
    localparam integer LIMIT = LIMIT_1 > ARM_LIMIT ? LIMIT_1 : ARM_LIMIT;
    localparam integer TIMER_BITS = count_width(LIMIT - 1);
    localparam integer RUN_BITS = count_width(RUN_LIMIT);
    localparam [TIMER_BITS-1:0] PREP_LAST = PREP_LIMIT - 1, ARM_LAST = ARM_LIMIT - 1,
                                CHECK_LAST = CHECK_LIMIT - 1;
    localparam [RUN_BITS-1:0] RUN_LAST = RUN_LIMIT - 1;
    reg [2:0] state;
    reg issued;
    reg [TIMER_BITS-1:0] timer;
    reg [RUN_BITS-1:0] run_count;
    wire [7:0] idx = {3'b0, sel_opcode_idx};
    assign sel_case_id = (sel_owner ? 8'd75 : 8'd0) +
                         (idx << 1) + idx + {6'b0, sel_variant};
    assign case_req = state == PREP && issued;
    assign run_enable = state == RUN || state == CHECK;
    assign cpu_rst = !run_enable;
    assign busy = state == PREP || state == ARM || run_enable;
    assign check_init = state == ARM && timer == 0;
    assign check_finish = state == CHECK && timer == 0;
    assign run_cycles = {{(32-RUN_BITS){1'b0}}, run_count};

    task finish_result;
        input passed;
        input [2:0] reason;
        begin
            state <= RESULT;
            result_case_id <= active_case_id;
            result_valid <= 1;
            result_pass <= passed;
            result_reason <= reason;
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            issued <= 0;
            timer <= 0;
            run_count <= 0;
            sel_owner <= 0;
            sel_opcode_idx <= 0;
            sel_variant <= 0;
            active_case_id <= 0;
            result_case_id <= 0;
            result_valid <= 0;
            result_pass <= 0;
            result_reason <= 0;
            display_page <= 0;
        end else begin
            if (key_pulse[4])
                display_page <= display_page + 1'b1;
            case (state)
                IDLE, RESULT: begin
                    if (owner_ready && sel_owner != owner_stable) begin
                        sel_owner <= owner_stable;
                        sel_opcode_idx <= 0;
                        sel_variant <= 0;
                    end else if (owner_ready) begin
                        case (key_pulse[3:0])
                            4'b0001: sel_opcode_idx <= sel_opcode_idx == 0 ?
                                                       5'd24 : sel_opcode_idx - 1'b1;
                            4'b0010: sel_opcode_idx <= sel_opcode_idx == 24 ?
                                                       5'd0 : sel_opcode_idx + 1'b1;
                            4'b1000: sel_variant <= sel_variant == 2 ? 2'd0 : sel_variant + 1'b1;
                            4'b0100: begin
                                active_case_id <= sel_case_id;
                                result_valid <= 0;
                                result_pass <= 0;
                                result_reason <= 0;
                                run_count <= 0;
                                timer <= 0;
                                issued <= 0;
                                state <= PREP;
                            end
                            default: begin end
                        endcase
                    end
                end
                PREP: begin
                    if (issued && case_ready) begin
                        if (case_available) begin
                            timer <= 0;
                            state <= ARM;
                        end else
                            finish_result(1'b0, 3'd2);
                    end else if (timer == PREP_LAST)
                        finish_result(1'b0, 3'd3);
                    else begin
                        if (!case_ready)
                            issued <= 1;
                        timer <= timer + 1'b1;
                    end
                end
                ARM: begin
                    if ((timer == 1 && check_done) ||
                        (timer == ARM_LAST && (check_done || program_done)))
                        finish_result(1'b0, 3'd6);
                    else if (timer == ARM_LAST)
                        state <= RUN;
                    else
                        timer <= timer + 1'b1;
                end
                RUN: begin
                    run_count <= run_count + 1'b1;
                    if (check_done)
                        finish_result(1'b0, 3'd6);
                    else if (program_done) begin
                        timer <= 0;
                        state <= CHECK;
                    end else if (run_count == RUN_LAST)
                        finish_result(1'b0, 3'd4);
                end
                CHECK: begin
                    if (check_done) begin
                        if (timer == 0)
                            finish_result(1'b0, 3'd6);
                        else
                            finish_result(check_pass, check_pass ? 3'd0 : 3'd1);
                    end else if (timer == CHECK_LAST)
                        finish_result(1'b0, 3'd5);
                    else
                        timer <= timer + 1'b1;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
