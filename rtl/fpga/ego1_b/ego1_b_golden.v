`timescale 1ns/1ps
// Independent fixed reference for the first two cases. Indexes are per stream,
// so simultaneous Writeback and Store are compared against separate entries.
module ego1_b_golden (
    input  wire [7:0]  case_id,
    input  wire [8:0]  wb_index, store_index, branch_index,
    output reg  [68:0] wb_expected,
    output reg  [95:0] store_expected,
    output reg  [32:0] branch_expected
);
    `include "ego1_b_layout.vh"
    always @* begin
        wb_expected = 0;
        store_expected = 0;
        branch_expected = 0;
        case (case_id)
            TEMP_A_ID: begin // Temporary ADD.W integration fixture.
                case (wb_index)
                    9'd0: wb_expected = {32'h1000, 5'd2, 32'd356};
                    9'd1: wb_expected = {32'h1004, 5'd3, 32'd113};
                    9'd2: wb_expected = {32'h1008, 5'd4, 32'd469};
                    9'd3: wb_expected = {32'h1010, 5'd5, 32'd469};
                    default: begin end
                endcase
                if (store_index == 0)
                    store_expected = {32'h100C, 32'd0, 32'd469};
            end
            B_AND_ID: begin
                case (wb_index)
                    9'd0: wb_expected = {32'h1000, 5'd1, 32'h78A71000};
                    9'd1: wb_expected = {32'h1004, 5'd1, 32'h78A71F01};
                    9'd2: wb_expected = {32'h1008, 5'd2, 32'd369};
                    9'd3: wb_expected = {32'h100C, 5'd3, 32'd139};
                    9'd4: wb_expected = {32'h1010, 5'd4, 32'd1};
                    9'd5: wb_expected = {32'h1018, 5'd6, 32'd1};
                    9'd6: wb_expected = {32'h1028, 5'd5, 32'h78A70101};
                    9'd7: wb_expected = {32'h102C, 5'd7, 32'd1};
                    9'd8: wb_expected = {32'h1030, 5'd8, 32'd1};
                    default: begin end
                endcase
                case (store_index)
                    9'd0: store_expected = {32'h1014, 32'd0, 32'h78A71F01};
                    9'd1: store_expected = {32'h1024, 32'd1, 32'd1};
                    default: begin end
                endcase
                if (branch_index == 0)
                    branch_expected = {1'b1, 32'h1024};
            end
            default: begin end
        endcase
    end
endmodule
