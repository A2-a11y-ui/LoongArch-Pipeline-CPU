`timescale 1ns / 1ps
// SLTUI real V0.9 CPU integration test, student A 2024218356.
// Golden values are independently computed from ISA semantics; no force/deposit.
module tb_a_sltui_full;
    parameter MEM_FILE = "D:/CPU_Project/LoongArch-Pipeline-CPU/tb/personal_a/programs/a_sltui_full.mem";
    parameter RESULTS_FILE = "D:/CPU_Project/LoongArch-Pipeline-CPU/tb/personal_a/results_a_sltui.csv";
    localparam [31:0] BASE = 32'h00001000;
    localparam integer N = 15;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1, sb_rst = 1, check_finish = 0;
    wire wb_commit_valid, mem_store_commit_valid;
    wire [31:0] wb_commit_pc, wb_commit_data;
    wire [4:0] wb_commit_rd;
    wire [31:0] mem_store_commit_pc, mem_store_commit_addr, mem_store_commit_data;
    wire mem_fault_valid, fetch_error_fire, id_unsupported, fault_sticky, program_done;
    wire id_raw_hazard, branch_resolve_valid, branch_redirect;
    wire dmem_req_fire, dmem_resp_fire, mdu_start_fire;
    wire [31:0] sb_wb_count, sb_st_count, sb_error_count;
    wire sb_check_done, sb_check_pass;
    integer cycles = 0, other_errors = 0, raw_cycles = 0, seen = 0, target_ok = 0;
    integer fd, i;
    reg passed;
    reg [31:0] words [0:N-1], expected [0:N-1];
    reg [4:0] dest [0:N-1];
    reg is_target [0:N-1];
    reg [8*24-1:0] tags [0:N-1];
    reg [31:0] final_regs [0:31];

    pipeline_cpu_fpga #(
        .PC_BASE(BASE), .PROGRAM_WORDS(N), .IMEM_FILE(MEM_FILE),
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
        .program_done(program_done), .id_raw_hazard(id_raw_hazard),
        .branch_resolve_valid(branch_resolve_valid), .branch_redirect(branch_redirect),
        .dmem_req_fire(dmem_req_fire), .dmem_resp_fire(dmem_resp_fire),
        .mdu_start_fire(mdu_start_fire)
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

    task ref_row;
        input integer k;
        input [8*24-1:0] tag;
        input [31:0] word;
        input [4:0] rd;
        input [31:0] data;
        input target;
        begin
            tags[k]=tag; words[k]=word; dest[k]=rd; expected[k]=data;
            is_target[k]=target; final_regs[rd]=data;
            sb.expect_wb(BASE+4*k, rd, data);
        end
    endtask

    always @(posedge clk) if (!rst) begin
        cycles = cycles + 1;
        if (id_raw_hazard === 1'b1) raw_cycles = raw_cycles + 1;
        if ({mem_fault_valid, fetch_error_fire, id_unsupported, fault_sticky,
             branch_resolve_valid, branch_redirect, dmem_req_fire, dmem_resp_fire,
             mdu_start_fire} !== 9'b0) begin
            other_errors = other_errors + 1;
            $display("SLTUI FULL FAIL unexpected fault/control event cycle=%0d", cycles);
        end
        if (wb_commit_valid === 1'b1) begin
            if (seen < N) begin
                $fwrite(fd,"%0d,%0s,%b,0x%08h,%0d,0x%08h,0x%08h,%0d,0x%08h,%0d,",
                        seen,tags[seen],is_target[seen],BASE+4*seen,dest[seen],expected[seen],
                        wb_commit_pc,wb_commit_rd,wb_commit_data,cycles);
                if (wb_commit_pc === BASE+4*seen && wb_commit_rd === dest[seen] &&
                    wb_commit_data === expected[seen]) begin
                    $fdisplay(fd,"PASS");
                    if (is_target[seen]) target_ok = target_ok + 1;
                    $display("PASS %0s pc=%08h rd=%0d data=%08h",tags[seen],wb_commit_pc,wb_commit_rd,wb_commit_data);
                end else begin
                    $fdisplay(fd,"FAIL");
                    $display("FAIL %0s pc=%08h rd=%0d data=%08h",tags[seen],wb_commit_pc,wb_commit_rd,wb_commit_data);
                end
            end else begin
                $fdisplay(fd,"%0d,EXTRA,NA,NA,NA,NA,0x%08h,%0d,0x%08h,%0d,FAIL",seen,wb_commit_pc,wb_commit_rd,wb_commit_data,cycles);
            end
            seen = seen + 1;
        end
    end

    initial begin
        fd = $fopen(RESULTS_FILE,"w");
        if (fd == 0) $fatal(1,"Cannot open %s",RESULTS_FILE);
        $fdisplay(fd,"index,case_id,is_sltui,expected_pc,expected_rd,expected_data,actual_pc,actual_rd,actual_data,cycle,status");
        #1;
        sb.clear_expectations();
        for (i=0;i<32;i=i+1) final_regs[i]=0;
        ref_row(0, "SET_R3", 32'h02859003, 5'd3, 32'h00000164, 1'b0);
        ref_row(1, "SID_MAIN", 32'h0241C465, 5'd5, 32'h00000000, 1'b1);
        ref_row(2, "SET_R4", 32'h0281C404, 5'd4, 32'h00000071, 1'b0);
        ref_row(3, "SID_REVERSE", 32'h02459086, 5'd6, 32'h00000001, 1'b1);
        ref_row(4, "NEG_IMM", 32'h027FFC67, 5'd7, 32'h00000001, 1'b1);
        ref_row(5, "EQUAL", 32'h02459068, 5'd8, 32'h00000000, 1'b1);
        ref_row(6, "SET_R9", 32'h02BFFC09, 5'd9, 32'hFFFFFFFF, 1'b0);
        ref_row(7, "MAX_UNSIGNED", 32'h027FFD2A, 5'd10, 32'h00000000, 1'b1);
        ref_row(8, "SET_R11", 32'h02BA700B, 5'd11, 32'hFFFFFE9C, 1'b0);
        ref_row(9, "NEG_SOURCE", 32'h0241C56C, 5'd12, 32'h00000000, 1'b1);
        ref_row(10, "MAX_IMM", 32'h025FFC6D, 5'd13, 32'h00000001, 1'b1);
        ref_row(11, "MIN_IMM", 32'h0260006E, 5'd14, 32'h00000001, 1'b1);
        ref_row(12, "ZERO_EQUAL", 32'h0240000F, 5'd15, 32'h00000000, 1'b1);
        ref_row(13, "SET_R16", 32'h15000010, 5'd16, 32'h80000000, 1'b0);
        ref_row(14, "SIGN_BOUNDARY", 32'h0260021F, 5'd31, 32'h00000001, 1'b1);
        for (i=0;i<N;i=i+1) begin
            if (dut.u_imem.rom[i] !== words[i]) begin
                $fdisplay(fd,"%0d,ROM_MISMATCH,NA,NA,NA,NA,NA,NA,NA,0,FAIL",i);
                $fclose(fd);
                $fatal(1,"ROM[%0d] expected=%h actual=%h",i,words[i],dut.u_imem.rom[i]);
            end
        end
        repeat (4) @(negedge clk);
        rst=0; sb_rst=0;
        while (program_done !== 1'b1 && cycles < 4000) @(negedge clk);
        if (program_done !== 1'b1) begin
            other_errors=other_errors+1;
            $display("SLTUI FULL FAIL program_done timeout");
        end
        repeat (30) @(negedge clk);
        check_finish=1;
        @(negedge clk); check_finish=0;
        repeat (20) @(negedge clk);
        for (i=0;i<32;i=i+1) begin
            if (dut.u_cpu.u_regfile.regs[i] !== final_regs[i]) begin
                other_errors=other_errors+1;
                $display("SLTUI FULL FAIL final r%0d expected=%h actual=%h",i,final_regs[i],dut.u_cpu.u_regfile.regs[i]);
            end
        end
        for (i=seen;i<N;i=i+1)
            $fdisplay(fd,"%0d,%0s,%b,0x%08h,%0d,0x%08h,NA,NA,NA,NA,FAIL_MISSING",i,tags[i],is_target[i],BASE+4*i,dest[i],expected[i]);
        passed=(sb_check_done===1'b1) && (sb_check_pass===1'b1) &&
               (sb_error_count===32'd0) && (sb_wb_count===32'd15) &&
               (sb_st_count===32'd0) && (other_errors==0) && (target_ok==10) &&
               (seen==N) && (program_done===1'b1) && (fault_sticky===1'b0);
        $fwrite(fd,"NA,RUN_SUMMARY,NA,NA,NA,NA,NA,NA,NA,%0d,",cycles);
        if (passed) $fdisplay(fd,"PASS"); else $fdisplay(fd,"FAIL");
        $fclose(fd);
        $display("SLTUI FULL RESULT TARGET=%0d/10 WB=%0d/15 STORE=%0d/0 DONE=%b FAULT=%b SB_ERRORS=%0d OTHER_ERRORS=%0d RAW_DIAG_CYCLES=%0d",target_ok,sb_wb_count,sb_st_count,program_done,fault_sticky,sb_error_count,other_errors,raw_cycles);
        if (!passed) $fatal(1,"SLTUI FULL FAIL");
        $display("ALL TESTS PASSED (SLTUI real full CPU)");
        $finish;
    end
endmodule
