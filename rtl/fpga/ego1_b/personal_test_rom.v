`timescale 1ns/1ps
// Packed 4-word-aligned image. Bank offset is a physical word address;
// the cache supplies a byte address relative to the beginning of the bank.
module personal_test_rom (
    input  wire        clk, rst,
    input  wire        bank_valid,
    input  wire [15:0] rom_base_word,
    input  wire [8:0]  case_words,
    input  wire        mem_req,
    input  wire [31:0] mem_addr,
    output reg         mem_ready, mem_addr_valid,
    output reg  [31:0] mem_rdata
);
    `include "ego1_b_layout.vh"
    localparam [31:0] NOP = 32'h02800000;
    wire [8:0] word_offset = {1'b0, mem_addr[9:2]};
    wire [8:0] last_word = case_words - 9'd1;
    // Both banks start on a line boundary. Within-line bits bypass the
    // address adder, and the final line can be read through its padding.
    wire [13:0] image_line = rom_base_word[15:2] + {7'b0, word_offset[8:2]};
    wire layout_ok = (rom_base_word == TEMP_A_BASE && case_words == TEMP_A_WORDS) ||
                     (rom_base_word == B_AND_BASE && case_words == B_AND_WORDS);
    reg pending, pending_legal, pending_padding;
    reg [15:0] pending_word;

    function [31:0] image_word;
        input [15:0] word_addr;
        case (word_addr)
            16'd0: image_word = 32'h02859002; // addi.w r2,r0,356
            16'd1: image_word = 32'h0281C403; // addi.w r3,r0,113
            16'd2: image_word = 32'h00100C44; // add.w r4,r2,r3
            16'd3: image_word = 32'h29800004; // st.w r4,r0,0
            16'd4: image_word = 32'h28800005; // ld.w r5,r0,0
            16'd8: image_word = 32'h14F14E21; // lu12i.w r1,0x78a71
            16'd9: image_word = 32'h03BC0421; // ori r1,r1,0xf01
            16'd10: image_word = 32'h0285C402; // addi.w r2,r0,369
            16'd11: image_word = 32'h02822C03; // addi.w r3,r0,139
            16'd12: image_word = 32'h00148C44; // and r4,r2,r3
            16'd13: image_word = 32'h29800001; // st.w r1,r0,0
            16'd14: image_word = 32'h02800406; // addi.w r6,r0,1
            16'd15: image_word = 32'h58000886; // beq r4,r6,0x1024 (last word in line)
            16'd16: image_word = 32'h29800000; // st.w r0,r0,0 (wrong path, next line)
            16'd17: image_word = 32'h29000404; // st.b r4,r0,1
            16'd18: image_word = 32'h28800005; // ld.w r5,r0,0
            16'd19: image_word = 32'h2A000407; // ld.bu r7,r0,1
            16'd20: image_word = 32'h00149C88; // and r8,r4,r7
            default: image_word = NOP;
        endcase
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            pending <= 0;
            pending_word <= 0;
            pending_legal <= 0;
            pending_padding <= 0;
            mem_ready <= 0;
            mem_addr_valid <= 0;
            mem_rdata <= 0;
        end else begin
            mem_ready <= pending;
            mem_addr_valid <= pending && pending_legal;
            if (pending) begin
                pending <= 0;
                mem_rdata <= !pending_legal ? 32'b0 :
                             pending_padding ? NOP : image_word(pending_word);
            end else if (mem_req) begin
                pending <= 1;
                pending_legal <= bank_valid && layout_ok &&
                                 mem_addr[31:10] == 0 && mem_addr[1:0] == 0 &&
                                 word_offset[8:2] <= last_word[8:2];
                pending_padding <= word_offset >= case_words;
                pending_word <= {image_line, word_offset[1:0]};
            end
        end
    end
endmodule
