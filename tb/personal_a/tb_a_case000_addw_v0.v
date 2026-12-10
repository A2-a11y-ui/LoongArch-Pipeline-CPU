`timescale 1ns/1ps
// Real ISA45 CPU; no forcing register state, no Mock B.
module tb_a_case000_addw_v0;
    reg clk=0; always #5 clk=~clk;
    reg rst=1, finish=0;
    wire wb, st, fault, fetch_err, unsupported, sticky, done;
    wire branch_valid, redirect, dreq, dresp, mstart, mresult, fetch_fire;
    wire [31:0] pc, data, st_pc, st_addr, st_data;
    wire [4:0] rd;
    wire [31:0] wb_n, st_n, sb_errors;
    wire sb_done, sb_pass;
    integer cycles=0, errors=0, fetch_n=0, fd;
    pipeline_cpu_fpga #(.PC_BASE(32'h1000), .PROGRAM_WORDS(3),
        .IMEM_FILE("a_case000_addw_v0.mem"), .DMEM_READ_LATENCY(8),
        .DMEM_WRITE_LATENCY(11), .DMEM_WORDS(256)) dut (
        .clk(clk), .rst(rst), .wb_commit_valid(wb), .wb_commit_pc(pc),
        .wb_commit_rd(rd), .wb_commit_data(data), .mem_store_commit_valid(st),
        .mem_store_commit_pc(st_pc), .mem_store_commit_addr(st_addr),
        .mem_store_commit_data(st_data), .mem_fault_valid(fault),
        .fetch_error_fire(fetch_err), .id_unsupported(unsupported),
        .fault_sticky(sticky), .program_done(done), .branch_resolve_valid(branch_valid),
        .branch_redirect(redirect), .dmem_req_fire(dreq), .dmem_resp_fire(dresp),
        .mdu_start_fire(mstart), .mdu_result_fire(mresult), .if_resp_fire(fetch_fire));
    v09_commit_scoreboard sb(.clk(clk), .sb_rst(rst), .wb_commit_valid(wb),
        .wb_commit_pc(pc), .wb_commit_rd(rd), .wb_commit_data(data),
        .store_commit_valid(st), .store_commit_pc(st_pc), .store_commit_addr(st_addr),
        .store_commit_data(st_data), .check_finish(finish), .wb_count(wb_n),
        .store_count(st_n), .error_count(sb_errors), .check_done(sb_done), .check_pass(sb_pass));
    task fail(input string msg);
        begin errors=errors+1; $display("ERROR case000 cycle=%0d %s", cycles,msg); end
    endtask
    always @(posedge clk) if (!rst) begin
        cycles=cycles+1;
        if ({fault,fetch_err,unsupported,sticky,branch_valid,redirect,dreq,dresp,mstart,mresult} !== 10'b0)
            fail("unexpected control, transaction, or fault");
        if (fetch_fire === 1'b1) begin
            if (fetch_n>=3 || dut.if_pc !== (32'h1000+4*fetch_n)) fail("unexpected fetch PC/count");
            case(fetch_n)
                0: if(dut.if_inst !== 32'h02859003) fail("fetch word 0");
                1: if(dut.if_inst !== 32'h0281c404) fail("fetch word 1");
                2: if(dut.if_inst !== 32'h00101065) fail("fetch word 2");
                default: fail("extra fetch");
            endcase
            fetch_n=fetch_n+1;
        end else if(fetch_fire !== 1'b0) fail("unknown fetch valid");
        if(wb === 1'b1) begin
            $display("WB pc=%08h rd=%0d data=%08h cycle=%0d",pc,rd,data,cycles);
            $fdisplay(fd,"WB,%0d,%08h,%0d,%08h",cycles,pc,rd,data);
        end
        if(st === 1'b1) $fdisplay(fd,"STORE,%0d,%08h,NA,%08h",cycles,st_pc,st_data);
    end
    initial begin
        fd=$fopen("a_case000_events.csv","w");
        if(!fd) $fatal(1,"cannot open events CSV");
        $fdisplay(fd,"event,cycle,pc,rd,data");
        #1;
        if(dut.u_imem.rom[0] !== 32'h02859003 || dut.u_imem.rom[1] !== 32'h0281c404 ||
           dut.u_imem.rom[2] !== 32'h00101065 || dut.u_imem.rom[3] !== 32'h02800000)
            $fatal(1,"ROM mismatch");
        sb.clear_expectations();
        sb.expect_wb(32'h1000,5'd3,32'h164);
        sb.expect_wb(32'h1004,5'd4,32'h71);
        sb.expect_wb(32'h1008,5'd5,32'h1d5);
        repeat(4) @(negedge clk); rst=0;
        while(done !== 1'b1 && cycles<2000) @(negedge clk);
        if(done !== 1'b1) fail("program_done timeout");
        finish=1; @(negedge clk); finish=0;
        // Also catch commits after final settlement.
        repeat(20) @(negedge clk);
        if(fetch_n!=3 || dut.pc_req_addr !== 32'h100c) fail("incorrect program endpoint");
        if(dut.u_cpu.u_regfile.regs[3] !== 32'h164 ||
           dut.u_cpu.u_regfile.regs[4] !== 32'h71 ||
           dut.u_cpu.u_regfile.regs[5] !== 32'h1d5) fail("final register mismatch");
        $fclose(fd);
        $display("A CASE000 RESULT WB=%0d/3 STORE=%0d/0 FETCH=%0d/3 R5=%08h SB_ERRORS=%0d OTHER_ERRORS=%0d",wb_n,st_n,fetch_n,dut.u_cpu.u_regfile.regs[5],sb_errors,errors);
        if(sb_done !== 1'b1 || sb_pass !== 1'b1 || wb_n !== 32'd3 || st_n !== 32'd0 || sb_errors !== 32'd0 || errors!=0 || done !== 1'b1 || sticky !== 1'b0)
            $fatal(1,"A CASE000 FAILED");
        $display("A CASE000 VERIFIED PASS"); $finish;
    end
    initial begin #100000; $fatal(1,"watchdog"); end
endmodule
