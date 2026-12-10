`timescale 1ns/1ps
module tb_a_branch_compare_candidate;
    reg rst, ex_valid;
    reg [3:0] branch_type;
    reg [31:0] pc, imm, a, b;
    wire rv0, tv0, rv1, tv1;
    wire [31:0] target0, target1;
    branch_resolve_v04_reference reference_dut(
        .rst(rst), .ex_valid(ex_valid), .branch_type(branch_type), .pc(pc), .imm(imm),
        .rs1_data(a), .rs2_data(b), .resolve_valid(rv0), .redirect_valid(tv0), .redirect_pc(target0));
    branch_resolve_v04 candidate_dut(
        .rst(rst), .ex_valid(ex_valid), .branch_type(branch_type), .pc(pc), .imm(imm),
        .rs1_data(a), .rs2_data(b), .resolve_valid(rv1), .redirect_valid(tv1), .redirect_pc(target1));
    reg [31:0] edges [0:15];
    reg [31:0] rng, ra, rb, rp, ri;
    integer i,j,k,s,checks,errors;
    integer taken [0:15];
    integer not_taken [0:15];
    function [31:0] next_rng;
        input [31:0] x;
        reg [31:0] t;
        begin t=x^(x<<13); t=t^(t>>17); next_rng=t^(t<<5); end
    endfunction
    task trial;
        input r,v;
        input [3:0] typ;
        input [31:0] av,bv,pv,iv;
        reg valid_g, taken_g;
        reg [31:0] target_g;
        begin
            rst=r; ex_valid=v; branch_type=typ; a=av; b=bv; pc=pv; imm=iv;
            valid_g = !r && v && (typ>=1) && (typ<=9);
            taken_g=0; target_g=0;
            if(valid_g) begin
                case(typ)
                    1: taken_g = (av==bv);
                    2: taken_g = (av!=bv);
                    3,4,5: taken_g=1;
                    6: taken_g=($signed(av)<$signed(bv));
                    7: taken_g=($signed(av)>=$signed(bv));
                    8: taken_g=(av<bv);
                    9: taken_g=(av>=bv);
                    default: taken_g=0;
                endcase
                if(taken_g) target_g = (typ==5) ? ((av+iv)&32'hffff_fffe) : (pv+iv);
                if(taken_g) taken[typ]=taken[typ]+1; else not_taken[typ]=not_taken[typ]+1;
            end
            #1;
            checks=checks+1;
            if({rv0,tv0,target0} !== {valid_g,taken_g,target_g} ||
               {rv1,tv1,target1} !== {valid_g,taken_g,target_g}) begin
                errors=errors+1;
                if(errors<=10) $display("BR_CMP MISMATCH type=%0d rst=%b valid=%b A=%h B=%h PC=%h IMM=%h REF=%h DUT=%h GOLD=%h", typ,r,v,av,bv,pv,iv,{rv0,tv0,target0},{rv1,tv1,target1},{valid_g,taken_g,target_g});
            end
        end
    endtask
    initial begin
        checks=0; errors=0; rng=32'h78a71ef4;
        for(i=0;i<16;i=i+1) begin taken[i]=0; not_taken[i]=0; end
        edges[0]=0; edges[1]=1; edges[2]=2; edges[3]=32'h7f;
        edges[4]=32'h80; edges[5]=32'hff; edges[6]=32'h100; edges[7]=32'hffff;
        edges[8]=32'h10000; edges[9]=32'h7fffffff; edges[10]=32'h80000000; edges[11]=32'h80000001;
        edges[12]=32'hfffffffe; edges[13]=32'hffffffff; edges[14]=32'h01000000; edges[15]=32'h00ffffff;
        // Every internal branch code, reset/valid combination and boundary pair.
        for(s=0;s<4;s=s+1) for(i=0;i<16;i=i+1) for(j=0;j<16;j=j+1) for(k=0;k<16;k=k+1)
            trial(s[1],s[0],k[3:0],edges[i],edges[j],edges[j],edges[i]);
        // Every bit as sole distinguishing bit, both operand orders.
        for(i=0;i<32;i=i+1) for(k=0;k<16;k=k+1) begin
            trial(0,1,k[3:0],32'h0,32'h1<<i,32'hffff_fffc,32'h8);
            trial(0,1,k[3:0],32'h1<<i,32'h0,32'h4,32'hffff_fffc);
        end
        // Reproducible binary random operands with equality/adjacent-value cases.
        for(i=0;i<4096;i=i+1) begin
            rng=next_rng(rng); ra=rng; rng=next_rng(rng); rb=rng;
            rng=next_rng(rng); rp=rng; rng=next_rng(rng); ri=rng;
            case(i%4)
                0: rb=ra;
                1: rb=ra+1;
                2: rb=ra-1;
                default: begin end
            endcase
            for(k=0;k<16;k=k+1) trial(0,1,k[3:0],ra,rb,rp,ri);
        end
        for(k=1;k<=9;k=k+1) begin
            $display("BR_CMP COVER TYPE=%0d TAKEN=%0d NOT_TAKEN=%0d",k,taken[k],not_taken[k]);
            if(taken[k]==0 || ((k==1 || k==2 || k>=6) && not_taken[k]==0)) errors=errors+1;
        end
        $display("BR_CMP RESULT CHECKS=%0d ERRORS=%0d",checks,errors);
        if(checks!=82944 || errors!=0) $fatal(1,"BR_CMP FAILED");
        $display("BR_CMP VERIFIED PASS CHECKS=82944 ERRORS=0");
        $finish;
    end
endmodule
