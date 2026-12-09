`timescale 1ns/1ps
module tb_owner_switch_conditioner;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg rst = 1'b1;
    reg owner_raw = 1'b0;
    wire stable3, ready3, stable1, ready1;
    owner_switch_conditioner #(.STABLE_CYCLES(3)) dut3 (
        .clk(clk), .rst(rst), .owner_raw(owner_raw),
        .owner_stable(stable3), .owner_ready(ready3)
    );
    owner_switch_conditioner #(.DEBOUNCE_CYCLES(1)) dut1 (
        .clk(clk), .rst(rst), .owner_raw(owner_raw),
        .owner_stable(stable1), .owner_ready(ready1)
    );

    integer checks = 0, errors = 0, cycles = 0;
    integer age = 0, streak = 0;
    reg delay1 = 0, delay2 = 0, last_sample = 0;
    reg exp_stable3 = 0, exp_ready3 = 0;
    reg exp_stable1 = 0, exp_ready1 = 0;

    task verify;
        input [8*96-1:0] label;
        input actual;
        input expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("ERROR cycle=%0d %0s actual=%b expected=%b", cycles, label, actual, expected);
            end
        end
    endtask

    // Reference is an independent run-length model driven by raw input,
    // not by hierarchical DUT state. Count every qualified sample, including
    // those equal to the accepted output; only the outputs are compared.
    always @(posedge clk) begin
        cycles = cycles + 1;
        if (rst) begin
            age = 0; streak = 0;
            delay1 = 0; delay2 = 0; last_sample = 0;
            exp_stable3 = 0; exp_ready3 = 0;
            exp_stable1 = 0; exp_ready1 = 0;
        end else begin
            if (age >= 2) begin
                if ((streak == 0) || (delay2 != last_sample)) streak = 1;
                else streak = streak + 1;
                last_sample = delay2;
                exp_stable1 = delay2; exp_ready1 = 1;
                if (streak >= 3) begin
                    exp_stable3 = delay2; exp_ready3 = 1;
                end
            end
            delay2 = delay1;
            delay1 = owner_raw;
            if (age < 2) age = age + 1;
        end
        #1;
        verify("N3 owner_ready", ready3, exp_ready3);
        verify("N3 owner_stable", stable3, exp_stable3);
        verify("N1 owner_ready", ready1, exp_ready1);
        verify("N1 owner_stable", stable1, exp_stable1);
    end

    task drive;
        input raw_value;
        input reset_value;
        input integer n;
        integer i;
        begin
            for (i = 0; i < n; i = i + 1) begin
                @(negedge clk); owner_raw = raw_value; rst = reset_value;
                @(posedge clk); #2;
            end
        end
    endtask

    initial begin
        // Start with SW7 already at B: no false initial A qualification.
        drive(1, 1, 2);
        drive(1, 0, 2);
        verify("startup B N1 not yet qualified", ready1, 0);
        verify("startup B N3 not yet qualified", ready3, 0);
        drive(1, 0, 1);
        verify("startup B N1 first actual sample", ready1, 1);
        verify("startup B N1 value", stable1, 1);
        drive(1, 0, 1);
        verify("startup B N3 N-1 boundary", ready3, 0);
        drive(1, 0, 1);
        verify("startup B N3 N boundary", ready3, 1);
        verify("startup B N3 value", stable3, 1);
        // B to A with two raw cycles of bounce; N3 must remain B.
        drive(0, 0, 2);
        drive(1, 0, 4);
        verify("N3 ignores two-sample bounce", stable3, 1);
        verify("N3 ready stays high after bounce", ready3, 1);
        // True B-to-A switch: two synchronization edges + N samples.
        drive(0, 0, 4);
        verify("B to A N-1 boundary", stable3, 1);
        drive(0, 0, 1);
        verify("B to A N boundary", stable3, 0);
        verify("B to A ready sticky", ready3, 1);
        // A to B with repeated one-sample bounce, followed by stable B.
        drive(1, 0, 1); drive(0, 0, 1);
        drive(1, 0, 1); drive(0, 0, 4);
        verify("A to B bounce rejected", stable3, 0);
        drive(1, 0, 4);
        verify("A to B N-1 boundary", stable3, 0);
        drive(1, 0, 1);
        verify("A to B N boundary", stable3, 1);
        drive(1, 0, 8);
        verify("long hold keeps selection", stable3, 1);
        // Reset when B is selected; first actual post-reset value is A.
        drive(1, 1, 2);
        verify("reset clears ready", ready3, 0);
        drive(0, 0, 4);
        verify("startup A N-1 boundary", ready3, 0);
        drive(0, 0, 1);
        verify("startup A qualified", ready3, 1);
        verify("startup A value", stable3, 0);
        // Reset while qualification is pending, then restart at B.
        drive(1, 0, 3);
        verify("pending switch not accepted", stable3, 0);
        drive(1, 1, 1);
        drive(1, 0, 5);
        verify("post-reset B requalified", ready3, 1);
        verify("post-reset B value", stable3, 1);
        // Alternating input during initial qualification must not be accepted.
        drive(0, 1, 1);
        repeat (4) begin drive(0, 0, 1); drive(1, 0, 1); end
        verify("initial bouncing input not qualified N3", ready3, 0);
        drive(1, 0, 5);
        verify("initial bounce then B qualified", ready3, 1);
        verify("initial bounce then B value", stable3, 1);
        $display("OWNER RESULT CYCLES=%0d CHECKS=%0d ERRORS=%0d", cycles, checks, errors);
        if (errors != 0) $fatal(1, "OWNER TEST FAILED");
        $display("ALL TESTS PASSED (owner switch conditioning subset of K01/K04/K05)");
        $finish;
    end
    initial begin
        #100000;
        $fatal(1, "OWNER TEST WATCHDOG TIMEOUT");
    end
endmodule
