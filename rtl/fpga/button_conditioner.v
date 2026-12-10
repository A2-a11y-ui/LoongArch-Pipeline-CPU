`timescale 1ns/1ps
// V1.1: active-high asynchronous mechanical button, synchronous reset.
// Reset conservatively treats the button as held until a stable release.
module button_conditioner #(
    parameter integer DEBOUNCE_CYCLES = 1000000
)(
    input  wire clk,
    input  wire rst,
    input  wire btn_raw,
    output reg  btn_level,
    output reg  press_pulse
);
    localparam integer COUNT_WIDTH = (DEBOUNCE_CYCLES <= 1) ? 1 : $clog2(DEBOUNCE_CYCLES);
    localparam [COUNT_WIDTH-1:0] LAST_COUNT = DEBOUNCE_CYCLES - 1;
    (* ASYNC_REG = "TRUE" *) reg btn_meta;
    (* ASYNC_REG = "TRUE" *) reg btn_sync;
    reg [COUNT_WIDTH-1:0] diff_count;
    reg armed;

    always @(posedge clk) begin
        if (rst) begin
            btn_meta <= 1'b1;
            btn_sync <= 1'b1;
        end else begin
            btn_meta <= btn_raw;
            btn_sync <= btn_meta;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            // A conservative synthetic held level prevents a held key at
            // reset release from becoming a false first press, even for N=1.
            btn_level   <= 1'b1;
            diff_count  <= {COUNT_WIDTH{1'b0}};
            armed       <= 1'b0;
            press_pulse <= 1'b0;
        end else begin
            press_pulse <= 1'b0;
            if (btn_sync == btn_level) begin
                diff_count <= {COUNT_WIDTH{1'b0}};
            end else if (diff_count == LAST_COUNT) begin
                diff_count <= {COUNT_WIDTH{1'b0}};
                btn_level  <= btn_sync;
                if (btn_sync == 1'b0) begin
                    armed <= 1'b1;
                end else begin
                    press_pulse <= armed;
                    armed <= 1'b0;
                end
            end else begin
                diff_count <= diff_count + 1'b1;
            end
        end
    end
endmodule
