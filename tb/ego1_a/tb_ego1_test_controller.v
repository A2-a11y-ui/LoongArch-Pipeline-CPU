`timescale 1ns/1ps
module tb_ego1_test_controller;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg rst = 1'b1;
    reg [4:0] key_pulse = 5'b0;
    reg owner_stable = 1'b0;
    reg owner_ready = 1'b0;
    wire sel_owner;
    wire [4:0] sel_opcode_idx;
    wire [1:0] sel_variant;
    wire [7:0] sel_case_id;
    wire [7:0] active_case_id;
    wire case_req;
    reg case_ready = 1'b0;
    reg case_available = 1'b0;
    wire cpu_rst;
    wire check_init;
    wire run_enable;
    reg program_done = 1'b0;
    wire check_finish;
    reg check_done = 1'b0;
    reg check_pass = 1'b0;
    wire busy;
    wire result_valid;
    wire result_pass;
    wire [7:0] result_case_id;
    wire [2:0] result_reason;
    wire [1:0] display_page;
    wire [31:0] run_cycles;

    integer checks = 0;
    integer errors = 0;
    integer owner_i, idx_i, var_i;

    ego1_test_controller #(
        .PREP_TIMEOUT_CYCLES(4),
        .RUN_TIMEOUT_CYCLES(5),
        .CHECK_TIMEOUT_CYCLES(4),
        .ARM_CYCLES(4)
    ) dut (
        .clk(clk), .rst(rst), .key_pulse(key_pulse),
        .owner_stable(owner_stable), .owner_ready(owner_ready),
        .sel_owner(sel_owner), .sel_opcode_idx(sel_opcode_idx),
        .sel_variant(sel_variant), .sel_case_id(sel_case_id),
        .active_case_id(active_case_id),
        .case_req(case_req), .case_ready(case_ready),
        .case_available(case_available),
        .cpu_rst(cpu_rst), .check_init(check_init),
        .run_enable(run_enable), .program_done(program_done),
        .check_finish(check_finish), .check_done(check_done),
        .check_pass(check_pass), .busy(busy),
        .result_valid(result_valid), .result_pass(result_pass),
        .result_case_id(result_case_id), .result_reason(result_reason),
        .display_page(display_page), .run_cycles(run_cycles)
    );

    task verify;
        input condition;
        input [8*120-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("ERROR t=%0t %0s", $time, label);
            end
        end
    endtask

    task tick;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                #1;
            end
        end
    endtask

    task pulse_keys;
        input [4:0] mask;
        begin
            @(negedge clk);
            key_pulse = mask;
            @(posedge clk);
            #1;
            @(negedge clk);
            key_pulse = 5'b0;
            #1;
        end
    endtask

    task apply_owner;
        input owner_value;
        begin
            @(negedge clk);
            owner_ready = 1'b1;
            owner_stable = owner_value;
            @(posedge clk);
            #1;
        end
    endtask

    task start_case;
        begin
            pulse_keys(5'b00100); // S2
            verify(busy && cpu_rst && !case_req, "Start enters PREP with req initially low");
        end
    endtask

    task accept_available_case;
        begin
            // First PREP edge observes req=0 and ready=0; req rises afterwards.
            tick(1);
            verify(case_req && cpu_rst && busy, "PREP issues only after sampled low ready");
            @(negedge clk);
            case_ready = 1'b1;
            case_available = 1'b1;
            @(posedge clk);
            #1;
            verify(!case_req && check_init && cpu_rst, "Handshake enters first ARM cycle");
            @(negedge clk);
            case_ready = 1'b0;
        end
    endtask

    task arm_four_edges;
        begin
            verify(check_init, "check_init asserted in first ARM interval");
            tick(1);
            verify(!check_init && cpu_rst && busy, "check_init is one ARM cycle");
            tick(2);
            verify(cpu_rst && busy, "ARM holds CPU reset through first three edges");
            tick(1);
            verify(!cpu_rst && run_enable && busy, "RUN begins after four post-Bank reset edges");
        end
    endtask

    task complete_run;
        begin
            @(negedge clk);
            program_done = 1'b1;
            @(posedge clk);
            #1;
            verify(check_finish && run_enable && !cpu_rst, "program_done enters CHECK and pulses finish");
        end
    endtask

    task complete_check_pass;
        begin
            tick(1); // finish edge; done must still be low
            verify(!check_finish && busy, "finish pulse ends after first CHECK edge");
            @(negedge clk);
            check_done = 1'b1;
            check_pass = 1'b1;
            @(posedge clk);
            #1;
            verify(result_valid && result_pass && result_reason == 3'd0,
                   "fresh checker PASS is captured");
            verify(!busy && cpu_rst && !run_enable, "RESULT holds CPU reset and clears busy");
        end
    endtask

    task reset_controller;
        begin
            @(negedge clk);
            rst = 1'b1;
            key_pulse = 0;
            case_ready = 0;
            case_available = 0;
            program_done = 0;
            check_done = 0;
            check_pass = 0;
            tick(2);
            verify(!busy && cpu_rst && !case_req && !result_valid,
                   "system reset returns IDLE and clears transaction/result");
            @(negedge clk);
            rst = 1'b0;
            tick(1);
        end
    endtask

    initial begin
        // Reset and basic defaults.
        tick(3);
        verify(cpu_rst && !busy && !result_valid && sel_case_id == 0,
               "reset defaults to IDLE and A index0 variant0");
        @(negedge clk); rst = 1'b0;
        tick(1);

        // K04: enumerate all 150 logical IDs without duplicates or gaps.
        for (owner_i = 0; owner_i < 2; owner_i = owner_i + 1) begin
            apply_owner(owner_i != 0);
            for (idx_i = 0; idx_i < 25; idx_i = idx_i + 1) begin
                for (var_i = 0; var_i < 3; var_i = var_i + 1) begin
                    verify(sel_case_id == (owner_i * 75 + idx_i * 3 + var_i),
                           "K04 case ID mapping / enumeration");
                    if (var_i < 2)
                        pulse_keys(5'b01000); // S3: advance variant
                    else if (idx_i < 24) begin
                        pulse_keys(5'b01000); // S3: variant 2 wraps to 0
                        pulse_keys(5'b00010); // S1: advance instruction index
                    end
                end
            end
        end
        verify(sel_case_id == 8'd149, "K04 final logical ID is 149");

        // Wraparound and multi-key rejection; S4 remains independent.
        pulse_keys(5'b00010);
        verify(sel_opcode_idx == 0 && sel_variant == 2,
               "K04 next index wraps 24 to 0");
        pulse_keys(5'b10000);
        verify(display_page == 1, "K08 S4 changes display page");
        begin : conflict_test
            reg [7:0] before_id;
            before_id = sel_case_id;
            pulse_keys(5'b00011); // S0 + S1 conflict
            verify(sel_case_id == before_id, "K05 simultaneous operation keys are rejected");
        end

        // Owner update and S2 in the same cycle: update owner, reject Start.
        @(negedge clk);
        owner_stable = 1'b0;
        owner_ready = 1'b1;
        key_pulse = 5'b00100;
        @(posedge clk); #1;
        verify(!busy && sel_owner == 0 && sel_case_id == 0,
               "K05 owner update wins and simultaneous Start is rejected");
        @(negedge clk); key_pulse = 0;

        // K06: stale ready must first return low before a new request is issued.
        case_ready = 1'b1;
        start_case();
        tick(1);
        verify(!case_req && busy, "K06 stale ready high is not accepted without request");
        @(negedge clk); case_ready = 0;
        tick(1);
        verify(case_req, "K06 request follows a sampled low ready");
        @(negedge clk); case_ready = 1; case_available = 1;
        @(posedge clk); #1;
        verify(check_init && !case_req, "K06 valid case handshake accepted");
        @(negedge clk); case_ready = 0;

        // K07: exact ARM reset count, then a real controller PASS sequence.
        arm_four_edges();
        // Owner changes and operation keys during RUN must not alter active ID
        // or pending selection; Start is not queued.
        @(negedge clk);
        owner_stable = 1'b1;
        key_pulse = 5'b00110; // S1 + S2 conflict, ignored while busy
        @(posedge clk); #1;
        verify(active_case_id == 0 && sel_owner == 0 && busy,
               "K08 busy owner/key changes do not alter active selection");
        verify(run_cycles == 32'd1 && run_enable && !cpu_rst,
               "K09 first RUN edge counted during busy key test");
        @(negedge clk); key_pulse = 0;
        // The original complete_run() waits for the next falling edge.
        // Explicitly sample the intervening RUN edge without changing timing.
        tick(1);
        verify(run_cycles == 32'd2 && run_enable && !cpu_rst,
               "K09 second RUN edge counted before program_done");
        complete_run();
        $display("K09 completion active_id=%0d run_cycles=%0d", active_case_id, run_cycles);
        verify(run_cycles == 32'd3,
               "K09 third RUN edge includes program_done sampling edge");
        complete_check_pass();
        $display("K09 snapshot result_id=%0d run_cycles=%0d", result_case_id, run_cycles);
        verify(result_case_id == 8'd0,
               "K09 result snapshots active ID");
        verify(run_cycles == 32'd3,
               "K09 run_cycles freezes throughout CHECK and RESULT");
        tick(1);
        verify(sel_owner == 1 && sel_opcode_idx == 0 && sel_variant == 0,
               "K12 owner change is applied in RESULT without erasing result");
        verify(result_valid && result_pass && result_case_id == 0,
               "K12 result snapshot survives pending owner update");

        // K06: unavailable case is a valid FAIL result (reason 2), no CPU run.
        program_done = 0; check_done = 0; check_pass = 0;
        start_case();
        tick(1);
        @(negedge clk); case_ready = 1; case_available = 0;
        @(posedge clk); #1;
        verify(result_valid && !result_pass && result_reason == 3'd2 &&
               !run_enable && cpu_rst, "K06 unavailable case returns reason 2");
        @(negedge clk); case_ready = 0;

        // PREP timeout while stale ready never returns low.
        case_ready = 1;
        start_case();
        tick(4);
        verify(result_valid && result_reason == 3'd3 && !run_enable,
               "K06 PREP timeout returns reason 3");
        @(negedge clk); case_ready = 0;

        // K10: RUN timeout includes the final timeout edge.
        program_done = 0; check_done = 0;
        start_case();
        accept_available_case();
        arm_four_edges();
        tick(5);
        verify(result_valid && result_reason == 3'd4 && run_cycles == 5,
               "K10 RUN timeout returns reason 4 with exact cycles");

        // K10: CHECK timeout is separate and does not change run_cycles.
        program_done = 0; check_done = 0;
        start_case();
        accept_available_case();
        arm_four_edges();
        complete_run();
        tick(4);
        verify(result_valid && result_reason == 3'd5 && run_cycles == 1,
               "K10 CHECK timeout returns reason 5");

        // K09/K10: stale/early check_done during RUN is a protocol error.
        program_done = 0; check_done = 0;
        start_case();
        accept_available_case();
        arm_four_edges();
        @(negedge clk); check_done = 1;
        @(posedge clk); #1;
        verify(result_valid && result_reason == 3'd6 && !result_pass,
               "K09 early checker done in RUN returns protocol reason 6");

        // check_done on the check_finish edge is also rejected.
        program_done = 0; check_done = 0;
        start_case();
        accept_available_case();
        arm_four_edges();
        @(negedge clk); program_done = 1;
        @(posedge clk); #1;
        verify(check_finish, "CHECK finish pulse begins");
        @(negedge clk); check_done = 1;
        @(posedge clk); #1;
        verify(result_valid && result_reason == 3'd6,
               "K09 done on finish edge is rejected as protocol error");

        // A fresh checker verdict with check_pass=0 is a normal test FAIL (reason 1).
        program_done = 0; check_done = 0; check_pass = 0;
        start_case();
        accept_available_case();
        arm_four_edges();
        complete_run();
        tick(1); // finish edge, done low
        @(negedge clk); check_done = 1; check_pass = 0;
        @(posedge clk); #1;
        verify(result_valid && !result_pass && result_reason == 3'd1,
               "K09 fresh checker FAIL is captured as reason 1");

        // K11: reset during PREP cancels request and clears any result.
        program_done = 0; check_done = 0;
        start_case();
        tick(1);
        reset_controller();

        // K11: reset during ARM.
        owner_ready = 1; owner_stable = 1;
        tick(1);
        start_case();
        accept_available_case();
        verify(check_init && cpu_rst, "K11 entered ARM before reset");
        reset_controller();

        // K11: reset during RUN.
        owner_ready = 1; owner_stable = 1;
        tick(1);
        start_case();
        accept_available_case();
        arm_four_edges();
        reset_controller();

        // K11: reset during CHECK.
        owner_ready = 1; owner_stable = 1;
        tick(1);
        start_case();
        accept_available_case();
        arm_four_edges();
        complete_run();
        reset_controller();

        // K11: reset from RESULT clears the retained result.
        owner_ready = 1; owner_stable = 1;
        tick(1);
        start_case();
        accept_available_case();
        arm_four_edges();
        complete_run();
        complete_check_pass();
        reset_controller();

        $display("CONTROLLER RESULT CHECKS=%0d ERRORS=%0d", checks, errors);
        if (errors != 0)
            $fatal(1, "EGO1 TEST CONTROLLER FAILED");
        $display("ALL TESTS PASSED (FSM K04-K12 directed regression; input conditioners tested separately)");
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "EGO1 TEST CONTROLLER WATCHDOG TIMEOUT");
    end
endmodule
