`timescale 1ns/1ps
module tb_button_conditioner;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1;
    reg raw3 = 1;
    reg raw1 = 1;
    wire level3, pulse3, level1, pulse1;
    integer pulses3 = 0, pulses1 = 0;
    integer checks = 0, errors = 0;
    button_conditioner #(.DEBOUNCE_CYCLES(3)) dut3 (
        .clk(clk), .rst(rst), .btn_raw(raw3), .btn_level(level3), .press_pulse(pulse3));
    button_conditioner #(.DEBOUNCE_CYCLES(1)) dut1 (
        .clk(clk), .rst(rst), .btn_raw(raw1), .btn_level(level1), .press_pulse(pulse1));
    always @(posedge clk) begin
        #1;
        if (!rst && pulse3 === 1'b1) pulses3 = pulses3 + 1;
        if (!rst && pulse1 === 1'b1) pulses1 = pulses1 + 1;
    end
    task verify;
        input cond;
        input [8*100-1:0] msg;
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL t=%0t %0s", $time, msg);
            end
        end
    endtask
    task tick;
        input integer n;
        begin repeat(n) @(posedge clk); #2; end
    endtask
    task drive3;
        input val;
        input integer n;
        begin @(negedge clk); raw3 = val; tick(n); end
    endtask
    task drive1;
        input val;
        input integer n;
        begin @(negedge clk); raw1 = val; tick(n); end
    endtask
    initial begin
        tick(3);
        verify(pulse3 === 0 && pulse1 === 0, "reset suppresses pulses");
        @(negedge clk); rst = 0;
        tick(8);
        verify(pulses3 == 0 && pulses1 == 0, "K01 held across reset");
        drive3(0,2); drive3(1,6);
        verify(level3 === 1 && pulses3 == 0, "K01 unstable release does not arm");
        drive3(0,4);
        verify(level3 === 1, "K02 release N-1 synchronized samples");
        tick(1);
        verify(level3 === 0 && pulse3 === 0, "K02 release Nth sample");
        drive3(1,2); drive3(0,6);
        verify(level3 === 0 && pulses3 == 0, "K02 short high bounce rejected");
        drive3(1,4);
        verify(level3 === 0 && pulse3 === 0, "K02 press N-1 samples");
        tick(1);
        verify(level3 === 1 && pulse3 === 1 && pulses3 == 1, "K02 press Nth sample exactly one pulse");
        tick(1);
        verify(pulse3 === 0, "K03 pulse width one cycle");
        tick(10);
        verify(pulses3 == 1, "K03 long hold no repeat");
        drive3(0,2); drive3(1,6);
        verify(level3 === 1 && pulses3 == 1, "K03 release bounce no rearm");
        drive3(0,5);
        verify(level3 === 0 && pulses3 == 1, "K03 stable release rearms without pulse");
        drive3(1,5);
        verify(pulse3 === 1 && pulses3 == 2, "K03 second valid press");
        tick(2);
        verify(pulse3 === 0 && pulses3 == 2, "K03 second pulse ends");
        drive1(0,2);
        verify(level1 === 1 && pulses1 == 0, "N=1 two synchronizer edges");
        tick(1);
        verify(level1 === 0 && pulse1 === 0, "N=1 release");
        drive1(1,2);
        verify(level1 === 0 && pulse1 === 0, "N=1 press not early");
        tick(1);
        verify(level1 === 1 && pulse1 === 1 && pulses1 == 1, "N=1 valid press");
        tick(5);
        verify(pulse1 === 0 && pulses1 == 1, "N=1 long hold");
        @(negedge clk); rst = 1;
        tick(2);
        verify(pulse3 === 0 && pulse1 === 0, "reset mid-hold");
        @(negedge clk); rst = 0;
        tick(8);
        verify(pulses3 == 2 && pulses1 == 1, "no ghost pulse after second reset");
        drive3(0,5); drive3(1,5);
        verify(pulses3 == 3, "rearm after second reset");
        drive1(0,3); drive1(1,3);
        verify(pulses1 == 2, "N=1 rearm after second reset");
        $display("BUTTON RESULT CHECKS=%0d ERRORS=%0d PULSES_N3=%0d PULSES_N1=%0d", checks, errors, pulses3, pulses1);
        if (errors != 0) $fatal(1, "BUTTON TEST FAILED");
        $display("ALL TESTS PASSED (button K01-K03 input conditioning subset)");
        $finish;
    end
    initial begin #100000; $fatal(1, "watchdog timeout"); end
endmodule
