`timescale 1ns/1ps
// Stage2: identical direct IF streams, independent architectural golden.
// No force, no RTL edits. Branch source discards canceled wrong-path offer.
module fwd_complex_trial #(parameter integer CASE_ID=3, MODE=1)(
    input wire clk, rst, output reg done
);
    localparam [31:0] BASE=32'h1000;
    localparam integer N=(CASE_ID==5)?9:10;
    localparam integer NX=(CASE_ID==4)?8:N;
    localparam integer NW=(CASE_ID==3)?8:((CASE_ID==4)?5:9);
    localparam integer NM=(CASE_ID==3)?4:0, NS=(CASE_ID==3)?2:0;
    localparam integer NB=(CASE_ID==4)?3:0, NR=(CASE_ID==4)?2:0;
    localparam integer ND=(CASE_ID==5)?4:0;
    reg [31:0] rom[0:15], ex_pc_gold[0:15], wb_pc_gold[0:15], wb_data_gold[0:15], reg_gold[0:31];
    reg [4:0] wb_rd_gold[0:15];
    reg [31:0] mem_pc_gold[0:3], mem_addr_gold[0:3], mem_data_gold[0:3];
    reg mem_write_gold[0:3];
    reg [31:0] br_pc_gold[0:3], br_target_gold[0:3];
    reg br_taken_gold[0:3];
    reg [31:0] m_pc_gold[0:3], m_a_gold[0:3], m_b_gold[0:3], m_res_gold[0:3];
    reg [2:0] m_op_gold[0:3];
    integer i;
    initial begin
        for(i=0;i<32;i=i+1) reg_gold[i]=0;
        for(i=0;i<16;i=i+1) begin rom[i]=32'h02800000; ex_pc_gold[i]=0; wb_pc_gold[i]=0; wb_data_gold[i]=0; wb_rd_gold[i]=0; end
        for(i=0;i<4;i=i+1) begin
            mem_pc_gold[i]=0; mem_addr_gold[i]=0; mem_data_gold[i]=0; mem_write_gold[i]=0;
            br_pc_gold[i]=0; br_target_gold[i]=0; br_taken_gold[i]=0;
            m_pc_gold[i]=0; m_a_gold[i]=0; m_b_gold[i]=0; m_res_gold[i]=0; m_op_gold[i]=0;
        end
        case(CASE_ID)
            3: begin // memory_shadow
                rom[0]=32'h02810004; // ADDI.W r4,r0,64
                rom[1]=32'h0281c405; // ADDI.W r5,r0,113
                rom[2]=32'h02859003; // ADDI.W r3,r0,356
                rom[3]=32'h29800085; // ST.W r5,r4,0
                rom[4]=32'h00101466; // ADD.W r6,r3,r5
                rom[5]=32'h28800087; // LD.W r7,r4,0
                rom[6]=32'h001018e8; // ADD.W r8,r7,r6
                rom[7]=32'h29801088; // ST.W r8,r4,4
                rom[8]=32'h28801089; // LD.W r9,r4,4
                rom[9]=32'h0010012a; // ADD.W r10,r9,r0
                ex_pc_gold[0]=32'h00001000;
                ex_pc_gold[1]=32'h00001004;
                ex_pc_gold[2]=32'h00001008;
                ex_pc_gold[3]=32'h0000100c;
                ex_pc_gold[4]=32'h00001010;
                ex_pc_gold[5]=32'h00001014;
                ex_pc_gold[6]=32'h00001018;
                ex_pc_gold[7]=32'h0000101c;
                ex_pc_gold[8]=32'h00001020;
                ex_pc_gold[9]=32'h00001024;
                wb_pc_gold[0]=32'h00001000; wb_rd_gold[0]=5'd4; wb_data_gold[0]=32'h00000040;
                wb_pc_gold[1]=32'h00001004; wb_rd_gold[1]=5'd5; wb_data_gold[1]=32'h00000071;
                wb_pc_gold[2]=32'h00001008; wb_rd_gold[2]=5'd3; wb_data_gold[2]=32'h00000164;
                wb_pc_gold[3]=32'h00001010; wb_rd_gold[3]=5'd6; wb_data_gold[3]=32'h000001d5;
                wb_pc_gold[4]=32'h00001014; wb_rd_gold[4]=5'd7; wb_data_gold[4]=32'h00000071;
                wb_pc_gold[5]=32'h00001018; wb_rd_gold[5]=5'd8; wb_data_gold[5]=32'h00000246;
                wb_pc_gold[6]=32'h00001020; wb_rd_gold[6]=5'd9; wb_data_gold[6]=32'h00000246;
                wb_pc_gold[7]=32'h00001024; wb_rd_gold[7]=5'd10; wb_data_gold[7]=32'h00000246;
                reg_gold[4]=32'h00000040;
                reg_gold[5]=32'h00000071;
                reg_gold[3]=32'h00000164;
                reg_gold[6]=32'h000001d5;
                reg_gold[7]=32'h00000071;
                reg_gold[8]=32'h00000246;
                reg_gold[9]=32'h00000246;
                reg_gold[10]=32'h00000246;
                mem_pc_gold[0]=32'h0000100c; mem_write_gold[0]=1'b1; mem_addr_gold[0]=32'h00000040; mem_data_gold[0]=32'h00000071;
                mem_pc_gold[1]=32'h00001014; mem_write_gold[1]=1'b0; mem_addr_gold[1]=32'h00000040; mem_data_gold[1]=32'h00000071;
                mem_pc_gold[2]=32'h0000101c; mem_write_gold[2]=1'b1; mem_addr_gold[2]=32'h00000044; mem_data_gold[2]=32'h00000246;
                mem_pc_gold[3]=32'h00001020; mem_write_gold[3]=1'b0; mem_addr_gold[3]=32'h00000044; mem_data_gold[3]=32'h00000246;
            end
            4: begin // branch_flush
                rom[0]=32'h02859003; // ADDI.W r3,r0,356
                rom[1]=32'h02859004; // ADDI.W r4,r0,356
                rom[2]=32'h58000864; // BEQ r3,r4,+8
                rom[3]=32'h028f9c1f; // ADDI.W r31,r0,999 [poison]
                rom[4]=32'h0281c465; // ADDI.W r5,r3,113
                rom[5]=32'h5c0008a5; // BNE r5,r5,+8
                rom[6]=32'h028004a6; // ADDI.W r6,r5,1
                rom[7]=32'h60000886; // BLT r4,r6,+8
                rom[8]=32'h028f981f; // ADDI.W r31,r0,998 [poison]
                rom[9]=32'h028004c7; // ADDI.W r7,r6,1
                ex_pc_gold[0]=32'h00001000;
                ex_pc_gold[1]=32'h00001004;
                ex_pc_gold[2]=32'h00001008;
                ex_pc_gold[3]=32'h00001010;
                ex_pc_gold[4]=32'h00001014;
                ex_pc_gold[5]=32'h00001018;
                ex_pc_gold[6]=32'h0000101c;
                ex_pc_gold[7]=32'h00001024;
                wb_pc_gold[0]=32'h00001000; wb_rd_gold[0]=5'd3; wb_data_gold[0]=32'h00000164;
                wb_pc_gold[1]=32'h00001004; wb_rd_gold[1]=5'd4; wb_data_gold[1]=32'h00000164;
                wb_pc_gold[2]=32'h00001010; wb_rd_gold[2]=5'd5; wb_data_gold[2]=32'h000001d5;
                wb_pc_gold[3]=32'h00001018; wb_rd_gold[3]=5'd6; wb_data_gold[3]=32'h000001d6;
                wb_pc_gold[4]=32'h00001024; wb_rd_gold[4]=5'd7; wb_data_gold[4]=32'h000001d7;
                reg_gold[3]=32'h00000164;
                reg_gold[4]=32'h00000164;
                reg_gold[5]=32'h000001d5;
                reg_gold[6]=32'h000001d6;
                reg_gold[7]=32'h000001d7;
                br_pc_gold[0]=32'h00001008; br_taken_gold[0]=1'b1; br_target_gold[0]=32'h00001010;
                br_pc_gold[1]=32'h00001014; br_taken_gold[1]=1'b0; br_target_gold[1]=32'h00000000;
                br_pc_gold[2]=32'h0000101c; br_taken_gold[2]=1'b1; br_target_gold[2]=32'h00001024;
            end
            5: begin // mdu_dependencies
                rom[0]=32'h02ba7003; // ADDI.W r3,r0,-356
                rom[1]=32'h0281c404; // ADDI.W r4,r0,113
                rom[2]=32'h001c1065; // MUL.W r5,r3,r4
                rom[3]=32'h001010a6; // ADD.W r6,r5,r4
                rom[4]=32'h00201067; // DIV.W r7,r3,r4
                rom[5]=32'h00209068; // MOD.W r8,r3,r4
                rom[6]=32'h001020e9; // ADD.W r9,r7,r8
                rom[7]=32'h001c112a; // MUL.W r10,r9,r4
                rom[8]=32'h0280054b; // ADDI.W r11,r10,1
                ex_pc_gold[0]=32'h00001000;
                ex_pc_gold[1]=32'h00001004;
                ex_pc_gold[2]=32'h00001008;
                ex_pc_gold[3]=32'h0000100c;
                ex_pc_gold[4]=32'h00001010;
                ex_pc_gold[5]=32'h00001014;
                ex_pc_gold[6]=32'h00001018;
                ex_pc_gold[7]=32'h0000101c;
                ex_pc_gold[8]=32'h00001020;
                wb_pc_gold[0]=32'h00001000; wb_rd_gold[0]=5'd3; wb_data_gold[0]=32'hfffffe9c;
                wb_pc_gold[1]=32'h00001004; wb_rd_gold[1]=5'd4; wb_data_gold[1]=32'h00000071;
                wb_pc_gold[2]=32'h00001008; wb_rd_gold[2]=5'd5; wb_data_gold[2]=32'hffff62dc;
                wb_pc_gold[3]=32'h0000100c; wb_rd_gold[3]=5'd6; wb_data_gold[3]=32'hffff634d;
                wb_pc_gold[4]=32'h00001010; wb_rd_gold[4]=5'd7; wb_data_gold[4]=32'hfffffffd;
                wb_pc_gold[5]=32'h00001014; wb_rd_gold[5]=5'd8; wb_data_gold[5]=32'hffffffef;
                wb_pc_gold[6]=32'h00001018; wb_rd_gold[6]=5'd9; wb_data_gold[6]=32'hffffffec;
                wb_pc_gold[7]=32'h0000101c; wb_rd_gold[7]=5'd10; wb_data_gold[7]=32'hfffff72c;
                wb_pc_gold[8]=32'h00001020; wb_rd_gold[8]=5'd11; wb_data_gold[8]=32'hfffff72d;
                reg_gold[3]=32'hfffffe9c;
                reg_gold[4]=32'h00000071;
                reg_gold[5]=32'hffff62dc;
                reg_gold[6]=32'hffff634d;
                reg_gold[7]=32'hfffffffd;
                reg_gold[8]=32'hffffffef;
                reg_gold[9]=32'hffffffec;
                reg_gold[10]=32'hfffff72c;
                reg_gold[11]=32'hfffff72d;
                m_pc_gold[0]=32'h00001008; m_op_gold[0]=3'd0; m_a_gold[0]=32'hfffffe9c; m_b_gold[0]=32'h00000071; m_res_gold[0]=32'hffff62dc;
                m_pc_gold[1]=32'h00001010; m_op_gold[1]=3'd3; m_a_gold[1]=32'hfffffe9c; m_b_gold[1]=32'h00000071; m_res_gold[1]=32'hfffffffd;
                m_pc_gold[2]=32'h00001014; m_op_gold[2]=3'd5; m_a_gold[2]=32'hfffffe9c; m_b_gold[2]=32'h00000071; m_res_gold[2]=32'hffffffef;
                m_pc_gold[3]=32'h0000101c; m_op_gold[3]=3'd0; m_a_gold[3]=32'hffffffec; m_b_gold[3]=32'h00000071; m_res_gold[3]=32'hfffff72c;
            end
            default: $fatal(1,"invalid complex CASE_ID");
        endcase
    end
    integer src_idx;
    wire if_valid = !rst && (src_idx>=0) && (src_idx<N);
    wire [31:0] if_pc=BASE+4*src_idx;
    wire [31:0] if_inst=if_valid?rom[src_idx]:32'h02800000;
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
        else if(redirect) begin
            if(target<BASE || target>=BASE+4*N || target[1:0]!=0) $fatal(1,"redirect outside program");
            src_idx<=(target-BASE)>>2;
        end else if(if_valid && if_ready) src_idx<=src_idx+1;
    end
    integer cycles, ex_count, wb_count, req_count, resp_count, st_count, br_count, red_count;
    integer mstart_count, mresult_count, raw_stalls, load_bubbles, overlap, mem_holds, mdu_holds;
    integer fwd_mem, fwd_wb, shadow_use, wrong_id, last_wb, drain, k;
    reg check_bubble, check_flush, check_hold;
    reg [31:0] held_id_pc, held_id_inst, held_ex_pc, held_ex_inst;
    reg held_ex_valid, held_id_valid;
    always @(posedge clk) begin
        if(rst) begin
            cycles=0; ex_count=0; wb_count=0; req_count=0; resp_count=0; st_count=0; br_count=0; red_count=0;
            mstart_count=0; mresult_count=0; raw_stalls=0; load_bubbles=0; overlap=0; mem_holds=0; mdu_holds=0;
            fwd_mem=0; fwd_wb=0; shadow_use=0; wrong_id=0; last_wb=0; drain=0; done=0;
            check_bubble=0; check_flush=0; check_hold=0;
            held_id_pc=0; held_id_inst=0; held_ex_pc=0; held_ex_inst=0; held_ex_valid=0; held_id_valid=0;
        end else begin
            cycles=cycles+1;
            if((^{if_ready,br,redirect,wb,store,load_use,unsupported,raw,mem_stall,req,resp,fault,mstart,mbusy,mdone,mresult,mzero,
                dut.id_valid,dut.ex_valid,dut.mem_valid,dut.wb_valid,dut.front_stall,dut.raw_interlock_stall}) === 1'bx)
                $fatal(1,"unknown control case=%0d mode=%0d cycle=%0d",CASE_ID,MODE,cycles);
            if(unsupported || fault || mzero) $fatal(1,"unexpected unsupported/fault/divzero");
            if(check_flush && (dut.id_valid || dut.ex_valid)) $fatal(1,"redirect failed to invalidate younger slots");
            if(check_bubble && (dut.ex_valid || !dut.id_valid || dut.id_pc!==held_id_pc || dut.id_inst!==held_id_inst))
                $fatal(1,"RAW/load-use bubble or ID hold failed");
            if(check_hold && (dut.ex_valid!==held_ex_valid || dut.id_valid!==held_id_valid ||
               (held_ex_valid && (dut.ex_pc!==held_ex_pc || dut.ex_inst!==held_ex_inst)) ||
               (held_id_valid && (dut.id_pc!==held_id_pc || dut.id_inst!==held_id_inst))))
                $fatal(1,"global hold lost pipeline payload");
            check_flush=redirect;
            check_bubble=(dut.raw_interlock_stall || load_use) && !dut.front_stall && !redirect;
            check_hold=dut.front_stall;
            held_id_pc=dut.id_pc; held_id_inst=dut.id_inst; held_id_valid=dut.id_valid;
            held_ex_pc=dut.ex_pc; held_ex_inst=dut.ex_inst; held_ex_valid=dut.ex_valid;
            if((check_bubble || check_hold || redirect) && if_ready) $fatal(1,"invalid IF accept");
            if(dut.raw_interlock_stall) begin
                if(MODE!=0) $fatal(1,"ON interlock active");
                raw_stalls=raw_stalls+1;
            end
            if(load_use && !dut.front_stall && !redirect) begin
                load_bubbles=load_bubbles+1;
                if(dut.raw_interlock_stall) overlap=overlap+1;
            end
            if(mem_stall) mem_holds=mem_holds+1;
            if(dut.mdu_hold) mdu_holds=mdu_holds+1;
            if(dut.ex_valid) begin
                if((^{dut.forward_a,dut.forward_b})===1'bx) $fatal(1,"unknown fwd select");
                if(MODE==0 && {dut.forward_a,dut.forward_b}!==4'b0) $fatal(1,"OFF forwarding");
            end
            if(dut.ex_valid && !dut.front_stall) begin
                if(ex_count>=NX) $fatal(1,"extra EX");
                if(dut.ex_pc!==ex_pc_gold[ex_count] || dut.ex_inst!==rom[(ex_pc_gold[ex_count]-BASE)>>2])
                    $fatal(1,"EX mismatch case=%0d mode=%0d index=%0d PC=%h",CASE_ID,MODE,ex_count,dut.ex_pc);
                ex_count=ex_count+1;
                if(dut.forward_a==2'b10) fwd_mem=fwd_mem+1;
                if(dut.forward_b==2'b10) fwd_mem=fwd_mem+1;
                if(dut.forward_a==2'b01) fwd_wb=fwd_wb+1;
                if(dut.forward_b==2'b01) fwd_wb=fwd_wb+1;
                if(dut.shadow_wb_valid && !dut.wb_valid) begin
                    if(dut.forward_a==2'b01) shadow_use=shadow_use+1;
                    if(dut.forward_b==2'b01) shadow_use=shadow_use+1;
                end
            end
            if(redirect && !br) $fatal(1,"redirect without branch");
            if(br) begin
                if(br_count>=NB) $fatal(1,"extra BR");
                if(dut.ex_pc!==br_pc_gold[br_count] || redirect!==br_taken_gold[br_count] || target!==br_target_gold[br_count])
                    $fatal(1,"branch mismatch PC=%h taken=%b target=%h",dut.ex_pc,redirect,target);
                if(redirect) begin
                    red_count=red_count+1;
                    if(!dut.id_valid || dut.id_pc!==dut.ex_pc+4) $fatal(1,"expected wrong path in ID not observed");
                    wrong_id=wrong_id+1;
                end
                $display("FWD2 BR CASE=%0d MODE=%0d PC=%08h TAKEN=%0d TARGET=%08h",CASE_ID,MODE,dut.ex_pc,redirect,target);
                br_count=br_count+1;
            end
            if(req) begin
                if(req_count>=NM || req_count!=resp_count) $fatal(1,"unexpected/duplicate DMEM request");
                if(dut.mem_pc!==mem_pc_gold[req_count] || dut.mem_alu_result!==mem_addr_gold[req_count] ||
                   dut.mem_mem_write!==mem_write_gold[req_count] || dut.mem_mem_read!==!mem_write_gold[req_count] ||
                   dut.mem_mem_size!==2'b10 || (dut.mem_mem_write && dut.mem_store_data!==mem_data_gold[req_count]))
                    $fatal(1,"DMEM request mismatch PC=%h addr=%h",dut.mem_pc,dut.mem_alu_result);
                req_count=req_count+1;
            end
            if(resp) begin
                if(resp_count>=NM || req_count!=resp_count+1) $fatal(1,"unexpected DMEM response");
                if(dut.mem_pc!==mem_pc_gold[resp_count] || dut.mem_alu_result!==mem_addr_gold[resp_count] ||
                   store!==mem_write_gold[resp_count] ||
                   (!mem_write_gold[resp_count] && dut.dmem_resp_rdata!==mem_data_gold[resp_count]))
                    $fatal(1,"DMEM response mismatch");
                if(store) begin
                    if(st_pc!==mem_pc_gold[resp_count] || st_addr!==mem_addr_gold[resp_count] || st_data!==mem_data_gold[resp_count])
                        $fatal(1,"store commit mismatch");
                    st_count=st_count+1;
                    $display("FWD2 STORE CASE=%0d MODE=%0d PC=%08h ADDR=%08h DATA=%08h",CASE_ID,MODE,st_pc,st_addr,st_data);
                end
                resp_count=resp_count+1;
            end else if(store) $fatal(1,"store without response");
            if(mstart) begin
                if(mstart_count>=ND || mstart_count!=mresult_count) $fatal(1,"unexpected/duplicate MDU start");
                if(dut.ex_pc!==m_pc_gold[mstart_count] || dut.ex_mdu_op!==m_op_gold[mstart_count] ||
                   dut.ex_forwarded_a!==m_a_gold[mstart_count] || dut.ex_forwarded_b!==m_b_gold[mstart_count])
                    $fatal(1,"MDU start operand mismatch");
                mstart_count=mstart_count+1;
            end
            if(mresult) begin
                if(mresult_count>=ND || mstart_count!=mresult_count+1) $fatal(1,"unexpected MDU result");
                if(dut.ex_pc!==m_pc_gold[mresult_count] || dut.mdu_result!==m_res_gold[mresult_count])
                    $fatal(1,"MDU result mismatch");
                mresult_count=mresult_count+1;
            end
            if(wb) begin
                if(wb_count>=NW) $fatal(1,"extra WB");
                if(wb_pc!==wb_pc_gold[wb_count] || wb_rd!==wb_rd_gold[wb_count] || wb_data!==wb_data_gold[wb_count])
                    $fatal(1,"WB mismatch case=%0d mode=%0d index=%0d pc=%h rd=%0d data=%h",CASE_ID,MODE,wb_count,wb_pc,wb_rd,wb_data);
                $display("FWD2 WB CASE=%0d MODE=%0d PC=%08h RD=%0d DATA=%08h CYCLE=%0d",CASE_ID,MODE,wb_pc,wb_rd,wb_data,cycles);
                wb_count=wb_count+1; last_wb=cycles;
            end
            if(wb_count==NW && !done) begin
                drain=drain+1;
                if(drain==9) begin
                    if(src_idx!=N || ex_count!=NX || dut.id_valid || dut.ex_valid || dut.mem_valid || dut.wb_valid || mbusy || mdone)
                        $fatal(1,"drain/count mismatch");
                    if(req_count!=NM || resp_count!=NM || st_count!=NS || br_count!=NB || red_count!=NR ||
                       wrong_id!=NR || mstart_count!=ND || mresult_count!=ND) $fatal(1,"event count mismatch");
                    for(k=0;k<32;k=k+1) if(dut.u_regfile.regs[k]!==reg_gold[k]) $fatal(1,"final GPR r%0d mismatch",k);
                    for(k=0;k<64;k=k+1) begin
                        if(dut.u_dmem.mem[k]!==((CASE_ID==3 && k==16)?32'd113:((CASE_ID==3 && k==17)?32'd582:32'd0)))
                            $fatal(1,"final RAM word %0d mismatch",k);
                    end
                    if(MODE==0 && (fwd_mem!=0 || fwd_wb!=0 || shadow_use!=0 || raw_stalls==0)) $fatal(1,"OFF coverage mismatch");
                    if(MODE==1 && raw_stalls!=0) $fatal(1,"ON interlock active");
                    if(CASE_ID==3 && (load_bubbles<2 || mem_holds==0 || (MODE==1 && shadow_use==0)))
                        $fatal(1,"memory/shadow coverage missing load=%0d mem=%0d shadow=%0d",load_bubbles,mem_holds,shadow_use);
                    if(CASE_ID==5 && mdu_holds==0) $fatal(1,"MDU hold not covered");
                    $display("FWD2 RESULT CASE=%0d MODE=%0d INST=%0d WB=%0d CYCLES=%0d RAW_STALL=%0d LOAD_BUBBLE=%0d OVERLAP=%0d MEM_HOLD=%0d MDU_HOLD=%0d FWD_MEM=%0d FWD_WB=%0d SHADOW=%0d REQ=%0d RESP=%0d STORE=%0d BR=%0d REDIRECT=%0d WRONG_ID=%0d MSTART=%0d MRESULT=%0d ERRORS=0",
                        CASE_ID,MODE,ex_count,wb_count,last_wb,raw_stalls,load_bubbles,overlap,mem_holds,mdu_holds,
                        fwd_mem,fwd_wb,shadow_use,req_count,resp_count,st_count,br_count,red_count,wrong_id,mstart_count,mresult_count);
                    done=1;
                end
            end
        end
    end
endmodule

module tb_a_forwarding_complex #(parameter integer CASE_ID=3);
    reg clk=0,rst=1;
    always #5 clk=~clk;
    wire on_done, off_done;
    fwd_complex_trial #(.CASE_ID(CASE_ID),.MODE(1)) u_on(clk,rst,on_done);
    fwd_complex_trial #(.CASE_ID(CASE_ID),.MODE(0)) u_off(clk,rst,off_done);
    initial begin
        repeat(4) @(negedge clk); rst=0;
        wait(on_done && off_done);
        @(negedge clk);
        $display("FWD2 CASE=%0d VERIFIED PASS",CASE_ID);
        $finish;
    end
    initial begin #50000; $fatal(1,"FWD2 watchdog"); end
endmodule
