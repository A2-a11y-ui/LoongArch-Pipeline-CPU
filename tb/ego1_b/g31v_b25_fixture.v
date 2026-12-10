`timescale 1ns/1ps
// Test-only port adapter for the original FPGA scoreboards. Its ROM
// fixture uses a separate image and window, with the production fetch path.
module g31v_b25_fixture #(
    parameter [31:0] PC_BASE = 32'h1000,
    parameter integer PROGRAM_WORDS = 97,
    parameter IMEM_FILE = "tb/personal_b/programs/personal_b25.mem",
    parameter integer DMEM_WORDS = 256,
    parameter integer DMEM_READ_LATENCY = 8,
    parameter integer DMEM_WRITE_LATENCY = 11
) (
    input  wire        clk, rst,
    output wire        wb_commit_valid,
    output wire [31:0] wb_commit_pc, wb_commit_data,
    output wire [4:0]  wb_commit_rd,
    output wire        mem_store_commit_valid,
    output wire [31:0] mem_store_commit_pc, mem_store_commit_addr, mem_store_commit_data,
    output wire        dmem_req_fire, dmem_resp_fire,
    output wire        mem_fault_valid, mem_fault_store,
    output wire [31:0] mem_fault_pc, mem_fault_addr,
    output wire        fault_sticky, program_done, id_unsupported, fetch_error_fire,
    output wire        mem_stall, load_use_stall, if_resp_hold,
    output wire        branch_resolve_valid, branch_redirect,
    output wire [31:0] branch_redirect_pc,
    output wire        mdu_start_fire, mdu_result_fire, mdu_div_zero,
    output wire [31:0] cache_hits, cache_misses, cache_refills,
    output wire        mdu_busy, mdu_done, if_resp_fire, adapter_busy, id_raw_hazard,
    output reg  [31:0] backing_transactions
);
    localparam [8:0] WORDS = PROGRAM_WORDS;
    initial if (PC_BASE != 32'h1000 || DMEM_WORDS != 256 || PROGRAM_WORDS < 1 || PROGRAM_WORDS > 256)
        $fatal(1, "Invalid B25 fixture configuration");
    pipeline_cpu_fpga_banked #(
        .DMEM_READ_LATENCY(DMEM_READ_LATENCY), .DMEM_WRITE_LATENCY(DMEM_WRITE_LATENCY),
        .USE_G31V(1), .ROM_IMAGE(IMEM_FILE)
    ) u_banked (
        .clk(clk), .rst(rst), .case_words(WORDS), .rom_base_word(16'd0), .rom_words(WORDS),
        .wb_valid(wb_commit_valid), .wb_pc(wb_commit_pc), .wb_rd(wb_commit_rd), .wb_data(wb_commit_data),
        .store_valid(mem_store_commit_valid), .store_pc(mem_store_commit_pc),
        .store_addr(mem_store_commit_addr), .store_data(mem_store_commit_data),
        .branch_valid(branch_resolve_valid), .branch_taken(branch_redirect), .branch_target(branch_redirect_pc),
        .dmem_req(dmem_req_fire), .dmem_resp(dmem_resp_fire),
        .mdu_start(mdu_start_fire), .mdu_result(mdu_result_fire),
        .fault_sticky(fault_sticky), .program_done(program_done)
    );
    assign mem_fault_valid = u_banked.mem_fault;
    assign mem_fault_store = u_banked.mem_fault_store;
    assign mem_fault_pc = u_banked.mem_fault_pc;
    assign mem_fault_addr = u_banked.mem_fault_addr;
    assign id_unsupported = u_banked.unsupported;
    assign fetch_error_fire = u_banked.fetch_fault;
    assign mem_stall = u_banked.g_g31v_core.u_cpu.mem_stall;
    assign id_raw_hazard = u_banked.g_g31v_core.u_cpu.id_raw_hazard;
    assign load_use_stall = u_banked.g_g31v_core.u_cpu.load_use_stall;
    assign if_resp_hold = u_banked.cache_valid && !u_banked.core_ready;
    assign mdu_div_zero = u_banked.g_g31v_core.u_cpu.mdu_div_zero;
    assign cache_hits = u_banked.g_credit.u_adapter.cache_hit_count;
    assign cache_misses = u_banked.g_credit.u_adapter.cache_miss_count;
    assign cache_refills = u_banked.g_credit.u_adapter.cache_refill_words;
    assign mdu_busy = u_banked.mdu_busy;
    assign mdu_done = u_banked.mdu_done;
    assign if_resp_fire = u_banked.cache_valid && u_banked.core_ready;
    assign adapter_busy = u_banked.cache_busy;
    always @(posedge clk) begin
        if (rst)
            backing_transactions <= 0;
        else if (u_banked.rom_ready)
            backing_transactions <= backing_transactions + 1'b1;
    end
endmodule
