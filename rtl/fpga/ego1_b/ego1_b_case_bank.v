`timescale 1ns/1ps
module ego1_b_case_bank #(
    parameter ENABLE_A_ADDW = 1
) (
    input  wire        clk, rst, cpu_rst,
    input  wire        case_req,
    input  wire [7:0]  active_case_id,
    output wire        case_ready, case_available,
    output reg         bank_valid,
    output reg  [7:0]  bank_case_id,
    output reg  [8:0]  case_words, rom_words,
    output reg  [15:0] rom_base_word,
    // Packed 9-bit counts, in order WB, Store, branch, DMEM, MDU.
    output reg  [44:0] golden_counts,
    output reg  [31:0] golden_value,
    output wire [31:0] golden_end_pc,
    output reg  [8:0]  golden_retired,
    output reg  [4:0]  golden_rd
);
    `include "ego1_b_layout.vh"
    localparam [2:0] IDLE = 0, LOOKUP = 1, PREPARED = 2, OFFER = 3, ACK = 4;
    reg [2:0] state;
    reg [7:0] requested_id;
    reg [8:0] pending_words, pending_rom_words;
    reg [15:0] pending_base;
    reg [44:0] pending_counts;
    reg [31:0] pending_value;
    reg [8:0] pending_end, pending_retired, end_word;
    reg [4:0] pending_rd;
    assign golden_end_pc = {20'h00001, 1'b0, end_word, 2'b0};

    assign case_ready = state == OFFER;
    // CPU reset is a precondition of a usable handshake. It remains high
    // throughout PREP in the V1.1 controller.
    assign case_available = (state == PREPARED || state == OFFER) &&
                            pending_words != 0 && cpu_rst;

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            requested_id <= 0;
            pending_words <= 0;
            pending_rom_words <= 0;
            pending_end <= 0;
            pending_retired <= 0;
            pending_rd <= 0;
            pending_base <= 0;
            pending_counts <= 0;
            pending_value <= 0;
            bank_valid <= 0;
            bank_case_id <= 0;
            case_words <= 0;
            rom_words <= 0;
            end_word <= 0;
            golden_retired <= 0;
            golden_rd <= 0;
            rom_base_word <= 0;
            golden_counts <= 0;
            golden_value <= 0;
        end else if (!case_req) begin
            // Every stage of this lookup is synchronous and owned by state.
            // A sampled low cancels it, even when a candidate is prepared.
            state <= IDLE;
            pending_words <= 0;
        end else begin
            case (state)
                IDLE: begin
                    requested_id <= active_case_id;
                    state <= LOOKUP;
                end
                LOOKUP: begin
                    pending_words <= 0;
                    pending_rom_words <= 0;
                    pending_end <= 0;
                    pending_retired <= 0;
                    pending_rd <= 0;
                    pending_base <= 0;
                    pending_counts <= 0;
                    pending_value <= 0;
                    if (requested_id != A_ADDW_ID || ENABLE_A_ADDW) begin
                        case (requested_id)
                            `include "g31v_case_directory.vh"
                            default: begin end
                        endcase
                    end
                    state <= PREPARED;
                end
                PREPARED: state <= OFFER;
                OFFER: begin
                    if (case_available) begin
                        bank_valid <= 1'b1;
                        bank_case_id <= requested_id;
                        case_words <= pending_words;
                        rom_words <= pending_rom_words;
                        end_word <= pending_end;
                        golden_retired <= pending_retired;
                        golden_rd <= pending_rd;
                        rom_base_word <= pending_base;
                        golden_counts <= pending_counts;
                        golden_value <= pending_value;
                    end
                    state <= ACK;
                end
                ACK: begin end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
