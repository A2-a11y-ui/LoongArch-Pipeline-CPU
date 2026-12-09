`timescale 1ns/1ps
// SID 2024218356, 356 / 113. Direct IF ready/valid stress; no cache model.
// Source follows redirect and never forces internal DUT signals.
module tb_a_compare_branch_stream;
    localparam integer N_WB=15, N_BR=8, N_MEM=4, N_ST=1;
    localparam [31:0] BASE=32'h00001000, LAST=32'h00001074;
    reg clk=0, rst=1, src_active=1;
    always #5 clk=~clk;
    reg [31:0] src_pc=BASE;
    reg [31:0] if_inst;
    wire if_ready, br_valid, redirect, wb_valid, st_valid, load_use, unsupported, raw;
    wire mem_stall, req_fire, resp_fire, fault, mdu_start, mdu_busy, mdu_done, mdu_result, mdu_zero;
    wire [31:0] target, wb_pc, wb_data, st_pc, st_addr, st_data;
    wire [4:0] wb_rd;
    always @(*) begin
        case(src_pc)
            32'h00001000: if_inst=32'h02810001; // ADDI.W 1, 0, 64
            32'h00001004: if_inst=32'h02859002; // ADDI.W 2, 0, 356
            32'h00001008: if_inst=32'h0281c403; // ADDI.W 3, 0, 113
            32'h0000100c: if_inst=32'h02ba7004; // ADDI.W 4, 0, -356
            32'h00001010: if_inst=32'h29800022; // ST.W 2, 1, 0
            32'h00001014: if_inst=32'h64000843; // BGE 2, 3, 8
            32'h00001018: if_inst=32'h29000023; // ST.B 3, 1, 0
            32'h0000101c: if_inst=32'h02ba7005; // ADDI.W 5, 0, -356
            32'h00001020: if_inst=32'h0281c406; // ADDI.W 6, 0, 113
            32'h00001024: if_inst=32'h600008a6; // BLT 5, 6, 8
            32'h00001028: if_inst=32'h29400823; // ST.H 3, 1, 2
            32'h0000102c: if_inst=32'h02859009; // ADDI.W 9, 0, 356
            32'h00001030: if_inst=32'h0281c40b; // ADDI.W 11, 0, 113
            32'h00001034: if_inst=32'h68000969; // BLTU 11, 9, 8
            32'h00001038: if_inst=32'h29800023; // ST.W 3, 1, 0
            32'h0000103c: if_inst=32'h02ba700c; // ADDI.W 12, 0, -356
            32'h00001040: if_inst=32'h6c000983; // BGEU 12, 3, 8
            32'h00001044: if_inst=32'h0285901e; // ADDI.W 30, 0, 356
            32'h00001048: if_inst=32'h28800028; // LD.W 8, 1, 0
            32'h0000104c: if_inst=32'h64000903; // BGE 8, 3, 8
            32'h00001050: if_inst=32'h29000023; // ST.B 3, 1, 0
            32'h00001054: if_inst=32'h2880002a; // LD.W 10, 1, 0
            32'h00001058: if_inst=32'h6800086a; // BLTU 3, 10, 8
            32'h0000105c: if_inst=32'h29400823; // ST.H 3, 1, 2
            32'h00001060: if_inst=32'h64000883; // BGE 4, 3, 8
            32'h00001064: if_inst=32'h0281c414; // ADDI.W 20, 0, 113
            32'h00001068: if_inst=32'h60000864; // BLT 3, 4, 8
            32'h0000106c: if_inst=32'h02859015; // ADDI.W 21, 0, 356
            32'h00001070: if_inst=32'h28800036; // LD.W 22, 1, 0
            32'h00001074: if_inst=32'h0285901f; // ADDI.W 31, 0, 356
            default: if_inst=32'hffffffff;
        endcase
    end
    pipeline_cpu_core_v08_mdu_datapath #(
        .DMEM_READ_LATENCY(8), .DMEM_WRITE_LATENCY(9), .DMEM_WORDS(64)
    ) dut (
        .clk(clk), .rst(rst), .if_valid(src_active), .if_pc(src_pc), .if_inst(if_inst), .if_ready(if_ready),
        .branch_resolve_valid(br_valid), .branch_redirect(redirect), .branch_redirect_pc(target),
        .wb_commit_valid(wb_valid), .wb_commit_pc(wb_pc), .wb_commit_rd(wb_rd), .wb_commit_data(wb_data),
        .mem_store_commit_valid(st_valid), .mem_store_commit_pc(st_pc), .mem_store_commit_addr(st_addr), .mem_store_commit_data(st_data),
        .load_use_stall(load_use), .id_unsupported(unsupported), .id_raw_hazard(raw),
        .mem_stall(mem_stall), .dmem_req_fire(req_fire), .dmem_resp_fire(resp_fire),
        .mem_fault_valid(fault), .mem_fault_pc(), .mem_fault_addr(), .mem_fault_store(),
        .mdu_start_fire(mdu_start), .mdu_busy(mdu_busy), .mdu_done(mdu_done),
        .mdu_result_fire(mdu_result), .mdu_div_zero(mdu_zero)
    );
    always @(posedge clk) begin
        if (rst) begin src_pc<=BASE; src_active<=1; end
        else if (redirect) begin src_pc<=target; src_active<=1; end
        else if (src_active && if_ready) begin
            if (src_pc==LAST) src_active<=0;
            else src_pc<=src_pc+4;
        end
    end
    reg [31:0] wp[0:N_WB-1], wd[0:N_WB-1], bp[0:N_BR-1], ba[0:N_BR-1], bb[0:N_BR-1], bt[0:N_BR-1];
    reg [4:0] wr[0:N_WB-1];
    reg [3:0] bk[0:N_BR-1];
    reg taken[0:N_BR-1];
    reg [31:0] mp[0:N_MEM-1], ma[0:N_MEM-1];
    reg mw[0:N_MEM-1];
    reg [31:0] final_reg[0:31];
    integer w=0, b=0, s=0, q=0, p=0, redirects=0, errors=0, cycles=0, drain=0, i;
    integer dual_ab=0, dual_ba=0, bubble_a=0, bubble_b=0, stall_branch=0;
    integer flush_byte=0, flush_half=0, flush_word=0, flush_wb=0, flush_verified=0;
    reg check_flush=0, check_bubble=0, outstanding=0;
    reg [31:0] held_id_pc;
    integer fd;
    task fail;
        input [8*160-1:0] msg;
        begin errors=errors+1; $display("FAIL cycle=%0d %0s",cycles,msg); end
    endtask
    initial begin
        for(i=0;i<32;i=i+1) final_reg[i]=0;
        wp[0]=32'h00001000; wr[0]=5'd1; wd[0]=32'h00000040;
        wp[1]=32'h00001004; wr[1]=5'd2; wd[1]=32'h00000164;
        wp[2]=32'h00001008; wr[2]=5'd3; wd[2]=32'h00000071;
        wp[3]=32'h0000100c; wr[3]=5'd4; wd[3]=32'hfffffe9c;
        wp[4]=32'h0000101c; wr[4]=5'd5; wd[4]=32'hfffffe9c;
        wp[5]=32'h00001020; wr[5]=5'd6; wd[5]=32'h00000071;
        wp[6]=32'h0000102c; wr[6]=5'd9; wd[6]=32'h00000164;
        wp[7]=32'h00001030; wr[7]=5'd11; wd[7]=32'h00000071;
        wp[8]=32'h0000103c; wr[8]=5'd12; wd[8]=32'hfffffe9c;
        wp[9]=32'h00001048; wr[9]=5'd8; wd[9]=32'h00000164;
        wp[10]=32'h00001054; wr[10]=5'd10; wd[10]=32'h00000164;
        wp[11]=32'h00001064; wr[11]=5'd20; wd[11]=32'h00000071;
        wp[12]=32'h0000106c; wr[12]=5'd21; wd[12]=32'h00000164;
        wp[13]=32'h00001070; wr[13]=5'd22; wd[13]=32'h00000164;
        wp[14]=32'h00001074; wr[14]=5'd31; wd[14]=32'h00000164;
        bp[0]=32'h00001014; bk[0]=4'd7; ba[0]=32'h00000164; bb[0]=32'h00000071; taken[0]=1'b1; bt[0]=32'h0000101c;
        bp[1]=32'h00001024; bk[1]=4'd6; ba[1]=32'hfffffe9c; bb[1]=32'h00000071; taken[1]=1'b1; bt[1]=32'h0000102c;
        bp[2]=32'h00001034; bk[2]=4'd8; ba[2]=32'h00000071; bb[2]=32'h00000164; taken[2]=1'b1; bt[2]=32'h0000103c;
        bp[3]=32'h00001040; bk[3]=4'd9; ba[3]=32'hfffffe9c; bb[3]=32'h00000071; taken[3]=1'b1; bt[3]=32'h00001048;
        bp[4]=32'h0000104c; bk[4]=4'd7; ba[4]=32'h00000164; bb[4]=32'h00000071; taken[4]=1'b1; bt[4]=32'h00001054;
        bp[5]=32'h00001058; bk[5]=4'd8; ba[5]=32'h00000071; bb[5]=32'h00000164; taken[5]=1'b1; bt[5]=32'h00001060;
        bp[6]=32'h00001060; bk[6]=4'd7; ba[6]=32'hfffffe9c; bb[6]=32'h00000071; taken[6]=1'b0; bt[6]=32'h00000000;
        bp[7]=32'h00001068; bk[7]=4'd6; ba[7]=32'h00000071; bb[7]=32'hfffffe9c; taken[7]=1'b0; bt[7]=32'h00000000;
        mp[0]=32'h00001010; ma[0]=32'h00000040; mw[0]=1'b1;
        mp[1]=32'h00001048; ma[1]=32'h00000040; mw[1]=1'b0;
        mp[2]=32'h00001054; ma[2]=32'h00000040; mw[2]=1'b0;
        mp[3]=32'h00001070; ma[3]=32'h00000040; mw[3]=1'b0;
        final_reg[1]=32'h00000040;
        final_reg[2]=32'h00000164;
        final_reg[3]=32'h00000071;
        final_reg[4]=32'hfffffe9c;
        final_reg[5]=32'hfffffe9c;
        final_reg[6]=32'h00000071;
        final_reg[8]=32'h00000164;
        final_reg[9]=32'h00000164;
        final_reg[10]=32'h00000164;
        final_reg[11]=32'h00000071;
        final_reg[12]=32'hfffffe9c;
        final_reg[20]=32'h00000071;
        final_reg[21]=32'h00000164;
        final_reg[22]=32'h00000164;
        final_reg[31]=32'h00000164;
        fd=$fopen("branch_stream_events.csv","w");
        if(fd==0) $fatal(1,"cannot open branch_stream_events.csv");
        $fdisplay(fd,"cycle,event,pc,a,b,c");
        repeat(4) @(negedge clk);
        rst=0;
    end
    // Check actual state after the edge that was observed by the monitor.
    always @(negedge clk) if (!rst) begin
        if(check_flush) begin
            if (dut.id_valid !== 1'b0 || dut.ex_valid !== 1'b0) fail("redirect did not invalidate both younger stages");
            else flush_verified=flush_verified+1;
        end
        if(check_bubble) begin
            if(dut.ex_valid !== 1'b0 || dut.id_valid !== 1'b1 || dut.id_pc !== held_id_pc)
                fail("load-use bubble or IF/ID hold incorrect");
        end
    end
    always @(posedge clk) if(!rst) begin
        cycles=cycles+1;
        check_flush=0; check_bubble=0;
        if ((^{br_valid,redirect,wb_valid,st_valid,req_fire,resp_fire,if_ready,load_use,mem_stall,fault,unsupported}) === 1'bx)
            fail("unknown control signal");
        if(fault || unsupported || mdu_start || mdu_result || mdu_zero) fail("unexpected fault, unsupported or MDU event");
        if(mem_stall && if_ready) fail("IF ready during MEM stall");
        if(dut.ex_valid && dut.ex_pc==32'h00001014 && mem_stall) begin
            stall_branch=stall_branch+1;
            if(br_valid !== 0 || redirect !== 0) fail("branch resolved before older MEM completed");
        end
        if(dut.bubble_idex_req && !dut.front_stall && !redirect) begin
            check_bubble=1; held_id_pc=dut.id_pc;
            if(load_use !== 1 || dut.id_valid !== 1 || dut.ex_valid !== 1 || dut.ex_mem_read !== 1)
                fail("effective bubble without true load dependency");
            case(dut.id_pc)
                32'h0000104c: begin
                    bubble_a=bubble_a+1;
                    if(dut.ex_pc !== 32'h00001048 || dut.ex_rd_addr !== 5'd8) fail("wrong load-use A producer");
                end
                32'h00001058: begin
                    bubble_b=bubble_b+1;
                    if(dut.ex_pc !== 32'h00001054 || dut.ex_rd_addr !== 5'd10) fail("wrong load-use B producer");
                end
                default: fail("unexpected effective load-use bubble");
            endcase
            $display("COVER LOAD_USE_BUBBLE id=%08h ex=%08h",dut.id_pc,dut.ex_pc);
            $fdisplay(fd,"%0d,BUBBLE,%08h,%08h,0,0",cycles,dut.id_pc,dut.ex_pc);
        end
        if(br_valid) begin
            if(b>=N_BR) fail("extra branch resolve");
            else begin
                if(dut.ex_pc !== bp[b] || dut.ex_branch_type !== bk[b] || dut.ex_forwarded_a !== ba[b] || dut.ex_forwarded_b !== bb[b] || redirect !== taken[b] || target !== bt[b])
                    fail("branch PC/type/operands/taken/target mismatch");
                $display("BR[%0d] pc=%08h type=%0d a=%08h b=%08h fwd=%b/%b taken=%b target=%08h",b,dut.ex_pc,dut.ex_branch_type,dut.ex_forwarded_a,dut.ex_forwarded_b,dut.forward_a,dut.forward_b,redirect,target);
                if(dut.ex_pc==32'h00001024) begin
                    if(dut.forward_a===2'b01 && dut.forward_b===2'b10 && dut.wb_valid===1 && dut.mem_valid===1 && dut.wb_rd_addr===5'd5 && dut.mem_rd_addr===5'd6) dual_ab=dual_ab+1;
                    else fail("BLT did not use real WB-A/MEM-B forwarding");
                end
                if(dut.ex_pc==32'h00001034) begin
                    if(dut.forward_a===2'b10 && dut.forward_b===2'b01 && dut.wb_valid===1 && dut.mem_valid===1 && dut.mem_rd_addr===5'd11 && dut.wb_rd_addr===5'd9) dual_ba=dual_ba+1;
                    else fail("BLTU did not use real MEM-A/WB-B forwarding");
                end
            end
            $fdisplay(fd,"%0d,BR,%08h,%b,%08h,%b%b",cycles,dut.ex_pc,redirect,target,dut.forward_a,dut.forward_b);
            b=b+1;
        end
        if(redirect) begin
            redirects=redirects+1; check_flush=1;
            if(br_valid !== 1 || dut.id_valid !== 1 || dut.id_pc !== dut.ex_pc+4)
                fail("redirect without valid fall-through in IF/ID");
            else begin
                case(dut.id_inst & 32'hffc00000)
                    32'h29000000: flush_byte=flush_byte+1;
                    32'h29400000: flush_half=flush_half+1;
                    32'h29800000: flush_word=flush_word+1;
                    32'h02800000: flush_wb=flush_wb+1;
                    default: fail("unexpected younger instruction on redirect");
                endcase
                $display("COVER FLUSH id_pc=%08h inst=%08h target=%08h",dut.id_pc,dut.id_inst,target);
                $fdisplay(fd,"%0d,FLUSH,%08h,%08h,%08h,0",cycles,dut.id_pc,dut.id_inst,target);
            end
        end
        if(wb_valid) begin
            if(w>=N_WB) fail("extra WB");
            else if(wb_pc !== wp[w] || wb_rd !== wr[w] || wb_data !== wd[w]) fail("WB scoreboard mismatch");
            $fdisplay(fd,"%0d,WB,%08h,%0d,%08h,0",cycles,wb_pc,wb_rd,wb_data); w=w+1;
        end
        if(st_valid) begin
            if(s!=0 || st_pc !== 32'h00001010 || st_addr !== 32'd64 || st_data !== 32'd356) fail("unexpected STORE commit");
            $fdisplay(fd,"%0d,STORE,%08h,%08h,%08h,0",cycles,st_pc,st_addr,st_data); s=s+1;
        end
        if(req_fire) begin
            if(outstanding) fail("overlapping memory requests");
            if(q>=N_MEM) fail("extra memory request");
            else if(dut.mem_pc !== mp[q] || dut.mem_alu_result !== ma[q] || dut.mem_mem_write !== mw[q]) fail("memory request PC/address/direction mismatch");
            $fdisplay(fd,"%0d,REQ,%08h,%08h,%b,0",cycles,dut.mem_pc,dut.mem_alu_result,dut.mem_mem_write);
            q=q+1; outstanding=1;
        end
        if(resp_fire) begin
            if(!outstanding) fail("response without request");
            if(p>=N_MEM) fail("extra memory response");
            else if(dut.mem_pc !== mp[p] || dut.mem_alu_result !== ma[p] || dut.mem_mem_write !== mw[p]) fail("memory response PC/address/direction mismatch");
            $fdisplay(fd,"%0d,RESP,%08h,%08h,%b,0",cycles,dut.mem_pc,dut.mem_alu_result,dut.mem_mem_write);
            p=p+1; outstanding=0;
        end
        if(!src_active && !dut.id_valid && !dut.ex_valid && !dut.mem_valid && !dut.wb_valid && !outstanding) drain=drain+1;
        else drain=0;
        if(cycles>2000) $fatal(1,"compare branch stream timeout");
        if(drain==20) begin
            if(w!=N_WB || b!=N_BR || redirects!=6 || s!=N_ST || q!=N_MEM || p!=N_MEM) fail("final event counts mismatch");
            if(dual_ab!=1 || dual_ba!=1 || bubble_a!=1 || bubble_b!=1 || stall_branch==0) fail("required forwarding/interlock/MEM overlap missing");
            if(flush_byte!=2 || flush_half!=2 || flush_word!=1 || flush_wb!=1 || flush_verified!=6) fail("required real flush coverage missing");
            for(i=0;i<32;i=i+1) if(dut.u_regfile.regs[i] !== final_reg[i]) begin
                $display("REG r%0d got=%08h expected=%08h",i,dut.u_regfile.regs[i],final_reg[i]); fail("final register mismatch");
            end
            $display("BRANCH STREAM RESULT BR=%0d/%0d REDIRECT=%0d/6 WB=%0d/%0d STORE=%0d/%0d REQ=%0d/%0d RESP=%0d/%0d ERRORS=%0d",b,N_BR,redirects,w,N_WB,s,N_ST,q,N_MEM,p,N_MEM,errors);
            $display("COVER DUAL_WB_MEM=%0d DUAL_MEM_WB=%0d BUBBLE_A=%0d BUBBLE_B=%0d MEM_BRANCH_WAIT=%0d FLUSH_B=%0d FLUSH_H=%0d FLUSH_W=%0d FLUSH_WB=%0d FLUSH_VERIFIED=%0d",dual_ab,dual_ba,bubble_a,bubble_b,stall_branch,flush_byte,flush_half,flush_word,flush_wb,flush_verified);
            $fclose(fd);
            if(errors!=0) $fatal(1,"COMPARE BRANCH STREAM FAIL");
            else begin $display("ALL TESTS PASSED (compare branch direct IF stream)"); $finish; end
        end
    end
endmodule
