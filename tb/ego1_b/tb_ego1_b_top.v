`timescale 1ns/1ps
module tb_ego1_b_top;
    wire credit_pending = dut.u_validation.u_banked.g_credit.u_adapter.pending;
    wire credit_draining = dut.u_validation.u_banked.g_credit.u_adapter.draining;
    wire [1:0] credit_count = dut.u_validation.u_banked.g_credit.u_adapter.count;
    reg clk = 0;
    always #5 clk = !clk;
    reg sys_rst_n = 0;
    reg [4:0] btn_raw = 5'b00100;
    reg owner_raw = 0;
    wire [15:0] led;
    wire [7:0] seg0, seg1, digit;
    ego1_b_top #(
        .USE_MOCK_A(0), .RESET_RELEASE_CYCLES(3), .A_DEBOUNCE_CYCLES(3), .SCAN_CYCLES(5)
    ) dut (
        .clk(clk), .sys_rst_n(sys_rst_n), .btn_raw(btn_raw), .owner_raw(owner_raw),
        .led(led), .seg0(seg0), .seg1(seg1), .digit(digit)
    );
    ego1_b_top #(
        .USE_MOCK_A(0), .RESET_RELEASE_CYCLES(3), .A_DEBOUNCE_CYCLES(3),
        .SCAN_CYCLES(5), .TEST_INJECT(1)
    ) bad_golden (
        .clk(clk), .sys_rst_n(sys_rst_n), .btn_raw(btn_raw), .owner_raw(owner_raw),
        .led(), .seg0(), .seg1(), .digit()
    );
    ego1_b_top #(
        .USE_MOCK_A(0), .RESET_RELEASE_CYCLES(3), .A_DEBOUNCE_CYCLES(3),
        .SCAN_CYCLES(5), .TEST_INJECT(2)
    ) bad_bank (
        .clk(clk), .sys_rst_n(sys_rst_n), .btn_raw(btn_raw), .owner_raw(owner_raw),
        .led(), .seg0(), .seg1(), .digit()
    );

    integer checks = 0, errors = 0, cycles = 0;
    integer successes = 0, golden_failures = 0, bank_failures = 0, aborts = 0, unavailable = 0;
    integer accepted_edge = 0, arm_edges = 0, init_pulses = 0, finish_pulses = 0;
    integer wb_seen = 0, store_seen = 0, branch_seen = 0, req_seen = 0, resp_seen = 0;
    integer store_total = 0, stores_before_abort;
    integer first_fetch_seen = 0, pad_seen = 0, boundary_seen = 0, fetch_seen = 0;
    reg last_run = 0;
    reg [31:0] first_wb_seen;
    reg last_req, last_quiet, last_init, last_finish, last_done;
    integer request_starts = 0, last_finish_edge;
    reg [31:0] a_image [0:3];
    reg [31:0] a_wb_pc [0:2];
    reg [4:0] a_wb_rd [0:2];
    reg [31:0] a_wb_data [0:2];
    reg [255:0] golden_header;
    integer golden_fd, golden_row, row_index;

    task verify;
        input condition;
        input [8*96-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL %0s t=%0t active=%0d selected=%0d reason=%0d code=%h",
                         label, $time, dut.active_case_id, dut.sel_case_id, dut.result_reason,
                         dut.u_validation.snapshot_error);
            end
        end
    endtask
    task tick;
        begin @(posedge clk); #1; end
    endtask
    task press;
        input [4:0] keys;
        begin
            btn_raw = keys;
            repeat (8) tick;
            btn_raw = 0;
            repeat (8) tick;
        end
    endtask
    task await_verdicts;
        integer delay_cycles;
        begin
            delay_cycles = 0;
            while (!(dut.result_valid && bad_golden.result_valid && bad_bank.result_valid) &&
                   delay_cycles < 1600) begin
                tick;
                delay_cycles = delay_cycles + 1;
            end
            tick; // Display LED outputs are registered.
            verify(dut.result_valid && bad_golden.result_valid && bad_bank.result_valid,
                   "all three real CPUs published verdicts");
        end
    endtask
    task complete;
        input [7:0] id;
        reg [31:0] value, endpoint;
        begin
            await_verdicts;
            value = id == 0 ? 32'd469 : 32'd1;
            endpoint = id == 0 ? 32'h100C : 32'h1034;
            verify(dut.result_pass && dut.result_reason == 0 && dut.result_case_id == id &&
                   dut.cpu_rst && !dut.run_enable, "normal run PASS followed by CPU reset");
            verify(dut.u_validation.bank_valid && dut.u_validation.case_words == (id == 0 ? 3 : 13) &&
                   dut.u_validation.bank_case_id == id && dut.run_cycles > 16, "locked bank and cycles");
            verify(dut.check_done && dut.check_pass && dut.u_validation.snapshot_id == id &&
                   dut.u_validation.snapshot_pc == endpoint &&
                   dut.u_validation.snapshot_actual == value &&
                   dut.u_validation.snapshot_expected == value, "complete terminal snapshot");
            verify(wb_seen == (id == 0 ? 3 : 9) && store_seen == (id == 0 ? 0 : 2) &&
                   branch_seen == (id == 0 ? 0 : 1) && req_seen == (id == 0 ? 0 : 4) &&
                   resp_seen == req_seen, "independent architectural event counts");
            verify(first_fetch_seen > 0 && pad_seen == (id == 0 ? 1 : 3) && boundary_seen > 0,
                   "fresh ROM refill at PC 1000 and final cache line incl padding");
            if (id == 0)
                verify(fetch_seen == 3, "official A ROM executes exactly three instructions");
            verify(first_wb_seen == (id == 0 ? 32'd356 : 32'h78A71000),
                   "same initial PC executed the selected program");
            verify(bad_golden.result_case_id == id && !bad_golden.result_pass &&
                   bad_golden.result_reason == 1 && bad_golden.check_done &&
                   bad_golden.u_validation.snapshot_error == 2, "corrupt golden FAIL from Checker");
            verify(bad_bank.result_case_id == id && !bad_bank.result_pass &&
                   bad_bank.result_reason == 1 && bad_bank.check_done &&
                   bad_bank.u_validation.snapshot_error != 0, "wrong physical bank FAIL from Checker");
            verify(led[12:8] == 5'b10110 && led[7:0] == id, "result ID and mutually exclusive LEDs");
            $display("EGO1 JOINT CASE=%0d PC=%h VALUE=%h RUN_CYCLES=%0d WB=%0d STORE=%0d DMEM=%0d/%0d FETCH=%0d PAD=%0d BAD_GOLDEN=%h BAD_BANK=%h",
                     id, endpoint, value, dut.run_cycles, wb_seen, store_seen, req_seen, resp_seen,
                     fetch_seen, pad_seen, bad_golden.u_validation.snapshot_error, bad_bank.u_validation.snapshot_error);
            successes = successes + 1;
            golden_failures = golden_failures + 1;
            bank_failures = bank_failures + 1;
            repeat (5) tick;
            verify(!dut.program_done && dut.check_done && dut.u_validation.snapshot_actual == value,
                   "CPU reset clears completion and preserves Checker");
        end
    endtask

    task scan_469;
        reg [7:0] observed, code;
        integer n, i;
        begin
            observed = 0;
            repeat (45) tick;
            for (n = 0; n < 45; n = n + 1) begin
                tick;
                if (digit != 0) begin
                    verify((digit & (digit - 1'b1)) == 0, "one active display digit");
                    for (i = 0; i < 8; i = i + 1) begin
                        if (digit[i] && !observed[i]) begin
                            case (i)
                                0: code = 8'h6D; // 5
                                1: code = 8'h5E; // D
                                2: code = 8'h06; // 1
                                default: code = 8'h3F;
                            endcase
                            verify(i < 4 ? seg0 === code && seg1 === 8'b0 :
                                           seg1 === code && seg0 === 8'b0, "exact segment bus for each digit");
                            observed[i] = 1;
                        end
                    end
                end
            end
            verify(observed == 8'hFF, "scan displays all eight hex digits of 000001D5");
        end
    endtask

    always @(posedge clk) begin
        cycles = cycles + 1;
        if (dut.rst) begin
            last_run = 0;
            last_req = 0; last_quiet = 0; last_init = 0; last_finish = 0; last_done = 0;
            accepted_edge = 0;
            last_finish_edge = 0;
        end else begin
            if (dut.case_req && !last_req) begin
                verify(last_quiet && dut.busy && dut.cpu_rst, "new request follows a sampled low-low edge");
                request_starts = request_starts + 1;
            end
            last_req = dut.case_req;
            last_quiet = !dut.case_req && !dut.case_ready;
            if (dut.case_req && dut.case_ready && dut.case_available) begin
                accepted_edge = cycles;
                verify(dut.cpu_rst && !dut.run_enable, "bank only accepted while CPU reset");
            end
            if (accepted_edge != 0 && cycles > accepted_edge && cycles <= accepted_edge + 4) begin
                verify(dut.cpu_rst && !dut.run_enable &&
                       dut.check_init === (cycles == accepted_edge + 1),
                       "every ARM edge holds CPU reset, with init on the first edge only");
                arm_edges = arm_edges + 1;
            end
            if (dut.check_init) begin
                init_pulses = init_pulses + 1;
                wb_seen = 0; store_seen = 0; branch_seen = 0; req_seen = 0; resp_seen = 0;
                first_fetch_seen = 0; pad_seen = 0; boundary_seen = 0; fetch_seen = 0;
                verify(cycles == accepted_edge + 1 && dut.cpu_rst && !dut.run_enable,
                       "init on first post-handshake reset edge");
            end
            if (last_init)
                verify(!dut.check_init && !dut.check_done && !dut.check_pass,
                       "check_init is a pulse and clears the preceding verdict");
            last_init = dut.check_init;
            if (dut.run_enable && !last_run)
                verify(cycles == accepted_edge + 5 && !dut.cpu_rst &&
                       !dut.check_done && !dut.program_done, "exact ARM interval and fresh RUN");
            last_run = dut.run_enable;
            if (dut.check_finish) begin
                finish_pulses = finish_pulses + 1;
                last_finish_edge = cycles;
                verify(dut.program_done && !dut.check_done && dut.run_enable,
                       "finish is issued without stale check_done");
            end
            if (last_finish)
                verify(!dut.check_finish, "check_finish is a single pulse");
            if (dut.check_done && !last_done)
                verify(dut.run_enable && dut.program_done && last_finish_edge > accepted_edge &&
                       cycles > last_finish_edge, "fresh done follows this run's finish and terminal drain");
            last_finish = dut.check_finish;
            last_done = dut.check_done;
            if (!dut.cpu_rst) begin
                if (dut.u_validation.u_banked.rom_req) begin
                    if (dut.u_validation.u_banked.rom_addr == 0)
                        first_fetch_seen = first_fetch_seen + 1;
                    if (dut.u_validation.u_banked.rom_addr >= {21'b0,dut.u_validation.case_words,2'b00})
                        pad_seen = pad_seen + 1;
                    if (dut.u_validation.u_banked.rom_addr ==
                        (dut.active_case_id == 0 ? 0 : 48))
                        boundary_seen = boundary_seen + 1;
                end
                if (dut.u_validation.u_banked.cache_valid && dut.u_validation.u_banked.core_ready) begin
                    verify(dut.u_validation.u_banked.cache_pc <
                           {21'b0,dut.u_validation.case_words,2'b00},
                           "padding refills never execute");
                    if (dut.active_case_id == 0)
                        verify(fetch_seen < 3 && dut.u_validation.u_banked.cache_pc == 4 * fetch_seen &&
                               dut.u_validation.u_banked.cache_inst === a_image[fetch_seen],
                               "real A fetch matches the PR 51 ROM");
                    fetch_seen = fetch_seen + 1;
                end
                if (dut.u_validation.wb_valid) begin
                    if (wb_seen == 0) begin
                        first_wb_seen = dut.u_validation.wb_data;
                        verify(dut.u_validation.wb_pc == 32'h1000, "first architectural WB at same bank base PC");
                    end
                    if (dut.active_case_id == 0)
                        verify(wb_seen < 3 && {dut.u_validation.wb_pc, dut.u_validation.wb_rd,
                               dut.u_validation.wb_data} === {a_wb_pc[wb_seen], a_wb_rd[wb_seen],
                               a_wb_data[wb_seen]}, "real A WB matches the PR 51 Golden");
                    if (dut.active_case_id == 75 && dut.u_validation.wb_pc == 32'h1028)
                        verify({dut.u_validation.wb_rd, dut.u_validation.wb_data} ==
                               {5'd5, 32'h78A70101}, "word load preserves the three untouched byte lanes");
                    if (dut.active_case_id == 75 && dut.u_validation.wb_pc == 32'h102C)
                        verify({dut.u_validation.wb_rd, dut.u_validation.wb_data} ==
                               {5'd7, 32'h00000001}, "byte load reads the stored AND result");
                    wb_seen = wb_seen + 1;
                end
                if (dut.u_validation.store_valid) begin
                    store_seen = store_seen + 1;
                    store_total = store_total + 1;
                    verify(dut.u_validation.store_pc != 32'h1020, "wrong-path Store cannot commit");
                end
                if (dut.u_validation.branch_valid) begin
                    branch_seen = branch_seen + 1;
                    verify(dut.u_validation.branch_taken && dut.u_validation.branch_target == 32'h1024,
                           "taken branch redirects over poison Store");
                end
                if (dut.u_validation.dmem_req) req_seen = req_seen + 1;
                if (dut.u_validation.dmem_resp) resp_seen = resp_seen + 1;
                if (dut.program_done) begin
                    verify(!(dut.u_validation.wb_valid || dut.u_validation.store_valid ||
                           dut.u_validation.dmem_req || dut.u_validation.dmem_resp),
                           "no architectural events after the wrapper announces terminal drain");
                end
                if (dut.u_validation.fault_valid)
                    verify(1'b0, "healthy CPU reported unexpected fault");
            end
        end
    end

    initial begin
        $readmemh("a_case000_addw_v0.mem", a_image);
        golden_fd = $fopen("golden_a_case000_addw_v0.csv", "r");
        if (!golden_fd || !$fgets(golden_header, golden_fd))
            $fatal(1, "cannot read the official A Golden");
        for (golden_row = 0; golden_row < 3; golden_row = golden_row + 1)
            if ($fscanf(golden_fd, "WB,%d,%h,%d,%h\n", row_index, a_wb_pc[golden_row],
                        a_wb_rd[golden_row], a_wb_data[golden_row]) != 4 || row_index != golden_row)
                $fatal(1, "invalid official A Golden row %0d", golden_row);
        $fclose(golden_fd);
        repeat (5) tick;
        sys_rst_n = 1;
        repeat (18) tick;
        verify(!dut.rst && dut.owner_ready && !dut.busy && dut.cpu_rst && init_pulses == 0,
               "held Start across synchronized reset does not execute");
        btn_raw = 0;
        repeat (9) tick;
        press(5'b00110); // S1 + S2 are both discarded.
        verify(!dut.busy && dut.sel_case_id == 0, "simultaneous navigation and Start rejected");
        press(5'b00100);
        // Changing the owner and pressing S3 while busy must leave A active.
        verify(dut.busy && dut.active_case_id == 0, "A locked before owner change");
        owner_raw = 1;
        press(5'b01000);
        verify(dut.active_case_id == 0 && dut.sel_case_id == 0, "pending and active frozen while busy");
        complete(0);
        verify(dut.sel_case_id == 75 && dut.result_case_id == 0 && led[7:0] == 0,
               "owner change updates pending, retains earlier result ID");
        press(5'b10000);
        verify(dut.display_page == 1, "S4 selects actual data");
        scan_469;
        press(5'b10000);
        verify(dut.display_page == 2, "S4 selects expected data");
        scan_469;
        verify(init_pulses == 1 && finish_pulses == 1 && !dut.busy,
               "S4 did not initialize another transaction");

        press(5'b00100);
        complete(75);
        owner_raw = 0;
        repeat (10) tick;
        verify(dut.sel_case_id == 0 && dut.result_case_id == 75, "B result keeps B label after owner returns");
        press(5'b00100);
        complete(0); // A -> B -> A.
        press(5'b00100);
        complete(0); // Same ID without changing keys or owner.

        press(5'b01000);
        verify(dut.sel_case_id == 1 && dut.result_case_id == 0, "select a variant without erasing result");
        // Every user-selectable case is now populated. Inject an
        // unavailable directory response while keeping the controller
        // and its stale-result checks unchanged.
        force dut.u_validation.u_bank.pending_words = 9'd0;
        force bad_golden.u_validation.u_bank.pending_words = 9'd0;
        force bad_bank.u_validation.u_bank.pending_words = 9'd0;
        press(5'b00100);
        await_verdicts;
        release dut.u_validation.u_bank.pending_words;
        release bad_golden.u_validation.u_bank.pending_words;
        release bad_bank.u_validation.u_bank.pending_words;
        verify(!dut.result_pass && dut.result_case_id == 1 && dut.result_reason == 2 &&
               dut.cpu_rst && dut.check_done && led[12:8] == 5'b01010, "unavailable result hides stale snapshot");
        repeat (45) tick;
        verify(digit == 0, "unavailable result blanks actual/expected page");
        press(5'b10000);
        repeat (45) tick;
        verify(dut.display_page == 3 && dut.u_validation.u_display.frame == 32'hD2000000 &&
               led[7:0] == 1,
               "diagnostic page identifies unavailable case and reason");
        unavailable = unavailable + 1;

        owner_raw = 1;
        repeat (10) tick;
        press(5'b00100);
        wait (dut.u_validation.dmem_req && !dut.cpu_rst);
        #1;
        stores_before_abort = store_total;
        sys_rst_n = 0;
        repeat (12) tick;
        verify(dut.rst && dut.cpu_rst && !dut.result_valid && !dut.check_done &&
               !dut.u_validation.bank_valid && store_total == stores_before_abort,
               "external reset during first Store aborts without a late commit or verdict");
        aborts = aborts + 1;
        sys_rst_n = 1;
        repeat (18) tick;
        verify(dut.sel_case_id == 75 && !dut.result_valid && !dut.check_done, "reboot selects B cleanly");
        press(5'b00100);
        complete(75);
        verify(successes == 5 && golden_failures == 5 && bank_failures == 5 && aborts == 1 &&
               unavailable == 1 && init_pulses == 6 && finish_pulses == 5 &&
               request_starts == 7 && arm_edges == 24,
               "exact normal, injected, aborted, unavailable and rerun coverage");
        $display("EGO1 JOINT CHECKS=%0d ERRORS=%0d PASS_RUNS=%0d GOLDEN_REJECTED=%0d BANK_REJECTED=%0d ABORT=%0d UNAVAILABLE=%0d ARM=%0d INIT=%0d FINISH=%0d",
                 checks, errors, successes, golden_failures, bank_failures, aborts,
                 unavailable, arm_edges, init_pulses, finish_pulses);
        if (errors) $fatal(1, "EGO1 joint verification failed");
        $display("ALL TESTS PASSED (EGO1 physical top with formal A and ISA45 CPU)");
        $finish;
    end

    initial #300000 $fatal(1, "EGO1 joint watchdog");
endmodule
