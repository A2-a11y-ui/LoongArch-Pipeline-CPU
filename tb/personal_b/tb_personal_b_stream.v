`timescale 1ns / 1ps
// Drive the real datapath directly so adjacent instructions reach ID and EX
// together. Run three interrupted prefixes, then replay the complete program.
module tb_personal_b_stream;
    parameter MEM_FILE = "tb/personal_b/programs/subword_stream.mem";
    localparam [31:0] BASE = 32'h00001000;
    localparam integer WORDS = 19, READ_LATENCY = 5, WRITE_LATENCY = 7;
    localparam [31:0] STUDENT = 32'h78A71F01;

    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1, replay = 0, finish_check = 0;
    reg if_valid = 0;
    reg [31:0] if_pc = 0, if_inst = 0;
    wire if_ready;
    wire wb_valid, store_valid, load_use, mem_stall;
    wire req_fire, resp_fire, fault, unsupported, redirect;
    wire mdu_start, mdu_result;
    wire [31:0] wb_pc, wb_data, store_pc, store_addr, store_data;
    wire [4:0] wb_rd;
    reg [31:0] rom [0:WORDS-1];

    pipeline_cpu_core_v08_mdu_datapath #(
        .DMEM_READ_LATENCY(READ_LATENCY), .DMEM_WRITE_LATENCY(WRITE_LATENCY)
    ) dut (
        .clk(clk), .rst(rst), .if_valid(if_valid), .if_pc(if_pc),
        .if_inst(if_inst), .if_ready(if_ready),
        .wb_commit_valid(wb_valid), .wb_commit_pc(wb_pc),
        .wb_commit_rd(wb_rd), .wb_commit_data(wb_data),
        .mem_store_commit_valid(store_valid), .mem_store_commit_pc(store_pc),
        .mem_store_commit_addr(store_addr), .mem_store_commit_data(store_data),
        .load_use_stall(load_use), .mem_stall(mem_stall), .id_unsupported(unsupported),
        .dmem_req_fire(req_fire), .dmem_resp_fire(resp_fire), .mem_fault_valid(fault),
        .branch_redirect(redirect), .mdu_start_fire(mdu_start), .mdu_result_fire(mdu_result)
    );

    wire [31:0] sb_wb, sb_store, sb_errors;
    wire sb_done, sb_pass;
    v09_commit_scoreboard sb (
        .clk(clk), .sb_rst(rst || !replay), .wb_commit_valid(wb_valid),
        .wb_commit_pc(wb_pc), .wb_commit_rd(wb_rd), .wb_commit_data(wb_data),
        .store_commit_valid(store_valid), .store_commit_pc(store_pc),
        .store_commit_addr(store_addr), .store_commit_data(store_data),
        .check_finish(finish_check), .wb_count(sb_wb), .store_count(sb_store),
        .error_count(sb_errors), .check_done(sb_done), .check_pass(sb_pass)
    );

    integer checks = 0, errors = 0, requests = 0, responses = 0;
    integer stores = 0, writes = 0, executed = 0, aborts = 0;
    integer bubbles = 0, starts = 0, results = 0, held_cycles = 0;
    reg [5:0] bubble_pcs = 0;
    reg pending = 0;
    localparam integer MEM_EVENTS = 13;
    reg [31:0] expected_mem_pc [0:MEM_EVENTS-1], expected_addr [0:MEM_EVENTS-1];
    reg expected_write [0:MEM_EVENTS-1];
    integer mem_golden_n = 0;

    task check;
        input condition;
        input [8*100-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL @%0t %0s", $time, label);
            end
        end
    endtask

    task expect_mem;
        input [31:0] pc, addr;
        input write;
        begin
            expected_mem_pc[mem_golden_n] = pc;
            expected_addr[mem_golden_n] = addr;
            expected_write[mem_golden_n] = write;
            mem_golden_n = mem_golden_n + 1;
        end
    endtask

    task send_prefix;
        input integer length;
        integer i;
        begin
            for (i = 0; i < length; i = i + 1) begin
                @(negedge clk);
                check((^rom[i]) !== 1'bx, "machine word is loaded");
                if_valid = 1;
                if_pc = BASE + 4*i;
                if_inst = rom[i];
                @(posedge clk);
                while (if_ready !== 1'b1) @(posedge clk);
            end
            #1 if_valid = 0;
        end
    endtask

    task abort_prefix;
        input integer length, expected_requests, expected_stores, expected_writes;
        input [31:0] pc, saved_word;
        input response_pending;
        begin
            send_prefix(length);
            @(negedge clk);
            while (dut.mem_request_accepted !== 1'b1 || dut.mem_pc !== pc ||
                   dut.dmem_resp_valid !== response_pending) @(negedge clk);
            check(requests == expected_requests && responses == expected_requests-1 && pending,
                  "abort targets the one outstanding request");
            check(stores == expected_stores && writes == expected_writes,
                  "only older instructions have committed before reset");
            check(dut.u_dmem.mem[0] === saved_word, "target Store has not changed RAM before reset");
            $display("B25 ABORT pc=%h response_pending=%b req=%0d resp=%0d older_stores=%0d RAM[0]=%h",
                     pc, response_pending, requests, responses, stores, dut.u_dmem.mem[0]);

            rst = 1;
            #1 check(!wb_valid && !store_valid && !req_fire && !resp_fire, "reset gates handshakes and commits");
            repeat (2) @(negedge clk);
            check(!dut.dmem_resp_valid && !dut.mem_request_accepted, "reset clears CPU and RAM transaction state");
            rst = 0;
            repeat (WRITE_LATENCY + 3) @(negedge clk);
            check(requests == 0 && responses == 0 && stores == 0 && writes == 0,
                  "aborted transaction causes no late response or commit");
            check(dut.u_dmem.mem[0] === saved_word, "committed bytes survive reset");
            aborts = aborts + 1;
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            requests = 0;
            responses = 0;
            stores = 0;
            writes = 0;
            pending = 0;
            executed = 0;
        end else begin
            check(!unsupported && !fault && !redirect, "no unexpected error or redirect");
            check(store_valid === dut.u_dmem.store_commit_fire, "Store trace matches RAM write enable");
            if (req_fire) begin
                check(!pending && requests < mem_golden_n, "one request per MEM slot");
                if (requests < mem_golden_n)
                    check({dut.mem_pc, dut.u_dmem.req_addr, dut.u_dmem.req_write} ===
                          {expected_mem_pc[requests], expected_addr[requests], expected_write[requests]},
                          "request matches PC, address and direction");
                requests = requests + 1;
                pending = 1;
            end
            if (resp_fire) begin
                check(pending && !req_fire, "response completes an older request");
                responses = responses + 1;
                pending = 0;
            end
            if (store_valid) stores = stores + 1;
            if (wb_valid) writes = writes + 1;

            if (replay) begin
                if (mem_stall && if_valid && !if_ready) held_cycles = held_cycles + 1;
                if (dut.ex_valid && !dut.front_stall) begin
                    check(executed < WORDS && dut.ex_pc === BASE + 4*executed &&
                          dut.ex_inst === rom[executed], "EX receives each machine word once");
                    executed = executed + 1;
                end
                if (load_use && !dut.front_stall) begin
                    bubbles = bubbles + 1;
                    case (dut.ex_pc)
                        32'h1014: bubble_pcs[0] = 1; // LD.B -> ST.B source
                        32'h101C: bubble_pcs[1] = 1; // LD.BU -> ST.H source
                        32'h1024: bubble_pcs[2] = 1; // LD.H -> ADD.W
                        32'h102C: bubble_pcs[3] = 1; // LD.BU -> ST.B base
                        32'h1034: bubble_pcs[4] = 1; // LD.H -> DIV.WU
                        32'h1040: bubble_pcs[5] = 1; // LD.HU -> ST.W source
                        default: check(0, "unexpected Load-use bubble PC");
                    endcase
                    check(!if_ready && dut.bubble_idex_req, "Load-use stops IF and bubbles ID/EX");
                end
                if (mdu_start) begin
                    starts = starts + 1;
                    check(dut.ex_pc === 32'h1038 && dut.ex_forwarded_a === 32'hFFFF8BA7 &&
                          dut.ex_forwarded_b === 32'd139 && !mem_stall,
                          "MDU starts with the extended Load value and b");
                end
                if (mdu_result) results = results + 1;
            end
        end
    end

    initial begin
        $readmemh(MEM_FILE, rom);
        #1;
        expect_mem(32'h1010, 0, 1);
        expect_mem(32'h1014, 2, 0);
        expect_mem(32'h1018, 1, 1);
        expect_mem(32'h101C, 1, 0);
        expect_mem(32'h1020, 2, 1);
        expect_mem(32'h1024, 2, 0);
        expect_mem(32'h102C, 3, 0);
        expect_mem(32'h1030, 3, 1);
        expect_mem(32'h1034, 2, 0);
        expect_mem(32'h103C, 2, 1);
        expect_mem(32'h1040, 2, 0);
        expect_mem(32'h1044, 4, 1);
        expect_mem(32'h1048, 4, 0);
        sb.expect_wb(32'h1000, 1, 32'h78A71000);
        sb.expect_wb(32'h1004, 1, STUDENT);
        sb.expect_wb(32'h1008, 2, 369);
        sb.expect_wb(32'h100C, 3, 139);
        sb.expect_wb(32'h1014, 4, 32'hFFFFFFA7);
        sb.expect_wb(32'h101C, 5, 32'h000000A7);
        sb.expect_wb(32'h1024, 6, 32'h000000A7);
        sb.expect_wb(32'h1028, 7, 32'h00000218);
        sb.expect_wb(32'h102C, 8, 0);
        sb.expect_wb(32'h1034, 9, 32'hFFFF8BA7);
        sb.expect_wb(32'h1038, 10, 32'h01D77A8F);
        sb.expect_wb(32'h1040, 11, 32'h00007A8F);
        sb.expect_wb(32'h1048, 12, 32'h00007A8F);
        sb.expect_store(32'h1010, 0, STUDENT);
        sb.expect_store(32'h1018, 1, 32'hFFFFFFA7);
        sb.expect_store(32'h1020, 2, 32'h000000A7);
        sb.expect_store(32'h1030, 3, 139);
        sb.expect_store(32'h103C, 2, 32'h01D77A8F);
        sb.expect_store(32'h1044, 4, 32'h00007A8F);

        repeat (3) @(negedge clk);
        rst = 0;
        abort_prefix(6, 2, 1, 4, 32'h1014, STUDENT, 0);
        abort_prefix(7, 3, 1, 5, 32'h1018, STUDENT, 1);
        abort_prefix(9, 5, 2, 6, 32'h1020, 32'h78A7A701, 0);

        replay = 1;
        send_prefix(WORDS);
        wait (sb_wb == 13);
        repeat (WRITE_LATENCY + 5) @(negedge clk);
        check(executed == WORDS, "all replay instructions reached EX");
        check(requests == MEM_EVENTS && responses == MEM_EVENTS && !pending,
              "every replay memory request completes once");
        check(aborts == 3 && stores == 6 && writes == 13, "abort and replay commit counts");
        check(bubbles == 6 && bubble_pcs == 6'b111111, "all six directed Load-use bubbles observed");
        check(starts == 1 && results == 1 && held_cycles > 0, "MDU handshakes and actual IF hold");
        check(dut.u_dmem.mem[0] === 32'h7A8FA701 && dut.u_dmem.mem[1] === 32'h00007A8F,
              "correct final RAM word after byte and halfword Stores");
        finish_check = 1;
        @(negedge clk);
        finish_check = 0;
        check(sb_done && sb_pass, "independent replay commit scoreboard");
        $display("B25 STREAM CHECKS=%0d ERRORS=%0d SB_ERRORS=%0d ABORT=%0d WB=%0d STORE=%0d REQ=%0d RESP=%0d LOAD_USE=%0d IF_HOLD=%0d MDU=%0d/%0d",
                 checks, errors, sb_errors, aborts, sb_wb, sb_store,
                 requests, responses, bubbles, held_cycles, starts, results);
        if (errors != 0 || sb_errors != 0) $fatal(1, "B25 stream failed");
        $display("ALL TESTS PASSED (B25 subword Load-use and Reset-Abort)");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "B25 stream timeout");
    end
endmodule
