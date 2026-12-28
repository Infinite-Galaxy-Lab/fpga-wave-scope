module scope_ac_rms(
    input clk, reset, start,
    input [15:0] count,
    input [9:0] mean,
    input [25:0] sum_codes,
    input [15:0] mean_remainder,
    input [35:0] sum_squares,
    output reg [9:0] rms = 0,
    output reg done = 0
);
    localparam [2:0] IDLE = 0, MULTIPLY = 1, ENERGY = 2, ROOT = 3;
    reg [2:0] state = IDLE;
    reg [25:0] factor = 0, gap = 0;
    reg [35:0] correction = 0, energy = 0;
    wire [15:0] half_count = {1'b0, count[15:1]};
    wire [15:0] quarter_up = {2'd0, count[15:2]} + (count[1:0] != 0);
    wire [36:0] difference = {1'b0, energy} - {11'd0, gap};

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            done <= 0;
        end else case (state)
            IDLE: if (start) begin
                // r = S - N×AVG，平方离差和 Q - AVG×(S+r)。
                factor <= sum_codes + {10'd0, mean_remainder} - {10'd0, half_count};
                rms <= 0;
                state <= MULTIPLY;
            end
            MULTIPLY: begin
                correction <= mean * factor;
                state <= ENERGY;
            end
            ENERGY: begin
                energy <= sum_squares - correction;
                gap <= {10'd0, quarter_up};
                state <= ROOT;
            end
            ROOT: begin
                // 依次比较 N×0.5²、N×1.5² …，得到四舍五入的方均根。
                if (difference[36]) begin
                    state <= IDLE;
                    done <= 1;
                end else begin
                    energy <= difference[35:0];
                    gap <= rms == 0 ? {9'd0, count, 1'b0} : gap + {9'd0, count, 1'b0};
                    rms <= rms + 1'b1;
                end
            end
            default: state <= IDLE;
        endcase
    end
endmodule
