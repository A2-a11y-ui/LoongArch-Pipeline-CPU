`timescale 1ns/1ps
// EGO1 A-side test controller, implementing the V1.1 public contract.
// All inputs/outputs are synchronous to clk except that rst is sampled
// synchronously as an active-high system reset.
module ego1_test_controller #(
    parameter integer PREP_TIMEOUT_CYCLES  = 4096,
    parameter integer RUN_TIMEOUT_CYCLES   = 100000,
    parameter integer CHECK_TIMEOUT_CYCLES = 4096,
    parameter integer ARM_CYCLES           = 4
)(
    input  wire        clk,
    input  wire        rst,
    input  wire [4:0]  key_pulse,
    input  wire        owner_stable,
    input  wire        owner_ready,

    output reg         sel_owner,
    output reg  [4:0]  sel_opcode_idx,
    output reg  [1:0]  sel_variant,
    output wire [7:0]  sel_case_id,
    output reg  [7:0]  active_case_id,

    output wire        case_req,
    input  wire        case_ready,
    input  wire        case_available,

    output wire        cpu_rst,
    output wire        check_init,
    output wire        run_enable,
    input  wire        program_done,
    output wire        check_finish,
    input  wire        check_done,
    input  wire        check_pass,

    output wire        busy,
    output reg         result_valid,
    output reg         result_pass,
    output reg  [7:0]  result_case_id,
    output reg  [2:0]  result_reason,
    output reg  [1:0]  display_page,
    output reg  [31:0] run_cycles
);

    localparam [2:0] ST_IDLE   = 3'd0;
    localparam [2:0] ST_PREP   = 3'd1;
    localparam [2:0] ST_ARM    = 3'd2;
    localparam [2:0] ST_RUN    = 3'd3;
    localparam [2:0] ST_CHECK  = 3'd4;
    localparam [2:0] ST_RESULT = 3'd5;

    localparam integer PREP_COUNT_WIDTH =
        (PREP_TIMEOUT_CYCLES <= 1) ? 1 : $clog2(PREP_TIMEOUT_CYCLES);
    localparam integer CHECK_COUNT_WIDTH =
        (CHECK_TIMEOUT_CYCLES <= 1) ? 1 : $clog2(CHECK_TIMEOUT_CYCLES);
    localparam integer ARM_COUNT_WIDTH =
        (ARM_CYCLES <= 1) ? 1 : $clog2(ARM_CYCLES);

    reg [2:0] state;
    reg owner_seen;
    reg prep_issued;
    reg [PREP_COUNT_WIDTH-1:0] prep_count;
    reg [ARM_COUNT_WIDTH-1:0] arm_count;
    reg [31:0] run_count;
    reg [CHECK_COUNT_WIDTH-1:0] check_count;

    wire owner_changed;
    wire start_event;
    wire [7:0] idx_times_three;

    assign owner_changed = owner_ready &&
                           ((!owner_seen) || (owner_stable != sel_owner));
    assign start_event = ((state == ST_IDLE) || (state == ST_RESULT)) &&
                         owner_ready && !owner_changed &&
                         (key_pulse[3:0] == 4'b0100);

    // case_id = owner*75 + opcode_idx*3 + variant; legal range is 0..149.
    assign idx_times_three = {2'b00, sel_opcode_idx, 1'b0} +
                             {3'b000, sel_opcode_idx};
    assign sel_case_id = (sel_owner ? 8'd75 : 8'd0) +
                         idx_times_three + {6'b000000, sel_variant};

    assign case_req = (!rst) && (state == ST_PREP) && prep_issued;
    assign cpu_rst = rst || !((state == ST_RUN) || (state == ST_CHECK));
    assign check_init = (!rst) && (state == ST_ARM) && (arm_count == 0);
    assign run_enable = (!rst) &&
                        ((state == ST_RUN) || (state == ST_CHECK));
    assign check_finish = (!rst) && (state == ST_CHECK) && (check_count == 0);
    assign busy = (!rst) &&
                  ((state == ST_PREP) || (state == ST_ARM) ||
                   (state == ST_RUN) || (state == ST_CHECK));

    always @(posedge clk) begin
        if (rst) begin
            state           <= ST_IDLE;
            owner_seen      <= 1'b0;
            sel_owner       <= 1'b0;
            sel_opcode_idx  <= 5'd0;
            sel_variant     <= 2'd0;
            active_case_id  <= 8'd0;
            prep_issued     <= 1'b0;
            prep_count      <= {PREP_COUNT_WIDTH{1'b0}};
            arm_count       <= {ARM_COUNT_WIDTH{1'b0}};
            run_count       <= 32'd0;
            check_count     <= {CHECK_COUNT_WIDTH{1'b0}};
            result_valid    <= 1'b0;
            result_pass     <= 1'b0;
            result_case_id  <= 8'd0;
            result_reason   <= 3'd0;
            display_page    <= 2'd0;
            run_cycles      <= 32'd0;
        end else begin
            // S4 is independent of CPU activity and of S0..S3 conflicts.
            if (key_pulse[4])
                display_page <= display_page + 2'd1;

            // Pending selection may change only in IDLE or RESULT.
            // A newly qualified / changed owner takes priority and rejects
            // simultaneous S0..S3 events. Busy-time owner changes are applied
            // only after the controller returns to RESULT.
            if ((state == ST_IDLE) || (state == ST_RESULT)) begin
                if (owner_ready && !owner_seen) begin
                    owner_seen     <= 1'b1;
                    sel_owner      <= owner_stable;
                    sel_opcode_idx <= 5'd0;
                    sel_variant    <= 2'd0;
                end else if (owner_ready && (owner_stable != sel_owner)) begin
                    sel_owner      <= owner_stable;
                    sel_opcode_idx <= 5'd0;
                    sel_variant    <= 2'd0;
                end else begin
                    case (key_pulse[3:0])
                        4'b0001: begin // S0: previous instruction, 0 -> 24
                            if (sel_opcode_idx == 5'd0)
                                sel_opcode_idx <= 5'd24;
                            else
                                sel_opcode_idx <= sel_opcode_idx - 5'd1;
                        end
                        4'b0010: begin // S1: next instruction, 24 -> 0
                            if (sel_opcode_idx == 5'd24)
                                sel_opcode_idx <= 5'd0;
                            else
                                sel_opcode_idx <= sel_opcode_idx + 5'd1;
                        end
                        4'b1000: begin // S3: variant 0 -> 1 -> 2 -> 0
                            if (sel_variant == 2'd2)
                                sel_variant <= 2'd0;
                            else
                                sel_variant <= sel_variant + 2'd1;
                        end
                        default: begin
                            // S2 is consumed by start_event. Multiple keys
                            // and no-key combinations are intentionally ignored.
                        end
                    endcase
                end
            end

            case (state)
                ST_IDLE: begin
                    if (start_event) begin
                        active_case_id <= sel_case_id;
                        result_valid   <= 1'b0;
                        result_pass    <= 1'b0;
                        result_case_id <= 8'd0;
                        result_reason  <= 3'd0;
                        run_cycles     <= 32'd0;
                        run_count      <= 32'd0;
                        prep_count     <= {PREP_COUNT_WIDTH{1'b0}};
                        prep_issued    <= 1'b0;
                        state          <= ST_PREP;
                    end
                end

                ST_PREP: begin
                    // First observe req=0 and ready=0 on a sampling edge.
                    // Only after that edge does case_req become high.
                    if (case_req && case_ready) begin
                        prep_issued <= 1'b0;
                        if (case_available) begin
                            arm_count <= {ARM_COUNT_WIDTH{1'b0}};
                            state <= ST_ARM;
                        end else begin
                            result_valid   <= 1'b1;
                            result_pass    <= 1'b0;
                            result_case_id <= active_case_id;
                            result_reason  <= 3'd2;
                            state          <= ST_RESULT;
                        end
                    end else if (prep_count == PREP_TIMEOUT_CYCLES - 1) begin
                        prep_issued    <= 1'b0;
                        result_valid   <= 1'b1;
                        result_pass    <= 1'b0;
                        result_case_id <= active_case_id;
                        result_reason  <= 3'd3;
                        state          <= ST_RESULT;
                    end else begin
                        prep_count <= prep_count + 1'b1;
                        if (!prep_issued && !case_ready)
                            prep_issued <= 1'b1;
                    end
                end

                ST_ARM: begin
                    // First ARM edge samples check_init. Ignore old done on
                    // that edge; all subsequent ARM edges require done=0.
                    if (arm_count == 0) begin
                        arm_count <= arm_count + 1'b1;
                    end else if (check_done) begin
                        result_valid   <= 1'b1;
                        result_pass    <= 1'b0;
                        result_case_id <= active_case_id;
                        result_reason  <= 3'd6;
                        state          <= ST_RESULT;
                    end else if (arm_count == ARM_CYCLES - 1) begin
                        if (program_done) begin
                            result_valid   <= 1'b1;
                            result_pass    <= 1'b0;
                            result_case_id <= active_case_id;
                            result_reason  <= 3'd6;
                            state          <= ST_RESULT;
                        end else begin
                            run_count  <= 32'd0;
                            run_cycles <= 32'd0;
                            state      <= ST_RUN;
                        end
                    end else begin
                        arm_count <= arm_count + 1'b1;
                    end
                end

                ST_RUN: begin
                    // Protocol violation outranks ordinary completion and timeout.
                    if (check_done) begin
                        run_cycles     <= run_count + 32'd1;
                        result_valid   <= 1'b1;
                        result_pass    <= 1'b0;
                        result_case_id <= active_case_id;
                        result_reason  <= 3'd6;
                        state          <= ST_RESULT;
                    end else if (program_done) begin
                        run_cycles <= run_count + 32'd1;
                        check_count <= {CHECK_COUNT_WIDTH{1'b0}};
                        state <= ST_CHECK;
                    end else if (run_count == RUN_TIMEOUT_CYCLES - 1) begin
                        run_cycles     <= run_count + 32'd1;
                        result_valid   <= 1'b1;
                        result_pass    <= 1'b0;
                        result_case_id <= active_case_id;
                        result_reason  <= 3'd4;
                        state          <= ST_RESULT;
                    end else begin
                        run_count  <= run_count + 32'd1;
                        run_cycles <= run_count + 32'd1;
                    end
                end

                ST_CHECK: begin
                    // check_finish is high only for the first CHECK sampling edge.
                    // A done on that same edge is stale/early and is rejected.
                    if (check_count == 0) begin
                        if (check_done) begin
                            result_valid   <= 1'b1;
                            result_pass    <= 1'b0;
                            result_case_id <= active_case_id;
                            result_reason  <= 3'd6;
                            state          <= ST_RESULT;
                        end else begin
                            check_count <= check_count + 1'b1;
                        end
                    end else if (check_done) begin
                        result_valid   <= 1'b1;
                        result_pass    <= check_pass;
                        result_case_id <= active_case_id;
                        result_reason  <= check_pass ? 3'd0 : 3'd1;
                        state          <= ST_RESULT;
                    end else if (check_count == CHECK_TIMEOUT_CYCLES - 1) begin
                        result_valid   <= 1'b1;
                        result_pass    <= 1'b0;
                        result_case_id <= active_case_id;
                        result_reason  <= 3'd5;
                        state          <= ST_RESULT;
                    end else begin
                        check_count <= check_count + 1'b1;
                    end
                end

                ST_RESULT: begin
                    if (start_event) begin
                        active_case_id <= sel_case_id;
                        result_valid   <= 1'b0;
                        result_pass    <= 1'b0;
                        result_case_id <= 8'd0;
                        result_reason  <= 3'd0;
                        run_cycles     <= 32'd0;
                        run_count      <= 32'd0;
                        prep_count     <= {PREP_COUNT_WIDTH{1'b0}};
                        prep_issued    <= 1'b0;
                        state          <= ST_PREP;
                    end
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
