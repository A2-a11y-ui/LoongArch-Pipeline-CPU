`timescale 1ns/1ps
module tb_a_fetch_adapter;
    parameter integer FAST = 0;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst=1, req_valid=0, resp_ready=0, redirect=0;
    reg [31:0] req_addr=0;
    reg fault_enable=0;
    wire req_ready, resp_valid, resp_error, busy;
    wire [31:0] resp_pc, resp_inst;
    wire mem_req, mem_ready, mem_addr_valid;
    wire [31:0] mem_addr, mem_rdata, hits, misses, refills, transactions;
    wire legacy_ready;
    generate if (FAST == 0) begin : g_base
        icache_if_adapter dut (
            .clk(clk),.rst(rst),.if_req_valid(req_valid),.if_req_addr(req_addr),
            .if_req_ready(req_ready),.if_resp_valid(resp_valid),.if_resp_ready(resp_ready),
            .if_resp_pc(resp_pc),.if_resp_inst(resp_inst),.if_resp_error(resp_error),
            .redirect(redirect),.busy(busy),.mem_req(mem_req),.mem_addr(mem_addr),
            .mem_ready(mem_ready),.mem_rdata(mem_rdata),
            .mem_addr_valid(mem_addr_valid && !fault_enable),
            .cache_hit_count(hits),.cache_miss_count(misses),.cache_refill_words(refills));
        assign legacy_ready = dut.cache_ready;
    end else begin : g_fast
        icache_if_adapter_fast_a dut (
            .clk(clk),.rst(rst),.if_req_valid(req_valid),.if_req_addr(req_addr),
            .if_req_ready(req_ready),.if_resp_valid(resp_valid),.if_resp_ready(resp_ready),
            .if_resp_pc(resp_pc),.if_resp_inst(resp_inst),.if_resp_error(resp_error),
            .redirect(redirect),.busy(busy),.mem_req(mem_req),.mem_addr(mem_addr),
            .mem_ready(mem_ready),.mem_rdata(mem_rdata),
            .mem_addr_valid(mem_addr_valid && !fault_enable),
            .cache_hit_count(hits),.cache_miss_count(misses),.cache_refill_words(refills));
        assign legacy_ready = dut.cache_ready;
    end endgenerate
    imem_latency #(.LATENCY(3)) backing (
        .clk(clk),.rst(rst),.mem_req(mem_req),.mem_addr(mem_addr),
        .mem_ready(mem_ready),.mem_rdata(mem_rdata),
        .mem_addr_valid(mem_addr_valid),.transactions(transactions));

    integer checks=0, errors=0, cycles=0, accepted=0, delivered=0, canceled=0;
    integer outstanding=0, overlap=0;
    reg [31:0] expected_pc=0, held_pc=0, held_inst=0;
    reg expected_error=0, held_error=0, held=0, last_req=0, last_resp=0;

    task check;
        input condition;
        input [8*100-1:0] message;
        begin
            checks=checks+1;
            if (condition !== 1'b1) begin
                errors=errors+1;
                $display("FETCH ERROR MODE=%0d CYCLE=%0d %0s",FAST,cycles,message);
            end
        end
    endtask

    // All stimulus changes on falling edges; sample real handshakes before NBA.
    // Independent one-entry architectural request scoreboard: pop before push.
    task step;
        input rv;
        input [31:0] addr;
        input rr;
        input red;
        input reset;
        begin
            @(negedge clk);
            req_valid=rv; req_addr=addr; resp_ready=rr; redirect=red; rst=reset;
            @(posedge clk);
            cycles=cycles+1;
            last_req=req_valid && req_ready;
            last_resp=resp_valid && resp_ready;
            if (rst || redirect) begin
                check(!last_req && !last_resp && !resp_valid && !req_ready,
                      "reset/redirect suppress external handshakes");
                canceled=canceled+outstanding;
                outstanding=0; held=0;
            end else begin
                if (held) begin
                    check(resp_valid && resp_pc===held_pc &&
                          resp_inst===held_inst && resp_error===held_error,
                          "response stays stable across backpressure");
                end
                if (resp_valid)
                    check(outstanding==1,"no unsolicited response");
                if (last_resp) begin
                    check(outstanding==1,"response has accepted request");
                    check(resp_pc===expected_pc,"response address ordered");
                    check(resp_error===expected_error,"response error matches golden");
                    check(resp_inst===(expected_error ? 32'b0 :
                          (32'hA5000000 | (expected_pc>>2))),"response data matches golden");
                    outstanding=outstanding-1; delivered=delivered+1;
                end
                if (last_req) begin
                    check(outstanding==0,"one logical outstanding request maximum");
                    expected_pc=req_addr;
                    expected_error=fault_enable || req_addr[1:0]!=0 || req_addr>=1024;
                    outstanding=outstanding+1; accepted=accepted+1;
                end
                if (last_req && last_resp) overlap=overlap+1;
                held=resp_valid && !resp_ready;
                held_pc=resp_pc; held_inst=resp_inst; held_error=resp_error;
            end
            #1;
        end
    endtask

    task idle;
        integer t;
        begin
            t=0;
            step(0,0,0,0,0);
            check(!resp_valid,"redirect deassertion exposes no stale result");
            while (busy && t<300) begin
                step(0,0,0,0,0); t=t+1;
                check(!resp_valid,"drain never exposes stale result");
            end
            check(!busy && req_ready && !resp_valid,"drain/idle complete");
        end
    endtask

    task issue;
        input [31:0] addr;
        integer t;
        begin
            t=0;
            step(1,addr,0,0,0);
            while (!last_req && t<300) begin
                step(1,addr,0,0,0); t=t+1;
            end
            check(last_req,"request accepted within timeout");
        end
    endtask

    task receive;
        integer t;
        begin
            t=0;
            step(0,0,1,0,0);
            while (!last_resp && t<300) begin
                step(0,0,1,0,0); t=t+1;
            end
            check(last_resp && !busy && outstanding==0,"response consumed and slot freed");
        end
    endtask

    // Identical address stream on both adapters, no idle gaps introduced by driver.
    task stream;
        input integer n;
        input random_stall;
        output integer elapsed;
        integer sent, got, start_cycle;
        reg [15:0] rng;
        begin
            sent=0; got=0; start_cycle=cycles; rng=16'h8356;
            while (got<n && cycles-start_cycle<2000) begin
                step(sent<n, (sent%16)*4, !random_stall || rng[0] || rng[3],0,0);
                if (last_req) sent=sent+1;
                if (last_resp) got=got+1;
                rng={rng[14:0],rng[15]^rng[13]^rng[12]^rng[10]};
            end
            elapsed=cycles-start_cycle;
            check(sent==n && got==n && !busy && outstanding==0,"stream counts and drain");
        end
    endtask

    integer cold_cycles, warm_cycles, stall_cycles, i, t, old_overlap, old_hits;
    initial begin
        step(0,0,0,0,1); step(0,0,0,0,1); step(0,0,0,0,0);
        check(hits==0 && misses==0 && refills==0 && transactions==0,"reset clears counters");
        // Cold sequential stream then exactly the same warm stream.
        stream(16,0,cold_cycles);
        check(hits==12 && misses==4 && refills==16 && transactions==16,"cold traffic exact");
        old_overlap=overlap;
        stream(16,0,warm_cycles);
        check(hits==28 && misses==4 && refills==16 && transactions==16,"warm traffic exact");
        if (FAST==0) begin
            check(warm_cycles==48 && overlap-old_overlap==0,"baseline 3-cycle hit interval");
        end else begin
            check(warm_cycles==17 && overlap-old_overlap==15,"fast consecutive hit handshakes");
        end
        old_hits=hits;
        stream(32,1,stall_cycles);
        check(hits==old_hits+32 && misses==4 && transactions==16,"random backpressure no extra fetch");

        // Full response slot: hold a second request while downstream stalls.
        issue(4);
        for (i=0;i<7;i=i+1) begin
            step(1,8,0,0,0);
            check(!last_req,"full slot cannot be overwritten");
        end
        step(1,8,1,0,0);
        check(last_resp,"held response consumed");
        if (FAST==1) check(last_req,"pop and push overlap");
        else check(!last_req,"baseline serialized");
        if (!last_req) issue(8);
        receive;

        // Redirect with held response, request and consumer all asserted.
        issue(12);
        step(0,0,0,0,0);
        check(resp_valid,"held result before redirect");
        step(1,16,1,1,0);
        idle;
        issue(20); receive;

        // Miss in flight: suppress request and response, drain and fetch target.
        issue(32'h80); step(0,0,0,0,0);
        check(busy && !resp_valid,"miss outstanding");
        step(1,32'h100,1,1,0);
        step(1,32'h100,1,1,0);
        idle; issue(32'h100); receive;

        // Redirect precisely at legacy completion, plus repeated redirect in drain.
        issue(32'h200);
        t=0;
        while (!legacy_ready && t<300) begin
            step(0,0,0,0,0); t=t+1;
        end
        check(legacy_ready && !resp_valid,"legacy completion edge observed");
        step(1,32'h204,1,1,0);
        check(!busy && !resp_valid,"completion-edge redirect discards result");
        step(1,32'h204,1,1,0);
        issue(32'h204); receive;

        // Invalid physical addresses and an injected backing refill failure.
        issue(32'h401); receive;
        issue(32'h002); receive;
        fault_enable=1;
        issue(32'h240); receive;
        fault_enable=0;
        issue(32'h240); receive;

        // Reset during outstanding memory refill and restart from clean cache.
        issue(32'h300); step(0,0,0,0,0); step(0,0,0,0,0);
        check(busy && !resp_valid,"reset during refill");
        step(0,0,0,0,1); step(0,0,0,0,1);
        step(0,0,0,0,0);
        check(!busy && hits==0 && misses==0 && refills==0 && transactions==0,
              "reset abort clears state and backing transactions");
        issue(0); receive;
        check(outstanding==0 && accepted==delivered+canceled,"request accounting");
        check(canceled==4,"four canceled requests including reset");
        $display("FETCH1 RESULT MODE=%0d COLD=%0d WARM=%0d STALL=%0d ACCEPTED=%0d DELIVERED=%0d CANCELED=%0d OVERLAP=%0d CHECKS=%0d ERRORS=%0d",
                 FAST,cold_cycles,warm_cycles,stall_cycles,accepted,delivered,canceled,overlap,checks,errors);
        if (errors!=0) $fatal(1,"FETCH1 failed");
        $display("FETCH1 VERIFIED PASS MODE=%0d",FAST);
        $finish;
    end
    initial begin
        #200000;
        $fatal(1,"FETCH1 watchdog");
    end
endmodule
