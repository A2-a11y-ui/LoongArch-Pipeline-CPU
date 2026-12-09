`timescale 1ns/1ps
module ego1_b_display #(
    parameter integer SCAN_CYCLES = 12500
) (
    input  wire        clk, rst,
    input  wire [7:0]  sel_case_id, active_case_id, result_case_id,
    input  wire        sel_owner, busy, result_valid, result_pass, check_done,
    input  wire [2:0]  result_reason,
    input  wire [1:0]  display_page,
    input  wire [15:0] run_cycles_low,
    input  wire [7:0]  snapshot_id, snapshot_error,
    input  wire [15:0] snapshot_pc_low,
    input  wire [31:0] snapshot_actual, snapshot_expected,
    (* IOB = "TRUE" *) output reg [15:0] led,
    (* IOB = "TRUE" *) output reg [7:0] seg0, seg1, digit
);
    `include "ego1_b_counter.vh"
    localparam integer PERIOD = SCAN_CYCLES < 4 ? 4 : SCAN_CYCLES;
    localparam integer SCAN_BITS = count_width(PERIOD - 1);
    localparam [SCAN_BITS-1:0] LAST_CLOCK = PERIOD - 1;
    wire visible_result = result_valid && !busy;
    wire show_snapshot = visible_result && check_done &&
                         (result_reason == 0 || result_reason == 1) &&
                         snapshot_id == result_case_id;
    wire [7:0] shown_id = busy ? active_case_id :
                         visible_result ? result_case_id : sel_case_id;
    wire [3:0] status = busy ? 4'd1 : visible_result ?
                       (result_pass ? 4'd2 : 4'd3) : 4'd0;
    wire [2:0] reason = visible_result ? result_reason : 3'b0;
    reg [25:0] heartbeat;

    reg [31:0] next_frame;
    reg next_visible;
    always @* begin
        next_visible = 1'b1;
        case (display_page)
            2'd1: begin
                next_frame = snapshot_actual;
                next_visible = show_snapshot;
            end
            2'd2: begin
                next_frame = snapshot_expected;
                next_visible = show_snapshot;
            end
            2'd3: next_frame = {4'hD, 1'b0, reason, show_snapshot ? snapshot_error : 8'b0,
                                show_snapshot && !result_pass ? snapshot_pc_low :
                                visible_result ? run_cycles_low : 16'b0};
            default: next_frame = {4'hC, status, shown_id, sel_case_id,
                                   1'b0, reason, 4'b0};
        endcase
    end

    // Active high. seg[0] is a, seg[6] is g and seg[7] is DP.
    function [7:0] hex_segments;
        input [3:0] hex;
        case (hex)
            0: hex_segments = 8'h3F; 1: hex_segments = 8'h06;
            2: hex_segments = 8'h5B; 3: hex_segments = 8'h4F;
            4: hex_segments = 8'h66; 5: hex_segments = 8'h6D;
            6: hex_segments = 8'h7D; 7: hex_segments = 8'h07;
            8: hex_segments = 8'h7F; 9: hex_segments = 8'h6F;
            10: hex_segments = 8'h77; 11: hex_segments = 8'h7C;
            12: hex_segments = 8'h39; 13: hex_segments = 8'h5E;
            14: hex_segments = 8'h79; 15: hex_segments = 8'h71;
        endcase
    endfunction

    reg [SCAN_BITS-1:0] scan_count;
    reg [2:0] scan_index;
    reg [31:0] frame;
    reg frame_visible, frame_data_page;
    wire expire_data_frame = frame_data_page && !show_snapshot;
    wire [3:0] nibble = frame[{scan_index, 2'b00} +: 4];
    always @(posedge clk) begin
        if (rst) begin
            heartbeat <= 0;
            led <= 0;
            scan_count <= LAST_CLOCK;
            scan_index <= 7;
            frame <= 0;
            frame_visible <= 0;
            frame_data_page <= 0;
            seg0 <= 0;
            seg1 <= 0;
            digit <= 0;
        end else begin
            heartbeat <= heartbeat + 1'b1;
            led <= {heartbeat[25], reason != 0, sel_owner,
                    show_snapshot, visible_result && !result_pass,
                    visible_result && result_pass, visible_result, busy, shown_id};
            if (scan_count == LAST_CLOCK) begin
                scan_count <= 0;
                scan_index <= scan_index + 1'b1;
                digit <= 0;
                if (scan_index == 7) begin
                    frame <= next_frame;
                    frame_visible <= next_visible;
                    frame_data_page <= display_page == 1 || display_page == 2;
                end
            end else begin
                scan_count <= scan_count + 1'b1;
                if (scan_count == 0) begin
                    seg0 <= scan_index[2] ? 8'b0 : hex_segments(nibble);
                    seg1 <= scan_index[2] ? hex_segments(nibble) : 8'b0;
                end
                if (scan_count == 1)
                    digit <= frame_visible ? (8'b1 << scan_index) : 8'b0;
            end
            // A new request can finish within one scan frame. Once a saved
            // data page loses its verdict, keep it blank until a new frame.
            if (expire_data_frame && !(scan_count == LAST_CLOCK && scan_index == 7)) begin
                frame_visible <= 0;
                digit <= 0;
            end
        end
    end
endmodule
