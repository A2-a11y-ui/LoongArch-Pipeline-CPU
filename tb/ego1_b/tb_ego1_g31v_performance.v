`timescale 1ns/1ps
// Same observation boundary as A's static benchmark: WB stage valid,
// including retiring branches, stores and instructions without a GPR write.
module tb_ego1_g31v_performance;
    parameter integer OPTIMIZED = 0;
    parameter integer WORDS = 86;
    localparam [31:0] END_PC = 32'h1000 + WORDS * 4;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1;
    wire retire, ex_complete, wb, store, branch, taken, dm_req, dm_resp;
    wire mdu_start, mdu_result, mdu_done, unexpected_fault, done;
    wire [31:0] retire_pc, ex_pc, ex_inst, wb_pc, wb_data, store_pc, store_addr, store_data;
    wire [31:0] target, stop_pc;
    wire [4:0] wb_rd;

`ifdef G31V_STATIC
    pipeline_cpu_fpga_fetch_timing_a #(
        .PROGRAM_WORDS(WORDS), .IMEM_FILE("program.mem"),
        .DMEM_READ_LATENCY(8), .DMEM_WRITE_LATENCY(11),
        .ENABLE_EX_FORWARDING(1), .ENABLE_FAST_FETCH(OPTIMIZED ? 3 : 0)
    ) dut (
        .clk(clk), .rst(rst), .program_done(done), .fault_sticky(unexpected_fault),
        .wb_commit_valid(wb), .wb_commit_pc(wb_pc), .wb_commit_rd(wb_rd), .wb_commit_data(wb_data),
        .mem_store_commit_valid(store), .mem_store_commit_pc(store_pc),
        .mem_store_commit_addr(store_addr), .mem_store_commit_data(store_data),
        .branch_resolve_valid(branch), .branch_redirect(taken), .branch_redirect_pc(target),
        .dmem_req_fire(dm_req), .dmem_resp_fire(dm_resp),
        .mdu_start_fire(mdu_start), .mdu_result_fire(mdu_result), .mdu_done(mdu_done)
    );
    assign stop_pc = dut.pc_req_addr;
    assign retire = dut.u_cpu.wb_valid;
    assign retire_pc = dut.u_cpu.wb_pc;
    assign ex_complete = dut.u_cpu.ex_valid && !dut.u_cpu.front_stall;
    assign ex_pc = dut.u_cpu.ex_pc;
    assign ex_inst = dut.u_cpu.ex_inst;
`else
    reg [8:0] bank_words;
    reg [15:0] bank_base;
    always @(posedge clk) if (rst) begin
        bank_words <= WORDS;
        bank_base <= 16'd8;
    end
    wire fault_valid, fault_sticky;
    assign unexpected_fault = fault_valid || fault_sticky;
    pipeline_cpu_fpga_banked #(
        .USE_G31V(OPTIMIZED), .ROM_IMAGE("perf_bank.mem")
    ) dut (
        .clk(clk), .rst(rst), .case_words(bank_words),
        .rom_base_word(bank_base), .rom_words(bank_words),
        .wb_valid(wb), .wb_pc(wb_pc), .wb_rd(wb_rd), .wb_data(wb_data),
        .store_valid(store), .store_pc(store_pc), .store_addr(store_addr), .store_data(store_data),
        .branch_valid(branch), .branch_taken(taken), .branch_target(target),
        .dmem_req(dm_req), .dmem_resp(dm_resp), .mdu_start(mdu_start), .mdu_result(mdu_result),
        .fault_valid(fault_valid), .fault_sticky(fault_sticky), .program_done(done), .stop_pc(stop_pc)
    );
    assign mdu_done = dut.mdu_done;
    generate if (OPTIMIZED) begin : g_opt_probes
        assign retire = dut.g_g31v_core.u_cpu.wb_valid;
        assign retire_pc = dut.g_g31v_core.u_cpu.wb_pc;
        assign ex_complete = dut.g_g31v_core.u_cpu.ex_valid && !dut.g_g31v_core.u_cpu.front_stall;
        assign ex_pc = dut.g_g31v_core.u_cpu.ex_pc;
        assign ex_inst = dut.g_g31v_core.u_cpu.ex_inst;
        always @(posedge clk) if (!rst) begin
            if ({1'b0, dut.g_credit.u_adapter.count} +
                (dut.g_credit.u_adapter.pending ? 3'd1 : 3'd0) > 3'd2)
                $fatal(1, "Two-credit capacity exceeded");
            if ((taken || dut.redirect_q || dut.g_credit.u_adapter.draining) &&
                dut.cache_valid && dut.core_ready)
                $fatal(1, "Wrong-path instruction delivered");
        end
    end else begin : g_legacy_probes
        assign retire = dut.g_legacy_core.u_cpu.wb_valid;
        assign retire_pc = dut.g_legacy_core.u_cpu.wb_pc;
        assign ex_complete = dut.g_legacy_core.u_cpu.ex_valid && !dut.g_legacy_core.u_cpu.front_stall;
        assign ex_pc = dut.g_legacy_core.u_cpu.ex_pc;
        assign ex_inst = dut.g_legacy_core.u_cpu.ex_inst;
    end endgenerate
    reg expected_redirect = 0;
    reg [31:0] expected_target;
    always @(posedge clk) if (!rst) begin
        if (dut.redirect_q !== expected_redirect ||
            (expected_redirect && dut.redirect_pc_q !== expected_target))
            $fatal(1, "Wrapper must redirect once at the correct target on the next edge");
        expected_redirect <= taken;
        if (taken) expected_target <= target;
    end
`endif

    reg [31:0] image [0:255];
    integer fd, cycles = 0, last_retire = 0, done_cycle = 0;
    integer n_retire = 0, n_wb = 0, n_store = 0, n_branch = 0, n_redirect = 0, n_ex = 0;
    integer n_req = 0, n_resp = 0, n_start = 0, n_result = 0;
    reg dmem_outstanding = 0;
    initial begin
        $readmemh("program.mem", image);
        fd = $fopen("events.csv", "w");
        if (!fd) $fatal(1, "Could not open event log");
        $fdisplay(fd, "event,pc,field1,field2");
        repeat (5) @(negedge clk);
        rst = 0;
        wait (done === 1'b1);
        repeat (50) @(negedge clk);
        if (stop_pc !== END_PC || n_retire == 0 || n_ex != n_retire || done_cycle < last_retire ||
            dmem_outstanding || n_req != n_resp || n_start != n_result)
            $fatal(1, "Completion or transaction mismatch stop=%h retired=%0d EX=%0d", stop_pc, n_retire, n_ex);
        $display("G31V PERF RESULT CYCLES=%0d DONE=%0d RETIRE=%0d WB=%0d STORE=%0d BR=%0d REDIRECT=%0d MDU=%0d DMEM=%0d ERRORS=0",
                 last_retire, done_cycle, n_retire, n_wb, n_store, n_branch, n_redirect, n_result, n_resp);
        $fclose(fd);
        $finish;
    end
    always @(posedge clk) if (!rst) begin
        cycles = cycles + 1;
        if (unexpected_fault !== 1'b0) $fatal(1, "CPU or instruction fetch fault");
        if (done && done_cycle == 0) done_cycle = cycles;
        if (ex_complete) begin
            if (ex_pc < 32'h1000 || ex_pc >= END_PC || ex_pc[1:0] != 0 ||
                ex_inst !== image[(ex_pc - 32'h1000) >> 2])
                $fatal(1, "EX machine word differs from the workload at %h", ex_pc);
            n_ex = n_ex + 1;
        end
        if (retire) begin
            n_retire = n_retire + 1;
            last_retire = cycles;
            $fdisplay(fd, "RETIRE,%08h,00000000,00000000", retire_pc);
        end
        if (wb) begin
            n_wb = n_wb + 1;
            $fdisplay(fd, "WB,%08h,%08h,%08h", wb_pc, {27'b0, wb_rd}, wb_data);
        end
        if (store) begin
            n_store = n_store + 1;
            $fdisplay(fd, "STORE,%08h,%08h,%08h", store_pc, store_addr, store_data);
        end
        if (branch) begin
            n_branch = n_branch + 1;
            if (taken) n_redirect = n_redirect + 1;
            $fdisplay(fd, "BR,%08h,%08h,%08h", ex_pc, {31'b0,taken}, target);
        end
        if (dm_req) begin
            if (dmem_outstanding) $fatal(1, "Overlapping DMEM requests");
            dmem_outstanding = 1;
            n_req = n_req + 1;
        end
        if (dm_resp) begin
            if (!dmem_outstanding || dm_req) $fatal(1, "Unexpected DMEM response");
            dmem_outstanding = 0;
            n_resp = n_resp + 1;
        end
        if (mdu_start) n_start = n_start + 1;
        if (mdu_result) begin
            if (!mdu_done) $fatal(1, "MDU result without completion");
            n_result = n_result + 1;
        end
    end
    initial #1000000 $fatal(1, "G31V benchmark watchdog");
endmodule
