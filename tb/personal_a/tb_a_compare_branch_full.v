`timescale 1ns / 1ps
// Student A 2024218356. Real FPGA CPU compare branch directed test.
// Simulation-only; golden event lists generated from explicit ISA expectations.
module tb_a_compare_branch_full;
    parameter MEM_FILE = "D:/CPU_Project/LoongArch-Pipeline-CPU/tb/personal_a/programs/a_compare_branch_full.mem";
    parameter RESULTS_FILE = "D:/CPU_Project/LoongArch-Pipeline-CPU/tb/personal_a/results_a_compare_branch.csv";
    localparam [31:0] BASE = 32'h00001000;
    localparam integer N=76, NW=37, NB=20, NR=13;
    reg clk=0; always #5 clk=~clk;
    reg rst=1, sb_rst=1, check_finish=0;
    wire wb_commit_valid, mem_store_commit_valid;
    wire [31:0] wb_commit_pc, wb_commit_data;
    wire [4:0] wb_commit_rd;
    wire [31:0] mem_store_commit_pc, mem_store_commit_addr, mem_store_commit_data;
    wire mem_fault_valid, fetch_error_fire, id_unsupported, fault_sticky, program_done;
    wire id_raw_hazard, branch_resolve_valid, branch_redirect, load_use_stall, mem_stall;
    wire [31:0] branch_redirect_pc;
    wire dmem_req_fire, dmem_resp_fire, mdu_start_fire;
    wire [31:0] sb_wb_count, sb_st_count, sb_error_count;
    wire sb_check_done, sb_check_pass;
    integer cycles=0, errors=0, bseen=0, bok=0, redirects=0, reqs=0, resps=0;
    integer raw_cycles=0, lu_cycles=0, mem_stall_cycles=0;
    integer i, fd;
    reg passed;
    reg [31:0] epc[0:NB-1], etarget[0:NB-1];
    reg etaken[0:NB-1];
    reg [8*40-1:0] tags[0:NB-1];
    reg [31:0] words[0:N-1], final_regs[0:31];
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
        .branch_redirect_pc(branch_redirect_pc), .load_use_stall(load_use_stall), .mem_stall(mem_stall),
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

    task expect_branch;
        input integer k;
        input [8*40-1:0] tag;
        input [31:0] p;
        input taken;
        input [31:0] target;
        begin tags[k]=tag; epc[k]=p; etaken[k]=taken; etarget[k]=target; end
    endtask

    always @(posedge clk) if (!rst) begin
        cycles=cycles+1;
        if (id_raw_hazard === 1'b1) raw_cycles=raw_cycles+1;
        if (load_use_stall === 1'b1) lu_cycles=lu_cycles+1;
        if (mem_stall === 1'b1) mem_stall_cycles=mem_stall_cycles+1;
        if (dmem_req_fire === 1'b1) reqs=reqs+1;
        if (dmem_resp_fire === 1'b1) resps=resps+1;
        if (branch_redirect === 1'b1) redirects=redirects+1;
        if ({mem_fault_valid,fetch_error_fire,id_unsupported,fault_sticky,mdu_start_fire} !== 5'b0) begin
            errors=errors+1; $display("FAIL unexpected fault or MDU event cycle=%0d",cycles);
        end
        if (branch_redirect === 1'b1 && branch_resolve_valid !== 1'b1) begin
            errors=errors+1; $display("FAIL redirect without resolve");
        end
        if (branch_resolve_valid === 1'b1) begin
            if (bseen >= NB) begin
                errors=errors+1; $display("FAIL extra branch pc=%h",dut.u_cpu.ex_pc);
                $fdisplay(fd,"BR,EXTRA,%0d,0x%08h,%b,0x%08h,FAIL",cycles,dut.u_cpu.ex_pc,branch_redirect,branch_redirect_pc);
            end else if (dut.u_cpu.ex_pc === epc[bseen] && branch_redirect === etaken[bseen] &&
                (!etaken[bseen] || branch_redirect_pc === etarget[bseen])) begin
                bok=bok+1;
                $display("PASS %0s pc=%h taken=%b target=%h",tags[bseen],dut.u_cpu.ex_pc,branch_redirect,branch_redirect_pc);
                $fdisplay(fd,"BR,%0s,%0d,0x%08h,%b,0x%08h,PASS",tags[bseen],cycles,dut.u_cpu.ex_pc,branch_redirect,branch_redirect_pc);
            end else begin
                errors=errors+1;
                $display("FAIL %0s pc=%h/%h taken=%b/%b target=%h/%h",tags[bseen],dut.u_cpu.ex_pc,epc[bseen],branch_redirect,etaken[bseen],branch_redirect_pc,etarget[bseen]);
                $fdisplay(fd,"BR,%0s,%0d,0x%08h,%b,0x%08h,FAIL",tags[bseen],cycles,dut.u_cpu.ex_pc,branch_redirect,branch_redirect_pc);
            end
            bseen=bseen+1;
        end else if (branch_resolve_valid !== 1'b0) begin
            errors=errors+1; $display("FAIL unknown branch valid");
        end
        if (wb_commit_valid === 1'b1)
            $fdisplay(fd,"WB,actual,%0d,0x%08h,%0d,0x%08h,SEE_SCOREBOARD",cycles,wb_commit_pc,wb_commit_rd,wb_commit_data);
        if (mem_store_commit_valid === 1'b1)
            $fdisplay(fd,"STORE,actual,%0d,0x%08h,0x%08h,0x%08h,SEE_SCOREBOARD",cycles,mem_store_commit_pc,mem_store_commit_addr,mem_store_commit_data);
    end
    initial begin
        fd=$fopen(RESULTS_FILE,"w");
        if (fd==0) $fatal(1,"Cannot open %s",RESULTS_FILE);
        $fdisplay(fd,"event,case,cycle,pc,rd_addr_or_taken,data_or_target,status");
        #1;
        sb.clear_expectations();
        words[0]=32'h02859003;
        words[1]=32'h0281C404;
        words[2]=32'h15000006;
        words[3]=32'h15000009;
        words[4]=32'h02BFFD29;
        words[5]=32'h02BFFC0A;
        words[6]=32'h29800003;
        words[7]=32'h02BA7005;
        words[8]=32'h60000CA4;
        words[9]=32'h0285901E;
        words[10]=32'h29000004;
        words[11]=32'h02800694;
        words[12]=32'h60000885;
        words[13]=32'h028006B5;
        words[14]=32'h02800694;
        words[15]=32'h60000863;
        words[16]=32'h028006B5;
        words[17]=32'h02800694;
        words[18]=32'h640008A4;
        words[19]=32'h028006B5;
        words[20]=32'h02800694;
        words[21]=32'h64000C85;
        words[22]=32'h0285901E;
        words[23]=32'h29400804;
        words[24]=32'h02800694;
        words[25]=32'h64000C63;
        words[26]=32'h0285901E;
        words[27]=32'h29800004;
        words[28]=32'h02800694;
        words[29]=32'h680008A4;
        words[30]=32'h028006B5;
        words[31]=32'h02800694;
        words[32]=32'h68000C85;
        words[33]=32'h0285901E;
        words[34]=32'h29000004;
        words[35]=32'h02800694;
        words[36]=32'h68000863;
        words[37]=32'h028006B5;
        words[38]=32'h02800694;
        words[39]=32'h6C000CA4;
        words[40]=32'h0285901E;
        words[41]=32'h29400804;
        words[42]=32'h02800694;
        words[43]=32'h6C000885;
        words[44]=32'h028006B5;
        words[45]=32'h02800694;
        words[46]=32'h6C000C63;
        words[47]=32'h0285901E;
        words[48]=32'h29800004;
        words[49]=32'h02800694;
        words[50]=32'h60000CC9;
        words[51]=32'h0285901E;
        words[52]=32'h29000004;
        words[53]=32'h02800694;
        words[54]=32'h64000D26;
        words[55]=32'h0285901E;
        words[56]=32'h29400804;
        words[57]=32'h02800694;
        words[58]=32'h68000D26;
        words[59]=32'h0285901E;
        words[60]=32'h29800004;
        words[61]=32'h02800694;
        words[62]=32'h6C000D46;
        words[63]=32'h0285901E;
        words[64]=32'h29000004;
        words[65]=32'h02800694;
        words[66]=32'h02800007;
        words[67]=32'h02800C08;
        words[68]=32'h028004E7;
        words[69]=32'h63FFFCE8;
        words[70]=32'h28800016;
        words[71]=32'h64000EC3;
        words[72]=32'h0285901E;
        words[73]=32'h29400804;
        words[74]=32'h02800694;
        words[75]=32'h0285901F;
        sb.expect_wb(32'h00001000,5'd3,32'h00000164); // setup
        sb.expect_wb(32'h00001004,5'd4,32'h00000071); // setup
        sb.expect_wb(32'h00001008,5'd6,32'h80000000); // setup
        sb.expect_wb(32'h0000100C,5'd9,32'h80000000); // setup
        sb.expect_wb(32'h00001010,5'd9,32'h7FFFFFFF); // setup
        sb.expect_wb(32'h00001014,5'd10,32'hFFFFFFFF); // setup
        sb.expect_wb(32'h0000101C,5'd5,32'hFFFFFE9C); // RAW_source
        sb.expect_wb(32'h0000102C,5'd20,32'h00000001); // target_marker
        sb.expect_wb(32'h00001034,5'd21,32'h00000001); // fallthrough
        sb.expect_wb(32'h00001038,5'd20,32'h00000002); // target_marker
        sb.expect_wb(32'h00001040,5'd21,32'h00000002); // fallthrough
        sb.expect_wb(32'h00001044,5'd20,32'h00000003); // target_marker
        sb.expect_wb(32'h0000104C,5'd21,32'h00000003); // fallthrough
        sb.expect_wb(32'h00001050,5'd20,32'h00000004); // target_marker
        sb.expect_wb(32'h00001060,5'd20,32'h00000005); // target_marker
        sb.expect_wb(32'h00001070,5'd20,32'h00000006); // target_marker
        sb.expect_wb(32'h00001078,5'd21,32'h00000004); // fallthrough
        sb.expect_wb(32'h0000107C,5'd20,32'h00000007); // target_marker
        sb.expect_wb(32'h0000108C,5'd20,32'h00000008); // target_marker
        sb.expect_wb(32'h00001094,5'd21,32'h00000005); // fallthrough
        sb.expect_wb(32'h00001098,5'd20,32'h00000009); // target_marker
        sb.expect_wb(32'h000010A8,5'd20,32'h0000000A); // target_marker
        sb.expect_wb(32'h000010B0,5'd21,32'h00000006); // fallthrough
        sb.expect_wb(32'h000010B4,5'd20,32'h0000000B); // target_marker
        sb.expect_wb(32'h000010C4,5'd20,32'h0000000C); // target_marker
        sb.expect_wb(32'h000010D4,5'd20,32'h0000000D); // target_marker
        sb.expect_wb(32'h000010E4,5'd20,32'h0000000E); // target_marker
        sb.expect_wb(32'h000010F4,5'd20,32'h0000000F); // target_marker
        sb.expect_wb(32'h00001104,5'd20,32'h00000010); // target_marker
        sb.expect_wb(32'h00001108,5'd7,32'h00000000); // setup
        sb.expect_wb(32'h0000110C,5'd8,32'h00000003); // setup
        sb.expect_wb(32'h00001110,5'd7,32'h00000001); // loop_inc
        sb.expect_wb(32'h00001110,5'd7,32'h00000002); // loop_inc
        sb.expect_wb(32'h00001110,5'd7,32'h00000003); // loop_inc
        sb.expect_wb(32'h00001118,5'd22,32'h00000164); // load_seed
        sb.expect_wb(32'h00001128,5'd20,32'h00000011); // target_marker
        sb.expect_wb(32'h0000112C,5'd31,32'h00000164); // done_marker
        sb.expect_store(32'h00001018,32'h00000000,32'h00000164);
        expect_branch(0,"BLT_signed_diff",32'h00001020,1'b1,32'h0000102C);
        expect_branch(1,"BLT_reverse",32'h00001030,1'b0,32'h00000000);
        expect_branch(2,"BLT_equal",32'h0000103C,1'b0,32'h00000000);
        expect_branch(3,"BGE_signed_diff",32'h00001048,1'b0,32'h00000000);
        expect_branch(4,"BGE_reverse",32'h00001054,1'b1,32'h00001060);
        expect_branch(5,"BGE_equal",32'h00001064,1'b1,32'h00001070);
        expect_branch(6,"BLTU_signed_diff",32'h00001074,1'b0,32'h00000000);
        expect_branch(7,"BLTU_reverse",32'h00001080,1'b1,32'h0000108C);
        expect_branch(8,"BLTU_equal",32'h00001090,1'b0,32'h00000000);
        expect_branch(9,"BGEU_signed_diff",32'h0000109C,1'b1,32'h000010A8);
        expect_branch(10,"BGEU_reverse",32'h000010AC,1'b0,32'h00000000);
        expect_branch(11,"BGEU_equal",32'h000010B8,1'b1,32'h000010C4);
        expect_branch(12,"BLT_boundary",32'h000010C8,1'b1,32'h000010D4);
        expect_branch(13,"BGE_boundary",32'h000010D8,1'b1,32'h000010E4);
        expect_branch(14,"BLTU_boundary",32'h000010E8,1'b1,32'h000010F4);
        expect_branch(15,"BGEU_boundary",32'h000010F8,1'b1,32'h00001104);
        expect_branch(16,"BLT_loop_1",32'h00001114,1'b1,32'h00001110);
        expect_branch(17,"BLT_loop_2",32'h00001114,1'b1,32'h00001110);
        expect_branch(18,"BLT_loop_exit",32'h00001114,1'b0,32'h00000000);
        expect_branch(19,"BGE_load_dependency",32'h0000111C,1'b1,32'h00001128);
        for (i=0;i<32;i=i+1) final_regs[i]=0;
        final_regs[3]=32'h00000164;
        final_regs[4]=32'h00000071;
        final_regs[5]=32'hFFFFFE9C;
        final_regs[6]=32'h80000000;
        final_regs[7]=32'h00000003;
        final_regs[8]=32'h00000003;
        final_regs[9]=32'h7FFFFFFF;
        final_regs[10]=32'hFFFFFFFF;
        final_regs[20]=32'h00000011;
        final_regs[21]=32'h00000006;
        final_regs[22]=32'h00000164;
        final_regs[31]=32'h00000164;
        for (i=0;i<N;i=i+1)
            if (dut.u_imem.rom[i] !== words[i]) $fatal(1,"ROM mismatch at %0d",i);
        repeat (4) @(negedge clk); rst=0; sb_rst=0;
        while (program_done !== 1'b1 && cycles<10000) @(negedge clk);
        if (program_done !== 1'b1) begin errors=errors+1; $display("FAIL timeout"); end
        repeat (30) @(negedge clk);
        check_finish=1; @(negedge clk); check_finish=0;
        repeat (20) @(negedge clk);
        for (i=0;i<32;i=i+1) if (dut.u_cpu.u_regfile.regs[i] !== final_regs[i]) begin
            errors=errors+1; $display("FAIL final r%0d got=%h expected=%h",i,dut.u_cpu.u_regfile.regs[i],final_regs[i]);
        end
        passed=(sb_check_done===1'b1)&&(sb_check_pass===1'b1)&&(sb_error_count===32'd0)&&
               (sb_wb_count===NW)&&(sb_st_count===32'd1)&&(bseen==NB)&&(bok==NB)&&
               (redirects==NR)&&(reqs==2)&&(resps==2)&&(errors==0)&&
               (program_done===1'b1)&&(fault_sticky===1'b0);
        $display("COMPARE BRANCH FULL RESULT BR=%0d/%0d BR_OK=%0d REDIRECT=%0d/%0d WB=%0d/%0d STORE=%0d/1 DMEM_REQ=%0d/2 DMEM_RESP=%0d/2 DONE=%b FAULT=%b SB_ERRORS=%0d OTHER_ERRORS=%0d RAW_DIAG_CYCLES=%0d LOAD_USE=%0d MEM_STALL=%0d",bseen,NB,bok,redirects,NR,sb_wb_count,NW,sb_st_count,reqs,resps,program_done,fault_sticky,sb_error_count,errors,raw_cycles,lu_cycles,mem_stall_cycles);
        if (passed) $fdisplay(fd,"SUMMARY,all,%0d,NA,NA,NA,PASS",cycles);
        else $fdisplay(fd,"SUMMARY,all,%0d,NA,NA,NA,FAIL",cycles);
        $fclose(fd);
        if (!passed) $fatal(1,"COMPARE BRANCH FULL FAIL");
        $display("ALL TESTS PASSED (compare branch real FPGA CPU)");
        $finish;
    end
endmodule
