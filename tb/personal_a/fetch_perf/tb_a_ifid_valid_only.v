`timescale 1ns/1ps
module tb_a_ifid_valid_only;
    reg clk=0; always #5 clk=~clk;
    reg rst=1, stall=0, flush=0, if_valid=0;
    reg [31:0] if_pc=0, if_inst=0;
    wire v_ref,v_new;
    wire [31:0] pc_ref,inst_ref,pc_new,inst_new;
    if_id_reg_reference ref_dut(clk,rst,stall,flush,if_valid,if_pc,if_inst,v_ref,pc_ref,inst_ref);
    if_id_reg dut(clk,rst,stall,flush,if_valid,if_pc,if_inst,v_new,pc_new,inst_new);
    integer steps=0,valid_steps=0,flush_steps=0,flush_stall_steps=0;
    integer invalid_nonzero=0;
    integer a,b,c;
    reg ev;
    reg [31:0] ep,ei;
    reg [31:0] sequence_no=0;
    task step(input [3:0] ctrl);
        begin
            @(negedge clk);
            {rst,flush,stall,if_valid}=ctrl;
            sequence_no=sequence_no+1;
            if_pc=32'h1000+(sequence_no<<2);
            if_inst=32'hdead0000^sequence_no;
            if (rst) begin ev=0; ep=0; ei=0; end
            else begin
                if (flush) ev=0;
                else if (!stall) ev=if_valid;
                if (!stall) begin ep=if_pc; ei=if_inst; end
            end
            @(posedge clk); #1;
            if (v_ref!==ev || v_new!==ev || pc_new!==ep || inst_new!==ei)
                $fatal(1,"IFID state mismatch step=%0d ctrl=%b",steps,ctrl);
            if (ev && (pc_ref!==pc_new || inst_ref!==inst_new))
                $fatal(1,"IFID valid payload mismatch step=%0d",steps);
            if (rst && (pc_ref!==0 || inst_ref!==0 || pc_new!==0 || inst_new!==0))
                $fatal(1,"IFID reset mismatch");
            steps=steps+1;
            if(ev) valid_steps=valid_steps+1;
            if(!rst && flush) flush_steps=flush_steps+1;
            if(!rst && flush && stall) flush_stall_steps=flush_stall_steps+1;
            if(!ev && (pc_new!=0 || inst_new!=0)) invalid_nonzero=invalid_nonzero+1;
        end
    endtask
    initial begin
        ev=0; ep=0; ei=0;
        // All ordered triples of reset/flush/stall/valid controls, each
        // beginning from deterministic reset. Payload varies every edge.
        for(a=0;a<16;a=a+1)
          for(b=0;b<16;b=b+1)
            for(c=0;c<16;c=c+1) begin
                step(4'b1000); step(a[3:0]); step(b[3:0]); step(c[3:0]);
            end
        if(steps!=16384 || valid_steps==0 || flush_steps==0 || flush_stall_steps==0 || invalid_nonzero==0)
            $fatal(1,"IFID coverage missing");
        $display("FETCH4C6 IFID VERIFIED PASS STEPS=%0d VALID=%0d FLUSH=%0d FLUSH_STALL=%0d INVALID_NONZERO=%0d ERRORS=0",steps,valid_steps,flush_steps,flush_stall_steps,invalid_nonzero);
        $finish;
    end
    initial begin #200000; $fatal(1,"IFID timeout"); end
endmodule
