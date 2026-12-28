module wave_dds_ab #(
    parameter AMP_TRIM = 906
)(
    input clk, sample, linked,
    input [1:0] mode_a, mode_b,
    input [13:0] freq_a, freq_b,
    input [10:0] vpp_a, vpp_b,
    input [6:0] duty_a, duty_b, sym_a, sym_b,
    input [8:0] lag_deg,
    output reg [11:0] data_a = 1024, data_b = 1024
);
    localparam integer GAIN_PER_MV = (AMP_TRIM * 65536 + 1000) / 2000;
    reg [4:0] slot = 16;
    reg link_sample = 0;
    reg [31:0] phase_a = 0, phase_b = 0;
    reg [31:0] lag_word = 0, offset = 0;
    wire channel_b = slot[3];
    wire [31:0] phase = channel_b ? phase_b : phase_a;

    reg [1:0] mode = 0;
    reg [13:0] freq_hz = 0;
    reg [10:0] vpp_mv = 0;
    reg [6:0] duty_pct = 0, symmetry_pct = 0;
    reg [44:0] tuning = 0;
    reg [20:0] duty_word = 0, sym_word = 0;
    reg [26:0] gain_word = 0;
    wire [17:0] up_word, down_word;
    wire [31:0] next_phase = phase + {3'b0, tuning[44:16]};
    wire [11:0] code;
    ramp_slopes slopes(symmetry_pct, up_word, down_word);
    wave_shape shape(clk, phase, mode, duty_word[20:8], sym_word[20:8],
                     up_word, down_word, gain_word[25:10], code);

    // 每组样点先算 A 后算 B，两路结果均在下一次 DAC 更新前锁存。
    always @(posedge clk) begin
        lag_word <= lag_deg * 24'd11930465;
        tuning <= freq_hz * 31'd1407374884 + 45'd32768;
        duty_word <= duty_pct * 14'd10486 + 21'd128;
        sym_word <= symmetry_pct * 14'd10486 + 21'd128;
        gain_word <= vpp_mv * GAIN_PER_MV[14:0] + 27'd512;

        if (sample) begin
            slot <= 0;
            link_sample <= linked;
            offset <= lag_word;
        end else if (slot < 16) slot <= slot + 1'b1;

        case (slot)
            0, 8: if (!channel_b || !link_sample) begin
                // 同步档的 B 沿用这次已锁存的 A 参数。
                mode <= channel_b ? mode_b : mode_a;
                freq_hz <= channel_b ? freq_b : freq_a;
                vpp_mv <= channel_b ? vpp_b : vpp_a;
                duty_pct <= channel_b ? duty_b : duty_a;
                symmetry_pct <= channel_b ? sym_b : sym_a;
            end
            2: phase_a <= next_phase;
            7: data_a <= code;
            10: phase_b <= link_sample ? phase_a - offset : next_phase;
            15: data_b <= code;
            default: ;
        endcase
    end
endmodule
