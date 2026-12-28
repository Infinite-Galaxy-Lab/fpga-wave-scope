module wave_dds #(
    parameter AMP_TRIM = 906
)(
    input clk, sample,
    input [1:0] mode,
    input [13:0] freq_hz,
    input [10:0] vpp_mv,
    input [6:0] duty_pct, symmetry_pct,
    input [8:0] lag_deg,
    output [11:0] data_a, data_b
);
    localparam integer GAIN_PER_MV = (AMP_TRIM * 65536 + 1000) / 2000;
    reg [31:0] phase = 0;
    reg [44:0] tuning = 0;
    reg [31:0] lag_word = 0;
    reg [20:0] duty_word = 0, sym_word = 0;
    reg [26:0] gain_word = 0;
    wire [17:0] up_word, down_word;
    ramp_slopes slopes(symmetry_pct, up_word, down_word);

    reg [1:0] active_mode = 0;
    reg [31:0] offset = 0;
    reg [12:0] duty_limit = 2048, sym_limit = 2048;
    reg [17:0] up_slope = 4000, down_slope = 4000;
    reg [15:0] gain = {AMP_TRIM[9:0], 6'b0};
    wire [31:0] phase_b = phase - offset;

    // 200 kS/s，32 位相位自然溢出；设置在采样边界一起更新。
    always @(posedge clk) begin
        tuning <= freq_hz * 31'd1407374884 + 45'd32768;
        lag_word <= lag_deg * 24'd11930465;
        duty_word <= duty_pct * 14'd10486 + 21'd128;
        sym_word <= symmetry_pct * 14'd10486 + 21'd128;
        gain_word <= vpp_mv * GAIN_PER_MV[14:0] + 27'd512;
        if (sample) begin
            phase <= phase + {3'b0, tuning[44:16]};
            active_mode <= mode;
            offset <= lag_word;
            duty_limit <= duty_word[20:8];
            sym_limit <= sym_word[20:8];
            up_slope <= up_word;
            down_slope <= down_word;
            gain <= gain_word[25:10];
        end
    end

    wave_shape a(clk, phase, active_mode, duty_limit, sym_limit, up_slope, down_slope, gain, data_a);
    wave_shape b(clk, phase_b, active_mode, duty_limit, sym_limit, up_slope, down_slope, gain, data_b);
endmodule
