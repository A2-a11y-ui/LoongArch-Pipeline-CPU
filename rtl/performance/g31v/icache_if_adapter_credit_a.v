// G31V source: 6c3f8c08f73e6b3e5a111daee5c029bdc3334e22, rtl_test_only/icache_if_adapter_credit_a.v
// Experimental two-credit IF adapter. No change to B's Cache or backing ROM.
// A queued response or a pending miss each consumes one logical credit.
// Request ready depends ONLY on registered occupancy/state, not consumer ready.
// At most one cache lookup/refill outstanding; two ordered responses buffered.
module icache_if_adapter_credit_a (
    input  wire        clk,
    input  wire        rst,

    input  wire        if_req_valid,
    input  wire [31:0] if_req_addr,
    output wire        if_req_ready,

    output wire        if_resp_valid,
    input  wire        if_resp_ready,
    output wire [31:0] if_resp_pc,
    output wire [31:0] if_resp_inst,
    output wire        if_resp_error,

    input  wire        redirect,
    output wire        busy,

    output wire        mem_req,
    output wire [31:0] mem_addr,
    input  wire        mem_ready,
    input  wire [31:0] mem_rdata,
    input  wire        mem_addr_valid,

    output wire [31:0] cache_hit_count,
    output wire [31:0] cache_miss_count,
    output wire [31:0] cache_refill_words
);
    reg pending, draining;
    reg [31:0] pending_pc;
    reg [1:0] count;
    reg rd_ptr, wr_ptr;
    reg [31:0] result_pc [0:1];
    reg [31:0] result_inst [0:1];
    reg result_error [0:1];
    wire [31:0] cache_inst;
    wire cache_ready, cache_fetch_valid, cache_stall, cache_hit;

    assign if_resp_valid = !rst && !redirect && (count != 0);
    assign if_resp_pc = result_pc[rd_ptr];
    assign if_resp_inst = result_inst[rd_ptr];
    assign if_resp_error = result_error[rd_ptr];
    wire pop = if_resp_valid && if_resp_ready;

    // Deliberately no look-ahead from pop to ready: break the long EX->IF path.
    // When full, the first pop restores a credit for the NEXT cycle.
    assign if_req_ready = !rst && !redirect && !pending && !draining && (count < 2);
    wire push = if_req_valid && if_req_ready;
    wire cache_req_valid = !rst && (pending || draining || push);
    wire [31:0] cache_req_addr = (pending || draining) ? pending_pc : if_req_addr;
    wire enqueue = !rst && !redirect && !draining && cache_ready && (pending || push);
    assign busy = pending || draining || (count != 0);

    icache_2way_latency u_icache (
        .clk(clk), .rst(rst),
        .req_valid(cache_req_valid), .req_addr(cache_req_addr),
        .inst(cache_inst), .ready(cache_ready),
        .fetch_valid(cache_fetch_valid),
        .stall(cache_stall), .hit(cache_hit),
        .mem_addr(mem_addr), .mem_req(mem_req),
        .mem_ready(mem_ready), .mem_rdata(mem_rdata),
        .mem_addr_valid(mem_addr_valid),
        .hit_count(cache_hit_count), .miss_count(cache_miss_count),
        .refill_words(cache_refill_words)
    );

    // Payload is only meaningful when its slot is valid. Do not clear the
    // wide payload on redirect: only the small occupancy/pointer state is killed.
    always @(posedge clk) begin
        if (enqueue) begin
            result_pc[wr_ptr] <= pending ? pending_pc : if_req_addr;
            result_inst[wr_ptr] <= cache_fetch_valid ? cache_inst : 32'b0;
            result_error[wr_ptr] <= !cache_fetch_valid;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            pending <= 1'b0;
            draining <= 1'b0;
            pending_pc <= 32'b0;
            count <= 2'd0;
            rd_ptr <= 1'b0;
            wr_ptr <= 1'b0;
        end else if (redirect) begin
            count <= 2'd0;
            rd_ptr <= 1'b0;
            wr_ptr <= 1'b0;
            draining <= (pending || draining) && !cache_ready;
            pending <= 1'b0;
        end else if (draining) begin
            if (cache_ready) draining <= 1'b0;
        end else begin
            case ({enqueue,pop})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
            if (pop) rd_ptr <= ~rd_ptr;
            if (enqueue) wr_ptr <= ~wr_ptr;
            if (pending) begin
                if (cache_ready) pending <= 1'b0;
            end else if (push && !cache_ready) begin
                pending <= 1'b1;
                pending_pc <= if_req_addr;
            end
        end
    end
endmodule
