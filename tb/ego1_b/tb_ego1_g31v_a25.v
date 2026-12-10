`timescale 1ns/1ps
module tb_ego1_g31v_a25;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1;
    reg [4:0] keys = 0;
    wire case_req, case_ready, case_available, cpu_rst, run_enable;
    wire check_init, check_finish, program_done, check_done, check_pass;
    wire sel_owner, busy, result_valid, result_pass;
    wire [7:0] sel_id, active_id, result_id;
    wire [2:0] reason;
    wire [1:0] page;
    wire [31:0] run_cycles;

    ego1_test_controller u_controller (
        .clk(clk), .rst(rst), .key_pulse(keys), .owner_stable(1'b0), .owner_ready(1'b1),
        .case_ready(case_ready), .case_available(case_available), .program_done(program_done),
        .check_done(check_done), .check_pass(check_pass),
        .sel_owner(sel_owner), .sel_opcode_idx(), .sel_variant(), .sel_case_id(sel_id),
        .active_case_id(active_id), .case_req(case_req), .cpu_rst(cpu_rst),
        .check_init(check_init), .run_enable(run_enable), .check_finish(check_finish),
        .busy(busy), .result_valid(result_valid), .result_pass(result_pass),
        .result_case_id(result_id), .result_reason(reason), .display_page(page), .run_cycles(run_cycles)
    );
    ego1_b_validation #(.SCAN_CYCLES(32)) dut (
        .clk(clk), .rst(rst), .sel_owner(sel_owner), .sel_case_id(sel_id),
        .active_case_id(active_id), .case_req(case_req), .cpu_rst(cpu_rst),
        .check_init(check_init), .run_enable(run_enable), .check_finish(check_finish),
        .case_ready(case_ready), .case_available(case_available), .program_done(program_done),
        .check_done(check_done), .check_pass(check_pass),
        .busy(busy), .result_valid(result_valid), .result_pass(result_pass),
        .result_case_id(result_id), .result_reason(reason), .display_page(page),
        .run_cycles(run_cycles), .test_inject(2'b0), .led(), .seg0(), .seg1(), .digit()
    );

    integer checks = 0, errors = 0, cases_passed = 0, wb_total = 0, br_total = 0, mdu_total = 0;
    integer wb, br, starts, results, executed, inits, finishes, index, id;
    integer words, base, want_wb, want_br, want_mdu, fd, read_count, wait_cycles;
    reg [31:0] end_pc, value, branch_pc, branch_target;
    reg [31:0] expected_word [0:7];
    reg [8*96-1:0] line;
    wire ex_complete = dut.u_banked.g_g31v_core.u_cpu.ex_valid &&
                       !dut.u_banked.g_g31v_core.u_cpu.front_stall;
    wire [31:0] ex_pc = dut.u_banked.g_g31v_core.u_cpu.ex_pc;
    wire [31:0] ex_inst = dut.u_banked.g_g31v_core.u_cpu.ex_inst;
    integer ex_word_index;

    task verify;
        input condition;
        input [8*96-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL case=%0d %0s error=%h PC=%h", id, label,
                         dut.snapshot_error, dut.snapshot_pc);
            end
        end
    endtask
    task tick;
        begin @(posedge clk); #1; end
    endtask
    task press;
        input [4:0] pulse;
        begin keys = pulse; tick; keys = 0; end
    endtask

    always @(posedge clk) begin
        if (!rst && check_init)
            inits = inits + 1;
        if (!rst && check_finish)
            finishes = finishes + 1;
        if (!rst && !cpu_rst) begin
            verify(!dut.store_valid && !dut.dmem_req && !dut.dmem_resp &&
                   !dut.fault_valid && !dut.fault_sticky, "A25 must not store, access DMEM, or fault");
            if (ex_complete) begin
                ex_word_index = (ex_pc - 32'h1000) >> 2;
                verify(ex_pc[1:0] == 0 && ex_word_index >= 0 && ex_word_index < words &&
                       ex_inst === expected_word[ex_word_index],
                       "executed PC and machine word from A's original case image");
                executed = executed + 1;
            end
            if (dut.wb_valid) wb = wb + 1;
            if (dut.branch_valid) begin
                br = br + 1;
                verify(dut.branch_taken && ex_pc === branch_pc &&
                       dut.branch_target === branch_target, "branch PC, direction, and target");
            end
            if (dut.mdu_start) starts = starts + 1;
            if (dut.mdu_result) results = results + 1;
        end
    end

    initial begin
        fd = $fopen("g31v_a25_cases.csv", "r");
        if (!fd) $fatal(1, "Missing A25 directory fixture");
        read_count = $fgets(line, fd);
        repeat (3) tick;
        rst = 0;
        repeat (2) tick;
        for (index = 0; index < 25; index = index + 1) begin
            read_count = $fscanf(fd, "%d,%d,%d,%h,%h,%d,%d,%h,%h,%d\n",
                id, words, base, end_pc, value, want_wb, want_br, branch_pc, branch_target, want_mdu);
            if (read_count != 10 || id != index * 3 || words < 1 || words > 8)
                $fatal(1, "Invalid A25 fixture row %0d", index);
            $sformat(line, "a25/case%03d.mem", id);
            $readmemh(line, expected_word, 0, ((words + 3) / 4) * 4 - 1);
            if (index != 0) press(5'b00010);
            verify(!sel_owner && sel_id == id[7:0], "V0 selection reached by S1");
            wb = 0;
            br = 0;
            starts = 0;
            results = 0;
            executed = 0;
            inits = 0;
            finishes = 0;
            press(5'b00100);
            verify(busy && !result_valid && cpu_rst && active_id == id[7:0], "start snapshots A25 ID");
            wait_cycles = 0;
            while (!result_valid && wait_cycles < 400) begin
                tick;
                wait_cycles = wait_cycles + 1;
            end
            verify(result_valid && result_pass && result_id == id[7:0] && reason == 0 &&
                   check_done && check_pass && dut.snapshot_error == 0, "real controller and Checker verdict");
            verify(dut.bank_valid && dut.bank_case_id == id[7:0] &&
                   dut.case_words == words && dut.rom_base_word == base, "committed Bank metadata");
            verify(dut.snapshot_id == id[7:0] && dut.snapshot_pc === end_pc &&
                   dut.snapshot_actual === value && dut.snapshot_expected === value, "value and terminal PC");
            verify(inits == 1 && finishes == 1 && cpu_rst, "one init and finish then CPU reset");
            verify(wb == want_wb && br == want_br && starts == want_mdu && results == want_mdu &&
                   executed == words - want_br, "full WB, branch, MDU and executed instruction counts");
            repeat (4) tick;
            verify(!program_done && check_done && check_pass && dut.snapshot_pc === end_pc &&
                   dut.snapshot_actual === value, "CPU reset preserves Checker result");
            if (!errors) cases_passed = cases_passed + 1;
            wb_total = wb_total + wb;
            br_total = br_total + br;
            mdu_total = mdu_total + results;
            $display("G31V A25 ID=%0d WORDS=%0d END=%08h VALUE=%08h WB=%0d/%0d BR=%0d/%0d MDU=%0d/%0d CYCLES=%0d ERRORS=%0d",
                     id, words, end_pc, value, wb, want_wb, br, want_br, results, want_mdu, run_cycles, errors);
        end
        if ($fscanf(fd, "%d", id) == 1) $fatal(1, "Extra A25 case");
        $fclose(fd);
        verify(cases_passed == 25 && wb_total == 70 && br_total == 9 && mdu_total == 4,
               "A25 full event coverage");
        $display("G31V A25 RESULT CASES=%0d/25 WB=%0d/70 STORE=0 BR=%0d/9 MDU=%0d/4 CHECKS=%0d ERRORS=%0d",
                 cases_passed, wb_total, br_total, mdu_total, checks, errors);
        if (errors) $fatal(1, "G31V dynamic A25 regression failed");
        $display("ALL TESTS PASSED (G31V production dynamic A25 V0)");
        $finish;
    end
    initial #120000 $fatal(1, "G31V A25 watchdog");
endmodule
