`include "../common/cpu_defs.vh"

module branch_unit (
    input  wire [3:0]  branch_type,
    input  wire [31:0] pc,
    input  wire [31:0] rs1_data,
    input  wire [31:0] rs2_data,
    input  wire [31:0] branch_imm,

    output reg         redirect,
    output reg  [31:0] target_pc
);

    // Branch type definitions
    localparam [3:0] BR_NONE = `CPU_BR_NONE;
    localparam [3:0] BR_BEQ = `CPU_BR_BEQ;
    localparam [3:0] BR_BNE = `CPU_BR_BNE;
    localparam [3:0] BR_B = `CPU_BR_B;
    localparam [3:0] BR_BL = `CPU_BR_BL;
    localparam [3:0] BR_JIRL = `CPU_BR_JIRL;
    localparam [3:0] BR_BLT = `CPU_BR_BLT;
    localparam [3:0] BR_BGE = `CPU_BR_BGE;
    localparam [3:0] BR_BLTU = `CPU_BR_BLTU;
    localparam [3:0] BR_BGEU = `CPU_BR_BGEU;

    
    // Combinational branch decision and target address
    always @(*) begin

        // Default: no branch
        redirect  = 1'b0;
        target_pc = 32'b0;

        case (branch_type)

            BR_NONE: begin
                redirect  = 1'b0;
                target_pc = 32'b0;
            end

            BR_BEQ: begin
                if (rs1_data == rs2_data) begin
                    redirect  = 1'b1;
                    target_pc = pc + branch_imm;
                end
            end

            BR_BNE: begin
                if (rs1_data != rs2_data) begin
                    redirect  = 1'b1;
                    target_pc = pc + branch_imm;
                end
            end

            BR_BLT: begin
                if ($signed(rs1_data) < $signed(rs2_data)) begin
                    redirect  = 1'b1;
                    target_pc = pc + branch_imm;
                end
            end

            BR_BGE: begin
                if ($signed(rs1_data) >= $signed(rs2_data)) begin
                    redirect  = 1'b1;
                    target_pc = pc + branch_imm;
                end
            end

            BR_BLTU: begin
                if ($unsigned(rs1_data) < $unsigned(rs2_data)) begin
                    redirect  = 1'b1;
                    target_pc = pc + branch_imm;
                end
            end

            BR_BGEU: begin
                if ($unsigned(rs1_data) >= $unsigned(rs2_data)) begin
                    redirect  = 1'b1;
                    target_pc = pc + branch_imm;
                end
            end

            BR_B: begin
                redirect  = 1'b1;
                target_pc = pc + branch_imm;
            end

            BR_BL: begin
                redirect  = 1'b1;
                target_pc = pc + branch_imm;
            end

            BR_JIRL: begin
                redirect  = 1'b1;
                target_pc = rs1_data + branch_imm;
            end

            default: begin
                redirect  = 1'b0;
                target_pc = 32'b0;
            end

        endcase
    end


endmodule
