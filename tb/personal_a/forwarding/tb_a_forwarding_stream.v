`timescale 1ns/1ps
// Direct continuous IF source, identical immutable program and golden events
// for each mode. No forcing of internal DUT signals. SID 2024218356.
module fwd_stream_trial #(
    parameter integer CASE_ID=0,
    parameter integer MODE=1
)(input wire clk, input wire rst, output reg done,
  output integer last_wb_cycle, output integer raw_stalls,
  output integer fwd_mem_ops, output integer fwd_wb_ops);
    localparam integer N=16, NWB=(CASE_ID==2)?15:16;
    localparam integer OFF_STALLS=(CASE_ID==0)?0:((CASE_ID==1)?30:17);
    localparam [31:0] BASE=32'h00001000;
    reg [31:0] program_words [0:N-1];
    reg [31:0] golden_pc [0:N-1], golden_data [0:N-1], golden_reg [0:31];
    reg [4:0] golden_rd [0:N-1];
    integer i;
    initial begin
        for(i=0;i<32;i=i+1) golden_reg[i]=0;
        for(i=0;i<N;i=i+1) begin golden_pc[i]=0; golden_data[i]=0; golden_rd[i]=0; end
        case(CASE_ID)
            0: begin // independent
                program_words[0] = 32'h02859003;
                program_words[1] = 32'h0281c404;
                program_words[2] = 32'h0281c805;
                program_words[3] = 32'h0281cc06;
                program_words[4] = 32'h0281d007;
                program_words[5] = 32'h0281d408;
                program_words[6] = 32'h0281d809;
                program_words[7] = 32'h0281dc0a;
                program_words[8] = 32'h0281e00b;
                program_words[9] = 32'h0281e40c;
                program_words[10] = 32'h0281e80d;
                program_words[11] = 32'h0281ec0e;
                program_words[12] = 32'h0281f00f;
                program_words[13] = 32'h0281f410;
                program_words[14] = 32'h0281f811;
                program_words[15] = 32'h0281fc12;
                golden_pc[0] = 32'h00001000; golden_rd[0] = 5'd3; golden_data[0] = 32'h00000164;
                golden_pc[1] = 32'h00001004; golden_rd[1] = 5'd4; golden_data[1] = 32'h00000071;
                golden_pc[2] = 32'h00001008; golden_rd[2] = 5'd5; golden_data[2] = 32'h00000072;
                golden_pc[3] = 32'h0000100c; golden_rd[3] = 5'd6; golden_data[3] = 32'h00000073;
                golden_pc[4] = 32'h00001010; golden_rd[4] = 5'd7; golden_data[4] = 32'h00000074;
                golden_pc[5] = 32'h00001014; golden_rd[5] = 5'd8; golden_data[5] = 32'h00000075;
                golden_pc[6] = 32'h00001018; golden_rd[6] = 5'd9; golden_data[6] = 32'h00000076;
                golden_pc[7] = 32'h0000101c; golden_rd[7] = 5'd10; golden_data[7] = 32'h00000077;
                golden_pc[8] = 32'h00001020; golden_rd[8] = 5'd11; golden_data[8] = 32'h00000078;
                golden_pc[9] = 32'h00001024; golden_rd[9] = 5'd12; golden_data[9] = 32'h00000079;
                golden_pc[10] = 32'h00001028; golden_rd[10] = 5'd13; golden_data[10] = 32'h0000007a;
                golden_pc[11] = 32'h0000102c; golden_rd[11] = 5'd14; golden_data[11] = 32'h0000007b;
                golden_pc[12] = 32'h00001030; golden_rd[12] = 5'd15; golden_data[12] = 32'h0000007c;
                golden_pc[13] = 32'h00001034; golden_rd[13] = 5'd16; golden_data[13] = 32'h0000007d;
                golden_pc[14] = 32'h00001038; golden_rd[14] = 5'd17; golden_data[14] = 32'h0000007e;
                golden_pc[15] = 32'h0000103c; golden_rd[15] = 5'd18; golden_data[15] = 32'h0000007f;
                golden_reg[3] = 32'h00000164;
                golden_reg[4] = 32'h00000071;
                golden_reg[5] = 32'h00000072;
                golden_reg[6] = 32'h00000073;
                golden_reg[7] = 32'h00000074;
                golden_reg[8] = 32'h00000075;
                golden_reg[9] = 32'h00000076;
                golden_reg[10] = 32'h00000077;
                golden_reg[11] = 32'h00000078;
                golden_reg[12] = 32'h00000079;
                golden_reg[13] = 32'h0000007a;
                golden_reg[14] = 32'h0000007b;
                golden_reg[15] = 32'h0000007c;
                golden_reg[16] = 32'h0000007d;
                golden_reg[17] = 32'h0000007e;
                golden_reg[18] = 32'h0000007f;
            end
            1: begin // raw_chain
                program_words[0] = 32'h02859003;
                program_words[1] = 32'h0281c463;
                program_words[2] = 32'h0281c463;
                program_words[3] = 32'h0281c463;
                program_words[4] = 32'h0281c463;
                program_words[5] = 32'h0281c463;
                program_words[6] = 32'h0281c463;
                program_words[7] = 32'h0281c463;
                program_words[8] = 32'h0281c463;
                program_words[9] = 32'h0281c463;
                program_words[10] = 32'h0281c463;
                program_words[11] = 32'h0281c463;
                program_words[12] = 32'h0281c463;
                program_words[13] = 32'h0281c463;
                program_words[14] = 32'h0281c463;
                program_words[15] = 32'h0281c463;
                golden_pc[0] = 32'h00001000; golden_rd[0] = 5'd3; golden_data[0] = 32'h00000164;
                golden_pc[1] = 32'h00001004; golden_rd[1] = 5'd3; golden_data[1] = 32'h000001d5;
                golden_pc[2] = 32'h00001008; golden_rd[2] = 5'd3; golden_data[2] = 32'h00000246;
                golden_pc[3] = 32'h0000100c; golden_rd[3] = 5'd3; golden_data[3] = 32'h000002b7;
                golden_pc[4] = 32'h00001010; golden_rd[4] = 5'd3; golden_data[4] = 32'h00000328;
                golden_pc[5] = 32'h00001014; golden_rd[5] = 5'd3; golden_data[5] = 32'h00000399;
                golden_pc[6] = 32'h00001018; golden_rd[6] = 5'd3; golden_data[6] = 32'h0000040a;
                golden_pc[7] = 32'h0000101c; golden_rd[7] = 5'd3; golden_data[7] = 32'h0000047b;
                golden_pc[8] = 32'h00001020; golden_rd[8] = 5'd3; golden_data[8] = 32'h000004ec;
                golden_pc[9] = 32'h00001024; golden_rd[9] = 5'd3; golden_data[9] = 32'h0000055d;
                golden_pc[10] = 32'h00001028; golden_rd[10] = 5'd3; golden_data[10] = 32'h000005ce;
                golden_pc[11] = 32'h0000102c; golden_rd[11] = 5'd3; golden_data[11] = 32'h0000063f;
                golden_pc[12] = 32'h00001030; golden_rd[12] = 5'd3; golden_data[12] = 32'h000006b0;
                golden_pc[13] = 32'h00001034; golden_rd[13] = 5'd3; golden_data[13] = 32'h00000721;
                golden_pc[14] = 32'h00001038; golden_rd[14] = 5'd3; golden_data[14] = 32'h00000792;
                golden_pc[15] = 32'h0000103c; golden_rd[15] = 5'd3; golden_data[15] = 32'h00000803;
                golden_reg[3] = 32'h00000803;
            end
            2: begin // mixed
                program_words[0] = 32'h02859003;
                program_words[1] = 32'h0281c404;
                program_words[2] = 32'h00101065;
                program_words[3] = 32'h001110a6;
                program_words[4] = 32'h0281c405;
                program_words[5] = 32'h001018a7;
                program_words[6] = 32'h028004e0;
                program_words[7] = 32'h02801408;
                program_words[8] = 32'h02801c09;
                program_words[9] = 32'h0280240a;
                program_words[10] = 32'h0010250b;
                program_words[11] = 32'h00102d6c;
                program_words[12] = 32'h02802c0d;
                program_words[13] = 32'h02bffdad;
                program_words[14] = 32'h001035ae;
                program_words[15] = 32'h001131cf;
                golden_pc[0] = 32'h00001000; golden_rd[0] = 5'd3; golden_data[0] = 32'h00000164;
                golden_pc[1] = 32'h00001004; golden_rd[1] = 5'd4; golden_data[1] = 32'h00000071;
                golden_pc[2] = 32'h00001008; golden_rd[2] = 5'd5; golden_data[2] = 32'h000001d5;
                golden_pc[3] = 32'h0000100c; golden_rd[3] = 5'd6; golden_data[3] = 32'h00000164;
                golden_pc[4] = 32'h00001010; golden_rd[4] = 5'd5; golden_data[4] = 32'h00000071;
                golden_pc[5] = 32'h00001014; golden_rd[5] = 5'd7; golden_data[5] = 32'h000001d5;
                golden_pc[6] = 32'h0000101c; golden_rd[6] = 5'd8; golden_data[6] = 32'h00000005;
                golden_pc[7] = 32'h00001020; golden_rd[7] = 5'd9; golden_data[7] = 32'h00000007;
                golden_pc[8] = 32'h00001024; golden_rd[8] = 5'd10; golden_data[8] = 32'h00000009;
                golden_pc[9] = 32'h00001028; golden_rd[9] = 5'd11; golden_data[9] = 32'h0000000c;
                golden_pc[10] = 32'h0000102c; golden_rd[10] = 5'd12; golden_data[10] = 32'h00000018;
                golden_pc[11] = 32'h00001030; golden_rd[11] = 5'd13; golden_data[11] = 32'h0000000b;
                golden_pc[12] = 32'h00001034; golden_rd[12] = 5'd13; golden_data[12] = 32'h0000000a;
                golden_pc[13] = 32'h00001038; golden_rd[13] = 5'd14; golden_data[13] = 32'h00000014;
                golden_pc[14] = 32'h0000103c; golden_rd[14] = 5'd15; golden_data[14] = 32'hfffffffc;
                golden_reg[3] = 32'h00000164;
                golden_reg[4] = 32'h00000071;
                golden_reg[5] = 32'h00000071;
                golden_reg[6] = 32'h00000164;
                golden_reg[7] = 32'h000001d5;
                golden_reg[8] = 32'h00000005;
                golden_reg[9] = 32'h00000007;
                golden_reg[10] = 32'h00000009;
                golden_reg[11] = 32'h0000000c;
                golden_reg[12] = 32'h00000018;
                golden_reg[13] = 32'h0000000a;
                golden_reg[14] = 32'h00000014;
                golden_reg[15] = 32'hfffffffc;
            end
            default: $fatal(1,"invalid CASE_ID");
        endcase
    end
    integer src_idx;
    wire if_valid = !rst && (src_idx<N);
    wire [31:0] if_pc = BASE + 4*src_idx;
    wire [31:0] if_inst = (src_idx<N) ? program_words[src_idx] : 32'h02800000;
    wire if_ready, br, redirect, wb, store, load_use, unsupported, raw;
    wire mem_stall, req, resp, fault, mstart, mbusy, mdone, mresult, mzero;
    wire [31:0] target, wb_pc, wb_data, st_pc, st_addr, st_data, fault_pc, fault_addr;
    wire [4:0] wb_rd;
    wire fault_store;
    pipeline_cpu_core_v08_mdu_datapath #(
        .DMEM_READ_LATENCY(8), .DMEM_WRITE_LATENCY(9), .DMEM_WORDS(64),
        .ENABLE_EX_FORWARDING(MODE)
    ) dut (
        .clk(clk), .rst(rst), .if_valid(if_valid), .if_pc(if_pc), .if_inst(if_inst), .if_ready(if_ready),
        .branch_resolve_valid(br), .branch_redirect(redirect), .branch_redirect_pc(target),
        .wb_commit_valid(wb), .wb_commit_pc(wb_pc), .wb_commit_rd(wb_rd), .wb_commit_data(wb_data),
        .mem_store_commit_valid(store), .mem_store_commit_pc(st_pc), .mem_store_commit_addr(st_addr), .mem_store_commit_data(st_data),
        .load_use_stall(load_use), .id_unsupported(unsupported), .id_raw_hazard(raw),
        .mem_stall(mem_stall), .dmem_req_fire(req), .dmem_resp_fire(resp),
        .mem_fault_valid(fault), .mem_fault_pc(fault_pc), .mem_fault_addr(fault_addr), .mem_fault_store(fault_store),
        .mdu_start_fire(mstart), .mdu_busy(mbusy), .mdu_done(mdone), .mdu_result_fire(mresult), .mdu_div_zero(mzero)
    );
    always @(posedge clk) begin
        if(rst) src_idx<=0;
        else if(if_valid && if_ready) src_idx<=src_idx+1;
    end
    integer cycles, ex_count, wb_count, drain, k, wb_id_ops;
    integer id_raw_cycles;
    reg bubble_expected;
    reg [31:0] held_id_pc, held_id_inst;
    always @(posedge clk) begin
        if(rst) begin
            cycles=0; ex_count=0; wb_count=0; drain=0; done=0;
            last_wb_cycle=0; raw_stalls=0; fwd_mem_ops=0; fwd_wb_ops=0;
            wb_id_ops=0; id_raw_cycles=0; bubble_expected=0;
            held_id_pc=0; held_id_inst=0;
        end else begin
            cycles=cycles+1;
            if({br,redirect,store,load_use,unsupported,mem_stall,req,resp,fault,mstart,mbusy,mdone,mresult,mzero} !== 14'b0)
                $fatal(1,"unexpected control case=%0d mode=%0d cycle=%0d",CASE_ID,MODE,cycles);
            if((^{if_ready,wb,dut.ex_valid,dut.front_stall,dut.raw_interlock_stall,raw}) === 1'bx)
                $fatal(1,"unknown control");
            if(bubble_expected) begin
                if(dut.ex_valid !== 1'b0 || dut.id_valid !== 1'b1 ||
                   dut.id_pc !== held_id_pc || dut.id_inst !== held_id_inst)
                    $fatal(1,"RAW bubble / IFID hold mismatch");
            end
            bubble_expected=dut.raw_interlock_stall;
            if(dut.raw_interlock_stall) begin
                if(MODE!=0 || if_ready!==1'b0) $fatal(1,"invalid interlock");
                raw_stalls=raw_stalls+1; held_id_pc=dut.id_pc; held_id_inst=dut.id_inst;
            end
            if(raw) id_raw_cycles=id_raw_cycles+1;
            if(dut.id_accept && !dut.front_stall && !dut.raw_interlock_req && !load_use && !redirect) begin
                if(dut.id_rs1_wb_bypass_hit) wb_id_ops=wb_id_ops+1;
                if(dut.id_rs2_wb_bypass_hit) wb_id_ops=wb_id_ops+1;
            end
            if(dut.ex_valid && !dut.front_stall) begin
                if(ex_count>=N) $fatal(1,"extra EX instruction");
                else if(dut.ex_pc !== BASE+4*ex_count || dut.ex_inst !== program_words[ex_count])
                    $fatal(1,"EX sequence mismatch case=%0d mode=%0d index=%0d",CASE_ID,MODE,ex_count);
                ex_count=ex_count+1;
                if((^{dut.forward_a,dut.forward_b})===1'bx) $fatal(1,"unknown forwarding select");
                if(MODE==0 && {dut.forward_a,dut.forward_b}!==4'b0) $fatal(1,"OFF forwarded operand");
                if(dut.forward_a==2'b10) fwd_mem_ops=fwd_mem_ops+1;
                if(dut.forward_b==2'b10) fwd_mem_ops=fwd_mem_ops+1;
                if(dut.forward_a==2'b01) fwd_wb_ops=fwd_wb_ops+1;
                if(dut.forward_b==2'b01) fwd_wb_ops=fwd_wb_ops+1;
            end
            if(wb) begin
                if(wb_count>=NWB) $fatal(1,"extra WB");
                else if(wb_pc!==golden_pc[wb_count] || wb_rd!==golden_rd[wb_count] || wb_data!==golden_data[wb_count])
                    $fatal(1,"WB mismatch case=%0d mode=%0d index=%0d pc=%h rd=%0d data=%h",CASE_ID,MODE,wb_count,wb_pc,wb_rd,wb_data);
                $display("FWD WB CASE=%0d MODE=%0d PC=%08h RD=%0d DATA=%08h CYCLE=%0d",CASE_ID,MODE,wb_pc,wb_rd,wb_data,cycles);
                wb_count=wb_count+1;
                last_wb_cycle=cycles;
            end
            if(wb_count==NWB && !done) begin
                drain=drain+1;
                if(drain==9) begin
                    if(src_idx!=N || ex_count!=N || dut.id_valid!==1'b0 || dut.ex_valid!==1'b0 || dut.mem_valid!==1'b0 || dut.wb_valid!==1'b0)
                        $fatal(1,"pipeline drain / instruction count mismatch");
                    for(k=0;k<32;k=k+1) if(dut.u_regfile.regs[k]!==golden_reg[k]) $fatal(1,"final register mismatch r%0d",k);
                    if(raw_stalls!=((MODE==0)?OFF_STALLS:0)) $fatal(1,"RAW stall count mismatch actual=%0d",raw_stalls);
                    if(last_wb_cycle!=N+4+((MODE==0)?OFF_STALLS:0)) $fatal(1,"cycle count mismatch actual=%0d",last_wb_cycle);
                    if(CASE_ID==0 && (fwd_mem_ops!=0 || fwd_wb_ops!=0)) $fatal(1,"false forwarding");
                    if(CASE_ID==1 && MODE==1 && (fwd_mem_ops!=15 || fwd_wb_ops!=0)) $fatal(1,"chain forwarding count mismatch");
                    if(CASE_ID==2 && MODE==1 && (fwd_mem_ops==0 || fwd_wb_ops==0 || wb_id_ops==0)) $fatal(1,"mixed path coverage missing");
                    $display("FWD RESULT CASE=%0d MODE=%0d INST=%0d WB=%0d CYCLES=%0d RAW_STALL=%0d FWD_MEM_OPS=%0d FWD_WB_OPS=%0d WB_ID_OPS=%0d RAW_DIAG=%0d ERRORS=0",CASE_ID,MODE,ex_count,wb_count,last_wb_cycle,raw_stalls,fwd_mem_ops,fwd_wb_ops,wb_id_ops,id_raw_cycles);
                    done=1;
                end
            end
        end
    end
endmodule

module tb_a_forwarding_stream #(parameter integer CASE_ID=0);
    reg clk=0, rst=1;
    always #5 clk=~clk;
    wire on_done, off_done;
    wire signed [31:0] on_cycles, off_cycles, on_stalls, off_stalls, on_mem, off_mem, on_wb, off_wb;
    fwd_stream_trial #(.CASE_ID(CASE_ID),.MODE(1)) u_on(clk,rst,on_done,on_cycles,on_stalls,on_mem,on_wb);
    fwd_stream_trial #(.CASE_ID(CASE_ID),.MODE(0)) u_off(clk,rst,off_done,off_cycles,off_stalls,off_mem,off_wb);
    initial begin
        repeat(4) @(negedge clk); rst=0;
        wait(on_done && off_done);
        @(negedge clk);
        if((CASE_ID==0 && on_cycles!=off_cycles) || (CASE_ID!=0 && off_cycles<=on_cycles)) $fatal(1,"comparison mismatch");
        $display("FWD STREAM CASE=%0d VERIFIED PASS ON=%0d OFF=%0d SAVED=%0d",CASE_ID,on_cycles,off_cycles,off_cycles-on_cycles);
        $finish;
    end
    initial begin #20000; $fatal(1,"FWD watchdog"); end
endmodule
