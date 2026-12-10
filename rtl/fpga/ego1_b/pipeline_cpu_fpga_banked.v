`timescale 1ns/1ps
// Dynamic counterpart of pipeline_cpu_fpga. Both configurations share
// the program window, ROM interface and terminal-drain accounting.
module pipeline_cpu_fpga_banked #(
    parameter integer DMEM_READ_LATENCY = 4,
    parameter integer DMEM_WRITE_LATENCY = 5,
    parameter USE_G31V = 1,
    parameter ROM_IMAGE = "g31v_program.mem"
) (
    input  wire        clk, rst,
    input  wire [8:0]  case_words,
    input  wire [15:0] rom_base_word,
    input  wire [8:0]  rom_words,
    output wire        wb_valid,
    output wire [31:0] wb_pc, wb_data,
    output wire [4:0]  wb_rd,
    output wire        store_valid,
    output wire [31:0] store_pc, store_addr, store_data,
    output wire        branch_valid, branch_taken,
    output wire [31:0] branch_target, event_ex_pc,
    output wire        retire_valid,
    output wire [2:0]  mdu_op,
    output wire [31:0] mdu_a, mdu_b, mdu_data,
    output wire        dmem_req, dmem_resp, mdu_start, mdu_result,
    output wire        fault_valid,
    output wire [31:0] fault_pc, fault_addr,
    output wire [2:0]  fault_kind,
    output reg         fault_sticky,
    output reg         program_done,
    output reg  [31:0] stop_pc,
    output wire        execution_idle
);
    localparam [31:0] PC_BASE = 32'h00001000;
    localparam integer DRAIN_CYCLES = 16;
    wire pc_valid, cache_req_ready;
    wire [31:0] next_pc;
    wire in_window = next_pc[31:12] == PC_BASE[31:12] &&
                     next_pc[1:0] == 0 && next_pc[11:2] < {1'b0, case_words};
    // The core kills the resolving edge through its raw redirect. G31V can
    // issue a speculative request on that edge; the one registered redirect
    // then stops the IF side, drops both credits, and moves to the target.
    wire request_enabled = USE_G31V || !branch_taken;
    reg redirect_q;
    reg [31:0] redirect_pc_q;
    always @(posedge clk) begin
        redirect_q <= !rst && branch_taken;
        redirect_pc_q <= branch_target;
    end
    pc_if_controller #(.RESET_PC(PC_BASE)) u_pc (
        .clk(clk), .rst(rst), .redirect(redirect_q), .redirect_pc(redirect_pc_q),
        .if_req_valid(pc_valid), .if_req_addr(next_pc),
        .if_req_ready(in_window && cache_req_ready && request_enabled)
    );

    wire cache_busy, cache_valid, cache_error, core_ready;
    wire [31:0] cache_pc, cache_inst;
    wire rom_req, rom_ready, rom_addr_valid;
    wire [31:0] rom_addr, rom_data;
    wire [31:0] architectural_if_pc = {PC_BASE[31:12], cache_pc[11:0]};
    // Core ready already includes Load-use, downstream hold and redirect.
    generate if (USE_G31V) begin : g_credit
        icache_if_adapter_credit_a u_adapter (
            .clk(clk), .rst(rst),
            .if_req_valid(pc_valid && in_window && request_enabled),
            .if_req_addr({20'b0, next_pc[11:0]}), .if_req_ready(cache_req_ready),
            .if_resp_valid(cache_valid), .if_resp_ready(core_ready),
            .if_resp_pc(cache_pc), .if_resp_inst(cache_inst), .if_resp_error(cache_error),
            .redirect(redirect_q), .busy(cache_busy),
            .mem_req(rom_req), .mem_addr(rom_addr), .mem_ready(rom_ready),
            .mem_rdata(rom_data), .mem_addr_valid(rom_addr_valid),
            .cache_hit_count(), .cache_miss_count(), .cache_refill_words()
        );
    end else begin : g_legacy
        icache_if_adapter u_adapter (
            .clk(clk), .rst(rst),
            .if_req_valid(pc_valid && in_window && request_enabled),
            .if_req_addr({20'b0, next_pc[11:0]}), .if_req_ready(cache_req_ready),
            .if_resp_valid(cache_valid), .if_resp_ready(core_ready),
            .if_resp_pc(cache_pc), .if_resp_inst(cache_inst), .if_resp_error(cache_error),
            .redirect(redirect_q), .busy(cache_busy),
            .mem_req(rom_req), .mem_addr(rom_addr), .mem_ready(rom_ready),
            .mem_rdata(rom_data), .mem_addr_valid(rom_addr_valid),
            .cache_hit_count(), .cache_miss_count(), .cache_refill_words()
        );
    end endgenerate

    personal_test_rom #(.INIT_FILE(ROM_IMAGE)) u_rom (
        .clk(clk), .rst(rst), .bank_valid(case_words != 0),
        .rom_base_word(rom_base_word), .case_words(rom_words),
        .mem_req(rom_req), .mem_addr(rom_addr), .mem_ready(rom_ready),
        .mem_addr_valid(rom_addr_valid), .mem_rdata(rom_data)
    );

    wire unsupported, mem_fault, mem_fault_store;
    wire [31:0] mem_fault_pc, mem_fault_addr;
    wire mdu_busy, mdu_done;
    wire fetch_fault = cache_valid && core_ready && cache_error;
    generate if (USE_G31V) begin : g_g31v_core
        pipeline_cpu_core_g31v #(
            .DMEM_READ_LATENCY(DMEM_READ_LATENCY), .DMEM_WRITE_LATENCY(DMEM_WRITE_LATENCY),
            .ENABLE_EX_FORWARDING(1)
        ) u_cpu (
            .clk(clk), .rst(rst),
            .if_valid(cache_valid && !cache_error), .if_pc(architectural_if_pc),
            .if_inst(cache_inst), .if_ready(core_ready),
            .branch_resolve_valid(branch_valid), .branch_redirect(branch_taken),
            .branch_redirect_pc(branch_target),
            .wb_commit_valid(wb_valid), .wb_commit_pc(wb_pc),
            .wb_commit_rd(wb_rd), .wb_commit_data(wb_data),
            .mem_store_commit_valid(store_valid), .mem_store_commit_pc(store_pc),
            .mem_store_commit_addr(store_addr), .mem_store_commit_data(store_data),
            .load_use_stall(), .id_unsupported(unsupported), .id_raw_hazard(),
            .mem_stall(), .dmem_req_fire(dmem_req), .dmem_resp_fire(dmem_resp),
            .mem_fault_valid(mem_fault), .mem_fault_pc(mem_fault_pc),
            .mem_fault_addr(mem_fault_addr), .mem_fault_store(mem_fault_store),
            .mdu_start_fire(mdu_start), .mdu_busy(mdu_busy), .mdu_done(mdu_done),
            .mdu_result_fire(mdu_result), .mdu_div_zero(),
            .observe_retire_valid(retire_valid), .observe_ex_pc(event_ex_pc),
            .observe_mdu_op(mdu_op), .observe_mdu_a(mdu_a), .observe_mdu_b(mdu_b),
            .observe_mdu_result(mdu_data)
        );
    end else begin : g_legacy_core
        // Legacy is retained only for the isolated performance comparison.
        assign retire_valid = 1'b0;
        assign event_ex_pc = 32'b0;
        assign mdu_op = 3'b0;
        assign {mdu_a, mdu_b, mdu_data} = 96'b0;
        pipeline_cpu_core_v08_mdu_datapath #(
            .DMEM_READ_LATENCY(DMEM_READ_LATENCY), .DMEM_WRITE_LATENCY(DMEM_WRITE_LATENCY)
        ) u_cpu (
            .clk(clk), .rst(rst),
            .if_valid(cache_valid && !cache_error), .if_pc(architectural_if_pc),
            .if_inst(cache_inst), .if_ready(core_ready),
            .branch_resolve_valid(branch_valid), .branch_redirect(branch_taken),
            .branch_redirect_pc(branch_target),
            .wb_commit_valid(wb_valid), .wb_commit_pc(wb_pc),
            .wb_commit_rd(wb_rd), .wb_commit_data(wb_data),
            .mem_store_commit_valid(store_valid), .mem_store_commit_pc(store_pc),
            .mem_store_commit_addr(store_addr), .mem_store_commit_data(store_data),
            .load_use_stall(), .id_unsupported(unsupported), .id_raw_hazard(),
            .mem_stall(), .dmem_req_fire(dmem_req), .dmem_resp_fire(dmem_resp),
            .mem_fault_valid(mem_fault), .mem_fault_pc(mem_fault_pc),
            .mem_fault_addr(mem_fault_addr), .mem_fault_store(mem_fault_store),
            .mdu_start_fire(mdu_start), .mdu_busy(mdu_busy), .mdu_done(mdu_done),
            .mdu_result_fire(mdu_result), .mdu_div_zero()
        );
    end endgenerate

    // Bring fault source flags and their payloads across a clock boundary
    // before selection. In particular, IF backpressure only drives a flag.
    reg mem_fault_q, mem_fault_store_q, fetch_fault_q, unsupported_q;
    reg [31:0] mem_fault_pc_q, mem_fault_addr_q, fetch_fault_pc_q;
    always @(posedge clk) begin
        mem_fault_q <= !rst && mem_fault;
        fetch_fault_q <= !rst && fetch_fault;
        unsupported_q <= !rst && unsupported;
        mem_fault_store_q <= mem_fault_store;
        mem_fault_pc_q <= mem_fault_pc;
        mem_fault_addr_q <= mem_fault_addr;
        fetch_fault_pc_q <= architectural_if_pc;
    end
    assign fault_valid = !rst && (mem_fault_q || fetch_fault_q || unsupported_q);
    assign fault_kind = mem_fault_q ? (mem_fault_store_q ? 3'd2 : 3'd1) :
                        fetch_fault_q ? 3'd3 : unsupported_q ? 3'd4 : 3'd0;
    assign fault_pc = mem_fault_q ? mem_fault_pc_q : fetch_fault_q ? fetch_fault_pc_q : 32'b0;
    assign fault_addr = mem_fault_q ? mem_fault_addr_q : fetch_fault_q ? fetch_fault_pc_q : 32'b0;

    // Backpressure (including unforwardable operands) prevents quiet drain.
    // Extra quiet cycles cover EX/MEM/WB and allow a retiring branch to
    // redirect back into the window before reporting a stop.
    // Sample the independent pipeline activity sources before fanning
    // the drain decision out to the checker. Sixteen cycles of the
    // registered quiet state exceed any unstalled pipeline depth.
    reg fetch_busy_q, core_busy_q, event_q;
    wire quiet = !(fetch_busy_q || core_busy_q || event_q);
    reg [4:0] quiet_count;
    assign execution_idle = program_done && quiet && !rst;
    always @(posedge clk) begin
        if (rst) begin
            fetch_busy_q <= 1;
            core_busy_q <= 1;
            event_q <= 1;
            quiet_count <= 0;
            program_done <= 0;
            stop_pc <= 0;
            fault_sticky <= 0;
        end else begin
            fetch_busy_q <= in_window || cache_busy || branch_taken || redirect_q;
            core_busy_q <= !core_ready || mdu_busy || mdu_done;
            event_q <= branch_valid || wb_valid || store_valid ||
                       dmem_req || dmem_resp || fault_valid;
            if (fault_valid)
                fault_sticky <= 1;
            if (!program_done) begin
                if (!quiet)
                    quiet_count <= 0;
                else if (quiet_count == DRAIN_CYCLES - 1) begin
                    stop_pc <= next_pc;
                    program_done <= 1;
                end else
                    quiet_count <= quiet_count + 1'b1;
            end
        end
    end
endmodule
