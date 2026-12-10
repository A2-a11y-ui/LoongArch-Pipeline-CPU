`timescale 1ns/1ps
// Identical pin-only stimulus and Golden for RTL and Vivado funcsim.
module tb_ego1_b_pins;
    reg clk = 0;
    always #5 clk = !clk;
    reg sys_rst_n = 0, owner_raw = 0;
    reg [4:0] btn_raw = 5'b00100;
    wire [15:0] led;
    wire [7:0] seg0, seg1, digit;
    `ifdef EGO1_NETLIST
    ego1_b_top dut (
    `else
    ego1_b_top #(.USE_MOCK_A(0), .RESET_RELEASE_CYCLES(3),
                 .A_DEBOUNCE_CYCLES(3), .SCAN_CYCLES(32)) dut (
    `endif
        .clk(clk), .sys_rst_n(sys_rst_n), .btn_raw(btn_raw), .owner_raw(owner_raw),
        .led(led), .seg0(seg0), .seg1(seg1), .digit(digit)
    );

    integer checks = 0, errors = 0, cycles = 0, samples = 0;
    integer results = 0, trace_fd, wait_cycles, j;
    reg trace_on = 0, saw_blank_while_busy = 0;
    always @(posedge clk) begin
        #1;
        if (trace_on) begin
            $fdisplay(trace_fd, "%0d,%04h,%02h,%02h,%02h", cycles, led, seg0, seg1, digit);
            samples = samples + 1;
        end
        cycles = cycles + 1;
    end

    task verify;
        input condition;
        input [8*96-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL %0s t=%0t led=%h digits=%h seg=%h/%h",
                         label, $time, led, digit, seg0, seg1);
            end
        end
    endtask
    task tick;
        begin @(posedge clk); #2; end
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
    task expect_result;
        input [7:0] id;
        input passed;
        integer n;
        begin
            n = 0;
            while (!led[9] && n < 250) begin
                tick;
                n = n + 1;
            end
            verify(led[7:0] === id && led[12:8] === (passed ? 5'b10110 : 5'b01010),
                   "result ID, PASS/FAIL, and snapshot-valid LED pins");
            results = results + 1;
        end
    endtask
    function [7:0] expected_segments;
        input [3:0] nibble;
        case (nibble)
            4'h0: expected_segments = 8'h3f;
            4'h1: expected_segments = 8'h06;
            4'h5: expected_segments = 8'h6d;
            4'h8: expected_segments = 8'h7f;
            4'ha: expected_segments = 8'h77;
            4'hb: expected_segments = 8'h7c;
            4'hc: expected_segments = 8'h39;
            4'hd: expected_segments = 8'h5e;
            4'hf: expected_segments = 8'h71;
            default: expected_segments = 8'hxx;
        endcase
    endfunction
    task scan_value;
        input [31:0] value;
        integer n, d;
        reg [7:0] seen, segments;
        begin
            seen = 0;
            repeat (256) tick;
            for (n = 0; n < 256; n = n + 1) begin
                tick;
                verify((digit & (digit - 1'b1)) === 8'b0, "digit selection remains onehot or blank");
                for (d = 0; d < 8; d = d + 1) begin
                    if (digit[d]) begin
                        segments = expected_segments(value[d*4 +: 4]);
                        verify(d < 4 ? seg0 === segments && seg1 === 0 :
                                       seg1 === segments && seg0 === 0, "segment pins equal the display Golden");
                        seen[d] = 1;
                    end
                end
            end
            verify(seen === 8'hff, "all eight digits of the Golden value displayed");
        end
    endtask

    initial begin
        trace_fd = $fopen("pin_trace.csv", "w");
        if (!trace_fd) $fatal(1, "could not open pin trace");
        $fdisplay(trace_fd, "cycle,led,seg0,seg1,digit");
        repeat (18) tick; // Let the gate-level global startup reset expire.
        trace_on = 1;
        sys_rst_n = 1;
        repeat (22) tick;
        verify(led[12:8] == 0, "Start held across reset never launches the CPU");
        btn_raw = 0;
        repeat (10) tick;

        press(5'b00100);
        expect_result(0, 1);
        press(5'b10000); // Actual
        scan_value(32'h000001d5);

        // Re-run the selected case before the current data frame can end.
        wait_cycles = 0;
        while (digit !== 8'h04 && wait_cycles < 256) begin
            tick;
            wait_cycles = wait_cycles + 1;
        end
        verify(digit === 8'h04, "rerun starts during display of old data");
        btn_raw = 5'b00100;
        for (j = 0; j < 10; j = j + 1) begin
            tick;
            if (led[8]) begin
                verify(digit === 0 && !led[9] && !led[12], "old data expires before frame end");
                saw_blank_while_busy = 1;
            end
        end
        btn_raw = 0;
        verify(saw_blank_while_busy, "busy with blanked data pins was observed");
        repeat (8) tick;
        expect_result(0, 1);

        owner_raw = 1;
        repeat (12) tick;
        verify(led[13] && led[7:0] == 0 && led[9], "B preselection retains the prior A verdict label");
        press(5'b00100);
        expect_result(75, 1);
        press(5'b10000); // Expected
        scan_value(32'h00000001);

        owner_raw = 0;
        repeat (12) tick;
        verify(!led[13] && led[7:0] == 75 && led[9], "A preselection retains the prior B verdict label");
        press(5'b00100);
        expect_result(0, 1);
        scan_value(32'h000001d5);

        press(5'b01000); // A ADD.W/V1.
        press(5'b00100);
        expect_result(1, 1);
        scan_value(32'h80000000);
        owner_raw = 1;
        repeat (12) tick;
        press(5'b00001); // Previous opcode wraps from B ID 75 to ID 147.
        press(5'b00100);
        expect_result(147, 1);
        scan_value(32'h000001fc);
        repeat (2) press(5'b01000);
        press(5'b00100);
        expect_result(149, 1);
        scan_value(32'h0000000d);
        owner_raw = 0;
        repeat (12) tick;
        verify(!led[13] && led[7:0] == 149 && led[9], "variant switch preserves B V2 result ID");
        press(5'b00001); // Wrap A to LU12I.W.
        repeat (2) press(5'b01000);
        press(5'b00100);
        expect_result(74, 1);
        scan_value(32'habca5000);
        sys_rst_n = 0;
        repeat (8) tick;
        verify(led === 0 && digit === 0, "external system reset clears result and digit selection");
        verify(results == 8, "pin test completed all eight requested cases");
        trace_on = 0;
        $fclose(trace_fd);
        $display("EGO1 PINS CHECKS=%0d ERRORS=%0d RESULTS=%0d PIN_SAMPLES=%0d",
                 checks, errors, results, samples);
        if (errors) $fatal(1, "EGO1 pin validation failed");
        $display("ALL TESTS PASSED (EGO1 pin validation)");
        $finish;
    end
    initial #75000 $fatal(1, "EGO1 pin watchdog");
endmodule
