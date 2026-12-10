`timescale 1ns/1ps
module ego1_b_reset #(
    parameter integer RELEASE_CYCLES = 1000000
) (
    input wire clk, sys_rst_n,
    output reg rst = 1'b1
);
    `include "ego1_b_counter.vh"
    localparam integer STABLE = RELEASE_CYCLES < 1 ? 1 : RELEASE_CYCLES;
    localparam integer BITS = count_width(STABLE - 1);
    localparam [BITS-1:0] LAST_SAMPLE = STABLE - 1;
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync = 0;
    reg [BITS-1:0] release_count = 0;
    always @(posedge clk) begin
        reset_sync <= {reset_sync[0], sys_rst_n};
        if (!reset_sync[1]) begin
            rst <= 1'b1;
            release_count <= 0;
        end else if (rst) begin
            if (release_count == LAST_SAMPLE)
                rst <= 1'b0;
            else
                release_count <= release_count + 1'b1;
        end
    end
endmodule
