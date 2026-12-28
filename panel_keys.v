module panel_keys #(parameter KEY_STABLE = 500000, LONG_MS = 600)(
    input clk, tick_ms, repeat_digits,
    input [2:0] key,
    output reg less = 0, more = 0, short_ok = 0, long_ok = 0
);
    wire [2:0] down;
    reg [2:0] released = 0, previous = 0;
    reg [4:0] boot_ms = 0;
    reg [$clog2(LONG_MS + 1)-1:0] held_ms = 0;
    reg [8:0] repeat_ms = 0;
    reg [1:0] repeat_key = 0;
    wire [2:0] active = down ^ released;
    wire [2:0] pressed = active & ~previous;
    wire one_direction = active[1:0] == 1 || active[1:0] == 2;

    genvar i;
    generate for (i = 0; i < 3; i = i + 1) begin : buttons
        key_filter #(.STABLE(KEY_STABLE)) filter(
            .clk(clk), .key(key[i]), .down(down[i]), .press()
        );
    end endgenerate

    always @(posedge clk) begin
        previous <= active;
        {less, more, short_ok, long_ok} <= 0;
        if (boot_ms != 20) begin
            if (tick_ms) begin
                boot_ms <= boot_ms + 1'b1;
                released <= down;
            end
        end else begin
            // 长按到门限只发一次，抬手不再发短按。
            if (active[2]) begin
                if (tick_ms && held_ms != LONG_MS) begin
                    held_ms <= held_ms + 1'b1;
                    long_ok <= held_ms == LONG_MS - 1;
                end
            end else begin
                short_ok <= previous[2] && held_ms != LONG_MS;
                held_ms <= 0;
            end

            if (active[2] || previous[2] || !one_direction) begin
                repeat_key <= 0;
                repeat_ms <= 0;
            end else if (|pressed[1:0]) begin
                {less, more} <= pressed[1:0];
                repeat_key <= repeat_digits ? active[1:0] : 2'd0;
                repeat_ms <= 0;
            end else if (!repeat_digits) begin
                repeat_key <= 0;
            end else if (tick_ms && repeat_key == active[1:0]) begin
                if (repeat_ms == 399) begin
                    {less, more} <= repeat_key;
                    repeat_ms <= 290;
                end else repeat_ms <= repeat_ms + 1'b1;
            end
        end
    end
endmodule
