`timescale 1ns/1ps
// A25 V2: independent ordered WB/branch goldens; speculative fetch is not retirement.
module tb_a25_v2_branch #(
    parameter integer CASE_ID=29,
    parameter integer WB_COUNT=5,
    parameter integer PROGRAM_WORDS=8,
    parameter integer BR_COUNT=2,
    parameter integer RED_COUNT=1,
    parameter integer RETIRE_COUNT=7,
    parameter integer ROM_WORDS=8,
    parameter integer CONDITIONAL=1,
    parameter integer JIRL_CASE=0
);
    reg clk=0; always #5 clk=~clk;
    reg rst=1, finish=0;
    wire wb, st, fault, fetch_err, unsupported, sticky, done;
    wire branch_valid, redirect, dreq, dresp, mstart, mresult, fetch_fire, load_use;
    wire [31:0] pc, data, st_pc, st_addr, st_data, redirect_pc;
    wire [4:0] rd;
    wire [31:0] wb_n, st_n, sb_errors;
    wire sb_done, sb_pass;
    reg [71:0] expected_wb [0:WB_COUNT-1]; // PC, rd[7:0], data
    reg [31:0] expected_rom [0:ROM_WORDS-1];
    reg [31:0] final_expected [0:31];
    integer i, reg_idx, fetch_idx;
    integer cycles=0, errors=0, fetch_n=0, br_n=0, redirect_n=0, fd;
    reg [ROM_WORDS-1:0] fetched=0, required_fetch=0;
    reg [71:0] expected_br [0:BR_COUNT-1]; // PC, taken byte, target
    // Explicit connections for all wrapper observation outputs.
    wire raw_hazard;
    wire obs_mem_stall;
    wire [31:0] obs_mem_fault_pc;
    wire [31:0] obs_mem_fault_addr;
    wire obs_mem_fault_store;
    wire obs_mdu_busy;
    wire obs_mdu_done;
    wire obs_mdu_div_zero;
    wire obs_if_resp_hold;
    wire obs_adapter_busy;
    wire [31:0] obs_cache_hits;
    wire [31:0] obs_cache_misses;
    wire [31:0] obs_cache_refills;
    wire [31:0] obs_backing_transactions;
    integer raw_accept_cycles=0;
`ifdef A25_G31V
    localparam integer OPTIMIZED=1;
    pipeline_cpu_fpga_fetch_timing_a #(.ENABLE_FAST_FETCH(3), .ENABLE_EX_FORWARDING(1), .PC_BASE(32'h1000), .PROGRAM_WORDS(PROGRAM_WORDS),
`else
    localparam integer OPTIMIZED=0;
    pipeline_cpu_fpga #(.PC_BASE(32'h1000), .PROGRAM_WORDS(PROGRAM_WORDS),
`endif
        .IMEM_FILE("program.mem"), .DMEM_READ_LATENCY(8),
        .DMEM_WRITE_LATENCY(11), .DMEM_WORDS(256)) dut (
        .clk(clk), .rst(rst), .wb_commit_valid(wb), .wb_commit_pc(pc),
        .wb_commit_rd(rd), .wb_commit_data(data), .mem_store_commit_valid(st),
        .mem_store_commit_pc(st_pc), .mem_store_commit_addr(st_addr),
        .mem_store_commit_data(st_data), .mem_fault_valid(fault),
        .fetch_error_fire(fetch_err), .id_unsupported(unsupported),
        .fault_sticky(sticky), .program_done(done), .branch_resolve_valid(branch_valid),
        .branch_redirect(redirect), .branch_redirect_pc(redirect_pc), .dmem_req_fire(dreq),
        .dmem_resp_fire(dresp), .mdu_start_fire(mstart), .mdu_result_fire(mresult),
        .if_resp_fire(fetch_fire), .load_use_stall(load_use),
        .id_raw_hazard(raw_hazard),
        .mem_stall(obs_mem_stall),
        .mem_fault_pc(obs_mem_fault_pc),
        .mem_fault_addr(obs_mem_fault_addr),
        .mem_fault_store(obs_mem_fault_store),
        .mdu_busy(obs_mdu_busy),
        .mdu_done(obs_mdu_done),
        .mdu_div_zero(obs_mdu_div_zero),
        .if_resp_hold(obs_if_resp_hold),
        .adapter_busy(obs_adapter_busy),
        .cache_hits(obs_cache_hits),
        .cache_misses(obs_cache_misses),
        .cache_refills(obs_cache_refills),
        .backing_transactions(obs_backing_transactions));
    v09_commit_scoreboard sb(.clk(clk), .sb_rst(rst), .wb_commit_valid(wb),
        .wb_commit_pc(pc), .wb_commit_rd(rd), .wb_commit_data(data),
        .store_commit_valid(st), .store_commit_pc(st_pc), .store_commit_addr(st_addr),
        .store_commit_data(st_data), .check_finish(finish), .wb_count(wb_n),
        .store_count(st_n), .error_count(sb_errors), .check_done(sb_done), .check_pass(sb_pass));
    reg [63:0] expected_trace [0:RETIRE_COUNT-1]; // ordered PC and instruction
    integer ex_n=0, retire_n=0, last_retire=0, done_cycle=0;
    integer younger_flush=0, first_younger=0, first_forward=0, target_n=0, if_redirect_n=0;
    integer poison_fetch=0;
    integer requests=0, deliveries=0, cancels=0, inflight=0, max_inflight=0;
    integer raw_edge_req=0;
    reg [31:0] request_queue [0:1];
    wire req_fire = dut.adapter_req_valid && dut.adapter_req_ready;
    reg check_pc=0;
    reg [31:0] expected_pc=0;
    reg previous_redirect=0, target_pending=0;
    reg [31:0] previous_target=0, next_target=0;
`ifdef A25_G31V
    wire if_red = dut.if_redirect;
    wire [31:0] if_red_pc = dut.if_redirect_pc;
`else
    wire if_red = redirect;
    wire [31:0] if_red_pc = redirect_pc;
`endif
    task fail(input string msg);
        begin errors=errors+1; $display("ERROR case=%0d cycle=%0d %s", CASE_ID,cycles,msg); end
    endtask
    always @(posedge clk) if (!rst) begin
        cycles=cycles+1;
        if ((^{redirect,if_red,dut.u_cpu.ex_valid,dut.u_cpu.id_valid,dut.u_cpu.wb_valid,dut.u_cpu.front_stall})===1'bx)
            fail("unknown pipeline control");
        if (OPTIMIZED) begin
            if (if_red !== previous_redirect || (if_red && if_red_pc !== previous_target)) fail("registered IF redirect mismatch");
            if (if_red && redirect) fail("overlapping redirect");
        end
        if (previous_redirect && (dut.u_cpu.id_valid !== 1'b0 || dut.u_cpu.ex_valid !== 1'b0)) fail("local flush did not clear younger stages");
        if ((redirect || if_red) && fetch_fire !== 1'b0) fail("response delivered during redirect");
        if (redirect) begin
            if (target_pending) fail("new redirect before previous target delivered");
            target_pending=1; next_target=redirect_pc;
            if (dut.u_cpu.id_valid === 1'b1) begin
                younger_flush=younger_flush+1;
                if (dut.u_cpu.id_pc !== dut.u_cpu.ex_pc+4) fail("unexpected younger IFID PC");
                if (redirect_n==0) first_younger=first_younger+1;
                $display("FLUSH younger_pc=%08h branch_pc=%08h cycle=%0d",dut.u_cpu.id_pc,dut.u_cpu.ex_pc,cycles);
            end
            if (redirect_n==0 && CONDITIONAL && dut.u_cpu.forward_a===2'b01 && dut.u_cpu.forward_b===2'b10 &&
                dut.u_cpu.wb_valid && dut.u_cpu.wb_reg_write && dut.u_cpu.wb_rd_addr==5'd3 && dut.u_cpu.wb_pc==32'h1000 &&
                dut.u_cpu.mem_valid && dut.u_cpu.mem_reg_write && dut.u_cpu.mem_rd_addr==5'd4 && dut.u_cpu.mem_pc==32'h1004 &&
                dut.u_cpu.ex_forwarded_a===expected_wb[0][31:0] && dut.u_cpu.ex_forwarded_b===expected_wb[1][31:0]) first_forward=first_forward+1;
            if (redirect_n==0 && JIRL_CASE && dut.u_cpu.forward_a===2'b10 && dut.u_cpu.mem_valid &&
                dut.u_cpu.mem_reg_write && dut.u_cpu.mem_rd_addr==5'd3 && dut.u_cpu.mem_pc==32'h1004 && dut.u_cpu.ex_forwarded_a===32'h1010) first_forward=first_forward+1;
        end
        // Independently account for every accepted fetch request, delivery and cancellation.
        // A canceled outstanding refill may drain internally but never enter this logical queue again.
        if ((^{req_fire,fetch_fire})===1'bx) fail("unknown IF handshake");
        if(check_pc && dut.pc_req_addr !== expected_pc) fail("PC redirect update mismatch");
        check_pc=if_red;
        if(if_red) expected_pc=if_red_pc;
        if(redirect && req_fire) raw_edge_req=raw_edge_req+1;
        if(if_red) begin
            if_redirect_n=if_redirect_n+1;
            if(req_fire || fetch_fire) fail("IF handshake during IF redirect");
            cancels=cancels+inflight; inflight=0;
        end else begin
            if(fetch_fire) begin
                if(inflight<1) fail("response without outstanding request");
                else begin
                    if(dut.adapter_resp_pc !== request_queue[0]) fail("response order/PC mismatch");
                    request_queue[0]=request_queue[1]; inflight=inflight-1;
                end
                deliveries=deliveries+1;
            end
            if(req_fire) begin
                requests=requests+1;
                if(inflight >= (OPTIMIZED?2:1)) fail("logical credit overflow");
                else begin
                    request_queue[inflight]=dut.physical_req_addr;
                    inflight=inflight+1;
                    if(inflight>max_inflight) max_inflight=inflight;
                end
            end
        end
        previous_redirect=redirect; if(redirect) previous_target=redirect_pc;
        if (dut.u_cpu.ex_valid && !dut.u_cpu.front_stall) begin
            if(ex_n>=RETIRE_COUNT) fail("extra EX instruction");
            else if({dut.u_cpu.ex_pc,dut.u_cpu.ex_inst} !== expected_trace[ex_n]) fail("EX PC/word sequence mismatch");
            ex_n=ex_n+1;
        end
        if (dut.u_cpu.wb_valid) begin
            if(retire_n>=RETIRE_COUNT) fail("extra retirement");
            else if(dut.u_cpu.wb_pc !== expected_trace[retire_n][63:32]) fail("retired PC sequence mismatch");
            retire_n=retire_n+1; last_retire=cycles;
            $fdisplay(fd,"RETIRE,%0d,%08h,NA,NA",cycles,dut.u_cpu.wb_pc);
        end
        if(done && done_cycle==0) done_cycle=cycles;
        if (raw_hazard === 1'b1) raw_accept_cycles=raw_accept_cycles+1;
        else if (raw_hazard !== 1'b0) fail("unknown RAW diagnostic");
        if ({fault,fetch_err,unsupported,sticky,dreq,dresp,mstart,mresult,load_use} !== 9'b0)
            fail("unexpected transaction, hazard, or fault");
        if (fetch_fire === 1'b1) begin
            fetch_n=fetch_n+1;
            if(target_pending) begin
                if(dut.if_pc !== next_target) fail("first delivery after redirect not target");
                target_pending=0; target_n=target_n+1;
            end
            $fdisplay(fd,"FETCH,%0d,%08h,NA,%08h",cycles,dut.if_pc,dut.if_inst);
            if ((^dut.if_pc) === 1'bx || dut.if_pc<32'h1000 || dut.if_pc>=32'h1000+4*PROGRAM_WORDS || dut.if_pc[1:0]!==2'b0)
                fail("fetch outside program window or unaligned");
            else begin
                fetch_idx=(dut.if_pc-32'h1000)>>2;
                if(dut.if_inst !== expected_rom[fetch_idx]) fail("fetch instruction mismatch");
                fetched[fetch_idx]=1'b1;
                if((dut.if_inst & 32'hffc00000)==32'h02800000 && dut.if_inst[4:0]==5'd7) poison_fetch=poison_fetch+1;
            end
        end else if(fetch_fire !== 1'b0) fail("unknown fetch valid");
        if(branch_valid === 1'b1) begin
            $display("BR OPERANDS pc=%08h A=%08h B=%08h SEL_A=%0d SEL_B=%0d cycle=%0d",dut.u_cpu.ex_pc,dut.u_cpu.ex_forwarded_a,dut.u_cpu.ex_forwarded_b,dut.u_cpu.forward_a,dut.u_cpu.forward_b,cycles);
            $display("BR pc=%08h taken=%0d target=%08h cycle=%0d",dut.u_cpu.ex_pc,redirect,redirect_pc,cycles);
            $fdisplay(fd,"BR,%0d,%08h,%0d,%08h",cycles,dut.u_cpu.ex_pc,redirect,redirect_pc);
            if(br_n>=BR_COUNT) fail("extra branch");
            else if(dut.u_cpu.ex_pc !== expected_br[br_n][71:40] || redirect !== expected_br[br_n][32] || redirect_pc !== expected_br[br_n][31:0])
                fail("branch PC/taken/target mismatch");
            br_n=br_n+1;
        end else if(branch_valid !== 1'b0) fail("unknown branch valid");
        if(redirect === 1'b1) begin
            redirect_n=redirect_n+1;
            if(branch_valid !== 1'b1) fail("redirect without branch");
        end else if(redirect !== 1'b0) fail("unknown redirect");
        if(wb === 1'b1) begin
            $display("WB pc=%08h rd=%0d data=%08h cycle=%0d",pc,rd,data,cycles);
            $fdisplay(fd,"WB,%0d,%08h,%0d,%08h",cycles,pc,rd,data);
            if(rd === 5'd7) fail("wrong-path writeback");
        end
        if(st === 1'b1) fail("unexpected store");
    end
    initial begin
        fd=$fopen("events.csv","w");
        if(!fd) $fatal(1,"cannot open events CSV");
        $fdisplay(fd,"event,cycle,pc,rd_or_taken,data_or_target");
        if(WB_COUNT<1 || WB_COUNT>16 || PROGRAM_WORDS<1 || PROGRAM_WORDS>16 || ROM_WORDS<PROGRAM_WORDS || ROM_WORDS>16 || ROM_WORDS%4!=0 || BR_COUNT<1 || BR_COUNT>8 || RED_COUNT>BR_COUNT || RETIRE_COUNT<1) $fatal(1,"invalid parameters");
        $readmemh("expected_rom.hex",expected_rom);
        $readmemh("expected_wb.hex",expected_wb);
        $readmemh("expected_br.hex",expected_br);
        $readmemh("expected_trace.hex",expected_trace);
        #1;
        sb.clear_expectations();
        for(i=0;i<ROM_WORDS;i=i+1)
            if((^expected_rom[i])===1'bx || dut.u_imem.rom[i] !== expected_rom[i] || (i>=PROGRAM_WORDS && expected_rom[i]!==32'h02800000))
                $fatal(1,"ROM/reference mismatch at %0d",i);
        for(i=0;i<32;i=i+1) final_expected[i]=0;
        for(i=0;i<WB_COUNT;i=i+1) begin
            if((^expected_wb[i])===1'bx || expected_wb[i][39:32]==0 || expected_wb[i][39:32]>31)
                $fatal(1,"invalid WB reference");
            if(expected_wb[i][71:40]<32'h1000 || expected_wb[i][71:40]>=32'h1000+4*PROGRAM_WORDS || expected_wb[i][41:40]!=0) $fatal(1,"invalid WB PC");
            required_fetch[(expected_wb[i][71:40]-32'h1000)>>2]=1'b1;
            sb.expect_wb(expected_wb[i][71:40],expected_wb[i][36:32],expected_wb[i][31:0]);
            final_expected[expected_wb[i][36:32]]=expected_wb[i][31:0];
        end
        for(i=0;i<BR_COUNT;i=i+1) begin
            if((^expected_br[i])===1'bx || expected_br[i][39:32]>1 || expected_br[i][71:40]<32'h1000 || expected_br[i][71:40]>=32'h1000+4*PROGRAM_WORDS || expected_br[i][41:40]!=0) $fatal(1,"invalid branch reference");
            required_fetch[(expected_br[i][71:40]-32'h1000)>>2]=1'b1;
        end
        for(i=0;i<RETIRE_COUNT;i=i+1) begin
            if((^expected_trace[i])===1'bx || expected_trace[i][63:32]<32'h1000 || expected_trace[i][63:32]>=32'h1000+4*PROGRAM_WORDS || expected_trace[i][33:32]!=0) $fatal(1,"invalid trace PC");
            if(expected_trace[i][31:0]!==expected_rom[(expected_trace[i][63:32]-32'h1000)>>2]) $fatal(1,"trace word mismatch");
            required_fetch[(expected_trace[i][63:32]-32'h1000)>>2]=1'b1;
        end
        repeat(4) @(negedge clk); rst=0;
        while(done !== 1'b1 && cycles<2000) @(negedge clk);
        if(done !== 1'b1) fail("program_done timeout");
        finish=1; @(negedge clk); finish=0;
        repeat(20) @(negedge clk);
        if((fetched & required_fetch)!==required_fetch || dut.pc_req_addr !== (32'h1000+4*PROGRAM_WORDS)) fail("missing fetch or incorrect endpoint");
        if(br_n!=BR_COUNT || redirect_n!=RED_COUNT) fail("branch or redirect count mismatch");
        for(reg_idx=0;reg_idx<32;reg_idx=reg_idx+1)
            if(dut.u_cpu.u_regfile.regs[reg_idx] !== final_expected[reg_idx]) begin
                $display("REG mismatch r%0d got=%08h expected=%08h",reg_idx,dut.u_cpu.u_regfile.regs[reg_idx],final_expected[reg_idx]);
                fail("final register mismatch");
            end
        if(ex_n!=RETIRE_COUNT || retire_n!=RETIRE_COUNT || last_retire<=0 || done_cycle<=last_retire) fail("EX/retire/done count mismatch");
        if(target_pending || previous_redirect || if_red || target_n!=RED_COUNT || if_redirect_n!=RED_COUNT) fail("redirect/target count mismatch");
        if(inflight!=0 || requests!=deliveries+cancels || deliveries!=fetch_n || check_pc || obs_adapter_busy!==1'b0) fail("fetch queue did not drain");
        $display("A25 V2 BR CREDIT CASE=%0d REQUESTS=%0d DELIVERIES=%0d CANCELS=%0d MAX=%0d RAW_EDGE_REQ=%0d",CASE_ID,requests,deliveries,cancels,max_inflight,raw_edge_req);
        if(OPTIMIZED && first_younger!=1) fail("first redirect did not actually flush younger IFID");
        if(OPTIMIZED && first_forward!=(CONDITIONAL || JIRL_CASE)) fail("first branch forwarding coverage missing");
        $display("A25 V2 BR COVER CASE=%0d OPT=%0d EX=%0d RETIRE=%0d IF_RED=%0d TARGETS=%0d YOUNGER=%0d FIRST_YOUNGER=%0d FIRST_FWD=%0d POISON_FETCH=%0d LAST_RETIRE=%0d DONE=%0d",CASE_ID,OPTIMIZED,ex_n,retire_n,if_redirect_n,target_n,younger_flush,first_younger,first_forward,poison_fetch,last_retire,done_cycle);
        $display("A25 OBS CASE=%0d RAW_ACCEPT_CYCLES=%0d", CASE_ID, raw_accept_cycles);
        $fclose(fd);
        $display("A25 V2 BR CASE=%0d RESULT WB=%0d/%0d STORE=%0d/0 BR=%0d/%0d REDIRECT=%0d/%0d R5=%08h R7=%08h SB_ERRORS=%0d OTHER_ERRORS=%0d",CASE_ID,wb_n,WB_COUNT,st_n,br_n,BR_COUNT,redirect_n,RED_COUNT,dut.u_cpu.u_regfile.regs[5],dut.u_cpu.u_regfile.regs[7],sb_errors,errors);
        $display("A25 V2 BR CASE=%0d FETCH_OBSERVED=%0d",CASE_ID,fetch_n);
        if(sb_done !== 1'b1 || sb_pass !== 1'b1 || wb_n !== WB_COUNT || st_n !== 32'd0 || sb_errors !== 32'd0 || errors!=0 || done !== 1'b1 || sticky !== 1'b0)
            $fatal(1,"A25 BR CASE FAILED");
        $display("A25 V2 BR CASE=%0d VERIFIED PASS",CASE_ID); $finish;
    end
    initial begin #100000; $fatal(1,"watchdog"); end
endmodule
