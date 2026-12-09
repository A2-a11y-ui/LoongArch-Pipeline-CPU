`timescale 1ns / 1ps
module tb_personal_b_width_unit;
    parameter integer FULL_WIDTHS = 0;
    localparam [1:0] BYTE_SIZE = 2'b00, HALF_SIZE = 2'b01, WORD_SIZE = 2'b10;
    localparam integer READ_LATENCY = 3, WRITE_LATENCY = 4;
    localparam [31:0] STUDENT = 32'h78A71F01;

    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1;

    reg [31:0] inst;
    wire decoded, is_load, is_store, is_unsigned;
    wire [1:0] decoded_size;
    load_store_decode_b25 u_decode (
        .inst(inst), .valid(decoded), .mem_read(is_load), .mem_write(is_store),
        .mem_size(decoded_size), .load_unsigned(is_unsigned)
    );

    reg req_valid = 0, req_write = 0, resp_ready = 0;
    wire req_ready, resp_valid, resp_error;
    reg [1:0] req_size = WORD_SIZE;
    reg [31:0] req_addr = 0, req_wdata = 0;
    wire [31:0] resp_rdata;
    dmem_latency #(
        .WORDS(5), .READ_LATENCY(READ_LATENCY), .WRITE_LATENCY(WRITE_LATENCY),
        .ENABLE_SUBWORD(1)
    ) dut (
        .clk(clk), .rst(rst), .req_valid(req_valid), .req_ready(req_ready),
        .req_write(req_write), .req_addr(req_addr), .req_wdata(req_wdata),
        .req_size(req_size), .resp_valid(resp_valid), .resp_ready(resp_ready),
        .resp_rdata(resp_rdata), .resp_error(resp_error)
    );

    integer checks = 0, errors = 0;
    integer requests = 0, responses = 0, stores = 0;
    integer offset;
    always @(posedge clk) begin
        if (req_valid && req_ready) requests = requests + 1;
        if (resp_valid && resp_ready && !rst) responses = responses + 1;
        if (dut.store_commit_fire) stores = stores + 1;
    end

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

    task expect_decode;
        input [31:0] word;
        input [5:0] expected;
        begin
            inst = word;
            #1;
            if ({decoded, is_load, is_store, decoded_size, is_unsigned} !== expected)
                $display("DECODE word=%h expected=%b actual=%b",
                         word, expected, {decoded, is_load, is_store, decoded_size, is_unsigned});
            check({decoded, is_load, is_store, decoded_size, is_unsigned} === expected,
                  "decode valid, direction, width and signedness");
        end
    endtask

    task issue;
        input write;
        input [1:0] size;
        input [31:0] addr;
        input [31:0] data;
        begin
            @(negedge clk);
            req_valid = 1;
            req_write = write;
            req_size = size;
            req_addr = addr;
            req_wdata = data;
            @(posedge clk);
            check(req_ready && req_valid, "accepted one request");
            #1;
            req_valid = 0;
            req_size = 2'b11;
            req_addr = 32'hFFFFFFFF;
            req_wdata = ~data;
            req_write = !write;
            check(!req_ready && !resp_valid, "request latched, response not combinational");
        end
    endtask

    task expect_response;
        input integer latency;
        input error_bit;
        input [31:0] data;
        integer cycle;
        begin
            for (cycle = 1; cycle < latency; cycle = cycle + 1) begin
                @(posedge clk);
                #1 check(!resp_valid && !req_ready, "request still outstanding");
            end
            @(posedge clk);
            #1;
            check(resp_valid && !req_ready, "response valid at configured latency");
            if ({resp_error, resp_rdata} !== {error_bit, data})
                $display("RESP expected=%b/%h actual=%b/%h", error_bit, data, resp_error, resp_rdata);
            check({resp_error, resp_rdata} === {error_bit, data}, "response data and error");
        end
    endtask

    task consume;
        begin
            @(negedge clk);
            resp_ready = 1;
            @(posedge clk);
            check(resp_valid && resp_ready, "one response handshake");
            #1;
            resp_ready = 0;
            check(!resp_valid && req_ready, "memory returns to idle");
        end
    endtask

    task read_word_at;
        input [1:0] size;
        input [31:0] addr;
        input error_bit;
        input [31:0] data;
        begin
            issue(0, size, addr, 0);
            expect_response(READ_LATENCY, error_bit, data);
            consume;
        end
    endtask

    task write_and_check;
        input [1:0] size;
        input [31:0] addr, data;
        input error_bit;
        input [31:0] earlier_word, later_word;
        integer observed_word, prior_stores;
        begin
            observed_word = (addr[31:2] < 5) ? addr[31:2] : 0;
            prior_stores = stores;
            issue(1, size, addr, data);
            expect_response(WRITE_LATENCY, error_bit, 0);
            repeat (2) begin
                @(posedge clk);
                #1;
                check(resp_valid && !req_ready && resp_error === error_bit &&
                      resp_rdata === 0, "Store response remains stable and blocks requests");
                check(dut.mem[observed_word] === earlier_word && stores == prior_stores,
                      "backpressured Store has no side effect");
            end
            consume;
            check(dut.mem[observed_word] === later_word &&
                  stores == prior_stores + (error_bit ? 0 : 1),
                  "Store commits once with only the selected lanes changed");
        end
    endtask

    task abort_pending_store;
        input [1:0] size;
        input [31:0] addr, original_word;
        integer prior_stores, prior_responses;
        begin
            prior_stores = stores;
            prior_responses = responses;
            issue(1, size, addr, 32'hABCDEF12);
            expect_response(WRITE_LATENCY, 0, 0);
            @(negedge clk);
            rst = 1;
            resp_ready = 1;
            #1 check(!dut.store_commit_fire, "reset wins over ready Store response");
            @(posedge clk);
            #1;
            check(!resp_valid && !req_ready, "reset cancels pending Store response");
            check(dut.mem[addr[31:2]] === original_word && stores == prior_stores &&
                  responses == prior_responses, "aborted Store leaves all lanes intact");
            @(negedge clk);
            rst = 0;
            resp_ready = 0;
            #1 check(req_ready && !resp_valid, "idle after abort");
        end
    endtask

    initial begin
        expect_decode(32'h28000802, {3'b110, BYTE_SIZE, 1'b0});
        expect_decode(32'h282003FF, {3'b110, BYTE_SIZE, 1'b0}); // si12=-2048
        expect_decode(32'h281FFC00, {3'b110, BYTE_SIZE, 1'b0}); // si12=2047, rd=r0
        expect_decode(32'h28800001, {3'b000, WORD_SIZE, 1'b0}); // legacy LD.W
        expect_decode(32'h29800001, {3'b000, WORD_SIZE, 1'b0}); // legacy ST.W
        expect_decode(32'h28C00001, {3'b000, WORD_SIZE, 1'b0}); // LA64 LD.D
        expect_decode(32'h00100000, {3'b000, WORD_SIZE, 1'b0}); // ADD.W
        if (FULL_WIDTHS) begin
            expect_decode(32'h2A000805, {3'b110, BYTE_SIZE, 1'b1});
            expect_decode(32'h28400807, {3'b110, HALF_SIZE, 1'b0});
            expect_decode(32'h2A400008, {3'b110, HALF_SIZE, 1'b1});
            expect_decode(32'h29000403, {3'b101, BYTE_SIZE, 1'b0});
            expect_decode(32'h29400802, {3'b101, HALF_SIZE, 1'b0});
            expect_decode(32'h29C00002, {3'b000, WORD_SIZE, 1'b0}); // LA64 ST.D
            expect_decode(32'h2A800003, {3'b000, WORD_SIZE, 1'b0}); // LA64 LD.WU
        end

        repeat (2) @(negedge clk);
        rst = 0;

        issue(1, WORD_SIZE, 0, STUDENT);
        expect_response(WRITE_LATENCY, 0, 0);
        check(dut.mem[0] === 0 && stores == 0, "word waits for response handshake");
        consume;
        check(dut.mem[0] === STUDENT && stores == 1, "student word committed once");

        for (offset = 0; offset < 4; offset = offset + 1)
            read_word_at(BYTE_SIZE, offset, 0, STUDENT);

        issue(0, BYTE_SIZE, 2, 0);
        expect_response(READ_LATENCY, 0, STUDENT);
        repeat (3) begin
            @(posedge clk);
            #1 check(resp_valid && !req_ready && !resp_error &&
                     resp_rdata === STUDENT, "backpressured byte read holds payload");
        end
        consume;

        read_word_at(BYTE_SIZE, 19, 0, 0);              // last legal byte
        read_word_at(BYTE_SIZE, 20, 1, 0);              // first invalid word
        read_word_at(BYTE_SIZE, 32'hFFFFFFFF, 1, 0);    // no wrap/alias
        read_word_at(WORD_SIZE, 2, 1, 0);               // word alignment unchanged
        read_word_at(2'b11, 0, 1, 0);                   // reserved size

        issue(0, BYTE_SIZE, 2, 0);
        @(negedge clk);
        rst = 1;
        @(posedge clk);
        #1 check(!resp_valid && !req_ready, "reset aborts a waiting byte read");
        @(negedge clk);
        rst = 0;
        repeat (READ_LATENCY + 1) begin
            @(posedge clk);
            #1 check(!resp_valid && req_ready, "no late response after reset");
        end
        read_word_at(WORD_SIZE, 0, 0, STUDENT);

        check(requests == 13 && responses == 12, "one aborted request, all others returned once");
        check(stores == 1, "exactly one Store committed");
        if (FULL_WIDTHS) begin
            read_word_at(HALF_SIZE, 0, 0, STUDENT);
            read_word_at(HALF_SIZE, 2, 0, STUDENT);
            read_word_at(HALF_SIZE, 1, 1, 0);
            read_word_at(HALF_SIZE, 3, 1, 0);

            write_and_check(BYTE_SIZE, 0, 32'hDEADBE69, 0, STUDENT,     32'h78A71F69);
            write_and_check(BYTE_SIZE, 1, 32'hABC0018B, 0, 32'h78A71F69, 32'h78A78B69);
            write_and_check(BYTE_SIZE, 2, 32'hFEDCBA80, 0, 32'h78A78B69, 32'h78808B69);
            write_and_check(BYTE_SIZE, 3, 32'h00000171, 0, 32'h78808B69, 32'h71808B69);
            write_and_check(HALF_SIZE, 0, 32'hDEAD8000, 0, 32'h71808B69, 32'h71808000);
            write_and_check(HALF_SIZE, 2, 32'hFACE7FFF, 0, 32'h71808000, 32'h7FFF8000);
            write_and_check(HALF_SIZE, 3, 32'hFFFFFFFF, 1, 32'h7FFF8000, 32'h7FFF8000);
            write_and_check(BYTE_SIZE, 20, 32'hFFFFFFFF, 1, 32'h7FFF8000, 32'h7FFF8000);
            write_and_check(HALF_SIZE, 20, 32'hFFFFFFFF, 1, 32'h7FFF8000, 32'h7FFF8000);
            write_and_check(HALF_SIZE, 18, STUDENT, 0, 0, 32'h1F010000);
            read_word_at(HALF_SIZE, 18, 0, 32'h1F010000);
            read_word_at(WORD_SIZE, 16, 0, 32'h1F010000);

            abort_pending_store(BYTE_SIZE, 1, 32'h7FFF8000);
            abort_pending_store(HALF_SIZE, 18, 32'h1F010000);
            read_word_at(WORD_SIZE, 0, 0, 32'h7FFF8000);
            read_word_at(WORD_SIZE, 16, 0, 32'h1F010000);
            check(requests == 33 && responses == 30, "exact count including three aborts");
            check(stores == 8, "all seven additional Stores commit exactly once");
        end
        $display("B25 WIDTH UNIT CHECKS=%0d ERRORS=%0d REQ=%0d RESP=%0d STORE=%0d",
                 checks, errors, requests, responses, stores);
        if (errors != 0) $fatal(1, "B25 width unit failed");
        $display("ALL TESTS PASSED (B25 width unit)");
        $finish;
    end

    initial begin
        #50000;
        $fatal(1, "B25 width unit timeout");
    end
endmodule
