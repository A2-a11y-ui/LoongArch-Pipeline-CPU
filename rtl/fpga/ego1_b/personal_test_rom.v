`timescale 1ns/1ps
module personal_test_rom #(
    parameter INIT_FILE = "g31v_program.mem"
) (
    input  wire        clk, rst,
    input  wire        bank_valid,
    input  wire [15:0] rom_base_word,
    input  wire [8:0]  case_words,
    input  wire        mem_req,
    input  wire [31:0] mem_addr,
    output reg         mem_ready, mem_addr_valid,
    output wire [31:0] mem_rdata
);
    localparam [31:0] NOP = 32'h02800000;
    wire [8:0] word_offset = {1'b0, mem_addr[9:2]};
    wire [8:0] last_word = case_words - 9'd1;
    // Banks are line aligned. A refill can read the padding of its final
    // line, and an invalid layout cannot wrap into a different bank.
    wire [9:0] base_line = {1'b0, rom_base_word[10:2]};
    wire [9:0] image_line = base_line + {4'b0, word_offset[7:2]};
    wire [9:0] last_line = base_line + {3'b0, last_word[8:2]};
    wire layout_ok = rom_base_word[15:11] == 0 && rom_base_word[1:0] == 0 &&
                     case_words != 0 && case_words <= 9'd256 && last_line < 10'd512;
    reg pending, pending_legal, pending_padding, response_padding;
    reg [10:0] pending_word;
    reg [31:0] rom_data;
    (* rom_style = "block" *) reg [31:0] image [0:2047];
    initial $readmemh(INIT_FILE, image);

    always @(posedge clk) begin
        if (pending)
            rom_data <= image[pending_word];
    end
    assign mem_rdata = !mem_addr_valid ? 32'b0 : response_padding ? NOP : rom_data;

    always @(posedge clk) begin
        if (rst) begin
            pending <= 0;
            pending_word <= 0;
            pending_legal <= 0;
            pending_padding <= 0;
            response_padding <= 0;
            mem_ready <= 0;
            mem_addr_valid <= 0;
        end else begin
            mem_ready <= pending;
            mem_addr_valid <= pending && pending_legal;
            if (pending) begin
                pending <= 0;
                response_padding <= pending_padding;
            end else if (mem_req) begin
                pending <= 1;
                pending_legal <= bank_valid && layout_ok &&
                                 mem_addr[31:10] == 0 && mem_addr[1:0] == 0 &&
                                 word_offset[8:2] <= last_word[8:2];
                pending_padding <= word_offset >= case_words;
                pending_word <= {image_line[8:0], word_offset[1:0]};
            end
        end
    end
endmodule
