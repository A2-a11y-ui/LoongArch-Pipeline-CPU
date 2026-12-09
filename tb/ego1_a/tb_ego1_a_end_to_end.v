`timescale 1ns/1ps
module tb_ego1_a_end_to_end;
    reg clk=0; always #5 clk=~clk;
    reg rst=1;
    reg [4:0] btn_raw=0;
    reg owner_raw=0;
    wire [4:0] key_pulse, btn_level;
    wire owner_stable, owner_ready, sel_owner;
    wire [4:0] sel_opcode_idx;
    wire [1:0] sel_variant, display_page;
    wire [7:0] sel_case_id, active_case_id, result_case_id;
    wire case_req, cpu_rst, check_init, run_enable, check_finish, busy, result_valid, result_pass;
    wire [2:0] result_reason;
    wire [31:0] run_cycles;
    wire b_ready,b_available,b_program_done,b_done,b_pass;
    reg fault_ready=0, fault_done=0;
    integer prep_delay=4, execution_delay=24, settlement_delay=3;
    reg golden_pass=1;
    wire [31:0] handshakes, requests, bank_drops, checker_drops, init_count, finish_count;
    wire [7:0] bank_id;
    genvar g;
    generate for(g=0;g<5;g=g+1) begin: keys
        button_conditioner #(.DEBOUNCE_CYCLES(3)) u_key(
            .clk(clk),.rst(rst),.btn_raw(btn_raw[g]),.btn_level(btn_level[g]),.press_pulse(key_pulse[g]));
    end endgenerate
    owner_switch_conditioner #(.STABLE_CYCLES(3)) u_owner(
        .clk(clk),.rst(rst),.owner_raw(owner_raw),.owner_stable(owner_stable),.owner_ready(owner_ready));
    ego1_test_controller #(.PREP_TIMEOUT_CYCLES(24),.RUN_TIMEOUT_CYCLES(48),
        .CHECK_TIMEOUT_CYCLES(16),.ARM_CYCLES(4)) dut(
        .clk(clk),.rst(rst),.key_pulse(key_pulse),.owner_stable(owner_stable),.owner_ready(owner_ready),
        .sel_owner(sel_owner),.sel_opcode_idx(sel_opcode_idx),.sel_variant(sel_variant),.sel_case_id(sel_case_id),
        .active_case_id(active_case_id),.case_req(case_req),.case_ready(b_ready|fault_ready),.case_available(b_available),
        .cpu_rst(cpu_rst),.check_init(check_init),.run_enable(run_enable),.program_done(b_program_done),
        .check_finish(check_finish),.check_done(b_done|fault_done),.check_pass(b_pass),.busy(busy),
        .result_valid(result_valid),.result_pass(result_pass),.result_case_id(result_case_id),.result_reason(result_reason),
        .display_page(display_page),.run_cycles(run_cycles));
    mock_ego1_b mock(.clk(clk),.rst(rst),.case_req(case_req),.active_case_id(active_case_id),
        .cpu_rst(cpu_rst),.check_init(check_init),.run_enable(run_enable),.check_finish(check_finish),
        .prep_delay(prep_delay),.execution_delay(execution_delay),.settlement_delay(settlement_delay),.golden_pass(golden_pass),
        .case_ready(b_ready),.case_available(b_available),.program_done(b_program_done),.check_done(b_done),.check_pass(b_pass),
        .handshakes(handshakes),.requests(requests),.bank_drops(bank_drops),.checker_drops(checker_drops),
        .init_count(init_count),.finish_count(finish_count),.bank_id(bank_id));
    integer checks=0, errors=0, csv, cycle=0;
    integer observed_run=0, arm_edges=0, starts=0, pulse_count=0;
    reg in_arm=0, in_check=0, prev_req=0, prev_ready=0, prev_busy=0;
    reg [7:0] locked_id=0;
    task verify(input logic ok, input string msg);
        begin checks=checks+1; if(ok!==1'b1) begin errors=errors+1; $display("ERROR t=%0t %s",$time,msg); end end
    endtask
    task tick(input integer n);
        repeat(n) begin @(posedge clk); #1; end
    endtask
    task raw(input [4:0] value);
        begin @(negedge clk); btn_raw=value; end
    endtask
    task press(input [4:0] mask);
        begin raw(mask); tick(7); raw(0); tick(7); end
    endtask
    task owner(input logic value);
        begin @(negedge clk); owner_raw=value; tick(8); end
    endtask
    task launch;
        begin raw(5'b00100); tick(7); verify(busy && !result_valid,"physical Start accepted"); raw(0); #1; end
    endtask
    task await_result(input [7:0] id, input [2:0] reason);
        integer i;
        begin
            i=0; while(!result_valid && i<240) begin tick(1); i=i+1; end
            verify(result_valid && !busy && cpu_rst && !run_enable && !case_req,"RESULT stable and CPU reset");
            verify(result_case_id===id && result_reason===reason && result_pass===(reason==0),"result ID/reason/pass");
            if(reason==0 || reason==1 || reason==4 || reason==5) verify(run_cycles==observed_run,"RUN count equals sampled execution edges");
            $display("CASE id=%0d reason=%0d cycles=%0d expected_reason=%0d",result_case_id,result_reason,run_cycles,reason);
            tick(8); // release re-arm and apply pending owner, without clearing old result
            verify(result_valid && result_case_id===id && result_reason===reason,"retained result survives idle clocks");
        end
    endtask
    task phase(input [2:0] expected);
        integer i;
        begin i=0; while(dut.state!==expected && i<150) begin tick(1); i=i+1; end
            verify(dut.state===expected,"target state reached before watchdog"); end
    endtask
    task system_reset;
        begin @(negedge clk); rst=1; btn_raw=0; fault_ready=0; fault_done=0; tick(3);
            verify(!busy && !result_valid && cpu_rst && !case_req,"system reset clears active transaction/result");
            @(negedge clk); rst=0; tick(8); end
    endtask
    // Monitor the actual sampling edges, independent of the stimulus tasks.
    always @(posedge clk) begin
        cycle=cycle+1;
        if(csv) $fdisplay(csv,"%0d,%0d,%02x,%02x,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",cycle,rst,btn_raw,key_pulse,owner_stable,owner_ready,sel_case_id,active_case_id,case_req,b_ready|fault_ready,cpu_rst,check_init,run_enable,b_program_done,check_finish,b_done|fault_done,result_valid,result_case_id,result_reason,run_cycles);
        if(rst) begin observed_run=0; arm_edges=0; in_arm=0; in_check=0; prev_req=0; prev_ready=0; prev_busy=0; locked_id=0; starts=0; pulse_count=0; end
        else begin
            if(key_pulse[2]) pulse_count=pulse_count+1;
            if(busy && !prev_busy) begin starts=starts+1; locked_id=active_case_id; end
            if(busy && prev_busy) verify(active_case_id===locked_id,"active ID locked during busy");
            if(case_req && !prev_req) verify(!prev_ready,"new request follows sampled ready low");
            if(check_init) begin in_arm=1; arm_edges=0; observed_run=0; in_check=0; end
            if(in_arm && cpu_rst) arm_edges=arm_edges+1;
            if(in_arm && !cpu_rst) begin verify(arm_edges==4,"exact four ARM reset sampling edges"); in_arm=0; end
            if(!busy) in_arm=0;
            if(check_finish) begin verify(!result_valid && run_enable && !cpu_rst,"program_done initiates checking, not PASS"); in_check=1; end
            if(run_enable && !in_check) observed_run=observed_run+1;
            if(run_enable) verify(!cpu_rst && busy,"run_enable implies CPU released and busy");
            prev_req=case_req; prev_ready=b_ready|fault_ready; prev_busy=busy;
        end
    end
    integer saved, i;
    initial begin
        csv=$fopen("ego1_a_events.csv","w");
        if(!csv) $fatal(1,"cannot open events CSV");
        $fdisplay(csv,"cycle,rst,raw_hex,pulse_hex,owner_stable,owner_ready,sel_id,active_id,req,ready,cpu_rst,init,run_enable,program_done,finish,done,result_valid,result_id,reason,run_cycles");
        btn_raw=5'b00100; tick(3); @(negedge clk); rst=0; tick(12);
        verify(starts==0 && pulse_count==0 && !busy && cpu_rst,"K01 held Start across reset is ignored");
        raw(0); tick(8); verify(owner_ready && sel_case_id==0,"initial owner A qualified");
        raw(5'b00100); tick(2); raw(0); tick(8);
        verify(starts==0 && pulse_count==0,"K02 two-cycle bounce rejected");
        // K03 physical long press: exactly one transaction, even through RESULT.
        raw(5'b00100); tick(75);
        verify(starts==1 && pulse_count==1 && result_valid && result_pass && result_case_id==0,"K03 long Start yields one PASS only");
        verify(run_cycles==25 && observed_run==25,"K09 completion edge included");
        raw(0); tick(8);
        // K04 physical wrap, variant cycling, owner switching.
        press(5'b00001); verify(sel_case_id==72,"K04 previous wraps 0 to 24");
        press(5'b00010); verify(sel_case_id==0,"K04 next wraps 24 to 0");
        press(5'b01000); verify(sel_case_id==1,"variant 1"); press(5'b01000); verify(sel_case_id==2,"variant 2");
        press(5'b01000); verify(sel_case_id==0,"variant wraps");
        press(5'b00011); verify(sel_case_id==0,"K05 simultaneous prev/next rejected");
        // Both filters use the same N=3 and synchronous clock: owner update and Start coincide.
        @(negedge clk); owner_raw=1; btn_raw=5'b00100; tick(8);
        verify(sel_case_id==75 && starts==1 && result_case_id==0,"K05 owner update wins over simultaneous physical Start");
        raw(0); tick(8);
        launch(); await_result(75,0); verify(bank_id==75,"B bank selected");
        owner(0); verify(sel_case_id==0 && result_case_id==75,"K12 pending selection separate from result");
        press(5'b01000); launch(); await_result(1,2); verify(bank_id==75,"unavailable does not change accepted bank");
        press(5'b01000); press(5'b01000);
        // K06 cancel a slow request, then rerun SAME ID with a new response.
        prep_delay=70; saved=bank_drops; launch(); await_result(0,3);
        prep_delay=4; launch(); await_result(0,0); tick(70);
        verify(bank_drops==saved+1 && result_case_id==0 && result_pass,"canceled bank completion dropped after same-ID rerun");
        // Cancel again; next request uses a different ID.
        prep_delay=70; saved=bank_drops; launch(); await_result(0,3); owner(1);
        prep_delay=4; launch(); await_result(75,0); tick(70);
        verify(bank_drops==saved+1 && bank_id==75 && result_case_id==75,"canceled bank completion dropped after different-ID rerun");
        owner(0);
        // Busy-time controls: longer execution permits a physical button and owner update.
        execution_delay=40; launch(); phase(3); saved=starts;
        @(negedge clk); owner_raw=1; btn_raw=5'b10110; tick(8);
        verify(busy && active_case_id==0 && sel_case_id==0 && display_page==1,"K08 operation keys ignored, S4 independent during RUN");
        raw(0); await_result(0,0); verify(starts==saved && sel_case_id==75,"K08 no queued start; owner applied in RESULT");
        owner(0);
        // CHECK still rejects operation keys; page changes independently.
        execution_delay=8; settlement_delay=14; launch(); phase(4); saved=starts;
        raw(5'b10100); tick(8);
        verify(busy && active_case_id==0 && display_page==2,"K08 Start ignored and S4 works during CHECK");
        raw(0); await_result(0,0); verify(starts==saved,"no queued CHECK Start");
        settlement_delay=3;
        // Normal checker FAIL, distinct from program_done.
        execution_delay=8; golden_pass=0; launch(); await_result(0,1); golden_pass=1;
        // K10 exact boundary completion priority on all three stages.
        prep_delay=21; execution_delay=47; settlement_delay=14;
        launch(); await_result(0,0); verify(run_cycles==48,"K10 RUN completion wins on final allowed edge");
        prep_delay=4; execution_delay=100; settlement_delay=3;
        launch(); await_result(0,4); verify(run_cycles==48,"K10 execution timeout exact count");
        execution_delay=8; settlement_delay=65; saved=checker_drops;
        launch(); await_result(0,5);
        settlement_delay=3; launch(); await_result(0,0); tick(65);
        verify(checker_drops==saved+1 && result_valid && result_pass,"old checker completion dropped after same-ID rerun");
        // Fault injection: stale ready must not cause any request.
        @(negedge clk); fault_ready=1; saved=requests; launch(); await_result(0,3);
        verify(requests==saved,"K06 stuck-ready fault cannot create a handshake");
        @(negedge clk); fault_ready=0; tick(2);
        // Old done not cleared after check_init is a detectable protocol fault.
        @(negedge clk); fault_done=1; launch(); await_result(0,6);
        @(negedge clk); fault_done=0; tick(2);
        // K11: reset in each active phase and from RESULT, then prove recovery.
        for(i=1;i<=5;i=i+1) begin
            launch(); phase(i[2:0]); system_reset();
            verify(sel_case_id==0 && owner_ready,"owner requalified after reset");
        end
        launch(); await_result(0,0);
        verify(init_count==1 && finish_count==1 && handshakes==1 && requests==1,"one request/init/finish per successful post-reset run");
        $fclose(csv);
        $display("A E2E RESULT CHECKS=%0d ERRORS=%0d",checks,errors);
        if(errors!=0) $fatal(1,"A E2E FAILED");
        $display("ALL TESTS PASSED (A end-to-end with simulation-only Mock B)");
        $finish;
    end
    initial begin #100000; $fatal(1,"E2E watchdog timeout"); end
endmodule
