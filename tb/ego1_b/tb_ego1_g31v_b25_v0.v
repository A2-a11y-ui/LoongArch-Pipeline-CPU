`timescale 1ns/1ps
module tb_ego1_g31v_b25_v0;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1;
    reg [4:0] keys = 0;
    reg [1:0] inject = 0;
    wire case_req, case_ready, case_available, cpu_rst, run_enable;
    wire check_init, check_finish, program_done, check_done, check_pass;
    wire sel_owner, busy, result_valid, result_pass;
    wire [7:0] sel_id, active_id, result_id;
    wire [2:0] reason;
    wire [1:0] page;
    wire [31:0] run_cycles;
    ego1_test_controller u_controller (
        .clk(clk), .rst(rst), .key_pulse(keys), .owner_stable(1'b1), .owner_ready(1'b1),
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
        .run_cycles(run_cycles), .test_inject(inject), .led(), .seg0(), .seg1(), .digit()
    );

    localparam integer LIMIT = 16;
    reg [31:0] pc_ref [0:LIMIT-1], word_ref [0:LIMIT-1], data_ref [0:LIMIT-1], aux_ref [0:LIMIT-1];
    reg [4:0] rd_ref [0:LIMIT-1];
    reg [23:0] kind_ref [0:LIMIT-1];
    integer wb_rows [0:LIMIT-1], store_rows [0:LIMIT-1], branch_rows [0:LIMIT-1], mem_rows [0:LIMIT-1];
    integer id, words, base, n_ex, n_wb, n_store, n_branch, n_mem, n_mdu;
    reg [31:0] end_pc, value, target_pc;
    integer checks = 0, errors = 0, successes = 0, distinct_passes = 0;
    integer golden_rejected = 0, bank_rejected = 0, aborts = 0, pre_abort_errors;
    reg [24:0] passed_ids = 0;
    integer total_ex = 0, total_wb = 0, total_store = 0, total_branch = 0, total_mem = 0, total_mdu = 0;
    integer ex, wb, st, br, req, resp, mdu_start, mdu_end, init_pulses = 0, finish_pulses = 0;
    integer target_seen, refills, redirects_delivered;
    reg trace_on = 0, waiting_target;
    integer row, case_fd, event_fd, i;
    reg [8*128-1:0] line;
    wire ex_complete = dut.u_banked.g_g31v_core.u_cpu.ex_valid &&
                       !dut.u_banked.g_g31v_core.u_cpu.front_stall;
    wire [31:0] ex_pc = dut.u_banked.g_g31v_core.u_cpu.ex_pc;
    wire [31:0] ex_word = dut.u_banked.g_g31v_core.u_cpu.ex_inst;
    wire [31:0] mem_pc = dut.u_banked.g_g31v_core.u_cpu.mem_pc;

    task verify;
        input condition;
        input [8*100-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL B V0 ID=%0d %0s EX=%0d WB=%0d ST=%0d BR=%0d REQ=%0d RESP=%0d code=%h PC=%h",
                         active_id, label, ex, wb, st, br, req, resp, dut.snapshot_error, dut.snapshot_pc);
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

    task read_case;
        input integer expected_id;
        integer fields, event_id, j, w, s, b, m, d;
        begin
            fields = $fscanf(case_fd, "%d,%d,%d,%h,%h,%d,%d,%d,%d,%d,%d,%h,",
                id, words, base, end_pc, value, n_ex, n_wb, n_store, n_branch, n_mem, n_mdu, target_pc);
            if (fields != 12 || id != expected_id || n_ex < 1 || n_ex > LIMIT)
                $fatal(1, "Invalid B V0 directory near %0d", expected_id);
            fields = $fgets(line, case_fd);
            w = 0; s = 0; b = 0; m = 0; d = 0;
            for (j = 0; j < n_ex; j = j + 1) begin
                fields = $fscanf(event_fd, "%d %s %h %h %h %h %h\n",
                    event_id, kind_ref[j], pc_ref[j], word_ref[j], rd_ref[j], data_ref[j], aux_ref[j]);
                if (fields != 7 || event_id != id) $fatal(1, "Invalid B V0 event fixture");
                if (kind_ref[j] == "WB" || kind_ref[j] == "LD" || kind_ref[j] == "MDU") begin
                    if (rd_ref[j] != 0) begin wb_rows[w] = j; w = w + 1; end
                end
                if (kind_ref[j] == "ST") begin store_rows[s] = j; s = s + 1; end
                if (kind_ref[j] == "BR") begin branch_rows[b] = j; b = b + 1; end
                if (kind_ref[j] == "LD" || kind_ref[j] == "ST") begin mem_rows[m] = j; m = m + 1; end
                if (kind_ref[j] == "MDU") d = d + 1;
            end
            if (w != n_wb || s != n_store || b != n_branch || m != n_mem || d != n_mdu)
                $fatal(1, "B V0 trace and directory counts disagree");
        end
    endtask

    always @(posedge clk) begin
        if (!rst && check_init) init_pulses = init_pulses + 1;
        if (!rst && check_finish) finish_pulses = finish_pulses + 1;
        if (trace_on && !rst && !cpu_rst) begin
            verify(!dut.fault_valid && !dut.fault_sticky, "no Fault in V0");
            verify(dut.store_valid === dut.u_banked.g_g31v_core.u_cpu.u_dmem.store_commit_fire,
                   "Store record coincides with the physical RAM commit");
            if (ex_complete) begin
                verify(ex < n_ex && {ex_pc, ex_word} === {pc_ref[ex], word_ref[ex]}, "exact EX PC and machine word");
                if (ex_pc == target_pc) target_seen = target_seen + 1;
                ex = ex + 1;
            end
            if (dut.wb_valid) begin
                row = wb_rows[wb];
                verify(wb < n_wb && {dut.wb_pc, dut.wb_rd, dut.wb_data} ===
                       {pc_ref[row], rd_ref[row], data_ref[row]}, "exact WB");
                wb = wb + 1;
            end
            if (dut.store_valid) begin
                row = store_rows[st];
                verify(st < n_store && {dut.store_pc, dut.store_addr, dut.store_data} ===
                       {pc_ref[row], aux_ref[row], data_ref[row]}, "exact Store PC, byte address and data");
                st = st + 1;
            end
            if (dut.branch_valid) begin
                row = branch_rows[br];
                verify(br < n_branch && {ex_pc, dut.branch_taken, dut.branch_target} ===
                       {pc_ref[row], (aux_ref[row] != 0), aux_ref[row]}, "exact branch PC, direction and target");
                br = br + 1;
            end
            if (dut.dmem_req) begin
                row = mem_rows[req];
                verify(req < n_mem && req == resp &&
                       {mem_pc, dut.u_banked.g_g31v_core.u_cpu.u_dmem.req_addr,
                        dut.u_banked.g_g31v_core.u_cpu.u_dmem.req_write} ===
                       {pc_ref[row], aux_ref[row], (kind_ref[row] == "ST")}, "exact DMEM request");
                req = req + 1;
            end
            if (dut.dmem_resp) begin
                row = mem_rows[resp];
                verify(!dut.dmem_req && resp < req && resp < n_mem &&
                       {mem_pc, dut.u_banked.g_g31v_core.u_cpu.mem_alu_result} ===
                       {pc_ref[row], aux_ref[row]}, "response belongs to the expected DMEM request");
                resp = resp + 1;
            end
            if (dut.mdu_start) mdu_start = mdu_start + 1;
            if (dut.mdu_result) mdu_end = mdu_end + 1;
            if (id == 147 && dut.u_banked.redirect_q) begin
                verify(dut.u_banked.g_credit.u_adapter.pending &&
                       dut.u_banked.g_credit.u_adapter.pending_pc == 32'h20 &&
                       !dut.u_banked.cache_valid, "taken BEQ cancels the wrong-path refill");
                refills = refills + 1;
                waiting_target = 1;
            end else if (waiting_target && dut.u_banked.cache_valid && dut.u_banked.core_ready) begin
                verify(dut.u_banked.cache_pc == 32'h28 &&
                       dut.u_banked.cache_inst == 32'h58000843, "first delivery after drain is the target BEQ");
                redirects_delivered = redirects_delivered + 1;
                waiting_target = 0;
            end
        end
    end

    task await_result;
        input [7:0] expected_id;
        input passing;
        integer n;
        begin
            n = 0;
            while (!result_valid && n < 400) begin tick; n = n + 1; end
            verify(result_valid && result_id === expected_id && result_pass === passing &&
                   reason == (passing ? 0 : 1) && check_done && check_pass === passing &&
                   dut.snapshot_id === expected_id && cpu_rst && !run_enable,
                   "formal result and Checker verdict");
        end
    endtask

    task run_v0;
        input [1:0] mode;
        reg [31:0] first_wb;
        integer saved_errors, slot;
        begin
            saved_errors = errors;
            ex = 0; wb = 0; st = 0; br = 0; req = 0; resp = 0;
            mdu_start = 0; mdu_end = 0; init_pulses = 0; finish_pulses = 0;
            target_seen = 0; refills = 0; redirects_delivered = 0; waiting_target = 0;
            inject = mode;
            trace_on = mode != 2;
            verify(sel_owner && sel_id == id[7:0], "V1.1 B selection");
            press(5'b00100);
            verify(busy && !result_valid && active_id == id[7:0], "new run captures selected ID");
            await_result(id[7:0], mode == 0);
            trace_on = 0;
            verify(dut.bank_case_id == id[7:0] && dut.case_words == words &&
                   dut.rom_base_word == base && init_pulses == 1 && finish_pulses == 1,
                   "bank metadata and one init/finish in every transaction");
            if (mode != 2) begin
                verify(ex == n_ex && wb == n_wb && st == n_store && br == n_branch &&
                       req == n_mem && resp == n_mem && mdu_start == n_mdu &&
                       mdu_end == n_mdu && target_seen == 1, "complete trace and target opcode executed once");
                if (id == 147)
                    verify(refills == 1 && redirects_delivered == 1 && !waiting_target, "directed taken and untaken BEQ");
            end
            if (mode == 0) begin
                verify(dut.snapshot_error == 0 && dut.snapshot_actual === value &&
                       dut.snapshot_expected === value && dut.snapshot_pc === end_pc, "qualified terminal snapshot");
                repeat (3) tick;
                verify(!program_done && check_done && check_pass && dut.snapshot_actual === value,
                       "CPU reset preserves published result");
                if (errors == saved_errors) begin
                    successes = successes + 1;
                    slot = (id - 75) / 3;
                    if (!passed_ids[slot]) distinct_passes = distinct_passes + 1;
                    passed_ids[slot] = 1;
                end
                total_ex = total_ex + ex; total_wb = total_wb + wb; total_store = total_store + st;
                total_branch = total_branch + br; total_mem = total_mem + resp; total_mdu = total_mdu + mdu_end;
                $display("B V0 ID=%0d BASE=%0d WORDS=%0d END=%h VALUE=%h WB=%0d STORE=%0d BR=%0d DMEM=%0d MDU=%0d",
                         id, base, words, end_pc, value, wb, st, br, resp, mdu_end);
            end else begin
                first_wb = data_ref[wb_rows[0]];
                if (mode == 1)
                    verify(dut.snapshot_error == 2 && dut.snapshot_pc === pc_ref[wb_rows[0]] &&
                           dut.snapshot_actual === first_wb &&
                           dut.snapshot_expected === (first_wb ^ 32'd1), "first WB corruption is diagnosed exactly");
                else
                    verify(dut.snapshot_error == 2 && dut.snapshot_pc == 32'h1000 &&
                           dut.snapshot_actual == 356, "wrong physical bank is detected");
                if (errors == saved_errors && mode == 1) golden_rejected = golden_rejected + 1;
                if (errors == saved_errors && mode == 2) bank_rejected = bank_rejected + 1;
            end
            inject = 0;
        end
    endtask

    task run_and;
        integer saved_errors;
        begin
            saved_errors = errors;
            verify(sel_id == 75, "initial B V0 ID");
            press(5'b00100);
            await_result(75, 1);
            verify(dut.snapshot_pc == 32'h1034 && dut.snapshot_actual == 1 &&
                   dut.u_checker.wb_seen == 9 && dut.u_checker.st_seen == 2 &&
                   dut.u_banked.g_g31v_core.u_cpu.u_dmem.mem[0] == 32'h78A70101,
                   "B75 executes with its frozen Golden and RAM readback");
            if (errors == saved_errors && !passed_ids[0]) begin
                distinct_passes = distinct_passes + 1;
                passed_ids[0] = 1;
            end
        end
    endtask

    initial begin
        case_fd = $fopen("b25_v0_cases.csv", "r");
        event_fd = $fopen("b25_v0_events.txt", "r");
        if (!case_fd || !event_fd) $fatal(1, "Missing B V0 fixtures");
        i = $fgets(line, case_fd);
        repeat (3) tick;
        rst = 0;
        repeat (2) tick;
        run_and;
        pre_abort_errors = errors;
        repeat (7) press(5'b00001);
        verify(sel_id == 129, "directed Reset-Abort selects ST.H");
        press(5'b00100);
        i = 0;
        while (!(dut.u_banked.g_g31v_core.u_cpu.mem_request_accepted &&
                 mem_pc == 32'h101c) && i < 250) begin tick; i = i + 1; end
        verify(i < 250 && !dut.dmem_resp && !dut.store_valid &&
               dut.u_banked.g_g31v_core.u_cpu.u_dmem.mem[0] == 32'h78A78B00,
               "ST.H in flight with earlier Store bytes still intact");
        rst = 1;
        repeat (3) tick;
        verify(!dut.store_valid && !dut.dmem_resp && !result_valid && !check_done &&
               dut.u_banked.g_g31v_core.u_cpu.u_dmem.mem[0] == 32'h78A78B00,
               "reset abort preserves prior valid writes and cancels in-flight ST.H");
        if (errors == pre_abort_errors) aborts = aborts + 1;
        rst = 0;
        repeat (2) tick;
        run_and;
        for (i = 78; i <= 147; i = i + 3) begin
            read_case(i);
            press(5'b00010);
            run_v0(0);
            run_v0(1);
        end
        run_v0(2);
        run_v0(0);
        if ($fscanf(case_fd, "%d", row) == 1 || $fscanf(event_fd, "%d", row) == 1)
            $fatal(1, "Unexpected extra B V0 data");
        $fclose(case_fd);
        $fclose(event_fd);
        verify(passed_ids == 25'h1ffffff && successes == 25 && golden_rejected == 24 && bank_rejected == 1,
               "24 distinct new V0 cases plus replay and 25 expected rejections");
        $display("B V0 RESULT CASES=%0d/25 NEW_PASS_RUNS=%0d ERRORS=%0d CHECKS=%0d EX=%0d WB=%0d STORE=%0d BR=%0d DMEM=%0d MDU=%0d GOLDEN_REJECTED=%0d BANK_REJECTED=%0d ABORT=%0d",
                 distinct_passes, successes, errors, checks, total_ex, total_wb, total_store, total_branch,
                 total_mem, total_mdu, golden_rejected, bank_rejected, aborts);
        if (errors) $fatal(1, "B25 dynamic V0 regression failed");
        $display("ALL TESTS PASSED (EGO1 B25 V0)");
        $finish;
    end
    initial #180000 $fatal(1, "B25 V0 watchdog");
endmodule
