`timescale 1ns/1ps
module tb_ego1_g31v_a75;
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

    // The legacy datapath is a test-only control. It uses the very same
    // committed dynamic ROM bank and remains running until its own stop.
    reg reference_running = 0;
    wire reference_done, reference_wb, reference_branch, reference_taken;
    wire reference_start, reference_result, reference_store, reference_req, reference_resp;
    wire reference_fault, reference_sticky;
    wire [31:0] reference_wb_pc, reference_wb_data, reference_target, reference_stop;
    wire [4:0] reference_wb_rd;
    pipeline_cpu_fpga_banked #(.USE_G31V(0)) reference_cpu (
        .clk(clk), .rst(!reference_running || rst),
        .case_words(dut.case_words), .rom_base_word(dut.rom_base_word), .rom_words(dut.rom_words),
        .wb_valid(reference_wb), .wb_pc(reference_wb_pc), .wb_rd(reference_wb_rd), .wb_data(reference_wb_data),
        .branch_valid(reference_branch), .branch_taken(reference_taken), .branch_target(reference_target),
        .mdu_start(reference_start), .mdu_result(reference_result),
        .store_valid(reference_store), .dmem_req(reference_req), .dmem_resp(reference_resp),
        .fault_valid(reference_fault), .fault_sticky(reference_sticky),
        .program_done(reference_done), .stop_pc(reference_stop)
    );
`define G31V_CPU dut.u_banked.g_g31v_core.u_cpu
`define REF_CPU reference_cpu.g_legacy_core.u_cpu
    integer fd, status, id, index, words, rom_words, base, want_retire, want_wb, want_br, want_mdu, target_rd;
    reg [31:0] end_pc, value;
    reg [63:0] trace_ref [0:255];
    reg [68:0] wb_ref [0:255];
    reg [64:0] branch_ref [0:255];
    reg [130:0] mdu_ref [0:255];
    reg [31:0] gpr_ref [0:31];
    integer retire_count [0:1], ex_count [0:1], wb_count [0:1], br_count [0:1];
    integer starts [0:1], ends [0:1], edges [0:1], last_retire [0:1];
    integer checks = 0, errors = 0, golden_checks = 0, reference_checks = 0;
    integer cases_passed = 0, base_cycles = 0, g31v_cycles = 0, controller_cycles = 0;
    integer total_wb = 0, total_branch = 0, total_mdu = 0, total_retire = 0, negatives = 0;
    integer inits = 0, finishes = 0, monitor_mode;
    reg tracing = 0;

    task verify;
        input condition;
        input [8*96-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL case=%0d mode=%0d %0s error=%h PC=%h", id, monitor_mode, label,
                         dut.snapshot_error, dut.snapshot_pc);
            end
        end
    endtask
    task golden;
        input integer cpu;
        input condition;
        input [8*64-1:0] label;
        begin
            reference_checks = reference_checks + (cpu == 1);
            golden_checks = golden_checks + (cpu == 0 && monitor_mode == 0);
            if (condition !== 1'b1)
                $display("TRACE MISMATCH reference_cpu=%0d cycle=%0d EX=%0d RETIRE=%0d WB=%0d BR=%0d MDU=%0d/%0d",
                         cpu, edges[cpu], ex_count[cpu], retire_count[cpu], wb_count[cpu], br_count[cpu],
                         starts[cpu], ends[cpu]);
            verify(condition, label);
        end
    endtask
    task tick;
        begin @(posedge clk); #1; end
    endtask
    task press;
        input [4:0] pulse;
        begin keys = pulse; tick; keys = 0; end
    endtask

    task observe_cycle;
        input integer cpu;
        input issued, retired, wb, branch, taken, mdu_start, mdu_result, unexpected_event;
        input [31:0] ex_pc, ex_word, retire_pc, wb_pc, wb_data, branch_target;
        input [4:0] wb_rd;
        input [2:0] mdu_op;
        input [31:0] mdu_a, mdu_b, mdu_data;
        begin
            edges[cpu] = edges[cpu] + 1;
            verify(!unexpected_event, "A25 has no Store, DMEM or Fault event");
            if (issued) begin
                golden(cpu, ex_count[cpu] < want_retire && {ex_pc, ex_word} === trace_ref[ex_count[cpu]],
                       "ordered executed PC and word (no padding or wrong path)");
                ex_count[cpu] = ex_count[cpu] + 1;
            end
            if (retired) begin
                golden(cpu, retire_count[cpu] < want_retire && retire_pc === trace_ref[retire_count[cpu]][63:32],
                       "ordered retired PC");
                retire_count[cpu] = retire_count[cpu] + 1;
                last_retire[cpu] = edges[cpu];
            end
            if (wb) begin
                golden(cpu, wb_count[cpu] < want_wb && {wb_pc, wb_rd, wb_data} === wb_ref[wb_count[cpu]],
                       "ordered WB PC, Rd and data");
                wb_count[cpu] = wb_count[cpu] + 1;
            end
            if (branch) begin
                golden(cpu, br_count[cpu] < want_br &&
                       {ex_pc, taken, branch_target} === branch_ref[br_count[cpu]],
                       "ordered Branch PC, Taken and Target");
                br_count[cpu] = br_count[cpu] + 1;
            end
            if (mdu_start) begin
                golden(cpu, starts[cpu] < want_mdu && starts[cpu] == ends[cpu] &&
                       {ex_pc, mdu_op, mdu_a, mdu_b} === mdu_ref[starts[cpu]][130:32],
                       "ordered MDU Start PC, Op, A and B");
                starts[cpu] = starts[cpu] + 1;
            end
            if (mdu_result) begin
                golden(cpu, ends[cpu] < want_mdu && starts[cpu] == ends[cpu] + 1 &&
                       {ex_pc, mdu_data} === {mdu_ref[ends[cpu]][130:99], mdu_ref[ends[cpu]][31:0]},
                       "ordered MDU Result PC and data");
                ends[cpu] = ends[cpu] + 1;
            end
        end
    endtask

    always @(posedge clk) begin
        if (tracing && !rst) begin
            if (check_init) inits = inits + 1;
            if (check_finish) finishes = finishes + 1;
            if (!cpu_rst) begin
                if (edges[0] == 0)
                    verify(run_enable && !check_done, "new RUN sees fresh Checker state");
                observe_cycle(0, `G31V_CPU.ex_valid && !`G31V_CPU.front_stall,
                    dut.retire_valid, dut.wb_valid, dut.branch_valid, dut.branch_taken, dut.mdu_start, dut.mdu_result,
                    dut.store_valid || dut.dmem_req || dut.dmem_resp || dut.fault_valid || dut.fault_sticky,
                    dut.event_ex_pc, `G31V_CPU.ex_inst, `G31V_CPU.wb_pc, dut.wb_pc, dut.wb_data,
                    dut.branch_target, dut.wb_rd, dut.mdu_op, dut.mdu_a, dut.mdu_b, dut.mdu_data);
            end
            if (reference_running)
                observe_cycle(1, `REF_CPU.ex_valid && !`REF_CPU.front_stall, `REF_CPU.wb_valid,
                    reference_wb, reference_branch, reference_taken, reference_start, reference_result,
                    reference_store || reference_req || reference_resp || reference_fault || reference_sticky,
                    `REF_CPU.ex_pc, `REF_CPU.ex_inst, `REF_CPU.wb_pc, reference_wb_pc, reference_wb_data,
                    reference_target, reference_wb_rd, `REF_CPU.ex_mdu_op,
                    `REF_CPU.ex_forwarded_a, `REF_CPU.ex_forwarded_b, `REF_CPU.mdu_result);
        end
    end

    task read_case;
        integer n;
        reg [31:0] pc, inst, data, a, b, target;
        integer rd, taken, op;
        begin
            status = $fscanf(fd, "%d %d %d %d %h %d %d %d %d %d %h",
                             id, words, rom_words, base, end_pc, want_retire, want_wb, want_br, want_mdu,
                             target_rd, value);
            if (status != 11 || id != index || words < 1 || words > 256 ||
                want_retire > 256 || want_wb > 256 || want_br > 256 || want_mdu > 256)
                $fatal(1, "invalid A75 case header %0d", index);
            for (n = 0; n < want_retire; n = n + 1) begin
                if ($fscanf(fd, "%h %h", pc, inst) != 2) $fatal(1, "invalid retirement row");
                trace_ref[n] = {pc, inst};
            end
            for (n = 0; n < want_wb; n = n + 1) begin
                if ($fscanf(fd, "%h %d %h", pc, rd, data) != 3) $fatal(1, "invalid WB row");
                wb_ref[n] = {pc, rd[4:0], data};
            end
            for (n = 0; n < want_br; n = n + 1) begin
                if ($fscanf(fd, "%h %d %h", pc, taken, target) != 3) $fatal(1, "invalid branch row");
                branch_ref[n] = {pc, taken[0], target};
            end
            for (n = 0; n < want_mdu; n = n + 1) begin
                if ($fscanf(fd, "%h %d %h %h %h", pc, op, a, b, data) != 5) $fatal(1, "invalid MDU row");
                mdu_ref[n] = {pc, op[2:0], a, b, data};
            end
            for (n = 0; n < 32; n = n + 1)
                if ($fscanf(fd, "%h", gpr_ref[n]) != 1) $fatal(1, "invalid GPR row");
        end
    endtask

    task finish_counts;
        input integer cpu;
        begin
            verify(ex_count[cpu] == want_retire && retire_count[cpu] == want_retire &&
                   wb_count[cpu] == want_wb && br_count[cpu] == want_br &&
                   starts[cpu] == want_mdu && ends[cpu] == want_mdu, "exact end-of-run event counts");
        end
    endtask

    task run_case;
        input integer mode;
        integer cpu, rd, before_errors, elapsed;
        reg [7:0] expected_error;
        begin
            before_errors = errors;
            monitor_mode = mode;
            expected_error = (mode == 1) ? 8'd4 : (mode == 2 || mode == 3) ? 8'd6 :
                             (mode == 4) ? 8'd7 : 8'd0;
            for (cpu = 0; cpu < 2; cpu = cpu + 1) begin
                retire_count[cpu] = 0; ex_count[cpu] = 0; wb_count[cpu] = 0; br_count[cpu] = 0;
                starts[cpu] = 0; ends[cpu] = 0; edges[cpu] = 0; last_retire[cpu] = 0;
            end
            inits = 0;
            finishes = 0;
            tracing = 1;
            press(5'b00100);
            verify(busy && !result_valid && cpu_rst && active_id == id[7:0], "Start captures case ID");
            fork
                begin
                    elapsed = 0;
                    while (cpu_rst && !result_valid && elapsed < 80) begin tick; elapsed = elapsed + 1; end
                    verify(run_enable && !cpu_rst, "controller releases CPU after ARM");
                    reference_running = mode == 0 && id % 3 == 2;
                    elapsed = 0;
                    while (!result_valid && elapsed < 400) begin tick; elapsed = elapsed + 1; end
                    verify(result_valid && result_id == id[7:0] && check_done && cpu_rst &&
                           result_pass == (expected_error == 0) && check_pass == result_pass &&
                           reason == (expected_error == 0 ? 0 : 1) &&
                           dut.snapshot_error == expected_error, "production Checker verdict, reason and result ID");
                    for (rd = 0; rd < 32; rd = rd + 1)
                        golden(0, `G31V_CPU.u_regfile.regs[rd] === gpr_ref[rd], "final architectural GPR");
                    finish_counts(0);
                    verify(dut.bank_valid && dut.bank_case_id == id[7:0] &&
                           dut.case_words == words && dut.rom_words == rom_words &&
                           dut.rom_base_word == base && dut.golden_end_pc === end_pc &&
                           dut.golden_retired == want_retire && dut.golden_rd == target_rd,
                           "committed Manifest fields and physical ROM Bank");
                    verify(inits == 1 && finishes == 1 && dut.snapshot_id == id[7:0],
                           "one init and finish with fresh snapshot ID");
                    if (!expected_error)
                        verify(dut.snapshot_pc === end_pc && dut.snapshot_actual === value &&
                               dut.snapshot_expected === value, "Manifest EndPC and target GPR");
                    if (mode == 1)
                        verify(dut.snapshot_pc == 32'h1010, "second Branch PC mismatch retained");
                    if (mode == 2 || mode == 3)
                        verify(dut.snapshot_pc == 32'h100C && dut.snapshot_actual == 0 &&
                               dut.snapshot_expected == (mode == 2 ? 32'd113 : 32'd356),
                               "second MDU operand or result mismatch retained");
                    if (mode == 4)
                        verify(dut.snapshot_pc === end_pc && dut.snapshot_actual == want_retire - 1 &&
                               dut.snapshot_expected == want_retire, "omitted retirement rejected");
                    verify(last_retire[0] > 0 && run_cycles > last_retire[0], "RUN cycles include terminal drain");
                    repeat (3) tick;
                    verify(!program_done && check_done && dut.snapshot_id == id[7:0] &&
                           dut.snapshot_error == expected_error, "CPU reset preserves verdict");
                    if (reference_running) begin
                        elapsed = 0;
                        while (!reference_done && elapsed < 400) begin tick; elapsed = elapsed + 1; end
                        verify(reference_done && reference_stop === end_pc, "legacy dynamic ROM endpoint");
                        finish_counts(1);
                        for (rd = 0; rd < 32; rd = rd + 1)
                            golden(1, `REF_CPU.u_regfile.regs[rd] === gpr_ref[rd], "legacy final architectural GPR");
                        $display("A V2 PERF ID=%0d BASE_RETIRE=%0d G31V_RETIRE=%0d CONTROLLER_RUN=%0d",
                                 id, last_retire[1], last_retire[0], run_cycles);
                        base_cycles = base_cycles + last_retire[1];
                        g31v_cycles = g31v_cycles + last_retire[0];
                        controller_cycles = controller_cycles + run_cycles;
                        reference_running = 0;
                    end
                end
                begin
                    // Corrupt only the Checker's sampled event, keeping the
                    // CPU streams visible to the independent scoreboard.
                    if (mode == 1) begin
                        wait ((dut.u_checker.sample[2] && dut.u_checker.br_seen == 1) || result_valid);
                        if (!result_valid) begin
                            force dut.u_checker.branch_sample = {32'h1010, 1'b0, 32'b0};
                            tick;
                            release dut.u_checker.branch_sample;
                        end
                    end else if (mode == 2) begin
                        wait ((dut.u_checker.sample[5] && dut.u_checker.start_seen == 1) || result_valid);
                        if (!result_valid) begin
                            force dut.u_checker.mdu_b_sample = 0;
                            tick;
                            release dut.u_checker.mdu_b_sample;
                        end
                    end else if (mode == 3) begin
                        wait ((dut.u_checker.sample[6] && dut.u_checker.result_seen == 1) || result_valid);
                        if (!result_valid) begin
                            force dut.u_checker.mdu_data_sample = 0;
                            tick;
                            release dut.u_checker.mdu_data_sample;
                        end
                    end else if (mode == 4) begin
                        wait ((dut.retire_valid && retire_count[0] == want_retire - 1) || result_valid);
                        if (!result_valid) begin
                            force dut.u_checker.raw[8] = 0;
                            tick;
                            release dut.u_checker.raw[8];
                        end
                    end
                end
            join
            tracing = 0;
            if (mode == 0) begin
                cases_passed = cases_passed + (errors == before_errors);
                total_wb = total_wb + wb_count[0];
                total_branch = total_branch + br_count[0];
                total_mdu = total_mdu + ends[0];
                total_retire = total_retire + retire_count[0];
                $display("A V%0d ID=%0d PASS=%0d WORDS=%0d ROM_WORDS=%0d BASE=%0d END=%h RD=%0d VALUE=%h RETIRE=%0d WB=%0d BR=%0d MDU=%0d GPR=32 LAST_RETIRE=%0d RUN=%0d",
                         id % 3, id, errors == before_errors, words, rom_words, base, end_pc, target_rd, value,
                         retire_count[0], wb_count[0], br_count[0], ends[0], last_retire[0], run_cycles);
            end else if (expected_error != 0 && errors == before_errors) begin
                negatives = negatives + 1;
                $display("A NEGATIVE ID=%0d MODE=%0d CODE=%0d", id, mode, dut.snapshot_error);
            end
        end
    endtask

    initial begin
        fd = $fopen("g31v_a75_events.txt", "r");
        if (!fd) $fatal(1, "missing A75 handoff fixture");
        repeat (3) tick;
        rst = 0;
        repeat (2) tick;
        for (index = 0; index < 75; index = index + 1) begin
            read_case;
            if (id != 0) begin
                if (id % 3 == 0) press(5'b00010);
                press(5'b01000);
            end
            verify(!sel_owner && sel_id == id[7:0], "navigation selects the exact variant ID");
            run_case(0);
            if (id == 29) begin
                run_case(1);
                run_case(4);
                run_case(5);
            end else if (id == 59) begin
                run_case(2);
                run_case(3);
                run_case(5);
            end
        end
        if ($fscanf(fd, "%d", id) == 1) $fatal(1, "extra A75 case");
        $fclose(fd);
        verify(cases_passed == 75 && total_retire == 357 && total_wb == 320 &&
               total_branch == 43 && total_mdu == 16 && negatives == 4 &&
               golden_checks == 3509, "full A75 and negative coverage");
        $display("A V2 PERF TOTAL BASE_RETIRE=%0d G31V_RETIRE=%0d CONTROLLER_RUN=%0d LEGACY_GOLDEN=%0d",
                 base_cycles, g31v_cycles, controller_cycles, reference_checks);
        $display("A75 RESULT CASES=%0d/75 CHECKS=%0d GOLDEN=%0d ERRORS=%0d RETIRE=%0d WB=%0d BR=%0d MDU=%0d GPR=2400 NEGATIVES=%0d",
                 cases_passed, checks, golden_checks, errors, total_retire, total_wb, total_branch, total_mdu, negatives);
        if (errors) $fatal(1, "A75 dynamic verification failed");
        $display("ALL TESTS PASSED (A75 formal dynamic EGO1)");
        $finish;
    end
    initial #400000 $fatal(1, "A75 verification watchdog");
`undef G31V_CPU
`undef REF_CPU
endmodule
