// A-side experimental IF adapter: one elastic response slot, direct cache launch.
// Reuses B's unchanged blocking cache. No speculative extra request, no new cache policy.
// A miss holds the accepted address until cache_ready; redirect drains it without delivery.
module icache_if_adapter_fast_a (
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
    reg pending, draining, result_valid;
    reg [31:0] pending_pc, result_pc, result_inst;
    reg result_error;
    wire [31:0] cache_inst;
    wire cache_ready, cache_fetch_valid, cache_stall, cache_hit;

    // The slot may be replaced at the same edge that its old response is consumed.
    // No new request can be accepted while a legacy miss or drain is outstanding.
    assign if_resp_valid = result_valid && !rst && !redirect;
    wire pop = if_resp_valid && if_resp_ready;
    assign if_req_ready = !rst && !redirect && !pending && !draining &&
                          (!result_valid || pop);
    wire push = if_req_valid && if_req_ready;

    // A hit completes at its request acceptance edge. A miss becomes pending.
    // Pending/drain drive the cache even during redirect so completion is not lost.
    wire cache_req_valid = !rst && (pending || draining || push);
    wire [31:0] cache_req_addr = (pending || draining) ? pending_pc : if_req_addr;

    assign if_resp_pc = result_pc;
    assign if_resp_inst = result_inst;
    assign if_resp_error = result_error;
    assign busy = pending || draining || result_valid;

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

    always @(posedge clk) begin
        if (rst) begin
            pending <= 1'b0;
            draining <= 1'b0;
            result_valid <= 1'b0;
            pending_pc <= 32'b0;
            result_pc <= 32'b0;
            result_inst <= 32'b0;
            result_error <= 1'b0;
        end else if (redirect) begin
            // Flush the response slot and never launch a new old-path request.
            // A completion on this very edge is consumed and discarded.
            result_valid <= 1'b0;
            draining <= (pending || draining) && !cache_ready;
            pending <= 1'b0;
        end else if (draining) begin
            if (cache_ready)
                draining <= 1'b0;
        end else begin
            if (pop)
                result_valid <= 1'b0;
            if (pending) begin
                if (cache_ready) begin
                    pending <= 1'b0;
                    result_valid <= 1'b1;
                    result_pc <= pending_pc;
                    result_inst <= cache_fetch_valid ? cache_inst : 32'b0;
                    result_error <= !cache_fetch_valid;
                end
            end else if (push) begin
                if (cache_ready) begin
                    result_valid <= 1'b1;
                    result_pc <= if_req_addr;
                    result_inst <= cache_fetch_valid ? cache_inst : 32'b0;
                    result_error <= !cache_fetch_valid;
                end else begin
                    pending <= 1'b1;
                    pending_pc <= if_req_addr;
                end
            end
        end
    end
endmodule
