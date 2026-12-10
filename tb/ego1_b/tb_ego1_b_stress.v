`timescale 1ns/1ps
module tb_ego1_b_stress;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1, owner = 0;
    reg [4:0] keys = 0;
    reg delay_request = 0, hide_program_done = 0;
    reg [1:0] inject = 0;
    reg [1:0] finish_mode = 0;
    wire case_req, case_ready, case_available, cpu_rst, run_enable;
    wire check_init, check_finish, program_done, check_done, check_pass;
    wire sel_owner, busy, result_valid, result_pass;
    wire [7:0] sel_id, active_id, result_id;
    wire [2:0] reason;
    wire [1:0] page;
    wire [31:0] run_cycles;

    ego1_test_controller #(
        .PREP_TIMEOUT_CYCLES(16), .RUN_TIMEOUT_CYCLES(224), .CHECK_TIMEOUT_CYCLES(12)
    ) u_controller (
        .clk(clk), .rst(rst), .key_pulse(keys), .owner_stable(owner), .owner_ready(1'b1),
        .case_ready(case_ready), .case_available(case_available),
        .program_done(program_done && !hide_program_done),
        .check_done(check_done), .check_pass(check_pass),
        .sel_owner(sel_owner), .sel_opcode_idx(), .sel_variant(),
        .sel_case_id(sel_id), .active_case_id(active_id), .case_req(case_req),
        .cpu_rst(cpu_rst), .check_init(check_init), .run_enable(run_enable),
        .check_finish(check_finish), .busy(busy), .result_valid(result_valid),
        .result_pass(result_pass), .result_case_id(result_id), .result_reason(reason),
        .display_page(page), .run_cycles(run_cycles)
    );

    // Normal V1.1 FINISH follows drain. Three fixture modes deliberately
    // place it one edge before, on, or one edge after a real final WB.
    wire [31:0] final_pc = active_id == 0 ? 32'h1008 : 32'h1030;
    wire final_wb = dut.wb_valid && dut.wb_pc == final_pc;
    wire final_mem = dut.u_banked.g_g31v_core.u_cpu.mem_slot_writeback &&
                     dut.u_banked.g_g31v_core.u_cpu.mem_pc == final_pc;
    reg final_wb_q;
    always @(posedge clk) final_wb_q <= !rst && !cpu_rst && final_wb;
    wire finish_b = finish_mode == 1 ? final_mem : finish_mode == 2 ? final_wb :
                    finish_mode == 3 ? final_wb_q : check_finish;
    wire [15:0] led;
    ego1_b_validation #(.SCAN_CYCLES(32)) dut (
        .clk(clk), .rst(rst), .sel_owner(sel_owner), .sel_case_id(sel_id),
        .active_case_id(active_id), .case_req(case_req && !delay_request),
        .cpu_rst(cpu_rst), .check_init(check_init), .run_enable(run_enable),
        .check_finish(finish_b), .case_ready(case_ready), .case_available(case_available),
        .program_done(program_done), .check_done(check_done), .check_pass(check_pass),
        .busy(busy), .result_valid(result_valid), .result_pass(result_pass),
        .result_case_id(result_id), .result_reason(reason), .display_page(page),
        .run_cycles(run_cycles), .test_inject(inject), .led(led), .seg0(), .seg1(), .digit()
    );

    integer checks = 0, errors = 0, cycles = 0;
    integer good_runs = 0, timeouts = 0, rejected = 0, aborted = 0;
    integer refills_at_redirect = 0, drained = 0, fetched_target = 0;
    integer wb_count = 0, store_count = 0, finished_edge = -1, last_wb_edge = -1;
    integer transactions = 0, prev_transactions, prev_refills, prev_targets, prev_drains;
    integer i;
    reg expect_target = 0, check_drain_entry = 0, saw_program_done = 0;

    task verify;
        input condition;
        input [8*96-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL %0s cycle=%0d active=%0d reason=%0d checker=%h",
                         label, cycles, active_id, reason, dut.snapshot_error);
            end
        end
    endtask
    task tick;
        begin @(posedge clk); #1; end
    endtask
    task start;
        input selected_owner;
        begin
            owner = selected_owner;
            if (sel_owner !== owner) tick;
            verify(!busy && sel_id == (owner ? 8'd75 : 8'd0), "selected id is ready for the next start");
            keys = 5'b00100;
            tick;
            keys = 0;
            verify(busy && !result_valid && active_id == sel_id && cpu_rst,
                   "start clears result and begins isolated PREP");
        end
    endtask
    task await_result;
        input passed;
        input [2:0] expected_reason;
        integer wait_cycles;
        begin
            wait_cycles = 0;
            while (!result_valid && wait_cycles < 320) begin
                tick;
                wait_cycles = wait_cycles + 1;
            end
            verify(result_valid && result_pass === passed && reason == expected_reason &&
                   result_id == active_id && cpu_rst && !run_enable,
                   "result reason, pass, id and CPU stop");
        end
    endtask
    task good;
        input selected_owner;
        reg [31:0] value;
        begin
            value = selected_owner ? 32'd1 : 32'd469;
            prev_refills = refills_at_redirect;
            prev_targets = fetched_target;
            prev_drains = drained;
            start(selected_owner);
            await_result(1, 0);
            verify(check_done && check_pass && dut.snapshot_id == active_id &&
                   dut.snapshot_actual == value && dut.snapshot_expected == value &&
                   dut.snapshot_pc == (selected_owner ? 32'h1034 : 32'h100C),
                   "independent result and terminal PC for the selected image");
            verify(wb_count == (selected_owner ? 9 : 3) &&
                   store_count == (selected_owner ? 2 : 0),
                   "retirement counts agree with the program");
            if (selected_owner)
                verify(refills_at_redirect == prev_refills + 1 &&
                       drained == prev_drains + 1 && fetched_target == prev_targets + 1,
                       "a real refill entered drain and restarted at the target");
            if (finish_mode != 0) begin
                verify(finished_edge >= 0 && last_wb_edge >= 0 &&
                       last_wb_edge - finished_edge == 2 - finish_mode,
                       "actual finish to CPU final WB spacing");
                $display("EGO1 FINISH EDGE MODE=%0d FINISH=%0d FINAL_WB=%0d",
                         finish_mode, finished_edge, last_wb_edge);
            end
            good_runs = good_runs + 1;
        end
    endtask

    always @(posedge clk) begin
        cycles = cycles + 1;
        if (rst || cpu_rst) begin
            expect_target = 0;
            check_drain_entry = 0;
        end
        if (!rst && case_req && case_ready && !delay_request)
            transactions = transactions + 1;
        if (check_init) begin
            wb_count = 0;
            store_count = 0;
            finished_edge = -1;
            last_wb_edge = -1;
            saw_program_done = 0;
        end
        if (!rst && !cpu_rst) begin
            if (finish_b) finished_edge = cycles;
            if (program_done) saw_program_done = 1;
            if (dut.wb_valid) wb_count = wb_count + 1;
            if (dut.store_valid) begin
                store_count = store_count + 1;
                verify(inject == 2 || active_id != 75 || dut.store_pc != 32'h1020,
                       "wrong-path store from the filled line must not retire");
            end
            if (final_wb) begin
                last_wb_edge = cycles;
                if (inject != 2)
                    verify(dut.wb_data == (active_id == 0 ? 32'd469 : 32'd1) &&
                           dut.wb_rd == (active_id == 0 ? 5'd5 : 5'd8),
                           "exact final CPU commit data and register");
            end
            if (check_drain_entry) begin
                verify(dut.u_banked.g_credit.u_adapter.draining, "adapter drains the abandoned miss");
                drained = drained + 1;
                check_drain_entry = 0;
            end
            if (dut.u_banked.redirect_q && inject != 2 && active_id == 75) begin
                verify(dut.u_banked.g_credit.u_adapter.pending &&
                       (dut.u_banked.g_credit.u_adapter.u_icache.state == 1 ||
                        dut.u_banked.g_credit.u_adapter.u_icache.state == 2) &&
                       dut.u_banked.g_credit.u_adapter.pending_pc == 32'h20 &&
                       dut.u_banked.g_credit.u_adapter.u_icache.miss_addr == 32'h20 &&
                       dut.u_banked.g_credit.u_adapter.u_icache.miss_count >= 3,
                       "redirect reached a previously started miss refill for old PC 1020");
                verify(!dut.u_banked.cache_valid && !dut.u_banked.cache_req_ready,
                       "redirect suppresses old response and request");
                refills_at_redirect = refills_at_redirect + 1;
                check_drain_entry = 1;
                expect_target = 1;
            end else if (expect_target) begin
                if (dut.u_banked.g_credit.u_adapter.draining)
                    verify(!dut.u_banked.cache_valid && !dut.u_banked.cache_req_ready,
                           "no instruction escapes the abandoned refill");
                if (dut.u_banked.cache_valid && dut.u_banked.core_ready) begin
                    verify(dut.u_banked.cache_pc == 32'h24 &&
                           dut.u_banked.cache_inst == 32'h29000404,
                           "first delivered response after drain is the exact target instruction");
                    expect_target = 0;
                    fetched_target = fetched_target + 1;
                end
            end
        end
    end

    initial begin
        repeat (3) tick;
        rst = 0;
        tick;
        for (i = 0; i < 12; i = i + 1) begin
            good(0);
            good(1);
            good(0);
        end
        repeat (6) good(1);
        for (i = 1; i <= 3; i = i + 1) begin
            finish_mode = i[1:0];
            good(1);
        end
        finish_mode = 0;

        // Let the request reach the Bank just before the A-side timeout.
        // Its unfinished lookup must be discarded on the next sampled low.
        prev_transactions = transactions;
        delay_request = 1;
        start(0);
        repeat (14) tick;
        delay_request = 0;
        await_result(0, 3);
        verify(transactions == prev_transactions && dut.u_bank.state == 2 && !case_ready &&
               dut.bank_case_id == 75, "PREP expired during the new lookup, leaving the prior bank");
        good(0); // Restart immediately with the same cancelled ID.
        verify(transactions == prev_transactions + 1, "fresh same-ID lookup made one transaction");
        timeouts = timeouts + 1;

        hide_program_done = 1;
        start(1);
        await_result(0, 4);
        verify(saw_program_done && wb_count == 9 && !check_done, "RUN timeout with actual CPU retirement");
        hide_program_done = 0;
        good(1);
        timeouts = timeouts + 1;

        force dut.execution_idle = 1'b0;
        start(1);
        await_result(0, 5);
        verify(saw_program_done && finished_edge >= 0 && !check_done,
               "CHECK timeout with unsettled real terminal events");
        tick;
        release dut.execution_idle;
        repeat (5) tick;
        verify(!check_done && !dut.u_checker.armed && !led[12],
               "aborted finish never publishes a late data snapshot");
        good(1);
        timeouts = timeouts + 1;

        for (i = 1; i <= 2; i = i + 1) begin
            inject = i[1:0];
            start(1);
            await_result(0, 1);
            verify(check_done && !check_pass && dut.snapshot_error == 2 &&
                   dut.snapshot_pc == 32'h1000, "real CPU detects wrong golden or wrong bank");
            rejected = rejected + 1;
        end
        inject = 0;
        good(1);

        start(1);
        wait (dut.u_banked.g_credit.u_adapter.draining);
        #1;
        rst = 1; // Cancel during the physical refill drain.
        repeat (2) tick;
        verify(!result_valid && !check_done && !dut.bank_valid &&
               !dut.u_banked.cache_busy && !dut.u_banked.rom_ready,
               "reset kills refill, request session and saved verdict");
        rst = 0;
        tick;
        good(1);
        aborted = aborted + 1;

        verify(good_runs == 50 && timeouts == 3 && rejected == 2 && aborted == 1,
               "all alternating, same-id, edge, timeout and recovery cases ran");
        $display("EGO1 STRESS CHECKS=%0d ERRORS=%0d PASS_RUNS=%0d TIMEOUTS=%0d INJECTED_FAIL=%0d ABORT=%0d REFILL_REDIRECT=%0d DRAIN=%0d TARGET=%0d",
                 checks, errors, good_runs, timeouts, rejected, aborted,
                 refills_at_redirect, drained, fetched_target);
        if (errors) $fatal(1, "EGO1 transaction and refill stress failed");
        $display("ALL TESTS PASSED (EGO1 CPU stress)");
        $finish;
    end
    initial #300000 $fatal(1, "EGO1 stress watchdog");
endmodule
