`timescale 1ns/1ps
// Timing candidate application benchmarks (G11/G21/G31). Only observation, no force/deposit.
module tb_a_fetch_reset_abort;
    parameter integer CASE_ID=0, FAST=3, MODE=1;
    reg measure=0;
    integer abort_count=0;
    localparam [31:0] BASE=32'h1000;
    localparam integer PROGRAM_WORDS=(CASE_ID==0)?8:16;
    reg clk=0; always #5 clk=~clk;
    reg rst=1;
    wire wb_commit_valid, mem_store_commit_valid, branch_resolve_valid, branch_redirect;
    wire [31:0] wb_commit_pc, wb_commit_data, mem_store_commit_pc, mem_store_commit_addr, mem_store_commit_data;
    wire [4:0] wb_commit_rd;
    wire [31:0] branch_redirect_pc;
    wire load_use_stall,id_unsupported,id_raw_hazard,mem_stall,dmem_req_fire,dmem_resp_fire;
    wire mem_fault_valid,mem_fault_store,mdu_start_fire,mdu_busy,mdu_done,mdu_result_fire,mdu_div_zero;
    wire [31:0] mem_fault_pc,mem_fault_addr;
    wire if_resp_fire,if_resp_hold,fetch_error_fire,adapter_busy;
    wire [31:0] cache_hits,cache_misses,cache_refills,backing_transactions;
    wire program_done,fault_sticky;
    reg [31:0] rom_gold[0:255],gpr_gold[0:31],ram_gold[0:255];
    reg [31:0] ret_gold[0:511];
    reg [31:0] wb_pc[0:511],wb_a[0:511],wb_b[0:511];
    reg [31:0] st_pc[0:63],st_a[0:63],st_b[0:63];
    reg [31:0] br_pc[0:127],br_a[0:127],br_b[0:127];
    integer n_words,n_ret,n_wb,n_st,n_br,n_redirect,n_mdu,n_dmem;
    integer cyc=0,last_ret=0,ri=0,wi=0,si=0,bi=0,redirects=0,ms=0,mr=0,dq=0,dr=0;
    integer req=0,resp=0,cancel=0,inflight=0,if_overlap=0;
    integer raw=0,bubble=0,raw_load_overlap=0,mem_hold=0,mdu_hold=0,if_hold=0,empty_ready=0,fwd_mem=0,fwd_wb=0,shadow=0;
    reg previous_redirect=0, check_target=0;
    reg [31:0] previous_target, expected_target;
    reg [31:0] request_queue [0:1];
    integer if_redirect_count=0, raw_redirect_request=0, max_inflight=0;
    integer i,fd;
    reg held=0,held_error,dm_out=0;
    reg [31:0] held_pc,held_inst;
    wire req_fire=dut.adapter_req_valid && dut.adapter_req_ready;
    pipeline_cpu_fpga_fetch_timing_a #(
        .PC_BASE(BASE),.PROGRAM_WORDS(PROGRAM_WORDS),.IMEM_FILE("program.mem"),
        .DMEM_READ_LATENCY(8),.DMEM_WRITE_LATENCY(11),.DMEM_WORDS(256),
        .ENABLE_EX_FORWARDING(MODE),.ENABLE_FAST_FETCH(FAST)
    ) dut (
        .clk(clk),.rst(rst),
        .wb_commit_valid(wb_commit_valid),.wb_commit_pc(wb_commit_pc),
        .wb_commit_rd(wb_commit_rd),.wb_commit_data(wb_commit_data),
        .mem_store_commit_valid(mem_store_commit_valid),
        .mem_store_commit_pc(mem_store_commit_pc),
        .mem_store_commit_addr(mem_store_commit_addr),
        .mem_store_commit_data(mem_store_commit_data),
        .branch_resolve_valid(branch_resolve_valid),
        .branch_redirect(branch_redirect),.branch_redirect_pc(branch_redirect_pc),
        .load_use_stall(load_use_stall),.id_unsupported(id_unsupported),.id_raw_hazard(id_raw_hazard),
        .mem_stall(mem_stall),.dmem_req_fire(dmem_req_fire),.dmem_resp_fire(dmem_resp_fire),
        .mem_fault_valid(mem_fault_valid),.mem_fault_pc(mem_fault_pc),
        .mem_fault_addr(mem_fault_addr),.mem_fault_store(mem_fault_store),
        .mdu_start_fire(mdu_start_fire),.mdu_busy(mdu_busy),
        .mdu_done(mdu_done),.mdu_result_fire(mdu_result_fire),.mdu_div_zero(mdu_div_zero),
        .if_resp_fire(if_resp_fire),.if_resp_hold(if_resp_hold),
        .fetch_error_fire(fetch_error_fire),.adapter_busy(adapter_busy),
        .cache_hits(cache_hits),.cache_misses(cache_misses),
        .cache_refills(cache_refills),.backing_transactions(backing_transactions),
        .program_done(program_done),.fault_sticky(fault_sticky)
    );
    wire load_bubble = dut.u_cpu.bubble_idex_req && !dut.u_cpu.front_stall && !branch_redirect;


    // Abort only before any DMEM request/Store, so no assumption about RAM clearing.
    // A completed P08 is also restarted (it never accesses DMEM).
    task reset_and_release;
        begin
            rst=1;
            repeat(4) begin
                @(posedge clk); #1;
                if ({dut.if_redirect,branch_redirect,dut.if_valid,if_resp_fire,req_fire,
                     adapter_busy,dut.g_credit.u_adapter.pending,dut.g_credit.u_adapter.draining,
                     dut.g_credit.u_adapter.count,dut.g_credit.u_adapter.rd_ptr,dut.g_credit.u_adapter.wr_ptr,
                     dut.u_cpu.id_valid,dut.u_cpu.ex_valid,dut.u_cpu.mem_valid,dut.u_cpu.wb_valid,
                     wb_commit_valid,mem_store_commit_valid,mdu_busy,program_done,fault_sticky} !== 0)
                    $fatal(1,"Reset state not cleared");
                if (dut.pc_req_addr!==BASE || cache_hits!==0 || cache_misses!==0 ||
                    cache_refills!==0 || backing_transactions!==0 || dut.if_redirect_pc!==0)
                    $fatal(1,"Reset PC/cache/counter mismatch");
                for(integer r=0;r<32;r=r+1)
                    if(dut.u_cpu.u_regfile.regs[r]!==0) $fatal(1,"Reset GPR %0d",r);
            end
            @(negedge clk); rst=0;
        end
    endtask
    task abort_at(input integer kind);
        reg hit;
        integer spins;
        begin
            hit=0; spins=0;
            while(!hit && spins<2000) begin
                @(negedge clk); spins=spins+1;
                case(kind)
                    0: hit=(dut.g_credit.u_adapter.pending && dut.mem_req);
                    1: hit=branch_redirect && !dut.if_redirect;
                    2: hit=dut.if_redirect && !branch_redirect;
                    3: hit=(dut.g_credit.u_adapter.count==2 && mdu_busy);
                    4: hit=program_done;
                    default: $fatal(1,"Unknown abort kind");
                endcase
            end
            if(!hit) $fatal(1,"Abort coverage not reached KIND=%0d",kind);
            if(kind==4) begin
                for(integer r=0;r<32;r=r+1)
                    if(dut.u_cpu.u_regfile.regs[r]!==gpr_gold[r]) $fatal(1,"Pre-restart P08 GPR %0d",r);
            end
            $display("FETCH4 RESET TRIGGER KIND=%0d PC=%h COUNT=%0d PENDING=%b RAW_REDIRECT=%b IF_REDIRECT=%b MDU_BUSY=%b DONE=%b",kind,dut.pc_req_addr,dut.g_credit.u_adapter.count,dut.g_credit.u_adapter.pending,branch_redirect,dut.if_redirect,mdu_busy,program_done);
            abort_count=abort_count+1;
            reset_and_release;
        end
    endtask
    always @(posedge clk) if(!rst && !measure) begin
        if(dmem_req_fire || mem_store_commit_valid || fetch_error_fire || mem_fault_valid || id_unsupported || mdu_div_zero)
            $fatal(1,"Unexpected DMEM/fault before restart");
    end

    initial begin
        for(i=0;i<256;i=i+1) begin rom_gold[i]=32'h02800000; ram_gold[i]=0; end
        for(i=0;i<32;i=i+1) gpr_gold[i]=0;
        case(CASE_ID)
        `include "fetch_bench_gold.vh"
        default: $fatal(1,"Unknown benchmark");
        endcase
        if(n_words!=PROGRAM_WORDS || (CASE_ID!=0 && CASE_ID!=2) || FAST!=3 || MODE!=1) $fatal(1,"Bad config");
        fd=$fopen("bench_events.csv","w"); if(!fd) $fatal(1,"CSV open failed");
        $fdisplay(fd,"event,pc,field1,field2");
        #1;
        for(i=0;i<256;i=i+1) if(dut.u_imem.rom[i]!==rom_gold[i]) $fatal(1,"ROM mismatch %0d",i);
        repeat(4) @(negedge clk); rst=0;
        if(CASE_ID==0) begin
            abort_at(0); // active cold miss
            abort_at(1); // before raw redirect sampling edge
            abort_at(2); // registered redirect pending, reset wins
            abort_at(4); // completed run, verify done clears on restart
        end else begin
            abort_at(3); // full response FIFO during first MDU hold
        end
        // No measured counters have advanced; no RAM writes were permitted.
        measure=1;
        wait(program_done===1'b1);
        repeat(50) @(negedge clk);
        if(ri!=n_ret || wi!=n_wb || si!=n_st || bi!=n_br || redirects!=n_redirect || ms!=n_mdu || mr!=n_mdu || dq!=n_dmem || dr!=n_dmem || dm_out || last_ret<=0) $fatal(1,"Architectural count mismatch RET=%0d WB=%0d ST=%0d BR=%0d MDU=%0d/%0d DMEM=%0d/%0d",ri,wi,si,bi,ms,mr,dq,dr);
        if(fault_sticky!==1'b0 || adapter_busy!==1'b0 || inflight!=0 || req!=resp+cancel || dut.u_cpu.id_valid || dut.u_cpu.ex_valid || dut.u_cpu.mem_valid || dut.u_cpu.wb_valid) $fatal(1,"Drain/fault/accounting mismatch");
        for(i=0;i<32;i=i+1) if(dut.u_cpu.u_regfile.regs[i]!==gpr_gold[i]) $fatal(1,"GPR mismatch r%0d",i);
        for(i=0;i<256;i=i+1) if(dut.u_cpu.u_dmem.mem[i]!==ram_gold[i]) $fatal(1,"RAM mismatch word %0d",i);
        if((MODE==0 && (fwd_mem!=0 || fwd_wb!=0 || shadow!=0)) || (MODE==1 && raw!=0) || (FAST==0 && if_overlap!=0)) $fatal(1,"Configuration mismatch");
        if(if_redirect_count!=n_redirect || previous_redirect || dut.if_redirect || check_target) $fatal(1,"IF redirect did not drain");
        $display("FETCH4C3 REDIRECT FAST=%0d COUNT=%0d RAW_EDGE_REQUESTS=%0d MAX_INFLIGHT=%0d",FAST,if_redirect_count,raw_redirect_request,max_inflight);
        $display("FETCH4C3 RESULT CASE=%0d FAST=%0d MODE=%0d RET=%0d WB=%0d STORE=%0d BR=%0d REDIRECT=%0d MDU=%0d DMEM=%0d CYCLES=%0d RAW=%0d LOAD=%0d RAW_LOAD_OVERLAP=%0d MEM_HOLD=%0d MDU_HOLD=%0d IF_HOLD=%0d EMPTY_READY=%0d FWD_MEM=%0d FWD_WB=%0d SHADOW=%0d REQ=%0d RESP=%0d CANCEL=%0d IF_OVERLAP=%0d HIT=%0d MISS=%0d REFILL=%0d BACKING=%0d ERRORS=0",CASE_ID,FAST,MODE,ri,wi,si,bi,redirects,ms,dq,last_ret,raw,bubble,raw_load_overlap,mem_hold,mdu_hold,if_hold,empty_ready,fwd_mem,fwd_wb,shadow,req,resp,cancel,if_overlap,cache_hits,cache_misses,cache_refills,backing_transactions);
        $display("FETCH4 RESET VERIFIED PASS CASE=%0d ABORT_RESTARTS=%0d ERRORS=0",CASE_ID,abort_count);
        $fclose(fd); $finish;
    end
    initial begin repeat(100000) @(posedge clk); $fatal(1,"Benchmark timeout"); end
    always @(posedge clk) if(!rst && measure) begin
        cyc=cyc+1;
        if((^{req_fire,if_resp_fire,branch_redirect,dut.adapter_resp_valid,dut.adapter_resp_ready,dut.u_cpu.wb_valid,dut.u_cpu.raw_interlock_stall,load_bubble,dut.u_cpu.front_stall,if_resp_hold})===1'bx) $fatal(1,"Unknown handshake/control");
        if((^{dut.if_redirect,branch_redirect})===1'bx) $fatal(1,"Unknown redirect");
        if (FAST==3) begin
            if (dut.if_redirect !== previous_redirect) $fatal(1,"Delayed redirect pulse mismatch");
            if (dut.if_redirect && dut.if_redirect_pc !== previous_target) $fatal(1,"Delayed redirect target mismatch");
            if (dut.if_redirect && branch_redirect) $fatal(1,"Unexpected overlapping redirect");
        end else if (dut.if_redirect !== branch_redirect ||
                     (branch_redirect && dut.if_redirect_pc !== branch_redirect_pc)) $fatal(1,"Direct redirect mismatch");
        if (check_target && dut.pc_req_addr !== expected_target) $fatal(1,"PC redirect update mismatch");
        check_target=dut.if_redirect;
        if (check_target) expected_target=dut.if_redirect_pc;
        previous_redirect=branch_redirect;
        if (branch_redirect) previous_target=branch_redirect_pc;
        if ((branch_redirect || dut.if_redirect) && if_resp_fire) $fatal(1,"Wrong-path response delivered");
        if (branch_redirect && req_fire) raw_redirect_request=raw_redirect_request+1;
        if(held && !dut.if_redirect) begin
            if(dut.adapter_resp_valid!==1'b1 || dut.adapter_resp_pc!==held_pc ||
               dut.adapter_resp_inst!==held_inst || dut.adapter_resp_error!==held_error)
                $fatal(1,"held IF response changed");
        end
        held=dut.adapter_resp_valid && !dut.adapter_resp_ready && !dut.if_redirect;
        if(held) begin
            held_pc=dut.adapter_resp_pc; held_inst=dut.adapter_resp_inst;
            held_error=dut.adapter_resp_error;
        end
        if(dut.if_redirect) begin
            if_redirect_count=if_redirect_count+1;
            if(req_fire || if_resp_fire) $fatal(1,"IF handshake during redirect");
            cancel=cancel+inflight; inflight=0;
        end else begin
            if(if_resp_fire) begin
                if(inflight<1 || dut.adapter_resp_pc!==request_queue[0]) $fatal(1,"IF response order/PC mismatch");
                request_queue[0]=request_queue[1];
                inflight=inflight-1; resp=resp+1;
            end
            if(req_fire) begin
                if(inflight >= ((FAST>=2)?2:1)) $fatal(1,"IF credit overflow");
                request_queue[inflight]=dut.physical_req_addr;
                inflight=inflight+1; req=req+1;
                if(inflight>max_inflight) max_inflight=inflight;
            end
            if(req_fire && if_resp_fire) if_overlap=if_overlap+1;
        end
        if(branch_redirect) redirects=redirects+1;
        if(ri<n_ret) begin
            if(dut.u_cpu.raw_interlock_stall) raw=raw+1;
            if(load_bubble) bubble=bubble+1;
            if(load_bubble && dut.u_cpu.raw_interlock_stall) raw_load_overlap=raw_load_overlap+1;
            if(mem_stall) mem_hold=mem_hold+1;
            if(dut.u_cpu.mdu_hold) mdu_hold=mdu_hold+1;
            if(if_resp_hold) if_hold=if_hold+1;
            if(dut.if_ready && dut.adapter_resp_ready && !dut.if_valid) empty_ready=empty_ready+1;
            if(dut.u_cpu.ex_valid && (dut.u_cpu.ex_is_mdu ? mdu_start_fire : !dut.u_cpu.front_stall)) begin
                if((^{dut.u_cpu.forward_a,dut.u_cpu.forward_b})===1'bx) $fatal(1,"Unknown forwarding select");
                if(dut.u_cpu.forward_a==2'b10) fwd_mem=fwd_mem+1;
                if(dut.u_cpu.forward_b==2'b10) fwd_mem=fwd_mem+1;
                if(dut.u_cpu.forward_a==2'b01) fwd_wb=fwd_wb+1;
                if(dut.u_cpu.forward_b==2'b01) fwd_wb=fwd_wb+1;
                if(dut.u_cpu.shadow_wb_valid && !dut.u_cpu.wb_valid) begin
                    if(dut.u_cpu.forward_a==2'b01) shadow=shadow+1;
                    if(dut.u_cpu.forward_b==2'b01) shadow=shadow+1;
                end
            end
        end
        if(fetch_error_fire || mem_fault_valid || id_unsupported || mdu_div_zero) $fatal(1,"CPU fault");
        if(dut.u_cpu.wb_valid) begin
            if(ri>=n_ret || dut.u_cpu.wb_pc!==ret_gold[ri]) $fatal(1,"Retirement mismatch index=%0d pc=%h",ri,dut.u_cpu.wb_pc);
            $fdisplay(fd,"RETIRE,%08h,00000000,00000000",dut.u_cpu.wb_pc); ri=ri+1; last_ret=cyc;
        end
        if(wb_commit_valid) begin
            if(wi>=n_wb || wb_commit_pc!==wb_pc[wi] || {27'b0,wb_commit_rd}!==wb_a[wi] || wb_commit_data!==wb_b[wi]) $fatal(1,"WB mismatch index=%0d pc=%h rd=%0d data=%h",wi,wb_commit_pc,wb_commit_rd,wb_commit_data);
            $fdisplay(fd,"WB,%08h,%08h,%08h",wb_commit_pc,{27'b0,wb_commit_rd},wb_commit_data); wi=wi+1;
        end
        if(mem_store_commit_valid) begin
            if(si>=n_st || mem_store_commit_pc!==st_pc[si] || mem_store_commit_addr!==st_a[si] || mem_store_commit_data!==st_b[si]) $fatal(1,"Store mismatch index=%0d",si);
            $fdisplay(fd,"STORE,%08h,%08h,%08h",mem_store_commit_pc,mem_store_commit_addr,mem_store_commit_data); si=si+1;
        end
        if(branch_resolve_valid) begin
            if(bi>=n_br || dut.u_cpu.ex_pc!==br_pc[bi] || {31'b0,branch_redirect}!==br_a[bi] || branch_redirect_pc!==br_b[bi]) $fatal(1,"Branch mismatch index=%0d pc=%h taken=%b target=%h",bi,dut.u_cpu.ex_pc,branch_redirect,branch_redirect_pc);
            $fdisplay(fd,"BR,%08h,%08h,%08h",dut.u_cpu.ex_pc,{31'b0,branch_redirect},branch_redirect_pc); bi=bi+1;
        end
        if(mdu_start_fire) ms=ms+1;
        if(mdu_result_fire) begin if(!mdu_done) $fatal(1,"MDU result without done"); mr=mr+1; end
        if(dmem_req_fire) begin if(dm_out) $fatal(1,"Overlapping DMEM request"); dm_out=1; dq=dq+1; end
        if(dmem_resp_fire) begin if(!dm_out) $fatal(1,"Unexpected DMEM response"); dm_out=0; dr=dr+1; end
    end
endmodule
