`timescale 1ns/1ps
// Simulation-only B model. No real ROM, CPU or checker arithmetic.
// Canceled work is kept as a delayed internal event and explicitly dropped.
module mock_ego1_b (
    input wire clk, rst, case_req,
    input wire [7:0] active_case_id,
    input wire cpu_rst, check_init, run_enable, check_finish,
    input integer prep_delay, execution_delay, settlement_delay,
    input wire golden_pass,
    output reg case_ready, case_available, program_done, check_done, check_pass,
    output integer handshakes, requests, bank_drops, checker_drops,
    output integer init_count, finish_count,
    output reg [7:0] bank_id
);
    reg pending, served, settling;
    reg [7:0] pending_id;
    integer bank_timer, old_bank_timer, run_timer, settle_timer, old_check_timer;
    always @(posedge clk) begin
        if (rst) begin
            pending <= 0; served <= 0; settling <= 0;
            case_ready <= 0; case_available <= 0; pending_id <= 0; bank_id <= 0;
            bank_timer <= 0; old_bank_timer <= 0;
            program_done <= 0; run_timer <= 0;
            check_done <= 0; check_pass <= 0; settle_timer <= 0; old_check_timer <= 0;
            handshakes <= 0; requests <= 0; bank_drops <= 0; checker_drops <= 0;
            init_count <= 0; finish_count <= 0;
        end else begin
            if (old_bank_timer > 0) begin
                old_bank_timer <= old_bank_timer - 1;
                if (old_bank_timer == 1) bank_drops <= bank_drops + 1;
            end
            if (old_check_timer > 0) begin
                old_check_timer <= old_check_timer - 1;
                if (old_check_timer == 1) checker_drops <= checker_drops + 1;
            end
            if (!case_req) begin
                if (pending && !case_ready) begin
                    if (old_bank_timer > 1) $fatal(1,"Mock bank cancellation slot occupied");
                    old_bank_timer <= bank_timer;
                end
                pending <= 0; served <= 0; case_ready <= 0; case_available <= 0;
            end else if (!served && !pending) begin
                pending <= 1; pending_id <= active_case_id;
                bank_timer <= prep_delay; requests <= requests + 1;
            end else if (pending && case_ready) begin
                // The sole accepted edge. Preserve bank metadata across cpu_rst.
                handshakes <= handshakes + 1;
                if (case_available) bank_id <= pending_id;
                pending <= 0; served <= 1; case_ready <= 0;
            end else if (pending) begin
                if (bank_timer <= 1) begin
                    case_ready <= 1;
                    case_available <= (pending_id == 0 || pending_id == 75);
                end else bank_timer <= bank_timer - 1;
            end
            if (cpu_rst) begin
                run_timer <= 0; program_done <= 0;
            end else if (run_enable && !program_done) begin
                run_timer <= run_timer + 1;
                if (run_timer + 1 >= execution_delay) program_done <= 1;
            end
            // Checker lifetime is independent of cpu_rst.
            if (check_init) begin
                check_done <= 0; check_pass <= 0; settling <= 0;
                init_count <= init_count + 1;
            end else if (!run_enable) begin
                if (settling) begin
                    if (old_check_timer > 1) $fatal(1,"Mock checker cancellation slot occupied");
                    old_check_timer <= settle_timer;
                end
                settling <= 0;
            end else if (check_finish) begin
                finish_count <= finish_count + 1;
                settle_timer <= settlement_delay; settling <= 1;
            end else if (settling) begin
                if (settle_timer <= 1) begin
                    check_done <= 1; check_pass <= golden_pass; settling <= 0;
                end else settle_timer <= settle_timer - 1;
            end
        end
    end
endmodule
