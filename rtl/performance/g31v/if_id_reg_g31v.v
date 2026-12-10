// G31V source: 6c3f8c08f73e6b3e5a111daee5c029bdc3334e22, tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v
// Valid-only IF/ID register for the G31V datapath.
// The payload is not architecturally meaningful when id_valid == 0.
module if_id_reg_g31v (
    input wire clk, rst, stall, flush,
    input wire if_valid,
    input wire [31:0] if_pc, if_inst,
    output reg id_valid,
    output reg [31:0] id_pc, id_inst
);
    // Control priority is exactly the original priority.
    always @(posedge clk) begin
        if (rst) id_valid <= 1'b0;
        else if (flush) id_valid <= 1'b0;
        else if (!stall) id_valid <= if_valid;
    end

    // Do not put flush or if_valid on the wide payload reset/enable path.
    // During a flush, the captured/held payload is invalid and must be ignored.
    // Reset is still deterministic, and stall still holds the payload.
    always @(posedge clk) begin
        if (rst) begin
            id_pc <= 32'b0;
            id_inst <= 32'b0;
        end else if (!stall) begin
            id_pc <= if_pc;
            id_inst <= if_inst;
        end
    end
endmodule
