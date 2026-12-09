`timescale 1ns / 1ps
// A01: student-specific ADDI.W full-CPU smoke test, simulation only.
// Reference: 0 + (2024218356 % 1000) = 356 = 0x164.
module tb_personal_a;
    parameter MEM_FILE = "D:/CPU_Project/LoongArch-Pipeline-CPU/tb/personal_a/programs/a01_addi.mem";
    parameter RESULTS_FILE = "D:/CPU_Project/LoongArch-Pipeline-CPU/tb/personal_a/results_a.csv";
    localparam [31:0] BASE = 32'h00001000;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1, sb_rst = 1, check_finish = 0;
    wire wb_commit_valid, mem_store_commit_valid;
    wire [31:0] wb_commit_pc, wb_commit_data;
    wire [4:0] wb_commit_rd;
    wire [31:0] mem_store_commit_pc, mem_store_commit_addr, mem_store_commit_data;
    wire mem_fault_valid, fetch_error_fire, id_unsupported, fault_sticky, program_done;
    wire [31:0] sb_wb_count, sb_st_count, sb_error_count;
    wire sb_check_done, sb_check_pass;
    integer cycles = 0, other_errors = 0, fd;
    reg [31:0] actual_pc = 32'hxxxxxxxx, actual_data = 32'hxxxxxxxx;
    reg [4:0] actual_rd = 5'bxxxxx;
    reg passed;

    pipeline_cpu_fpga #(
        .PC_BASE(BASE), .PROGRAM_WORDS(1), .IMEM_FILE(MEM_FILE),
        .DMEM_READ_LATENCY(8), .DMEM_WRITE_LATENCY(11), .DMEM_WORDS(256)
    ) dut (
        .clk(clk), .rst(rst),
        .wb_commit_valid(wb_commit_valid), .wb_commit_pc(wb_commit_pc),
        .wb_commit_rd(wb_commit_rd), .wb_commit_data(wb_commit_data),
        .mem_store_commit_valid(mem_store_commit_valid),
        .mem_store_commit_pc(mem_store_commit_pc),
        .mem_store_commit_addr(mem_store_commit_addr),
        .mem_store_commit_data(mem_store_commit_data),
        .mem_fault_valid(mem_fault_valid), .fetch_error_fire(fetch_error_fire),
        .id_unsupported(id_unsupported), .fault_sticky(fault_sticky),
        .program_done(program_done)
    );

    v09_commit_scoreboard sb (
        .clk(clk), .sb_rst(sb_rst),
        .wb_commit_valid(wb_commit_valid), .wb_commit_pc(wb_commit_pc),
        .wb_commit_rd(wb_commit_rd), .wb_commit_data(wb_commit_data),
        .store_commit_valid(mem_store_commit_valid),
        .store_commit_pc(mem_store_commit_pc),
        .store_commit_addr(mem_store_commit_addr),
        .store_commit_data(mem_store_commit_data),
        .check_finish(check_finish), .wb_count(sb_wb_count),
        .store_count(sb_st_count), .error_count(sb_error_count),
        .check_done(sb_check_done), .check_pass(sb_check_pass)
    );

    // Observe real commit events, never force or deposit architectural state.
    always @(posedge clk) if (!rst) begin
        cycles = cycles + 1;
        if (wb_commit_valid === 1'b1) begin
            actual_pc = wb_commit_pc;
            actual_rd = wb_commit_rd;
            actual_data = wb_commit_data;
            $display("A01 WB pc=%08h rd=%0d data=%08h cycle=%0d", actual_pc, actual_rd, actual_data, cycles);
        end
        if ({mem_fault_valid, fetch_error_fire, id_unsupported, fault_sticky} !== 4'b0000) begin
            other_errors = other_errors + 1;
            $display("A01 FAIL fault/unknown at cycle %0d", cycles);
        end
    end

    initial begin
        // CSV contains observations from this run, not prefilled PASS claims.
        fd = $fopen(RESULTS_FILE, "w");
        if (fd == 0) $fatal(1, "A01 cannot open results file: %s", RESULTS_FILE);
        $fdisplay(fd, "case_id,student_id,instruction,actual_pc,actual_rd,actual_data,wb_count,store_count,program_done,fault_sticky,reg_r3,cycles,sb_errors,other_errors,status");
        #1;
        if (dut.u_imem.rom[0] !== 32'h02859003) begin
            $fdisplay(fd, "A01,2024218356,ADDI.W,NA,NA,NA,NA,NA,NA,NA,NA,0,NA,1,FAIL_ROM");
            $fclose(fd);
            $fatal(1, "A01 ROM mismatch: expected 02859003 got %h", dut.u_imem.rom[0]);
        end
        sb.clear_expectations();
        sb.expect_wb(BASE, 5'd3, 32'h00000164);
        // No expect_store call: the expected Store count is zero.
        repeat (4) @(negedge clk);
        rst = 0;
        sb_rst = 0;
        while ((program_done !== 1'b1) && (cycles < 2000)) @(negedge clk);
        if (program_done !== 1'b1) begin
            other_errors = other_errors + 1;
            $display("A01 FAIL program_done timeout");
        end
        repeat (30) @(negedge clk);
        check_finish = 1;
        @(negedge clk);
        check_finish = 0;
        repeat (20) @(negedge clk);
        if (dut.u_cpu.u_regfile.regs[3] !== 32'h00000164) begin
            other_errors = other_errors + 1;
            $display("A01 FAIL final r3=%h", dut.u_cpu.u_regfile.regs[3]);
        end
        if (program_done !== 1'b1 || fault_sticky !== 1'b0)
            other_errors = other_errors + 1;
        passed = (sb_check_done === 1'b1) && (sb_check_pass === 1'b1) &&
                 (sb_error_count === 32'd0) && (sb_wb_count === 32'd1) &&
                 (sb_st_count === 32'd0) && (other_errors == 0);
        $fwrite(fd, "A01,2024218356,ADDI.W,0x%08h,%0d,0x%08h,%0d,%0d,%b,%b,0x%08h,%0d,%0d,%0d,",
                actual_pc, actual_rd, actual_data, sb_wb_count, sb_st_count,
                program_done, fault_sticky, dut.u_cpu.u_regfile.regs[3], cycles,
                sb_error_count, other_errors);
        if (passed) $fdisplay(fd, "PASS");
        else $fdisplay(fd, "FAIL");
        $fclose(fd);
        $display("A01 RESULT WB=%0d/1 STORE=%0d/0 DONE=%b FAULT=%b R3=%08h SB_ERRORS=%0d OTHER_ERRORS=%0d",
                 sb_wb_count, sb_st_count, program_done, fault_sticky,
                 dut.u_cpu.u_regfile.regs[3], sb_error_count, other_errors);
        if (!passed) $fatal(1, "A01 FAIL (personal ADDI.W full CPU)");
        $display("A01 PASS (personal ADDI.W full CPU)");
        $finish;
    end
endmodule
