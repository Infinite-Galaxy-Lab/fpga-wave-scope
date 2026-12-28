module scope_period #(
    parameter ENABLE_DUTY = 1
)(
    input clk,
    input hold,
    input valid,
    input [9:0] sample, center,
    output reg [11:0] period_10us = 0,  // 单位 0.01 ms
    output reg [9:0] frequency = 0,
    output [7:0] duty_bcd
);
    reg armed = 0, low_d = 0, high_d = 0;
    reg [9:0] elapsed = 1002, previous = 0;
    reg [2:0] periods = 0;
    reg [12:0] span = 0, divisor = 0;
    reg [17:0] quotient = 0;
    reg [12:0] remainder = 0;
    reg [4:0] divide_count = 0;

    wire low = {1'b0, sample} + 11'd24 <= {1'b0, center};
    wire high = {1'b0, sample} >= {1'b0, center} + 11'd24;
    wire [9:0] interval = elapsed + 10'd1;
    wire interval_valid = interval >= 23 && interval <= 1002;
    wire [9:0] tolerance = 10'd3 + {5'd0, previous[9:5]};
    wire [9:0] period_delta = interval >= previous ? interval - previous : previous - interval;
    wire [12:0] total_span = span + {3'd0, interval};
    wire rise = armed && high && high_d;
    wire consistent = interval_valid && (previous == 0 || period_delta <= tolerance);
    wire block_end = periods == 7;
    wire span_valid = total_span >= 199 && total_span <= 8001;
    wire [13:0] shifted = {remainder, quotient[17]};
    wire [13:0] difference = shifted - {1'b0, divisor};
    wire [17:0] next_quotient = {quotient[16:0], ~difference[13]};

    generate
        if (ENABLE_DUTY) begin : duty_readout
            scope_duty duty(
                clk,
                hold || (valid && (rise ? !consistent || (block_end && !span_valid) : elapsed == 1002)),
                valid && !armed && low && low_d,
                valid && rise && consistent && block_end && span_valid,
                interval, total_span, duty_bcd
            );
        end else begin : no_duty_readout
            assign duty_bcd = 8'hff;
        end
    endgenerate

    always @(posedge clk) begin
        if (hold) begin
            armed <= 0;
            low_d <= 0;
            high_d <= 0;
            elapsed <= 1002;
            previous <= 0;
            periods <= 0;
            span <= 0;
            divide_count <= 0;
            period_10us <= 0;
            frequency <= 0;
        end else begin
            // 8 个周期共 N 点，F = 200000/N，T = N/2（0.01 ms），分别舍入。
            if (divide_count != 0) begin
                remainder <= difference[13] ? shifted[12:0] : difference[12:0];
                quotient <= next_quotient;
                divide_count <= divide_count - 1'b1;
                if (divide_count == 1) begin
                    frequency <= next_quotient[9:0];
                    period_10us <= divisor[12:1] + {11'd0, divisor[0]};
                end
            end

            if (valid) begin
                low_d <= low;
                high_d <= high;
                if (low && low_d)
                    armed <= 1;
                if (rise) begin
                    // 两点确认越过迟滞带，连续周期一致时才加入累计。
                    armed <= 0;
                    elapsed <= 0;
                    previous <= interval_valid ? interval : 10'd0;
                    if (!consistent) begin
                        periods <= 0;
                        span <= 0;
                        divide_count <= 0;
                        period_10us <= 0;
                        frequency <= 0;
                    end else begin
                        periods <= periods + 1'b1;
                        span <= block_end ? 13'd0 : total_span;
                        if (block_end) begin
                            // 量程两端容许首尾边沿相差一个采样点。
                            if (span_valid) begin
                                divisor <= total_span;
                                remainder <= 0;
                                quotient <= 18'd200000 + {6'd0, total_span[12:1]};
                                divide_count <= 18;
                            end else begin
                                divide_count <= 0;
                                period_10us <= 0;
                                frequency <= 0;
                            end
                        end
                    end
                end else if (elapsed < 1002) begin
                    elapsed <= interval;
                end else begin
                    previous <= 0;
                    periods <= 0;
                    span <= 0;
                    divide_count <= 0;
                    period_10us <= 0;
                    frequency <= 0;
                end
            end
        end
    end
endmodule

module scope_duty(
    input clk, clear, fall, complete,
    input [9:0] high_width,
    input [12:0] total_width,
    output reg [7:0] percent = 8'hff   // 00～99 为 BCD，A0 表示 100，FF 表示无读数
);
    reg [12:0] high_span = 0, numerator = 0, denominator = 0, remainder = 0;
    reg [6:0] steps = 0;
    reg [7:0] count = 0;
    wire [13:0] sum = {1'b0, remainder} + {1'b0, numerator};
    wire [14:0] difference = {1'b0, sum} - {2'd0, denominator};
    wire [7:0] next_count = count[3:0] == 9 ? {count[7:4] + 4'd1, 4'd0} : count + 1'b1;

    always @(posedge clk) begin
        if (clear) begin
            high_span <= 0;
            steps <= 0;
            percent <= 8'hff;
        end else begin
            // 上升沿和下降沿均由连续两点确认，累计八个周期的高宽。
            if (fall)
                high_span <= high_span + {3'd0, high_width};
            if (complete) begin
                high_span <= 0;
                numerator <= high_span;
                denominator <= total_width;
                remainder <= {1'b0, total_width[12:1]};
                count <= 0;
                steps <= 100;
            end else if (steps != 0) begin
                // 从半个分母开始累加高宽，100 拍直接得到四舍五入的百分数。
                steps <= steps - 1'b1;
                remainder <= difference[14] ? sum[12:0] : difference[12:0];
                if (!difference[14]) count <= next_count;
                if (steps == 1) percent <= difference[14] ? count : next_count;
            end
        end
    end
endmodule
