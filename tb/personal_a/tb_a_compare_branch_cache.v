`timescale 1ns / 1ps
// Student A 2024218356. Cross-cache-line compare branch redirect/drain test.
// Simulation-only; golden event lists generated from explicit ISA expectations.
module tb_a_compare_branch_cache;
    parameter MEM_FILE = "a_compare_branch_cache.mem";
    parameter RESULTS_FILE = "branch_cache_arch_events.csv";
    localparam [31:0] BASE = 32'h00001000;
    localparam integer N=36, NW=15, NB=4, NR=4;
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


    localparam integer NF=20;
    reg [31:0] fetch_expected[0:NF-1];
    integer fetch_count=0, cache_errors=0, cache_fd;
    integer miss_launch=0, miss_active=0, drain_seen=0, target_req=0, target_deliver=0;
    integer drain_cycles=0;
    reg [1:0] track=0; // 0 idle, 1 drain/reopen, 2 wait target delivery
    reg saw_drain=0, launch_case=0;
    reg [31:0] target_pc=0, old_pc=0, miss_before=0, refill_before=0;
    task cache_fail;
        input [8*100-1:0] reason;
        begin
            cache_errors=cache_errors+1;
            $display("FAIL CACHE time=%0t %0s", $time, reason);
        end
    endtask
    // Sample the same pre-NBA edge as the actual ready/valid handshakes.
    // State encodings verified against the repository adapter and cache sources.
    always @(posedge clk) if (!rst) begin
        if (dut.if_resp_fire === 1'b1) begin
            if (fetch_count>=NF) cache_fail("extra IF delivery");
            else if (dut.if_pc !== fetch_expected[fetch_count] ||
                     dut.if_inst !== words[(fetch_expected[fetch_count]-BASE)>>2])
                cache_fail("IF delivery PC/instruction differs from expected path");
            fetch_count=fetch_count+1;
            $fdisplay(cache_fd,"%0t,DELIVER,%h,%h,%d,%d,%d,%d", $time,
                dut.if_pc,dut.if_inst,dut.u_adapter.state,dut.u_adapter.u_icache.state,dut.cache_misses,dut.cache_refills);
        end
        if (branch_redirect === 1'b1) begin
            if (track!=0) cache_fail("second redirect before target delivery");
            if (dut.if_resp_fire !== 1'b0 || dut.adapter_req_ready !== 1'b0 ||
                dut.adapter_resp_valid !== 1'b0)
                cache_fail("redirect failed to mask old IF handshake");
            if (dut.u_adapter.state !== 2'd1 ||
                dut.u_adapter.cache_ready !== 1'b0 ||
                dut.u_adapter.pending_pc !== (dut.u_cpu.ex_pc+32'd4-BASE))
                cache_fail("redirect did not overlap outstanding wrong-path cache request");
            else if (dut.u_adapter.u_icache.state === 2'd0 &&
                     dut.u_adapter.u_icache.cache_hit === 1'b0) begin
                miss_launch=miss_launch+1;
                launch_case=1;
            end else if (dut.u_adapter.u_icache.state === 2'd1 ||
                         dut.u_adapter.u_icache.state === 2'd2) begin
                miss_active=miss_active+1;
                launch_case=0;
            end else cache_fail("outstanding request not a cold/active miss");
            target_pc=branch_redirect_pc;
            old_pc=dut.u_adapter.pending_pc+BASE;
            miss_before=dut.cache_misses;
            refill_before=dut.cache_refills;
            track=1; saw_drain=0;
            $display("COVER CACHE_REDIRECT pc=%h stale=%h target=%h cache_state=%0d",dut.u_cpu.ex_pc,old_pc,target_pc,dut.u_adapter.u_icache.state);
            $fdisplay(cache_fd,"%0t,REDIRECT,%h,%h,%d,%d,%d,%d",$time,old_pc,target_pc,dut.u_adapter.state,dut.u_adapter.u_icache.state,dut.cache_misses,dut.cache_refills);
        end else if (track==1) begin
            if (dut.u_adapter.state===2'd3) begin
                if (!saw_drain) begin
                    drain_seen=drain_seen+1; saw_drain=1;
                    $fdisplay(cache_fd,"%0t,DRAIN,%h,%h,%d,%d,%d,%d",$time,old_pc,target_pc,dut.u_adapter.state,dut.u_adapter.u_icache.state,dut.cache_misses,dut.cache_refills);
                end
                drain_cycles=drain_cycles+1;
                if (dut.if_resp_fire !== 1'b0 || dut.adapter_req_ready !== 1'b0 ||
                    dut.adapter_resp_valid !== 1'b0)
                    cache_fail("DRAIN exposed stale response or accepted request");
            end
            if (dut.adapter_req_valid && dut.adapter_req_ready) begin
                if (!saw_drain || dut.physical_req_addr !== target_pc-BASE)
                    cache_fail("first request after drain not target");
                if (launch_case &&
                    (dut.cache_misses !== miss_before+32'd1 ||
                     dut.cache_refills !== refill_before+32'd4))
                    cache_fail("cold miss did not drain exactly four refill words");
                target_req=target_req+1; track=2;
                $fdisplay(cache_fd,"%0t,TARGET_REQ,%h,%h,%d,%d,%d,%d",$time,target_pc,old_pc,dut.u_adapter.state,dut.u_adapter.u_icache.state,dut.cache_misses,dut.cache_refills);
            end
            if (dut.if_resp_fire !== 1'b0) cache_fail("delivery before target request");
        end else if (track==2 && dut.if_resp_fire === 1'b1) begin
            if (dut.if_pc !== target_pc) cache_fail("first delivery after drain not target");
            target_deliver=target_deliver+1; track=0;
            $fdisplay(cache_fd,"%0t,TARGET_DELIVER,%h,%h,%d,%d,%d,%d",$time,target_pc,old_pc,dut.u_adapter.state,dut.u_adapter.u_icache.state,dut.cache_misses,dut.cache_refills);
        end
    end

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
        cache_fd=$fopen("branch_cache_events.csv","w");
        if (cache_fd==0) $fatal(1,"Cannot open branch_cache_events.csv");
        $fdisplay(cache_fd,"time,event,pc,other,adapter_state,cache_state,misses,refills");
        fetch_expected[0]=32'h00001000;
        fetch_expected[1]=32'h00001004;
        fetch_expected[2]=32'h00001008;
        fetch_expected[3]=32'h0000100C;
        fetch_expected[4]=32'h00001020;
        fetch_expected[5]=32'h00001024;
        fetch_expected[6]=32'h00001028;
        fetch_expected[7]=32'h0000102C;
        fetch_expected[8]=32'h00001040;
        fetch_expected[9]=32'h00001044;
        fetch_expected[10]=32'h00001048;
        fetch_expected[11]=32'h0000104C;
        fetch_expected[12]=32'h00001060;
        fetch_expected[13]=32'h00001064;
        fetch_expected[14]=32'h00001068;
        fetch_expected[15]=32'h0000106C;
        fetch_expected[16]=32'h00001080;
        fetch_expected[17]=32'h00001084;
        fetch_expected[18]=32'h00001088;
        fetch_expected[19]=32'h0000108C;
        fd=$fopen(RESULTS_FILE,"w");
        if (fd==0) $fatal(1,"Cannot open %s",RESULTS_FILE);
        $fdisplay(fd,"event,case,cycle,pc,rd_addr_or_taken,data_or_target,status");
        #1;
        sb.clear_expectations();
        words[0]=32'h02859003;
        words[1]=32'h0281C404;
        words[2]=32'h02BA7005;
        words[3]=32'h64001464;
        words[4]=32'h29000004;
        words[5]=32'h29400804;
        words[6]=32'h29800004;
        words[7]=32'h0285901E;
        words[8]=32'h29800003;
        words[9]=32'h02800414;
        words[10]=32'h0281C415;
        words[11]=32'h600014A4;
        words[12]=32'h29000004;
        words[13]=32'h29400804;
        words[14]=32'h29800004;
        words[15]=32'h0285901E;
        words[16]=32'h02800694;
        words[17]=32'h028006B5;
        words[18]=32'h02800017;
        words[19]=32'h68001483;
        words[20]=32'h29000004;
        words[21]=32'h29400804;
        words[22]=32'h29800004;
        words[23]=32'h0285901E;
        words[24]=32'h02800694;
        words[25]=32'h028006B5;
        words[26]=32'h028006F7;
        words[27]=32'h6C0014A4;
        words[28]=32'h29000004;
        words[29]=32'h29400804;
        words[30]=32'h29800004;
        words[31]=32'h0285901E;
        words[32]=32'h28800016;
        words[33]=32'h0285901F;
        words[34]=32'h02800694;
        words[35]=32'h028006B5;
        sb.expect_wb(32'h00001000,5'd3,32'h00000164);
        sb.expect_wb(32'h00001004,5'd4,32'h00000071);
        sb.expect_wb(32'h00001008,5'd5,32'hFFFFFE9C);
        sb.expect_store(32'h00001020,32'h00000000,32'h00000164);
        sb.expect_wb(32'h00001024,5'd20,32'h00000001);
        sb.expect_wb(32'h00001028,5'd21,32'h00000071);
        sb.expect_wb(32'h00001040,5'd20,32'h00000002);
        sb.expect_wb(32'h00001044,5'd21,32'h00000072);
        sb.expect_wb(32'h00001048,5'd23,32'h00000000);
        sb.expect_wb(32'h00001060,5'd20,32'h00000003);
        sb.expect_wb(32'h00001064,5'd21,32'h00000073);
        sb.expect_wb(32'h00001068,5'd23,32'h00000001);
        sb.expect_wb(32'h00001080,5'd22,32'h00000164);
        sb.expect_wb(32'h00001084,5'd31,32'h00000164);
        sb.expect_wb(32'h00001088,5'd20,32'h00000004);
        sb.expect_wb(32'h0000108C,5'd21,32'h00000074);
        expect_branch(0,"BGE_cross_line",32'h0000100C,1'b1,32'h00001020);
        expect_branch(1,"BLT_cross_line",32'h0000102C,1'b1,32'h00001040);
        expect_branch(2,"BLTU_cross_line",32'h0000104C,1'b1,32'h00001060);
        expect_branch(3,"BGEU_cross_line",32'h0000106C,1'b1,32'h00001080);
        for (i=0;i<32;i=i+1) final_regs[i]=0;
        final_regs[3]=32'h00000164;
        final_regs[4]=32'h00000071;
        final_regs[5]=32'hFFFFFE9C;
        final_regs[20]=32'h00000004;
        final_regs[21]=32'h00000074;
        final_regs[22]=32'h00000164;
        final_regs[23]=32'h00000001;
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
               (cache_errors==0)&&(fetch_count==NF)&&(miss_launch+miss_active==4)&&
               (drain_seen==4)&&(target_req==4)&&(target_deliver==4)&&(track==0)&&
               (program_done===1'b1)&&(fault_sticky===1'b0);
        $display("COMPARE BRANCH CACHE ARCH RESULT BR=%0d/%0d BR_OK=%0d REDIRECT=%0d/%0d WB=%0d/%0d STORE=%0d/1 DMEM_REQ=%0d/2 DMEM_RESP=%0d/2 DONE=%b FAULT=%b SB_ERRORS=%0d OTHER_ERRORS=%0d RAW_DIAG_CYCLES=%0d LOAD_USE=%0d MEM_STALL=%0d",bseen,NB,bok,redirects,NR,sb_wb_count,NW,sb_st_count,reqs,resps,program_done,fault_sticky,sb_error_count,errors,raw_cycles,lu_cycles,mem_stall_cycles);
        $display("CACHE REDIRECT RESULT LAUNCH=%0d ACTIVE=%0d DRAIN=%0d DRAIN_CYCLES=%0d TARGET_REQ=%0d TARGET_DELIVER=%0d IF_DELIVER=%0d/%0d ERRORS=%0d",miss_launch,miss_active,drain_seen,drain_cycles,target_req,target_deliver,fetch_count,NF,cache_errors);
        $fclose(cache_fd);
        if (passed) $fdisplay(fd,"SUMMARY,all,%0d,NA,NA,NA,PASS",cycles);
        else $fdisplay(fd,"SUMMARY,all,%0d,NA,NA,NA,FAIL",cycles);
        $fclose(fd);
        if (!passed) $fatal(1,"COMPARE BRANCH CACHE FAIL");
        $display("ALL TESTS PASSED (compare branch cache redirect drain)");
        $finish;
    end
endmodule
