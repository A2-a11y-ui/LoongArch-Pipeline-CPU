`timescale 1ns/1ps
// Checker state belongs to the system-reset domain. cpu_rst gates sampling
// and can cancel a started run, but cannot erase an already published result.
module ego1_b_checker (
    input  wire        clk, rst, cpu_rst,
    input  wire        check_init, check_finish, run_enable,
    input  wire        bank_valid,
    input  wire [7:0]  bank_case_id, active_case_id,
    input  wire [8:0]  case_words,
    input  wire [44:0] golden_counts,
    input  wire [31:0] golden_value,
    input  wire        inject_bad_golden,
    input  wire        program_done, execution_idle, fault_sticky,
    input  wire [31:0] stop_pc,
    input  wire        wb_valid,
    input  wire [31:0] wb_pc, wb_data,
    input  wire [4:0]  wb_rd,
    input  wire        store_valid,
    input  wire [31:0] store_pc, store_addr, store_data,
    input  wire        branch_valid, branch_taken,
    input  wire [31:0] branch_target,
    input  wire        dmem_req, dmem_resp, mdu_start, mdu_result,
    input  wire        fault_valid,
    input  wire [2:0]  fault_kind,
    input  wire [31:0] fault_pc, fault_addr,
    output reg         check_done, check_pass,
    output reg  [7:0]  snapshot_id, snapshot_error,
    output reg  [31:0] snapshot_pc, snapshot_actual, snapshot_expected
);
    localparam [7:0] ERR_META = 1, ERR_WB = 2, ERR_STORE = 3, ERR_BRANCH = 4,
                     ERR_DMEM = 5, ERR_MDU = 6, ERR_COUNT = 7, ERR_END = 8,
                     ERR_FAULT_BASE = 8'h10;
    localparam integer WB = 0, ST = 1, BR = 2, REQ = 3, RESP = 4,
                       START = 5, RESULT = 6, FAULT = 7;
    wire [7:0] raw = {fault_valid, mdu_result, mdu_start, dmem_resp,
                      dmem_req, branch_valid, store_valid, wb_valid};
    reg [7:0] sample;
    reg [68:0] wb_sample;
    reg [95:0] store_sample;
    reg [32:0] branch_sample;
    reg [2:0] fault_kind_sample;
    reg [31:0] fault_pc_sample, fault_addr_sample;

    reg armed, started, finish_pending, idle_sample, settled, corrupt_golden;
    reg [7:0] golden_id;
    reg [31:0] end_expected, value_expected;
    reg [8:0] n_wb, n_st, n_br, n_mem, n_mdu;
    reg [8:0] wb_seen, st_seen, br_seen, req_seen, resp_seen, start_seen, result_seen;
    reg [8:0] fault_seen;
    reg [31:0] last_wb;
    reg [7:0] first_error;
    reg [31:0] first_pc, first_actual, first_expected;

    wire [68:0] wb_ref;
    wire [95:0] st_ref;
    wire [32:0] br_ref;
    wire [66:0] fault_ref;
    wire [8:0] n_fault;
    wire [68:0] wb_compare = wb_ref ^ {68'b0, (corrupt_golden && wb_seen == 0)};
    ego1_b_golden u_golden (
        .clk(clk), .init(check_init && !rst), .case_id(bank_case_id),
        .advance_wb(sample[WB]), .advance_store(sample[ST]),
        .advance_branch(sample[BR]), .advance_fault(sample[FAULT]),
        .wb_expected(wb_ref), .store_expected(st_ref), .branch_expected(br_ref),
        .fault_expected(fault_ref), .fault_count(n_fault)
    );

    function [8:0] increment;
        input [8:0] value;
        increment = (&value) ? value : value + 1'b1;
    endfunction

    wire count_bad = wb_seen != n_wb || st_seen != n_st || br_seen != n_br ||
                     req_seen != n_mem || resp_seen != n_mem ||
                     start_seen != n_mdu || result_seen != n_mdu || fault_seen != n_fault;
    reg [31:0] count_actual, count_expected;
    always @* begin
        if (wb_seen != n_wb) begin
            count_actual = {23'b0, wb_seen}; count_expected = {23'b0, n_wb};
        end else if (st_seen != n_st) begin
            count_actual = {23'b0, st_seen}; count_expected = {23'b0, n_st};
        end else if (br_seen != n_br) begin
            count_actual = {23'b0, br_seen}; count_expected = {23'b0, n_br};
        end else if (req_seen != n_mem || resp_seen != n_mem) begin
            count_actual = {7'b0, req_seen, 7'b0, resp_seen};
            count_expected = {7'b0, n_mem, 7'b0, n_mem};
        end else if (start_seen != n_mdu || result_seen != n_mdu) begin
            count_actual = {7'b0, start_seen, 7'b0, result_seen};
            count_expected = {7'b0, n_mdu, 7'b0, n_mdu};
        end else begin
            count_actual = {23'b0, fault_seen}; count_expected = {23'b0, n_fault};
        end
    end

    task record_error;
        input [7:0] code;
        input [31:0] pc, actual_value, expected_value;
        begin
            first_error <= code;
            first_pc <= pc;
            first_actual <= actual_value;
            first_expected <= expected_value;
        end
    endtask

    task stage_snapshot;
        input [7:0] code;
        input [31:0] pc, actual_value, expected_value;
        begin
            snapshot_error <= code;
            snapshot_pc <= pc;
            snapshot_actual <= actual_value;
            snapshot_expected <= expected_value;
            snapshot_id <= golden_id;
        end
    endtask

    // The sampled valid bits own these payloads. Avoid spreading each
    // retirement pulse onto the clock enables of an entire tuple.
    always @(posedge clk) begin
        wb_sample <= {wb_pc, wb_rd, wb_data};
        store_sample <= {store_pc, store_addr, store_data};
        branch_sample <= {branch_taken, branch_target};
        fault_kind_sample <= fault_kind;
        fault_pc_sample <= fault_pc;
        fault_addr_sample <= fault_addr;
    end

    always @(posedge clk) begin
        if (rst || check_init) begin
            armed <= !rst;
            started <= 0;
            finish_pending <= 0;
            idle_sample <= 0;
            settled <= 0;
            corrupt_golden <= !rst && inject_bad_golden;
            golden_id <= rst ? 8'd0 : bank_case_id;
            end_expected <= rst ? 32'd0 : {20'h00001, 1'b0, case_words, 2'b00};
            value_expected <= rst ? 32'd0 : golden_value;
            {n_wb, n_st, n_br, n_mem, n_mdu} <= rst ? 45'd0 : golden_counts;
            {wb_seen, st_seen, br_seen, req_seen, resp_seen, start_seen, result_seen} <= 63'd0;
            fault_seen <= 0;
            sample <= 0;
            last_wb <= 0;
            first_error <= (!rst && (!bank_valid || bank_case_id != active_case_id ||
                            case_words == 0 || case_words > 9'd256)) ? ERR_META : 8'b0;
            first_pc <= 0;
            first_actual <= 0;
            first_expected <= 0;
            check_done <= 0;
            check_pass <= 0;
            snapshot_id <= 0;
            snapshot_error <= 0;
            snapshot_pc <= 0;
            snapshot_actual <= 0;
            snapshot_expected <= 0;
        end else if (armed) begin
            if (!run_enable || cpu_rst) begin
                sample <= 0;
                idle_sample <= 0;
                settled <= 0;
                if (started) begin
                    armed <= 0;
                    finish_pending <= 0;
                end
            end else begin
                started <= 1;
                sample <= raw;
                idle_sample <= program_done && execution_idle && !(|raw);

                if (sample[WB]) begin
                    wb_seen <= increment(wb_seen);
                    last_wb <= wb_sample[31:0];
                end
                if (sample[ST]) st_seen <= increment(st_seen);
                if (sample[BR]) br_seen <= increment(br_seen);
                if (sample[REQ]) req_seen <= increment(req_seen);
                if (sample[RESP]) resp_seen <= increment(resp_seen);
                if (sample[START]) start_seen <= increment(start_seen);
                if (sample[RESULT]) result_seen <= increment(result_seen);
                if (sample[FAULT]) fault_seen <= increment(fault_seen);

                // Check every count independently even if events coincide.
                // Faults are compared as a separate exact stream. Empty
                // streams still reject any fault, as in all V0 cases.
                if (first_error == 0) begin
                    if (sample[FAULT] && (fault_seen >= n_fault ||
                        {fault_kind_sample, fault_pc_sample, fault_addr_sample} != fault_ref))
                        record_error(ERR_FAULT_BASE | {5'b0, fault_kind_sample},
                                     fault_pc_sample, fault_addr_sample,
                                     fault_seen < n_fault ? fault_ref[31:0] : 32'b0);
                    else if (sample[WB] && (wb_seen >= n_wb || wb_sample != wb_compare))
                        record_error(ERR_WB, wb_sample[68:37], wb_sample[31:0],
                                     wb_seen < n_wb ? wb_compare[31:0] : 32'b0);
                    else if (sample[ST] && (st_seen >= n_st || store_sample != st_ref))
                        record_error(ERR_STORE, store_sample[95:64], store_sample[31:0],
                                     st_seen < n_st ? st_ref[31:0] : 32'b0);
                    else if (sample[BR] && (br_seen >= n_br || branch_sample != br_ref))
                        record_error(ERR_BRANCH, 0, branch_sample[31:0],
                                     br_seen < n_br ? br_ref[31:0] : 32'b0);
                    else if ((sample[REQ] && (req_seen >= n_mem || req_seen != resp_seen)) ||
                             (sample[RESP] && (resp_seen >= n_mem || resp_seen >= req_seen)))
                        record_error(ERR_DMEM, 0, {7'b0, req_seen, 7'b0, resp_seen},
                                     {7'b0, n_mem, 7'b0, n_mem});
                    else if ((sample[START] && (start_seen >= n_mdu || start_seen != result_seen)) ||
                             (sample[RESULT] && (result_seen >= n_mdu || result_seen >= start_seen)))
                        record_error(ERR_MDU, 0, {7'b0, start_seen, 7'b0, result_seen},
                                     {7'b0, n_mdu, 7'b0, n_mdu});
                end

                if (check_finish)
                    finish_pending <= 1;
                // Stage the diagnostic from registered events and counts.
                // A new event invalidates the stage before its verdict can
                // be published, including a raw event on the publish edge.
                settled <= finish_pending && idle_sample && !(|sample);
                if (finish_pending && idle_sample && !(|sample)) begin
                    if (first_error != 0)
                        stage_snapshot(first_error, first_pc, first_actual, first_expected);
                    else if (fault_sticky != (fault_seen != 0))
                        stage_snapshot(ERR_FAULT_BASE, stop_pc, 0, 0);
                    else if (stop_pc != end_expected)
                        stage_snapshot(ERR_END, stop_pc, stop_pc, end_expected);
                    else if (count_bad)
                        stage_snapshot(ERR_COUNT, stop_pc, count_actual, count_expected);
                    else if (last_wb != value_expected)
                        stage_snapshot(ERR_META, stop_pc, last_wb, value_expected);
                    else
                        stage_snapshot(0, stop_pc, last_wb, value_expected);
                end
                if (settled && idle_sample && !(|sample) && !(|raw) &&
                    program_done && execution_idle) begin
                    check_done <= 1;
                    check_pass <= snapshot_error == 0;
                    finish_pending <= 0;
                    armed <= 0;
                end
            end
        end
    end
endmodule
