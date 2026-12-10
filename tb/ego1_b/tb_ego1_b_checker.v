`timescale 1ns/1ps
module tb_ego1_b_checker;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1, cpu_rst = 1, check_init = 0, check_finish = 0, run_enable = 0;
    reg inject_bad_golden = 0, program_done = 0, execution_idle = 0, fault_sticky = 0;
    reg [31:0] stop_pc = 32'h1014;
    reg wb_valid = 0, store_valid = 0, branch_valid = 0, branch_taken = 0;
    reg [31:0] wb_pc = 0, wb_data = 0, store_pc = 0, store_addr = 0, store_data = 0;
    reg [4:0] wb_rd = 0;
    reg [31:0] branch_target = 0;
    reg dmem_req = 0, dmem_resp = 0, mdu_start = 0, mdu_result = 0, fault_valid = 0;
    reg [2:0] fault_kind = 0;
    reg [31:0] fault_pc = 0, fault_addr = 0;
    wire done, passed;
    wire [7:0] snapshot_id, snapshot_error;
    wire [31:0] snapshot_pc, snapshot_actual, snapshot_expected;

    ego1_b_checker dut (
        .clk(clk), .rst(rst), .cpu_rst(cpu_rst), .check_init(check_init),
        .check_finish(check_finish), .run_enable(run_enable), .bank_valid(1'b1),
        .bank_case_id(8'd0), .active_case_id(8'd0), .case_words(9'd5),
        .golden_counts({9'd4,9'd1,9'd0,9'd2,9'd0}), .golden_value(32'd469),
        .inject_bad_golden(inject_bad_golden), .program_done(program_done),
        .execution_idle(execution_idle), .fault_sticky(fault_sticky), .stop_pc(stop_pc),
        .wb_valid(wb_valid), .wb_pc(wb_pc), .wb_rd(wb_rd), .wb_data(wb_data),
        .store_valid(store_valid), .store_pc(store_pc), .store_addr(store_addr), .store_data(store_data),
        .branch_valid(branch_valid), .branch_taken(branch_taken), .branch_target(branch_target),
        .dmem_req(dmem_req), .dmem_resp(dmem_resp), .mdu_start(mdu_start), .mdu_result(mdu_result),
        .fault_valid(fault_valid), .fault_kind(fault_kind), .fault_pc(fault_pc), .fault_addr(fault_addr),
        .check_done(done), .check_pass(passed), .snapshot_id(snapshot_id),
        .snapshot_error(snapshot_error), .snapshot_pc(snapshot_pc),
        .snapshot_actual(snapshot_actual), .snapshot_expected(snapshot_expected)
    );

    integer checks = 0, errors = 0, verdicts = 0;
    task verify;
        input condition;
        input [8*96-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL %0s t=%0t code=%h", label, $time, snapshot_error);
            end
        end
    endtask
    task tick;
        begin @(posedge clk); #1; end
    endtask
    task init_run;
        input bad_golden;
        begin
            cpu_rst = 1;
            run_enable = 0;
            program_done = 0;
            execution_idle = 0;
            fault_sticky = 0;
            stop_pc = 32'h1014;
            inject_bad_golden = bad_golden;
            check_init = 1;
            wb_valid = 1; // Must be ignored during ARM, including the init edge.
            wb_pc = 32'hBAD;
            tick;
            check_init = 0;
            inject_bad_golden = 0;
            tick;
            wb_valid = 0;
            verify(!done && !passed && snapshot_error == 0, "init clears old verdict and ignores reset WB");
            cpu_rst = 0;
            run_enable = 1;
            tick;
        end
    endtask
    task wb;
        input [31:0] pc;
        input [4:0] rd;
        input [31:0] value;
        begin
            wb_valid = 1;
            wb_pc = pc;
            wb_rd = rd;
            wb_data = value;
            tick;
            wb_valid = 0;
        end
    endtask
    task prefix_events;
        begin
            wb(32'h1000, 2, 356);
            wb(32'h1004, 3, 113);
            dmem_req = 1;
            wb(32'h1008, 4, 469);
            dmem_req = 0;
            tick;
            store_valid = 1;
            store_pc = 32'h100C;
            store_addr = 0;
            store_data = 469;
            dmem_resp = 1;
            tick;
            store_valid = 0;
            dmem_resp = 0;
            dmem_req = 1;
            tick;
            dmem_req = 0;
            tick;
            dmem_resp = 1;
            tick;
            dmem_resp = 0;
        end
    endtask
    task finish_request;
        begin
            program_done = 1;
            check_finish = 1;
            verify(!done, "program_done alone has no verdict");
            tick;
            check_finish = 0;
            verify(!done, "finish leaves time to consume already sampled events");
        end
    endtask
    task expect_result;
        input [7:0] code;
        input [31:0] pc, actual_value, expected_value;
        begin
            execution_idle = 1;
            repeat (4) tick;
            verify(done && passed === (code == 0) &&
                   snapshot_id == 0 && snapshot_error == code, "expected verdict and diagnostic");
            verify(snapshot_pc == pc && snapshot_actual == actual_value &&
                   snapshot_expected == expected_value, "exact snapshot contents");
            cpu_rst = 1;
            run_enable = 0;
            program_done = 0;
            execution_idle = 0;
            repeat (5) tick;
            verify(done && passed === (code == 0) && snapshot_error == code &&
                   snapshot_pc == pc && snapshot_actual == actual_value &&
                   snapshot_expected == expected_value, "CPU reset preserves the verdict snapshot");
            $display("EGO1 CHECKER VERDICT CODE=%0d PC=%h ACTUAL=%h EXPECTED=%h",
                     snapshot_error, snapshot_pc, snapshot_actual, snapshot_expected);
            verdicts = verdicts + 1;
        end
    endtask

    initial begin
        tick;
        rst = 0;
        init_run(0);
        prefix_events;
        finish_request;
        wb(32'h1010, 5, 469); // Legal late WB after finish was sampled.
        verify(!done, "late WB must settle");
        expect_result(0, 32'h1014, 469, 469);

        init_run(1);
        prefix_events;
        check_finish = 1;
        program_done = 1;
        wb(32'h1010, 5, 469); // Last WB on finish edge.
        check_finish = 0;
        expect_result(2, 32'h1000, 356, 357);

        init_run(0);
        prefix_events;
        finish_request;
        expect_result(7, 32'h1014, 3, 4); // Missing final WB.

        init_run(0);
        prefix_events;
        wb(32'h1010, 5, 469);
        finish_request;
        wb(32'h1014, 6, 1); // Extra WB after finish.
        expect_result(2, 32'h1014, 1, 0);

        init_run(0);
        prefix_events;
        store_valid = 1;
        store_pc = 32'h1010;
        store_addr = 4;
        store_data = 42;
        wb(32'h1010, 5, 469); // Concurrent WB must not mask extra Store.
        store_valid = 0;
        finish_request;
        expect_result(3, 32'h1010, 42, 0);

        init_run(0);
        prefix_events;
        wb(32'h1010, 5, 469);
        stop_pc = 32'h1200;
        finish_request;
        expect_result(8, 32'h1200, 32'h1200, 32'h1014);

        init_run(0);
        prefix_events;
        wb(32'h1010, 5, 469);
        fault_valid = 1;
        fault_sticky = 1;
        fault_kind = 2;
        fault_pc = 32'h100C;
        fault_addr = 3;
        tick;
        fault_valid = 0;
        finish_request;
        expect_result(8'h12, 32'h100C, 3, 0);

        init_run(0);
        finish_request;
        cpu_rst = 1;
        run_enable = 0;
        tick;
        execution_idle = 1;
        cpu_rst = 0;
        run_enable = 1;
        repeat (5) tick;
        verify(!done && !passed, "aborted settlement cannot publish late");
        init_run(0);
        prefix_events;
        wb(32'h1010, 5, 469);
        finish_request;
        expect_result(0, 32'h1014, 469, 469);
        rst = 1;
        tick;
        verify(!done && !passed && !snapshot_actual, "system reset clears prior snapshot");
        verify(verdicts == 8, "eight expected verdicts covered");
        $display("EGO1 CHECKER CHECKS=%0d ERRORS=%0d VERDICTS=%0d", checks, errors, verdicts);
        if (errors) $fatal(1, "EGO1 checker verification failed");
        $display("ALL TESTS PASSED (EGO1 checker events, settlement and abort)");
        $finish;
    end
    initial #20000 $fatal(1, "EGO1 checker watchdog");
endmodule
