`timescale 1ns / 1ps
// Member A, SID 2024218356. Directed module test; not full CPU execution.
module tb_a_compare_branch_unit;
    reg [31:0] inst, pc, a, b;
    reg rst, ex_valid, override_en;
    reg [3:0] override_type;
    wire [4:0] rs1_addr, rs2_addr, rd_addr;
    wire rs1_used, rs2_used, alu_src_imm, reg_write, mem_read, mem_write;
    wire valid, wb_sel_mem;
    wire [3:0] alu_op, branch_type;
    wire [2:0] imm_sel;
    wire [1:0] wb_sel;
    wire [31:0] imm, redirect_pc, unit_pc;
    wire resolve_valid, redirect_valid, unit_redirect;
    wire [3:0] resolved_type = override_en ? override_type : branch_type;
    integer cases = 0, checks = 0, errors = 0;
    integer old_errors;

    decoder u_decoder (
        .inst(inst), .rs1_addr(rs1_addr), .rs2_addr(rs2_addr), .rd_addr(rd_addr),
        .rs1_used(rs1_used), .rs2_used(rs2_used), .alu_op(alu_op), .imm_sel(imm_sel),
        .alu_src_imm(alu_src_imm), .reg_write(reg_write), .mem_read(mem_read),
        .mem_write(mem_write), .wb_sel_mem(wb_sel_mem), .valid(valid),
        .branch_type(branch_type), .wb_sel(wb_sel)
    );
    imm_gen u_imm (.inst(inst), .imm_sel(imm_sel), .imm(imm));
    branch_resolve_v04 u_resolve (
        .rst(rst), .ex_valid(ex_valid), .branch_type(resolved_type),
        .pc(pc), .imm(imm), .rs1_data(a), .rs2_data(b),
        .resolve_valid(resolve_valid), .redirect_valid(redirect_valid), .redirect_pc(redirect_pc)
    );
    branch_unit u_legacy (
        .branch_type(resolved_type), .pc(pc), .rs1_data(a), .rs2_data(b),
        .branch_imm(imm), .redirect(unit_redirect), .target_pc(unit_pc)
    );

    task eq32;
        input [8*40-1:0] name;
        input [31:0] actual, expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL %0s got=%08h expected=%08h", name, actual, expected);
            end
        end
    endtask

    // Fixed independent golden expectations: expected taken/offset supplied by caller.
    task directed;
        input [8*40-1:0] name;
        input [5:0] opcode;
        input [3:0] expected_type;
        input [31:0] lhs, rhs;
        input [15:0] offs;
        input [31:0] expected_imm;
        input expected_taken;
        input [31:0] expected_target;
        begin
            cases = cases + 1; old_errors = errors;
            rst = 0; ex_valid = 1; override_en = 0;
            pc = 32'h00001000; a = lhs; b = rhs;
            // rj=3, rd=11; offs low bits intentionally differ from rd.
            inst = {opcode, offs, 5'd3, 5'd11};
            #1;
            eq32("valid", valid, 1);
            eq32("branch_type", branch_type, expected_type);
            eq32("rs1_addr", rs1_addr, 3);
            eq32("rs2_addr", rs2_addr, 11);
            eq32("rs1_used", rs1_used, 1);
            eq32("rs2_used", rs2_used, 1);
            eq32("reg_write", reg_write, 0);
            eq32("mem_read", mem_read, 0);
            eq32("mem_write", mem_write, 0);
            eq32("imm_sel", imm_sel, 5);
            eq32("imm", imm, expected_imm);
            eq32("resolve_valid", resolve_valid, 1);
            eq32("redirect_valid", redirect_valid, expected_taken);
            eq32("redirect_pc", redirect_pc, expected_target);
            eq32("legacy redirect", unit_redirect, expected_taken);
            eq32("legacy target", unit_pc, expected_target);
            if (errors == old_errors)
                $display("PASS %0s inst=%08h a=%08h b=%08h taken=%b target=%08h", name, inst, a, b, redirect_valid, redirect_pc);
        end
    endtask

    task suppressed;
        input [8*40-1:0] name;
        input [3:0] typ;
        input r, v;
        begin
            cases = cases + 1; old_errors = errors;
            rst = r; ex_valid = v; override_en = 1; override_type = typ;
            // For BGEU, equal operands would take the branch if it were enabled.
            a = 32'd356; b = 32'd356;
            #1;
            eq32("suppressed resolve_valid", resolve_valid, 0);
            eq32("suppressed redirect_valid", redirect_valid, 0);
            eq32("suppressed redirect_pc", redirect_pc, 0);
            if (errors == old_errors) $display("PASS %0s", name);
        end
    endtask

    initial begin
        // SID derivatives: 356, 113, -356; 32-bit signed/unsigned boundaries.
        directed("BLT signed difference", 6'h18, 6, 32'hfffffe9c, 113, 16'd3, 12, 1, 32'h100c);
        directed("BLT reverse",           6'h18, 6, 113, 32'hfffffe9c, 16'd3, 12, 0, 0);
        directed("BLT equal",             6'h18, 6, 356, 356, 16'd3, 12, 0, 0);
        directed("BLT min backward",      6'h18, 6, 32'h80000000, 32'h7fffffff, 16'hfffd, 32'hfffffff4, 1, 32'h0ff4);
        directed("BGE signed difference", 6'h19, 7, 32'hfffffe9c, 113, 16'd3, 12, 0, 0);
        directed("BGE reverse",           6'h19, 7, 113, 32'hfffffe9c, 16'd3, 12, 1, 32'h100c);
        directed("BGE equal",             6'h19, 7, 356, 356, 16'd3, 12, 1, 32'h100c);
        directed("BGE max backward",      6'h19, 7, 32'h7fffffff, 32'h80000000, 16'hfffd, 32'hfffffff4, 1, 32'h0ff4);
        directed("BLTU unsigned difference",6'h1a, 8, 32'hfffffe9c, 113, 16'd3, 12, 0, 0);
        directed("BLTU reverse",          6'h1a, 8, 113, 32'hfffffe9c, 16'd3, 12, 1, 32'h100c);
        directed("BLTU equal",            6'h1a, 8, 356, 356, 16'd3, 12, 0, 0);
        directed("BLTU high bit backward",6'h1a, 8, 32'h7fffffff, 32'h80000000, 16'hfffd, 32'hfffffff4, 1, 32'h0ff4);
        directed("BGEU unsigned difference",6'h1b, 9, 32'hfffffe9c, 113, 16'd3, 12, 1, 32'h100c);
        directed("BGEU reverse",          6'h1b, 9, 113, 32'hfffffe9c, 16'd3, 12, 0, 0);
        directed("BGEU equal",            6'h1b, 9, 356, 356, 16'd3, 12, 1, 32'h100c);
        directed("BGEU high bit backward",6'h1b, 9, 32'hffffffff, 32'h80000000, 16'hfffd, 32'hfffffff4, 1, 32'h0ff4);
        suppressed("reset masks BGEU", 4'd9, 1, 1);
        suppressed("invalid EX masks BGEU", 4'd9, 0, 0);
        suppressed("NONE", 4'd0, 0, 1);
        suppressed("reserved 10", 4'd10, 0, 1);
        suppressed("reserved 11", 4'd11, 0, 1);
        suppressed("reserved 15", 4'd15, 0, 1);
        $display("COMPARE BRANCH UNIT RESULT CASES=%0d CHECKS=%0d ERRORS=%0d", cases, checks, errors);
        if (cases == 22 && checks == 274 && errors == 0)
            $display("ALL TESTS PASSED (compare branch decoder/imm_gen/resolver/branch_unit)");
        else begin
            $display("TESTS FAILED (compare branch unit)");
            $fatal(1, "compare branch unit failed");
        end
        $finish;
    end
endmodule
