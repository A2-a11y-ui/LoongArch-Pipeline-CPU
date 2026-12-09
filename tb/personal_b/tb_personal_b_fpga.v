`timescale 1ns / 1ps
// Runs machine code through the production FPGA wrapper and matches a fixed
// instruction and commit reference independently of the DUT decoder.
module tb_personal_b_fpga;
    parameter MEM_FILE = "tb/personal_b/programs/ldb.mem";
    parameter GOLDEN_FILE = "tb/personal_b/programs/ldb.golden";
    parameter integer PROGRAM_WORDS = 12;
    localparam [31:0] PC_BASE = 32'h00001000;
    localparam integer DMEM_WORDS = 256, LIMIT = 256;

    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1, sb_finish = 0;
    wire wb_commit_valid, store_commit_valid;
    wire [31:0] wb_pc, wb_data, store_pc, store_addr, store_data;
    wire [4:0] wb_rd;
    wire req_fire, resp_fire, fault_valid, fault_store, fault_sticky;
    wire [31:0] fault_pc, fault_addr;
    wire done, unsupported, fetch_error, mem_stall, load_use, if_hold;
    wire branch_valid, redirect, mdu_start, mdu_result, mdu_div_zero;
    wire [31:0] redirect_pc, cache_hits, cache_misses;

    pipeline_cpu_fpga #(
        .PC_BASE(PC_BASE), .PROGRAM_WORDS(PROGRAM_WORDS), .IMEM_FILE(MEM_FILE),
        .DMEM_WORDS(DMEM_WORDS), .DMEM_READ_LATENCY(8), .DMEM_WRITE_LATENCY(11)
    ) dut (
        .clk(clk), .rst(rst), .wb_commit_valid(wb_commit_valid),
        .wb_commit_pc(wb_pc), .wb_commit_data(wb_data), .wb_commit_rd(wb_rd),
        .mem_store_commit_valid(store_commit_valid), .mem_store_commit_pc(store_pc),
        .mem_store_commit_addr(store_addr), .mem_store_commit_data(store_data),
        .dmem_req_fire(req_fire), .dmem_resp_fire(resp_fire),
        .mem_fault_valid(fault_valid), .mem_fault_store(fault_store),
        .mem_fault_pc(fault_pc), .mem_fault_addr(fault_addr), .fault_sticky(fault_sticky),
        .program_done(done), .id_unsupported(unsupported), .fetch_error_fire(fetch_error),
        .mem_stall(mem_stall), .load_use_stall(load_use), .if_resp_hold(if_hold),
        .branch_resolve_valid(branch_valid), .branch_redirect(redirect),
        .branch_redirect_pc(redirect_pc), .mdu_start_fire(mdu_start),
        .mdu_result_fire(mdu_result), .mdu_div_zero(mdu_div_zero),
        .cache_hits(cache_hits), .cache_misses(cache_misses)
    );

    wire [31:0] wb_count, store_count, sb_errors;
    wire sb_done, sb_pass;
    v09_commit_scoreboard #(.MAX_WB(LIMIT), .MAX_STORE(LIMIT)) sb (
        .clk(clk), .sb_rst(rst), .wb_commit_valid(wb_commit_valid),
        .wb_commit_pc(wb_pc), .wb_commit_data(wb_data), .wb_commit_rd(wb_rd),
        .store_commit_valid(store_commit_valid), .store_commit_pc(store_pc),
        .store_commit_addr(store_addr), .store_commit_data(store_data),
        .check_finish(sb_finish), .wb_count(wb_count), .store_count(store_count),
        .error_count(sb_errors), .check_done(sb_done), .check_pass(sb_pass)
    );

    reg [23:0] exec_kind [0:LIMIT-1];
    reg [31:0] exec_pc [0:LIMIT-1], exec_word [0:LIMIT-1], exec_aux [0:LIMIT-1];
    reg [31:0] mem_pc_expected [0:LIMIT-1], mem_addr_expected [0:LIMIT-1];
    reg mem_write_expected [0:LIMIT-1], mem_error_expected [0:LIMIT-1];
    reg [31:0] ram_addr [0:LIMIT-1], ram_data [0:LIMIT-1];
    integer n_exec = 0, n_mem = 0, n_ram = 0, n_fault = 0;
    integer n_mdu = 0, n_branch = 0;
    integer exec_seen = 0, req_seen = 0, resp_seen = 0, fault_seen = 0;
    integer mdu_started = 0, mdu_finished = 0, branches = 0;
    integer mem_stalls = 0, load_stalls = 0, if_holds = 0;
    integer checks = 0, errors = 0, ix;
    reg pending = 0;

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

    task read_golden;
        integer file_id, fields;
        reg [23:0] kind;
        reg [4:0] rd;
        reg [31:0] pc, word, value, aux;
        begin
            file_id = $fopen(GOLDEN_FILE, "r");
            if (!file_id) $fatal(1, "Cannot open %0s", GOLDEN_FILE);
            while (!$feof(file_id)) begin
                fields = $fscanf(file_id, "%s %h %h %h %h %h", kind, pc, word, rd, value, aux);
                if (fields == 6) begin
                    if (kind == "RAM") begin
                        if (n_ram >= LIMIT || aux[1:0] != 0 || aux[31:2] >= DMEM_WORDS)
                            $fatal(1, "Invalid RAM expectation at address %h", aux);
                        ram_addr[n_ram] = aux;
                        ram_data[n_ram] = value;
                        n_ram = n_ram + 1;
                    end else begin
                        if (n_exec >= LIMIT || pc < PC_BASE ||
                            pc >= PC_BASE + PROGRAM_WORDS * 4 || pc[1:0] != 0)
                            $fatal(1, "Invalid EX expectation at PC %h", pc);
                        exec_kind[n_exec] = kind;
                        exec_pc[n_exec] = pc;
                        exec_word[n_exec] = word;
                        exec_aux[n_exec] = aux;
                        n_exec = n_exec + 1;

                        case (kind)
                            "WB", "MDU", "LD": if (rd != 0) sb.expect_wb(pc, rd, value);
                            "ST": sb.expect_store(pc, aux, value);
                            "LF", "SF", "BR": begin end
                            default: $fatal(1, "Unknown golden event %0s", kind);
                        endcase
                        case (kind)
                            "LD", "ST", "LF", "SF": begin
                                mem_pc_expected[n_mem] = pc;
                                mem_addr_expected[n_mem] = aux;
                                mem_write_expected[n_mem] = (kind == "ST" || kind == "SF");
                                mem_error_expected[n_mem] = (kind == "LF" || kind == "SF");
                                if (mem_error_expected[n_mem]) n_fault = n_fault + 1;
                                n_mem = n_mem + 1;
                            end
                            "MDU": n_mdu = n_mdu + 1;
                            "BR": n_branch = n_branch + 1;
                            default: begin end
                        endcase
                    end
                end else if (!$feof(file_id) || fields > 0) begin
                    $fatal(1, "Incomplete golden record after %0d instructions", n_exec);
                end
            end
            $fclose(file_id);
            if (n_exec == 0 || n_mem == 0 || n_ram == 0)
                $fatal(1, "Golden reference must include EX, MEM and RAM checks");
        end
    endtask

    always @(posedge clk) begin
        if (!rst) begin
            check(!unsupported && !fetch_error, "no unsupported instruction or fetch error");
            if (mem_stall) mem_stalls = mem_stalls + 1;
            if (load_use) load_stalls = load_stalls + 1;
            if (if_hold) if_holds = if_holds + 1;
            if (branch_valid) branches = branches + 1;
            if (mdu_start) mdu_started = mdu_started + 1;
            if (mdu_result) mdu_finished = mdu_finished + 1;

            if (dut.u_cpu.ex_valid && !dut.u_cpu.front_stall) begin
                check(exec_seen < n_exec, "no extra instruction reaches EX completion");
                if (exec_seen < n_exec) begin
                    if ({dut.u_cpu.ex_pc, dut.u_cpu.ex_inst} !==
                        {exec_pc[exec_seen], exec_word[exec_seen]})
                        $display("EX[%0d] expected %h/%h got %h/%h", exec_seen,
                                 exec_pc[exec_seen], exec_word[exec_seen],
                                 dut.u_cpu.ex_pc, dut.u_cpu.ex_inst);
                    check({dut.u_cpu.ex_pc, dut.u_cpu.ex_inst} ===
                          {exec_pc[exec_seen], exec_word[exec_seen]}, "EX PC and machine word");
                    check(branch_valid === (exec_kind[exec_seen] == "BR"), "branch resolves once in EX");
                    check(mdu_result === (exec_kind[exec_seen] == "MDU"), "MDU result completes in EX");
                    if (exec_kind[exec_seen] == "BR")
                        check(redirect === (exec_aux[exec_seen] != 0) &&
                              redirect_pc === exec_aux[exec_seen], "branch direction and target");
                    if (exec_kind[exec_seen] == "MDU")
                        check(mdu_div_zero === exec_aux[exec_seen][0], "MDU divide-by-zero flag");
                end
                exec_seen = exec_seen + 1;
            end

            if (req_fire) begin
                check(!pending && req_seen < n_mem, "single outstanding DMEM request");
                if (req_seen < n_mem) begin
                    if ({dut.u_cpu.mem_pc, dut.u_cpu.u_dmem.req_addr, dut.u_cpu.u_dmem.req_write} !==
                        {mem_pc_expected[req_seen], mem_addr_expected[req_seen], mem_write_expected[req_seen]})
                        $display("MEM[%0d] expected pc=%h addr=%h wr=%b got pc=%h addr=%h wr=%b",
                                 req_seen, mem_pc_expected[req_seen], mem_addr_expected[req_seen],
                                 mem_write_expected[req_seen], dut.u_cpu.mem_pc,
                                 dut.u_cpu.u_dmem.req_addr, dut.u_cpu.u_dmem.req_write);
                    check({dut.u_cpu.mem_pc, dut.u_cpu.u_dmem.req_addr, dut.u_cpu.u_dmem.req_write} ===
                          {mem_pc_expected[req_seen], mem_addr_expected[req_seen], mem_write_expected[req_seen]},
                          "DMEM request PC, byte address and direction");
                end
                pending = 1;
                req_seen = req_seen + 1;
            end

            if (resp_fire) begin
                check(pending && !req_fire && resp_seen < n_mem, "response pairs with earlier request");
                if (resp_seen < n_mem) begin
                    check(dut.u_cpu.mem_pc === mem_pc_expected[resp_seen] &&
                          dut.u_cpu.mem_alu_result === mem_addr_expected[resp_seen],
                          "MEM slot retains PC and byte address until response");
                    check(fault_valid === mem_error_expected[resp_seen], "response fault status");
                    check(store_commit_valid ===
                          (mem_write_expected[resp_seen] && !mem_error_expected[resp_seen]),
                          "only successful Store responses commit");
                    if (mem_error_expected[resp_seen])
                        check({fault_pc, fault_addr, fault_store} ===
                              {mem_pc_expected[resp_seen], mem_addr_expected[resp_seen], mem_write_expected[resp_seen]},
                              "fault PC, byte address and direction");
                end
                pending = 0;
                resp_seen = resp_seen + 1;
            end else begin
                check(!store_commit_valid && !fault_valid, "no Store or fault outside a response");
            end
            if (fault_valid) fault_seen = fault_seen + 1;
            check(store_commit_valid === dut.u_cpu.u_dmem.store_commit_fire,
                  "Store trace equals the physical memory write event");
        end
    end

    initial begin
        #1;
        read_golden;
        repeat (3) @(negedge clk);
        rst = 0;
        wait (done);
        repeat (4) @(negedge clk);
        check(exec_seen == n_exec, "complete EX trace");
        check(req_seen == n_mem && resp_seen == n_mem && !pending, "complete DMEM trace");
        check(fault_seen == n_fault && fault_sticky === (n_fault != 0), "faults and sticky flag");
        check(branches == n_branch, "complete branch stream");
        check(mdu_started == n_mdu && mdu_finished == n_mdu, "complete MDU stream");
        check(mem_stalls > 0 && if_holds > 0, "actual MEM/IF backpressure");
        check(cache_hits > 0 && cache_misses > 0, "actual I-Cache hits and misses");
        check(dut.u_cpu.u_regfile.regs[0] === 0, "r0 stays zero");
        for (ix = 0; ix < n_ram; ix = ix + 1) begin
            if (dut.u_cpu.u_dmem.mem[ram_addr[ix][31:2]] !== ram_data[ix])
                $display("RAM addr=%h expected=%h actual=%h", ram_addr[ix], ram_data[ix],
                         dut.u_cpu.u_dmem.mem[ram_addr[ix][31:2]]);
            check(dut.u_cpu.u_dmem.mem[ram_addr[ix][31:2]] === ram_data[ix], "final RAM word");
        end
        sb_finish = 1;
        @(negedge clk);
        sb_finish = 0;
        check(sb_done && sb_pass, "independent commit scoreboard");
        $display("B25 FPGA CHECKS=%0d ERRORS=%0d SB_ERRORS=%0d EX=%0d/%0d WB=%0d STORE=%0d REQ=%0d RESP=%0d FAULT=%0d STICKY=%b",
                 checks, errors, sb_errors, exec_seen, n_exec, wb_count, store_count,
                 req_seen, resp_seen, fault_seen, fault_sticky);
        $display("B25 FPGA CONTROL MDU=%0d/%0d BRANCH=%0d MEM_STALL=%0d LOAD_USE=%0d IF_HOLD=%0d HIT=%0d MISS=%0d",
                 mdu_started, mdu_finished, branches, mem_stalls, load_stalls, if_holds,
                 cache_hits, cache_misses);
        if (errors != 0 || sb_errors != 0) $fatal(1, "B25 FPGA CPU failed");
        $display("ALL TESTS PASSED (B25 FPGA CPU)");
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "B25 FPGA CPU timeout");
    end
endmodule
