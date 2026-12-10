`timescale 1ns/1ps
// Real ISA45 CPU; no forcing register state, no Mock B.
module tb_a25_v2_arith #(
    parameter integer CASE_ID=2,
    parameter integer PROGRAM_WORDS=8,
    parameter integer TWO_SOURCE=1
);
    // {PC[31:0], instruction[31:0], rd[7:0], data[31:0]}; generated
    // from the independent reviewed golden.csv, NOT from DUT output.
    reg [103:0] expected [0:PROGRAM_WORDS-1];
    integer i, reg_idx;
    reg [31:0] final_expected [0:31];
    reg [31:0] target_data;
    wire [31:0] redirect_pc_unused;
    reg clk=0; always #5 clk=~clk;
    reg rst=1, finish=0;
    wire wb, st, fault, fetch_err, unsupported, sticky, done;
    wire branch_valid, redirect, dreq, dresp, mstart, mresult, fetch_fire;
    wire [31:0] pc, data, st_pc, st_addr, st_data;
    wire [4:0] rd;
    wire [31:0] wb_n, st_n, sb_errors;
    wire sb_done, sb_pass;
    integer cycles=0, errors=0, fetch_n=0, fd;
    // Explicit connections for all wrapper observation outputs.
    wire load_use;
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
    integer ex_n=0, dual_priority=0, first_wb_a=0, first_mem_b=0, result_mem_a=0;
    integer last_wb_cycle=0;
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
        .branch_redirect(redirect), .branch_redirect_pc(redirect_pc_unused), .dmem_req_fire(dreq), .dmem_resp_fire(dresp),
        .mdu_start_fire(mstart), .mdu_result_fire(mresult), .if_resp_fire(fetch_fire),
        .load_use_stall(load_use),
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
    task fail(input string msg);
        begin errors=errors+1; $display("ERROR case=%0d cycle=%0d %s", CASE_ID,cycles,msg); end
    endtask
    always @(posedge clk) if (!rst) begin
        cycles=cycles+1;
        if (raw_hazard === 1'b1) raw_accept_cycles=raw_accept_cycles+1;
        else if (raw_hazard !== 1'b0) fail("unknown RAW diagnostic");
        if ({fault,fetch_err,unsupported,sticky,branch_valid,redirect,dreq,dresp,mstart,mresult,load_use} !== 11'b0)
            fail("unexpected control, transaction, or fault");
        // EX acceptance: count real advancing instructions, not a RAW diagnostic.
        if (dut.u_cpu.ex_valid === 1'b1 && dut.u_cpu.front_stall === 1'b0) begin
            if (ex_n>=PROGRAM_WORDS) fail("extra EX advance");
            else if(dut.u_cpu.ex_pc !== expected[ex_n][103:72] ||
                    dut.u_cpu.ex_inst !== expected[ex_n][71:40]) fail("EX PC/instruction mismatch");
            if (ex_n==2) begin
                if(dut.u_cpu.forward_a === 2'b01 && dut.u_cpu.wb_valid === 1'b1 &&
                   dut.u_cpu.wb_reg_write === 1'b1 && dut.u_cpu.wb_rd_addr === 5'd3 &&
                   dut.u_cpu.wb_pc === 32'h1000 && dut.u_cpu.ex_rs1_addr === 5'd3 &&
                   dut.u_cpu.ex_forwarded_a === expected[0][31:0]) first_wb_a=first_wb_a+1;
                if(TWO_SOURCE && dut.u_cpu.forward_b === 2'b10 && dut.u_cpu.mem_valid === 1'b1 &&
                   dut.u_cpu.mem_reg_write === 1'b1 && dut.u_cpu.mem_rd_addr === 5'd4 &&
                   dut.u_cpu.mem_pc === 32'h1004 && dut.u_cpu.ex_rs2_addr === 5'd4 &&
                   dut.u_cpu.ex_forwarded_b === expected[1][31:0]) first_mem_b=first_mem_b+1;
            end
            if (ex_n==6) begin
                // Both older producers write r3; newer EX/MEM must win.
                if(dut.u_cpu.mem_valid === 1'b1 && dut.u_cpu.mem_reg_write === 1'b1 &&
                   dut.u_cpu.mem_rd_addr === 5'd3 && dut.u_cpu.mem_pc === 32'h1014 &&
                   dut.u_cpu.wb_valid === 1'b1 && dut.u_cpu.wb_reg_write === 1'b1 &&
                   dut.u_cpu.wb_rd_addr === 5'd3 && dut.u_cpu.wb_pc === 32'h1010 &&
                   dut.u_cpu.ex_rs1_addr === 5'd3 && dut.u_cpu.forward_a === 2'b10 &&
                   dut.u_cpu.exmem_forward_data === expected[5][31:0] &&
                   dut.u_cpu.wb_data === expected[4][31:0] &&
                   dut.u_cpu.ex_forwarded_a === expected[5][31:0]) dual_priority=dual_priority+1;
            end
            if(ex_n==7 && dut.u_cpu.forward_a === 2'b10 &&
               dut.u_cpu.mem_valid === 1'b1 && dut.u_cpu.mem_reg_write === 1'b1 &&
               dut.u_cpu.mem_rd_addr === 5'd5 && dut.u_cpu.mem_pc === 32'h1018 &&
               dut.u_cpu.ex_rs1_addr === 5'd5 && dut.u_cpu.ex_forwarded_a === expected[6][31:0])
                result_mem_a=result_mem_a+1;
            $display("A25 V2 EX PC=%08h A=%08h B=%08h SEL_A=%0d SEL_B=%0d CYCLE=%0d",dut.u_cpu.ex_pc,dut.u_cpu.ex_forwarded_a,dut.u_cpu.ex_forwarded_b,dut.u_cpu.forward_a,dut.u_cpu.forward_b,cycles);
            ex_n=ex_n+1;
        end
        if (fetch_fire === 1'b1) begin
            if (fetch_n>=PROGRAM_WORDS) fail("extra fetch");
            else if (dut.if_pc !== expected[fetch_n][103:72] ||
                     dut.if_inst !== expected[fetch_n][71:40]) fail("fetch PC/instruction mismatch");
            fetch_n=fetch_n+1;
        end else if(fetch_fire !== 1'b0) fail("unknown fetch valid");
        if(wb === 1'b1) begin
            last_wb_cycle=cycles;
            $display("WB pc=%08h rd=%0d data=%08h cycle=%0d",pc,rd,data,cycles);
            $fdisplay(fd,"WB,%0d,%08h,%0d,%08h",cycles,pc,rd,data);
        end
        if(st === 1'b1) $fdisplay(fd,"STORE,%0d,%08h,NA,%08h",cycles,st_pc,st_data);
    end
    initial begin
        fd=$fopen("events.csv","w");
        if(!fd) $fatal(1,"cannot open events CSV");
        $fdisplay(fd,"event,cycle,pc,rd,data");
        if(PROGRAM_WORDS!=8 || (TWO_SOURCE!=0 && TWO_SOURCE!=1)) $fatal(1,"unsupported program length");
        $readmemh("expected.hex", expected);
        #1;
        sb.clear_expectations();
        for (i=0;i<32;i=i+1) final_expected[i]=0;
        for (i=0;i<PROGRAM_WORDS;i=i+1) begin
            if ((^expected[i]) === 1'bx || expected[i][103:72] !== (32'h1000+4*i) ||
                expected[i][39:32]==0 || expected[i][39:32]>31 ||
                dut.u_imem.rom[i] !== expected[i][71:40]) $fatal(1,"ROM/reference mismatch at %0d",i);
            sb.expect_wb(expected[i][103:72],expected[i][36:32],expected[i][31:0]);
            final_expected[expected[i][36:32]]=expected[i][31:0];
        end
        for(i=PROGRAM_WORDS;i<8;i=i+1)
            if(dut.u_imem.rom[i] !== 32'h02800000) $fatal(1,"invalid ROM padding");
        repeat(4) @(negedge clk); rst=0;
        while(done !== 1'b1 && cycles<2000) @(negedge clk);
        if(done !== 1'b1) fail("program_done timeout");
        finish=1; @(negedge clk); finish=0;
        // Also catch commits after final settlement.
        repeat(20) @(negedge clk);
        if(fetch_n!=PROGRAM_WORDS || dut.pc_req_addr !== (32'h1000+4*PROGRAM_WORDS)) fail("incorrect program endpoint");
        for(reg_idx=0;reg_idx<32;reg_idx=reg_idx+1)
            if(dut.u_cpu.u_regfile.regs[reg_idx] !== final_expected[reg_idx]) begin
                $display("REG mismatch r%0d got=%08h expected=%08h",reg_idx,dut.u_cpu.u_regfile.regs[reg_idx],final_expected[reg_idx]);
                fail("final register mismatch");
            end
        target_data = dut.u_cpu.u_regfile.regs[expected[PROGRAM_WORDS-1][36:32]];
        $display("A25 V2 OBS CASE=%0d RAW_ACCEPT_CYCLES=%0d", CASE_ID, raw_accept_cycles);
        if(ex_n!=8 || last_wb_cycle<=0) fail("EX advance count or last WB cycle");
        if(OPTIMIZED && (first_wb_a!=1 || first_mem_b!=TWO_SOURCE || dual_priority!=1 || result_mem_a!=1))
            fail("required physical forwarding coverage missing");
        $display("A25 V2 COVER CASE=%0d OPT=%0d EX=%0d WB_A=%0d MEM_B=%0d DUAL=%0d RESULT_MEM=%0d LAST_WB=%0d",CASE_ID,OPTIMIZED,ex_n,first_wb_a,first_mem_b,dual_priority,result_mem_a,last_wb_cycle);
        $fclose(fd);
        $display("A25 V2 CASE=%0d RESULT WB=%0d/%0d STORE=%0d/0 FETCH=%0d/%0d TARGET=%08h SB_ERRORS=%0d OTHER_ERRORS=%0d",CASE_ID,wb_n,PROGRAM_WORDS,st_n,fetch_n,PROGRAM_WORDS,target_data,sb_errors,errors);
        if(sb_done !== 1'b1 || sb_pass !== 1'b1 || wb_n !== PROGRAM_WORDS || st_n !== 32'd0 || sb_errors !== 32'd0 || errors!=0 || done !== 1'b1 || sticky !== 1'b0)
            $fatal(1,"A25 V2 CASE FAILED");
        $display("A25 V2 CASE=%0d VERIFIED PASS",CASE_ID); $finish;
    end
    initial begin #100000; $fatal(1,"watchdog"); end
endmodule
