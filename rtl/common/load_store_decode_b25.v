`timescale 1ns / 1ps
// Team-B LA32 load/store-width decoder.
// Kept separate from decoder.v so the comparison/branch work on team A's
// branch can merge without sharing the main decoder case tree.
module load_store_decode_b25 (
    input  wire [31:0] inst,
    output reg         valid,
    output reg         mem_read,
    output reg         mem_write,
    output reg  [1:0]  mem_size,
    output reg         load_unsigned
);
    localparam [31:0] MASK_I12 = 32'hFFC00000;
    localparam [31:0] OP_LD_B  = 32'h28000000;
    localparam [31:0] OP_LD_BU = 32'h2A000000;
    localparam [31:0] OP_LD_H  = 32'h28400000;
    localparam [31:0] OP_LD_HU = 32'h2A400000;
    localparam [31:0] OP_ST_B  = 32'h29000000;
    localparam [31:0] OP_ST_H  = 32'h29400000;

    localparam [1:0] MEM_SIZE_BYTE = 2'b00;
    localparam [1:0] MEM_SIZE_HALF = 2'b01;
    localparam [1:0] MEM_SIZE_WORD = 2'b10;

    always @(*) begin
        valid         = 1'b0;
        mem_read      = 1'b0;
        mem_write     = 1'b0;
        mem_size      = MEM_SIZE_WORD;
        load_unsigned = 1'b0;

        case (inst & MASK_I12)
            OP_LD_B, OP_LD_BU: begin
                valid         = 1'b1;
                mem_read      = 1'b1;
                mem_size      = MEM_SIZE_BYTE;
                load_unsigned = ((inst & MASK_I12) == OP_LD_BU);
            end
            OP_LD_H, OP_LD_HU: begin
                valid         = 1'b1;
                mem_read      = 1'b1;
                mem_size      = MEM_SIZE_HALF;
                load_unsigned = ((inst & MASK_I12) == OP_LD_HU);
            end
            OP_ST_B: begin
                valid     = 1'b1;
                mem_write = 1'b1;
                mem_size  = MEM_SIZE_BYTE;
            end
            OP_ST_H: begin
                valid    = 1'b1;
                mem_write = 1'b1;
                mem_size  = MEM_SIZE_HALF;
            end
            default: begin end
        endcase
    end
endmodule
