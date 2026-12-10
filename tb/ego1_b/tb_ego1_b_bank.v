`timescale 1ns/1ps
module tb_ego1_b_bank;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1, cpu_rst = 1, case_req = 0;
    reg [7:0] active_case_id = 0;
    wire case_ready, case_available, bank_valid;
    wire [7:0] bank_id;
    wire [8:0] words;
    wire [15:0] base_word;
    wire [44:0] counts;
    wire [31:0] value;
    ego1_b_case_bank u_bank (
        .clk(clk), .rst(rst), .cpu_rst(cpu_rst), .case_req(case_req),
        .active_case_id(active_case_id), .case_ready(case_ready), .case_available(case_available),
        .bank_valid(bank_valid), .bank_case_id(bank_id), .case_words(words),
        .rom_base_word(base_word), .golden_counts(counts), .golden_value(value)
    );
    reg rom_rst = 1, mem_req = 0;
    reg test_layout = 0;
    reg [15:0] test_base;
    reg [8:0] test_words;
    reg [31:0] mem_addr = 0;
    wire mem_ready, mem_addr_valid;
    wire [31:0] mem_data;
    personal_test_rom u_rom (
        .clk(clk), .rst(rom_rst), .bank_valid(bank_valid),
        .rom_base_word(test_layout ? test_base : base_word),
        .case_words(test_layout ? test_words : words), .mem_req(mem_req), .mem_addr(mem_addr),
        .mem_ready(mem_ready), .mem_addr_valid(mem_addr_valid), .mem_rdata(mem_data)
    );

    wire [8:0] allocated_words = u_bank.rom_words;
    integer checks = 0, errors = 0, valid_ids = 0, unavailable_ids = 0, invalid_ids = 0;
    integer cancels = 0, reads = 0, id, stage;
    reg expected_available;
    reg [7:0] last_available;
    task verify;
        input condition;
        input [8*96-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL %0s id=%0d t=%0t", label, active_case_id, $time);
            end
        end
    endtask
    task tick;
        begin @(posedge clk); #1; end
    endtask
    task offer;
        input [7:0] req_id;
        input available;
        begin
            active_case_id = req_id;
            case_req = 1;
            tick;
            verify(!case_ready, "no ready when request captured");
            tick;
            verify(!case_ready && case_available === available, "offer metadata precedes ready");
            tick;
            verify(case_ready && case_available === available, "one ready with correct availability");
        end
    endtask
    task retire;
        begin
            tick;
            verify(!case_ready, "ready drops after handshake");
            repeat (2) tick;
            verify(!case_ready, "held req cannot create second response");
            case_req = 0;
            tick;
            verify(!case_ready && !case_available, "low req returns protocol to idle");
        end
    endtask
    task read_rom;
        input [31:0] addr, data;
        input legal;
        begin
            mem_req = 1;
            mem_addr = addr;
            tick;
            verify(!mem_ready, "synchronous ROM captures before responding");
            mem_req = 0;
            tick;
            verify(mem_ready && mem_addr_valid === legal && mem_data === data,
                   "exact ROM data and range qualifier");
            tick;
            verify(!mem_ready && !mem_addr_valid, "one ROM response");
            reads = reads + 1;
        end
    endtask

    initial begin
        tick;
        rst = 0;
        rom_rst = 0;
        verify(!case_ready && !bank_valid, "clean reset");
        for (id = 0; id < 256; id = id + 1) begin
            expected_available = id < 150;
            offer(id[7:0], expected_available);
            retire;
            if (expected_available) begin
                last_available = id[7:0];
                verify(bank_valid && bank_id == id[7:0], "requested bank committed");
                if (id == 0)
                    verify(words == 3 && base_word == 0 && value == 469 &&
                           counts == {9'd3,9'd0,9'd0,9'd0,9'd0}, "official A ADD.W metadata");
                else if (id == 75)
                    verify(words == 13 && base_word == 8 && value == 1 &&
                           counts == {9'd9,9'd2,9'd1,9'd4,9'd0}, "B AND metadata");
                else
                    verify(words > 0 && base_word >= 24 && base_word[1:0] == 0,
                           "case metadata describes an aligned, nonempty image");
                verify(allocated_words == ((words + 3) & ~3) &&
                       base_word + allocated_words <= 2048, "ROM allocation is distinct from ProgramWords");
                valid_ids = valid_ids + 1;
            end else begin
                verify(bank_valid && bank_id == last_available,
                       "unavailable/invalid ID preserves previous bank");
                if (id < 150) unavailable_ids = unavailable_ids + 1;
                else invalid_ids = invalid_ids + 1;
            end
        end
        verify(bank_id == 149 && base_word >= 512 && words == 11, "new case uses the upper ROM half");
        read_rom(0, 32'h02800C01, 1);
        read_rom(48, 0, 0);
        offer(147, 1);
        retire;
        verify(bank_id == 147 && base_word >= 256 && words == 12, "V0 case retains its original ROM window");
        read_rom(0, 32'h0285C402, 1);
        read_rom(44, 32'h00100C5C, 1);
        read_rom(48, 0, 0);
        offer(74, 1);
        retire;
        verify(bank_id == 74 && base_word >= 1024 && words == 8, "A V2 uses the added ROM address bit");
        read_rom(0, 32'h02859003, 1);
        read_rom(32, 0, 0);
        test_layout = 1;
        test_base = 2044;
        test_words = 4;
        read_rom(12, 32'h02800000, 1);
        test_words = 5;
        read_rom(0, 0, 0);
        test_base = 2048;
        test_words = 4;
        read_rom(0, 0, 0);
        test_base = 257;
        read_rom(0, 0, 0);
        test_layout = 0;
        offer(75, 1);
        retire;
        for (stage = 1; stage <= 3; stage = stage + 1) begin
            case_req = 1;
            active_case_id = 0;
            repeat (stage) tick;
            verify(case_ready === (stage == 3), "cancel at capture, prepared and ready");
            case_req = 0;
            tick;
            verify(!case_ready && bank_id == 75 && words == 13,
                   "withdrawal wins before handshake");
            offer(0, 1);
            active_case_id = 75;
            retire;
            verify(bank_id == 0 && words == 3, "new same-ID request keeps its captured ID");
            offer(75, 1);
            retire;
            cancels = cancels + 1;
        end

        cpu_rst = 0;
        offer(0, 0);
        retire;
        verify(bank_id == 75, "bank cannot switch while CPU active");
        cpu_rst = 1;
        offer(0, 1);
        retire;
        read_rom(0, 32'h02859003, 1);
        read_rom(4, 32'h0281C404, 1);
        read_rom(8, 32'h00101065, 1);
        read_rom(12, 32'h02800000, 1);
        read_rom(16, 0, 0);
        read_rom(32, 0, 0);
        read_rom(9, 0, 0);
        read_rom(1024, 0, 0);

        mem_addr = 0;
        mem_req = 1;
        tick;
        rom_rst = 1;
        mem_req = 0;
        tick;
        verify(!mem_ready && bank_id == 0, "CPU reset cancels pending ROM read only");
        rom_rst = 0;
        tick;
        verify(!mem_ready, "no late ROM response after abort");
        offer(75, 1);
        retire;
        read_rom(0, 32'h14F14E21, 1);
        read_rom(48, 32'h00149C88, 1);
        read_rom(52, 32'h02800000, 1);
        read_rom(60, 32'h02800000, 1);
        read_rom(64, 0, 0);
        case_req = 1;
        tick;
        rst = 1;
        tick;
        rst = 0;
        case_req = 0;
        tick;
        verify(!bank_valid && !case_ready && words == 0, "system reset clears bank and lookup");
        read_rom(0, 0, 0);
        verify(valid_ids == 150 && unavailable_ids == 0 && invalid_ids == 106 && cancels == 3,
               "full ID matrix and cancel stages covered");

        $display("EGO1 BANK CHECKS=%0d ERRORS=%0d AVAILABLE=%0d UNAVAILABLE=%0d INVALID=%0d CANCEL=%0d READS=%0d",
                 checks, errors, valid_ids, unavailable_ids, invalid_ids, cancels, reads);
        if (errors) $fatal(1, "EGO1 bank verification failed");
        $display("ALL TESTS PASSED (EGO1 case protocol and packed ROM)");
        $finish;
    end
    initial #100000 $fatal(1, "EGO1 bank watchdog");
endmodule
