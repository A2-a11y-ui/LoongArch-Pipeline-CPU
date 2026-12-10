`timescale 1ns/1ps
// V1.1: SW7 personnel selection. All state uses the common clk domain.
// owner_ready remains high after first qualification until synchronous reset.
module owner_switch_conditioner #(
    parameter integer DEBOUNCE_CYCLES = 1000000,
    // Alias for tops using the more descriptive parameter name.
    parameter integer STABLE_CYCLES = DEBOUNCE_CYCLES
)(
    input  wire clk,
    input  wire rst,
    input  wire owner_raw,
    output reg  owner_stable,
    output reg  owner_ready
);
    // STABLE_CYCLES must be >= 1. N=1 is supported.
    localparam integer COUNT_WIDTH = (STABLE_CYCLES <= 1) ? 1 : $clog2(STABLE_CYCLES);
    localparam [COUNT_WIDTH-1:0] LAST_COUNT = STABLE_CYCLES - 1;
    (* ASYNC_REG = "TRUE" *) reg owner_meta;
    (* ASYNC_REG = "TRUE" *) reg owner_sync;
    reg [1:0] sample_valid;
    reg candidate;
    reg [COUNT_WIDTH-1:0] stable_count;

    always @(posedge clk) begin
        if (rst) begin
            owner_meta   <= 1'b0;
            owner_sync   <= 1'b0;
            sample_valid <= 2'b00;
        end else begin
            owner_meta   <= owner_raw;
            owner_sync   <= owner_meta;
            sample_valid <= {sample_valid[0], 1'b1};
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            owner_stable <= 1'b0;
            owner_ready  <= 1'b0;
            candidate    <= 1'b0;
            stable_count <= {COUNT_WIDTH{1'b0}};
        end else if (!sample_valid[1]) begin
            // Do not qualify the artificial reset value of the synchronizer.
            stable_count <= {COUNT_WIDTH{1'b0}};
        end else if (owner_ready && owner_sync == owner_stable) begin
            // Returning to the accepted level cancels a pending change.
            stable_count <= {COUNT_WIDTH{1'b0}};
        end else if (STABLE_CYCLES == 1) begin
            owner_stable <= owner_sync;
            owner_ready  <= 1'b1;
            stable_count <= {COUNT_WIDTH{1'b0}};
        end else if ((stable_count == 0) || (owner_sync != candidate)) begin
            candidate    <= owner_sync;
            stable_count <= 1'b1;
        end else if (stable_count == LAST_COUNT) begin
            // The current sample is exactly the Nth consecutive sample.
            owner_stable <= owner_sync;
            owner_ready  <= 1'b1;
            stable_count <= {COUNT_WIDTH{1'b0}};
        end else begin
            stable_count <= stable_count + 1'b1;
        end
    end
endmodule
