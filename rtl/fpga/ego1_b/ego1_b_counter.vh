// Constant minimum width for an unsigned counter with the given maximum.
function integer count_width;
    input integer maximum;
    integer remaining;
    begin
        count_width = 1;
        remaining = maximum >> 1;
        while (remaining != 0) begin
            count_width = count_width + 1;
            remaining = remaining >> 1;
        end
    end
endfunction
