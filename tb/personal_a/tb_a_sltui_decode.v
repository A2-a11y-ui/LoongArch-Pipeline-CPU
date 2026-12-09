`timescale 1ns / 1ps
// SLTUI combinational path test: real decoder -> imm_gen -> alu.
// Simulation only. Operand a is supplied by this TB, not read from CPU regfile.
// Expected data independently derived from 32-bit unsigned ISA semantics.
module tb_a_sltui_decode;
    reg [31:0] inst, source_a;
    wire [4:0] rs1_addr, rs2_addr, rd_addr;
    wire rs1_used, rs2_used, alu_src_imm, reg_write;
    wire mem_read, mem_write, wb_sel_mem, valid;
    wire [3:0] alu_op;
    wire [2:0] imm_sel;
    wire [3:0] branch_type;
    wire [1:0] wb_sel;
    wire [31:0] imm, result;
    integer cases, checks, errors;

    decoder u_decoder (
        .inst(inst), .rs1_addr(rs1_addr), .rs2_addr(rs2_addr),
        .rd_addr(rd_addr), .rs1_used(rs1_used), .rs2_used(rs2_used),
        .alu_op(alu_op), .imm_sel(imm_sel), .alu_src_imm(alu_src_imm),
        .reg_write(reg_write), .mem_read(mem_read), .mem_write(mem_write),
        .wb_sel_mem(wb_sel_mem), .valid(valid),
        .branch_type(branch_type), .wb_sel(wb_sel)
    );
    imm_gen u_imm (.inst(inst), .imm_sel(imm_sel), .imm(imm));
    alu u_alu (.a(source_a), .b(alu_src_imm ? imm : 32'hDEADBEEF),
               .alu_op(alu_op), .result(result));

    task eq32;
        input [8*24-1:0] label_text;
        input [31:0] actual, expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL %0s inst=%08h actual=%08h expected=%08h",
                         label_text, inst, actual, expected);
            end
        end
    endtask

    task check_case;
        input [8*24-1:0] tag;
        input [31:0] word, a, expected_imm, expected_result;
        input [4:0] expected_rj, expected_rd;
        integer before_errors;
        begin
            before_errors = errors;
            inst = word; source_a = a;
            #1;
            cases = cases + 1;
            eq32("valid", valid, 1);
            eq32("rs1_addr", rs1_addr, expected_rj);
            eq32("rs2_addr", rs2_addr, 0);
            eq32("rd_addr", rd_addr, expected_rd);
            eq32("rs1_used", rs1_used, 1);
            eq32("rs2_used", rs2_used, 0);
            eq32("alu_op SLTU", alu_op, 7);
            eq32("imm_sel", imm_sel, 1);
            eq32("alu_src_imm", alu_src_imm, 1);
            eq32("reg_write", reg_write, 1);
            eq32("mem_read", mem_read, 0);
            eq32("mem_write", mem_write, 0);
            eq32("wb_sel_mem", wb_sel_mem, 0);
            eq32("branch_type", branch_type, 0);
            eq32("wb_sel", wb_sel, 0);
            eq32("sign_extended_imm", imm, expected_imm);
            eq32("alu_result", result, expected_result);
            if (errors == before_errors)
                $display("PASS %0s inst=%08h a=%08h imm=%08h result=%08h", tag, inst, source_a, imm, result);
            else
                $display("FAIL CASE %0s", tag);
        end
    endtask

    initial begin
        cases=0; checks=0; errors=0; inst=0; source_a=0;
        check_case("SID_MAIN", 32'h0241C465, 32'h00000164, 32'h00000071, 32'h00000000, 5'd3, 5'd5);
        check_case("SID_REVERSE", 32'h02459086, 32'h00000071, 32'h00000164, 32'h00000001, 5'd4, 5'd6);
        check_case("NEG_IMM", 32'h027FFC67, 32'h00000164, 32'hFFFFFFFF, 32'h00000001, 5'd3, 5'd7);
        check_case("EQUAL", 32'h02459068, 32'h00000164, 32'h00000164, 32'h00000000, 5'd3, 5'd8);
        check_case("MAX_UNSIGNED", 32'h027FFD2A, 32'hFFFFFFFF, 32'hFFFFFFFF, 32'h00000000, 5'd9, 5'd10);
        check_case("NEG_SOURCE", 32'h0241C56C, 32'hFFFFFE9C, 32'h00000071, 32'h00000000, 5'd11, 5'd12);
        check_case("MAX_IMM", 32'h025FFC6D, 32'h00000164, 32'h000007FF, 32'h00000001, 5'd3, 5'd13);
        check_case("MIN_IMM", 32'h0260006E, 32'h00000164, 32'hFFFFF800, 32'h00000001, 5'd3, 5'd14);
        check_case("ZERO_EQUAL", 32'h0240000F, 32'h00000000, 32'h00000000, 32'h00000000, 5'd0, 5'd15);
        check_case("SIGN_BOUNDARY", 32'h0260021F, 32'h80000000, 32'hFFFFF800, 32'h00000001, 5'd16, 5'd31);
        $display("SLTUI UNIT RESULT CASES=%0d CHECKS=%0d ERRORS=%0d", cases, checks, errors);
        if (errors != 0 || cases != 10 || checks != 170)
            $fatal(1, "SLTUI UNIT FAIL");
        $display("ALL TESTS PASSED (SLTUI decoder/imm_gen/ALU)");
        $finish;
    end
endmodule
