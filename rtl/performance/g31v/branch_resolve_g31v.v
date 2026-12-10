// G31V source: 6c3f8c08f73e6b3e5a111daee5c029bdc3334e22, rtl_test_only/branch_resolve_v04.v
`timescale 1ns / 1ps
// EX-stage branch resolver for the V0.4 TEST-ONLY streaming CPU.
// Uses the branch_type encodings from official decoder.v.
// LoongArch offs16/offs26 are already sign-extended AND shifted by 2
// by the official imm_gen.v. Branch PC is the branch instruction address.
`include "cpu_defs.vh"
module branch_resolve_g31v (
    input  wire        rst,
    input  wire        ex_valid,
    input  wire [3:0]  branch_type,
    input  wire [31:0] pc,
    input  wire [31:0] imm,
    input  wire [31:0] rs1_data,
    input  wire [31:0] rs2_data,
    output wire        resolve_valid,
    output reg         redirect_valid,
    output reg [31:0]  redirect_pc
);

    localparam [3:0] BR_BEQ  = `CPU_BR_BEQ,
                     BR_BNE  = `CPU_BR_BNE,
                     BR_B    = `CPU_BR_B,
                     BR_BL   = `CPU_BR_BL,
                     BR_JIRL = `CPU_BR_JIRL,
                     BR_BLT  = `CPU_BR_BLT,
                     BR_BGE  = `CPU_BR_BGE,
                     BR_BLTU = `CPU_BR_BLTU,
                     BR_BGEU = `CPU_BR_BGEU;

    assign resolve_valid = !rst && ex_valid &&
           (branch_type >= BR_BEQ) &&
           (branch_type <= BR_BGEU);

    // Four parallel byte comparisons; combine by most significant unequal byte.
    // For binary operands signed order differs from unsigned order only when
    // the sign bits differ. No extra state or pipeline stage is introduced.
    wire [3:0] lane_eq, lane_lt;
    genvar lane;
    generate for (lane = 0; lane < 4; lane = lane + 1) begin : g_compare_byte
        assign lane_eq[lane] = (rs1_data[8*lane +: 8] == rs2_data[8*lane +: 8]);
        assign lane_lt[lane] = (rs1_data[8*lane +: 8] <  rs2_data[8*lane +: 8]);
    end endgenerate
    wire eq_hi = lane_eq[3] && lane_eq[2];
    wire lt_hi = lane_lt[3] || (lane_eq[3] && lane_lt[2]);
    wire lt_lo = lane_lt[1] || (lane_eq[1] && lane_lt[0]);
    wire cmp_eq = &lane_eq;
    wire cmp_ltu = lt_hi || (eq_hi && lt_lo);
    wire cmp_lts = (rs1_data[31] ^ rs2_data[31]) ? rs1_data[31] : cmp_ltu;

    always @(*) begin
        redirect_valid = 1'b0;
        redirect_pc = 32'd0;
        if (resolve_valid) begin
            case (branch_type)
                BR_BEQ:  begin
                    redirect_valid = cmp_eq;
                    redirect_pc = pc + imm;
                end
                BR_BNE:  begin
                    redirect_valid = !cmp_eq;
                    redirect_pc = pc + imm;
                end
				                // Signed comparison branches.
                BR_BLT: begin
                    redirect_valid =
                        cmp_lts;
                    redirect_pc = pc + imm;
                end

                BR_BGE: begin
                    redirect_valid =
                        !cmp_lts;
                    redirect_pc = pc + imm;
                end

                // Unsigned comparison branches.
                BR_BLTU: begin
                    redirect_valid =
                        cmp_ltu;
                    redirect_pc = pc + imm;
                end

                BR_BGEU: begin
                    redirect_valid =
                        !cmp_ltu;
                    redirect_pc = pc + imm;
                end
                BR_B, BR_BL: begin
                    redirect_valid = 1'b1;
                    redirect_pc = pc + imm;
                end
                BR_JIRL: begin
                    redirect_valid = 1'b1;
                    // JIRL clears address bit zero by architectural rule.
                    redirect_pc = (rs1_data + imm) & 32'hffff_fffe;
                end
                default: begin end
            endcase
        end
        // Target is architecturally meaningful only when redirect_valid=1.
        if (!redirect_valid) redirect_pc = 32'd0;
    end
endmodule
