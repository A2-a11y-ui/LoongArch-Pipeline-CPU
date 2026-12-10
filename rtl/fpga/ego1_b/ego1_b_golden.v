`timescale 1ns/1ps
// Independent compact streams. Read the next tuple on the same edge that
// samples CPU events, with one separate read per architecturally distinct event.
module ego1_b_golden (
    input  wire        clk, init,
    input  wire [7:0]  case_id,
    input  wire        advance_wb, advance_store, advance_branch, advance_fault, advance_mdu,
    output wire [68:0] wb_expected,
    output wire [95:0] store_expected,
    output wire [64:0] branch_expected,
    output wire [66:0] fault_expected,
    output wire [130:0] mdu_expected,
    output reg  [8:0]  fault_count,
    output reg         mdu_present
);
    `include "g31v_golden_layout.vh"
    reg [WB_ADDR_BITS-1:0] wb_ptr;
    reg [STORE_ADDR_BITS-1:0] store_ptr;
    reg [BRANCH_ADDR_BITS-1:0] branch_ptr;
    reg [FAULT_ADDR_BITS-1:0] fault_ptr;
    reg [MDU_ADDR_BITS-1:0] mdu_ptr;
    wire [WB_ADDR_BITS-1:0] wb_addr = wb_ptr + advance_wb;
    wire [STORE_ADDR_BITS-1:0] store_addr = store_ptr + advance_store;
    wire [BRANCH_ADDR_BITS-1:0] branch_addr = branch_ptr + advance_branch;
    wire [FAULT_ADDR_BITS-1:0] fault_addr = fault_ptr + advance_fault;
    wire [MDU_ADDR_BITS-1:0] mdu_addr = mdu_ptr + advance_mdu;

    (* rom_style = "block" *) reg [44:0] wb_rom [0:(1<<WB_ADDR_BITS)-1];
    reg [49:0] store_rom [0:(1<<STORE_ADDR_BITS)-1];
    reg [17:0] branch_rom [0:(1<<BRANCH_ADDR_BITS)-1];
    reg [42:0] fault_rom [0:(1<<FAULT_ADDR_BITS)-1];
    reg [44:0] wb_word;
    reg [49:0] store_word;
    reg [17:0] branch_word;
    reg [42:0] fault_word;
    reg [106:0] mdu_rom [0:(1<<MDU_ADDR_BITS)-1];
    reg [106:0] mdu_word;
    initial begin
        $readmemh("g31v_golden_wb.mem", wb_rom);
        $readmemh("g31v_golden_store.mem", store_rom);
        $readmemh("g31v_golden_branch.mem", branch_rom);
        $readmemh("g31v_golden_fault.mem", fault_rom);
        $readmemh("g31v_golden_mdu.mem", mdu_rom);
    end

    assign wb_expected = {20'h00001, 2'b0, wb_word[44:37], 2'b0, wb_word[36:0]};
    assign store_expected = {20'h00001, 2'b0, store_word[49:42], 2'b0, 22'b0, store_word[41:0]};
    wire [31:0] branch_target = branch_word[17] ? {20'h00001, 1'b0, branch_word[8:0], 2'b0} : 32'b0;
    assign branch_expected = {20'h00001, 2'b0, branch_word[16:9], 2'b0, branch_word[17], branch_target};
    assign fault_expected = {fault_word[42:40], 20'h00001, 2'b0, fault_word[39:32], 2'b0, fault_word[31:0]};

    assign mdu_expected = {20'h00001, 2'b0, mdu_word[106:99], 2'b0, mdu_word[98:0]};

    always @(posedge clk) begin
        wb_word <= wb_rom[wb_addr];
        store_word <= store_rom[store_addr];
        branch_word <= branch_rom[branch_addr];
        fault_word <= fault_rom[fault_addr];
        mdu_word <= mdu_rom[mdu_addr];
        if (init) begin
            case (case_id)
                `include "g31v_golden_bases.vh"
                default: {wb_ptr, store_ptr, branch_ptr, fault_ptr, mdu_ptr, fault_count, mdu_present} <= 0;
            endcase
        end else begin
            wb_ptr <= wb_addr;
            store_ptr <= store_addr;
            branch_ptr <= branch_addr;
            fault_ptr <= fault_addr;
            mdu_ptr <= mdu_addr;
        end
    end
endmodule
