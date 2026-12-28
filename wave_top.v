module wave_top #(
    parameter [1:0] DAC_REF = 2'b00,
    parameter MS_CYCLES = 50000,
    parameter KEY_STABLE = 10 * MS_CYCLES,
    parameter TFT_RESET_TICKS = 500000,
    parameter TFT_WAIT_TICKS = 6000000,
    parameter TFT_SPI_HALF = 3,
    parameter TFT_INVERT = 1,
    parameter LONG_MS = 600,
    parameter ADC_SPAN_MV = 0,
    parameter ENABLE_AUTOSET = 1,
    parameter ENABLE_AC_RMS = 0,
    parameter ENABLE_DUTY = 1,
    parameter ENABLE_SCOPE_X = 0
)(
    input clk,
    input [2:0] key,
    input adc_dout,
    output [3:0] led,
    output dac_cs, dac_sclk, dac_din,
    output adc_cs, adc_sck,
    output tft_sck, tft_sda, tft_rst, tft_dc, tft_cs
);
    localparam integer DAA_VPP = 22616, DAB_VPP = 22594, TARGET_VPP = 20000;
    localparam integer MEASURED_VPP = (DAA_VPP + DAB_VPP) / 2;
    localparam integer AMP_TRIM = (1024 * TARGET_VPP + MEASURED_VPP / 2) / MEASURED_VPP;

    reg [7:0] sample_count = 0;
    reg [$clog2(MS_CYCLES + 1)-1:0] ms_count = 0;
    wire sample = sample_count == 249;
    wire tick_ms = ms_count == MS_CYCLES - 1;

    always @(posedge clk) begin
        sample_count <= sample ? 8'd0 : sample_count + 1'b1;
        if (tick_ms) ms_count <= 0;
        else ms_count <= ms_count + 1'b1;
    end

    wire less, more, short_ok, long_ok;
    wire scope, hold, freq_khz, amp_rms, error;
    wire [1:0] y_scale;
    wire [2:0] scope_focus, y_center;
    wire [1:0] x_pos;
    wire shown_valid, autoset_frame;
    wire [9:0] shown_min, shown_max, shown_mean, shown_ac_rms;
    wire ac_view;
    wire [11:0] shown_period_10us;
    wire [9:0] shown_frequency;
    wire [7:0] shown_duty;
    wire [2:0] timebase, panel_state, field, choice;
    wire [1:0] mode;
    wire [13:0] freq_hz;
    wire [10:0] vpp_mv, vrms_mv;
    wire [6:0] duty_pct, symmetry_pct;
    wire [8:0] lag_deg;
    wire [27:0] draft;
    wire [2:0] length;
    wire [3:0] token;

    panel_keys #(KEY_STABLE, LONG_MS) buttons(
        clk, tick_ms, panel_state == 2, key,
        less, more, short_ok, long_ok
    );

`ifdef SCOPE_DIAGNOSTICS
    localparam ENABLE_CHANNELS = 0, USE_AC_RMS = 0, USE_DUTY = 0;
`else
    localparam ENABLE_CHANNELS = 1, USE_AC_RMS = ENABLE_AC_RMS, USE_DUTY = ENABLE_DUTY;
`endif
    wire [1:0] channel;
    wire [40:0] dds_a, dds_b;
    wire [1:0] mode_a, mode_b;
    wire [13:0] freq_a, freq_b;
    wire [10:0] vpp_a, vpp_b;
    wire [6:0] duty_a, duty_b, sym_a, sym_b;
    assign {mode_a, freq_a, vpp_a, duty_a, sym_a} = dds_a;
    assign {mode_b, freq_b, vpp_b, duty_b, sym_b} = dds_b;

    // 下载后两路先输出中心电平，再由面板提交目标幅值。
    wave_panel #(.START_VPP_MV(11'd0), .ENABLE_AUTOSET(ENABLE_AUTOSET),
                 .ENABLE_CHANNELS(ENABLE_CHANNELS), .ENABLE_AC_RMS(USE_AC_RMS),
                 .ENABLE_SCOPE_X(ENABLE_SCOPE_X)) panel(
        clk, less, more, short_ok, long_ok, autoset_frame, shown_min, shown_max, shown_period_10us,
        scope, hold, scope_focus, y_scale, y_center, timebase, panel_state, field, choice,
        mode, freq_hz, vpp_mv, duty_pct, symmetry_pct, lag_deg,
        freq_khz, amp_rms, vrms_mv, draft, length, token, error, channel, dds_a, dds_b, x_pos, ac_view
    );

    wire [11:0] data_a, data_b;
    wire dac_hold;
`ifdef SCOPE_DIAGNOSTICS
    wire [1:0] dds_mode;
    wire [13:0] dds_freq;
    wire [10:0] dds_vpp;
    wave_dds #(.AMP_TRIM(AMP_TRIM[11:0])) dds(
        clk, sample, dds_mode, dds_freq, dds_vpp, duty_pct, symmetry_pct,
        lag_deg, data_a, data_b
    );
`else
    wave_dds_ab #(.AMP_TRIM(AMP_TRIM)) dds(
        clk, sample, channel == 0, mode_a, mode_b, freq_a, freq_b,
        vpp_a, vpp_b, duty_a, duty_b, sym_a, sym_b, lag_deg, data_a, data_b
    );
`endif
    tlv5638 #(DAC_REF) dac(
        clk, sample && !dac_hold, data_a, data_b, dac_cs, dac_sclk, dac_din
    );

    wire adc_valid;
    wire [9:0] adc_sample;
    wire [1:0] adc_timing;
    wire adc_pause, adc_paused;
    wire scope_running = scope && !hold;
    tlv1549 adc(clk, adc_dout, adc_timing, adc_pause,
                adc_paused, adc_cs, adc_sck, adc_valid, adc_sample);

    wire [19:0] envelope;
    wire capture_ready, shown_triggered;
    wire [2:0] shown_timebase;
    wire frame_done;
    wire [8:0] pixel_x;
    wire [7:0] pixel_y;
    wire next_pixel;
    wire [15:0] pixel;

    reg [1:0] frame_x_pos = 0;
    always @(posedge clk) if (ENABLE_SCOPE_X && frame_done) frame_x_pos <= x_pos;
    wire [1:0] shown_x_pos = ENABLE_SCOPE_X ? frame_x_pos : 2'd0;

    wire [7:0] plot_column = pixel_x[7:0] - 8'd35;
`ifdef SCOPE_DIAGNOSTICS
    // 诊断档可以切换采样率，固定 25 kS/s 的读数仅在正式版启用。
    scope_capture #(.MEASURE_PERIOD(0), .ENABLE_AC_RMS(USE_AC_RMS), .ENABLE_DUTY(USE_DUTY)) capture(
`else
    scope_capture #(.ENABLE_AC_RMS(USE_AC_RMS), .ENABLE_DUTY(USE_DUTY)) capture(
`endif
        clk, adc_valid, adc_sample, !scope_running, timebase, frame_done, plot_column,
        envelope, capture_ready, shown_valid, shown_timebase, shown_min, shown_max, shown_triggered,
        shown_period_10us, shown_frequency, autoset_frame, shown_x_pos,
        pixel_y < 8'd73 || pixel_y > 8'd202, shown_mean, shown_ac_rms, shown_duty
    );

    scope_screen #(.ADC_SPAN_MV(ADC_SPAN_MV), .ENABLE_AUTOSET(ENABLE_AUTOSET),
                   .ENABLE_CHANNELS(ENABLE_CHANNELS), .ENABLE_AC_RMS(USE_AC_RMS), .ENABLE_DUTY(USE_DUTY),
                   .ENABLE_SCOPE_X(ENABLE_SCOPE_X)) screen(
        clk, pixel_x, pixel_y, next_pixel, frame_done, scope, hold, y_scale, scope_focus, y_center,
        field, panel_state, choice, mode, freq_hz, vpp_mv, vrms_mv,
        duty_pct, symmetry_pct, lag_deg, freq_khz, amp_rms, error,
        draft, length, token, timebase, shown_timebase, shown_min, shown_max, shown_valid, shown_triggered,
        shown_period_10us, shown_frequency, autoset_frame, envelope, pixel, channel, shown_x_pos,
        shown_mean, shown_ac_rms, ac_view, shown_duty
    );

    wire lcd_refresh;
`ifdef SCOPE_DIAGNOSTICS
    wire [3:0] pc_request, pc_profile, pc_result;
    wire pc_busy;
    assign adc_timing = pc_profile >= 5 && pc_profile <= 7 ? pc_profile[1:0] : 2'd0;
    assign dds_mode = pc_profile == 0 ? mode : 2'd0;
    // 诊断扫频只改频率，三档均使用 0.500 Vpp。
    assign dds_freq = pc_profile == 0 ? freq_hz :
                      pc_profile == 8 ? 14'd500 :
                      pc_profile == 9 ? 14'd1000 : 14'd200;
    assign dds_vpp = pc_profile == 0 ? vpp_mv :
                     pc_profile == 1 || pc_profile == 8 || pc_profile == 9 ? 11'd500 :
                     pc_profile == 3 ? 11'd1000 : 11'd0;

    altsource_probe #(
        .instance_id("ADCC"), .source_width(4), .probe_width(5),
        .source_initial_value("0"), .enable_metastability("YES")
    ) pc_control(
        .source_clk(clk), .source_ena(1'b1), .source(pc_request),
        .probe({pc_busy, pc_result})
    );
    altsource_probe #(
        .instance_id("ADCS"), .source_width(1), .probe_width(1),
        .source_initial_value("0"), .enable_metastability("YES")
    ) adc_control(
        .source_clk(clk), .source_ena(1'b1), .source(adc_pause), .probe(adc_paused)
    );
    scope_diagnostics diagnostics(
        clk, scope && hold, adc_valid, adc_sample, frame_done,
        pc_request, pc_profile, pc_result, pc_busy, lcd_refresh, dac_hold
    );
`else
    assign dac_hold = 1'b0;
    assign adc_timing = 2'd0;
    // 发生器页与冻结时无需采样，实时示波器恢复原帧率。
    assign adc_pause = !scope_running;
    assign lcd_refresh = 1'b1;
`endif
    st7789 #(TFT_RESET_TICKS, TFT_WAIT_TICKS, TFT_SPI_HALF, TFT_INVERT) lcd(
        clk, lcd_refresh, frame_done, pixel_x, pixel_y, next_pixel, pixel,
        tft_sck, tft_sda, tft_rst, tft_dc, tft_cs
    );

    assign led = 4'b0001 << mode;
endmodule
