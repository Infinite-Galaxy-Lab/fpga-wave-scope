module scope_screen #(
    parameter ADC_SPAN_MV = 0,
    parameter ENABLE_AUTOSET = 1,
    parameter ENABLE_CHANNELS = 1,
    parameter ENABLE_AC_RMS = 1,
    parameter ENABLE_DUTY = 1,
    parameter ENABLE_SCOPE_X = 1
)(
    input clk,
    input [8:0] x,
    input [7:0] y,
    input next_pixel, frame_done,
    input scope_live, hold_live,
    input [1:0] y_scale_live,
    input [2:0] scope_focus_live, y_center_live,
    input [2:0] field_live, state_live, choice_live,
    input [1:0] mode_live,
    input [13:0] freq_live,
    input [10:0] vpp_live, vrms_live,
    input [6:0] duty_live, symmetry_live,
    input [8:0] lag_live,
    input khz_live, rms_live, error_live,
    input [27:0] draft_live,
    input [2:0] length_live,
    input [3:0] token_live,
    input [2:0] timebase_live, shown_timebase,
    input [9:0] shown_min, shown_max,
    input shown_valid, shown_triggered,
    input [11:0] shown_period_10us,
    input [9:0] shown_frequency,
    input autoset_frame,
    input [19:0] envelope,
    output reg [15:0] pixel = 16'h0841,
    input [1:0] channel_live,
    input [1:0] x_pos,
    input [9:0] shown_mean, shown_ac_rms,
    input ac_view_live,
    input [7:0] shown_duty
);
    reg scope = 0, hold = 0, ac_view = 0;
    reg [1:0] channel = 0;
    reg [1:0] y_scale = 0;
    reg [2:0] scope_focus = 0, y_center = 3'd4;
    reg [2:0] field = 0, state = 0, choice = 0;
    reg [1:0] mode = 0;
    reg [13:0] freq_hz = 10000;
    reg [10:0] vpp_mv = 2000, vrms_mv = 707;
    reg [6:0] duty_pct = 50, symmetry_pct = 50;
    reg [8:0] lag_deg = 0;
    reg freq_khz = 0, amp_rms = 0, error = 0;
    reg [27:0] draft = 0;
    reg [2:0] length = 0, timebase = 1;
    reg [3:0] token = 0;

    // 屏幕一帧内沿用同一组页面与参数，按键更新留到下一帧。
    always @(posedge clk) if (frame_done) begin
        {scope, hold, ac_view, channel, scope_focus, y_scale, y_center, field, state, choice, mode, freq_hz,
         vpp_mv, vrms_mv, duty_pct, symmetry_pct, lag_deg,
         freq_khz, amp_rms, error, draft, length, token, timebase}
        <= {scope_live, hold_live, ac_view_live, channel_live, scope_focus_live, y_scale_live, y_center_live, field_live, state_live, choice_live,
            mode_live, freq_live, vpp_live, vrms_live, duty_live, symmetry_live, lag_live,
            khz_live, rms_live, error_live, draft_live, length_live, token_live, timebase_live};
    end

    localparam OPTION = 1, NUMBER = 2, UNIT = 3;
    localparam [2:0] RUN_HOLD = 0, TIMEBASE = 1, X_POS = 2, Y_SCALE = 3, Y_CENTER = 4, MEASURE = 5, AUTOSET = 6;
    // 示波页统一文字列，焦点光标占标签左侧一格。
    localparam integer LEFT_LABEL = 199, RIGHT_LABEL = 79, RIGHT_CURSOR = RIGHT_LABEL + 8;
    localparam integer AXIS_ROW = 206, AUTOSET_COL = 24;
    localparam integer AUTOSET_X = 8 + 12 * AUTOSET_COL;
    localparam CALIBRATED = ADC_SPAN_MV != 0;
    localparam [13:0] SCALE_MV = ADC_SPAN_MV[13:0];
    localparam [31:0] DIV_256_MV = (ADC_SPAN_MV + 2) / 4,
                      DIV_128_MV = (ADC_SPAN_MV + 4) / 8,
                      DIV_64_MV = (ADC_SPAN_MV + 8) / 16;
    wire [9:0] raw_vpp = shown_max - shown_min;
    wire at_rail = shown_min == 10'd0 || shown_max == 10'd1023;
    wire [23:0] adc_product = raw_vpp * SCALE_MV + 24'd512;
    wire [13:0] span = CALIBRATED ? adc_product[23:10] : {4'd0, raw_vpp};
    wire [13:0] amplitude = amp_rms ? {3'd0, vrms_mv} : {3'd0, vpp_mv};
    wire [13:0] shape = mode == 1 ? {7'd0, duty_pct} : {7'd0, symmetry_pct};
    wire [1:0] label_x = state == OPTION && scope_focus == X_POS ? choice[1:0] : x_pos;
    wire [1:0] label_scale = state == OPTION && scope_focus == Y_SCALE ? choice[1:0] : y_scale;
    wire [2:0] label_center = state == OPTION && scope_focus == Y_CENTER ? choice : y_center;
    wire [13:0] div_value = label_scale == 0 ? DIV_256_MV[13:0] :
                            label_scale == 1 ? DIV_128_MV[13:0] : DIV_64_MV[13:0];
    reg [13:0] left_value, right_value;
    reg left_fixed3;
    wire [23:0] left_digits, right_digits;

    // 每行最多两个读数。换行后，TFT 发到文字列前已完成十进制转换。
    always @* begin
        left_value = 0;
        right_value = 0;
        left_fixed3 = 0;
        if (scope) begin
            if (y >= 21 && y < 35) begin
                left_value = span;
                right_value = {4'd0, ENABLE_AC_RMS && ac_view ? shown_ac_rms : shown_mean};
                left_fixed3 = CALIBRATED;
            end else if (y >= 38 && y < 52) begin
                left_value = {4'd0, shown_min};
                right_value = {4'd0, shown_max};
            end else if (y >= 55 && y < 69) begin
                left_value = {4'd0, shown_frequency};
                right_value = {2'd0, shown_period_10us};
            end else if (y >= AXIS_ROW && y < AXIS_ROW + 14) begin
                left_value = div_value;
                left_fixed3 = CALIBRATED;
            end
        end else if (y >= 56 && y < 70) begin
            left_value = freq_hz;
            left_fixed3 = freq_khz;
        end else if (y >= 78 && y < 92) begin
            left_value = amplitude;
            left_fixed3 = 1;
        end else if (y >= 100 && y < 114)
            left_value = shape;
        else if (y >= 122 && y < 136)
            left_value = {5'd0, lag_deg};
    end

    wave_number left_number(clk, left_value, left_fixed3, left_digits);
    wave_number right_number(clk, right_value, 1'b0, right_digits);

    function [7:0] digit_char(input [3:0] n);
        begin
            case (n)
                10: digit_char = ".";
                11: digit_char = "<";
                15: digit_char = " ";
                default: digit_char = "0" + {4'b0, n};
            endcase
        end
    endfunction

    function [31:0] code_label(input [15:0] bcd);
        begin
            code_label = {digit_char(bcd[15:12]), digit_char(bcd[11:8]),
                          digit_char(bcd[7:4]), digit_char(bcd[3:0])};
        end
    endfunction

    function [31:0] center_label(input [2:0] center);
        begin
            case (center)
                0: center_label = "   0";
                1: center_label = " 128";
                2: center_label = " 256";
                3: center_label = " 384";
                4: center_label = " 512";
                5: center_label = " 640";
                6: center_label = " 768";
                default: center_label = " 896";
            endcase
        end
    endfunction

    function [47:0] reading(input [19:0] bcd, input fixed3);
        begin
            reading = {fixed3 ? digit_char(bcd[19:16]) : " ",
                       fixed3 ? digit_char(bcd[15:12]) : digit_char(bcd[19:16]),
                       fixed3 ? "." : digit_char(bcd[15:12]),
                       digit_char(bcd[11:8]), digit_char(bcd[7:4]), digit_char(bcd[3:0])};
        end
    endfunction

    function [47:0] waveform(input [1:0] kind);
        begin
            case (kind)
                0: waveform = "SINE  ";
                1: waveform = "SQUARE";
                2: waveform = "TRI   ";
                3: waveform = "SAW   ";
            endcase
        end
    endfunction

    function [31:0] channel_label(input [1:0] channel_id);
        case (channel_id)
            1: channel_label = "A   ";
            2: channel_label = "B   ";
            default: channel_label = "LINK";
        endcase
    endfunction

    function [79:0] time_label(input [2:0] setting);
        begin
            case (setting)
                0: time_label = "0.2 MS/DIV";
                1: time_label = "0.5 MS/DIV";
                2: time_label = "1 MS/DIV  ";
                3: time_label = "2 MS/DIV  ";
                4: time_label = "5 MS/DIV  ";
                5: time_label = "10 MS/DIV ";
                6: time_label = "50 MS/DIV ";
                7: time_label = "100 MS/DIV";
            endcase
        end
    endfunction

    reg [207:0] line;
    reg [7:0] text_y;
    reg [4:0] col = 0;
    reg [3:0] dx = 0;
    reg [7:0] letter = " ";
    wire [4:0] dots;
    font5x7 font(letter, text_y[3:1], dots);

    wire [27:0] left_draft = draft << ((3'd7 - length) * 4);
    reg [55:0] draft_text;
    integer i;
    always @* begin
        for (i = 0; i < 7; i = i + 1)
            draft_text[55-i*8 -: 8] = i < length ? digit_char(left_draft[27-i*4 -: 4]) : " ";
        line = {26{8'h20}};
        text_y = 8'hFF;
        if (!scope) begin
            if (y >= 8 && y < 22) begin
                line[207 -: 16*8] = "SIGNAL GENERATOR";
                if (ENABLE_CHANNELS)
                    line[79:0] = {field == 5 ? ">CHAN " : " CHAN ", channel_label(channel)};
                text_y = y - 8'd8;
            end else if (y >= 34 && y < 48) begin
                line[207 -: 12*8] = {field == 0 ? ">WAVE " : " WAVE ", waveform(mode)};
                text_y = y - 8'd34;
            end else if (y >= 56 && y < 70) begin
                line[207 -: 16*8] = {field == 1 ? ">FREQ " : " FREQ ",
                                    reading(left_digits[19:0], freq_khz), freq_khz ? " KHZ" : " HZ "};
                text_y = y - 8'd56;
            end else if (y >= 78 && y < 92) begin
                line[207 -: 17*8] = {field == 2 ? ">AMP  " : " AMP  ",
                                    reading(left_digits[19:0], 1'b1), amp_rms ? " VRMS" : " VPP "};
                text_y = y - 8'd78;
            end else if (y >= 100 && y < 114 && (mode == 1 || mode == 2)) begin
                line[207 -: 14*8] = {field == 3 ? ">" : " ", mode == 1 ? "DUTY  " : "SYMM  ",
                                    reading(left_digits[19:0], 1'b0), "%"};
                text_y = y - 8'd100;
            end else if (y >= 122 && y < 136 && (!ENABLE_CHANNELS || channel == 0)) begin
                line[207 -: 17*8] = {field == 4 ? ">LAG B " : " LAG B ",
                                     reading(left_digits[19:0], 1'b0), " DEG"};
                text_y = y - 8'd122;
            end else if (y >= 152 && y < 166) begin
                if (state == NUMBER || state == UNIT)
                    line[207 -: 15*8] = {"INPUT  ", draft_text, state == NUMBER ? "_" : " "};
                else if (state == OPTION) begin
                    if (ENABLE_CHANNELS && field == 5)
                        line[207 -: 11*8] = {"CHAN > ", channel_label(choice[1:0])};
                    else line[207 -: 13*8] = {"WAVE > ", waveform(choice[1:0])};
                end
                text_y = y - 8'd152;
            end else if (y >= 172 && y < 186) begin
                if (state == NUMBER)
                    line[207 -: 18*8] = {error ? "CHECK INPUT " : "CHAR        ",
                                         token == 11 ? "DELETE" : {"  ", digit_char(token), "   "}};
                else if (state == UNIT && length == 0)
                    line[207 -: 17*8] = "DISPLAY UNIT ONLY";
                text_y = y - 8'd172;
            end else if (y >= 196 && y < 210 && state == UNIT) begin
                line[207 -: 25*8] = "K10 EDIT / HOLD CANCEL   ";
                text_y = y - 8'd196;
            end else if (y >= 217 && y < 231) begin
                case (state)
                    NUMBER: line = "K10 ADD/HOLD NEXT  K9- K8+";
                    UNIT: case (field)
                        1: line = "K9 HZ             K8 KHZ  ";
                        2: line = "K9 VPP            K8 VRMS ";
                        default: line = "K9 SAVE                   ";
                    endcase
                    OPTION: line = "K10 SET/HOLD CANCEL  - +  ";
                    default: line = "K10 EDIT/HOLD SCOPE  - +  ";
                endcase
                text_y = y - 8'd217;
            end
        end else begin
            if (y >= 4 && y < 18) begin
                line[LEFT_LABEL -: 5*8] = "SCOPE";
                line[143 -: 5*8] = {scope_focus == RUN_HOLD ? ">" : " ", hold ? "HOLD" : "RUN "};
                line[RIGHT_CURSOR -: 11*8] = {scope_focus == TIMEBASE ? ">" : " ",
                    time_label(state == OPTION && scope_focus == TIMEBASE ? choice :
                               shown_valid ? shown_timebase : timebase)};
                text_y = y - 8'd4;
            end else if (y >= 21 && y < 35) begin
                if (shown_valid) begin
                    if (CALIBRATED)
                        line[LEFT_LABEL -: 10*8] = {"VPP", reading(left_digits[19:0], 1'b1), "V"};
                    else
                        line[LEFT_LABEL -: 8*8] = {"P-P ", code_label(left_digits[15:0])};
                    line[111 -: 8*8] = {ENABLE_AC_RMS && ac_view ? "RMS " : "AVG ", code_label(right_digits[15:0])};
                    line[39 -: 4*8] = shown_triggered ? "EDGE" : "AUTO";
                end
                else line[LEFT_LABEL -: 18*8] = "WAITING FOR SAMPLE";
                if (ENABLE_AC_RMS && shown_valid && scope_focus == MEASURE)
                    line[119 -: 8] = ">";
                text_y = y - 8'd21;
            end else if (y >= 38 && y < 52) begin
                if (shown_valid) begin
                    line[LEFT_LABEL -: 8*8] = {"MIN ", code_label(left_digits[15:0])};
                    line[RIGHT_LABEL -: 8*8] = {"MAX ", code_label(right_digits[15:0])};
                end
                if (ENABLE_SCOPE_X)
                    line[119 -: 24] = {scope_focus == X_POS ? ">" : " ", "X",
                                       label_x == 0 ? "0" : label_x == 1 ? "2" : "4"};
                text_y = y - 8'd38;
            end else if (y >= 55 && y < 69 && shown_valid) begin
                if (shown_period_10us != 0 && !at_rail) begin
                    line[LEFT_LABEL -: 9*8] = {"F ", code_label(left_digits[15:0]), " HZ"};
                    if (ENABLE_DUTY && shown_duty != 8'hff)
                        line[119 -: 32] = shown_duty == 8'ha0 ? "100%" :
                            {"D", shown_duty[7:4] == 0 ? " " : digit_char(shown_duty[7:4]),
                             digit_char(shown_duty[3:0]), "%"};
                    line[RIGHT_LABEL -: 10*8] = {"T ",
                        digit_char(right_digits[15:12]), digit_char(right_digits[11:8]), ".",
                        digit_char(right_digits[7:4]), digit_char(right_digits[3:0]), " MS"};
                end else begin
                    line[LEFT_LABEL -: 9*8] = "F   -- HZ";
                    line[RIGHT_LABEL -: 8*8] = "T  -- MS";
                    if (at_rail) line[119 -: 4*8] = "RAIL";
                end
                text_y = y - 8'd55;
            end else if (y >= AXIS_ROW && y < AXIS_ROW + 14) begin
                line[207 -: 8] = scope_focus == Y_SCALE ? ">" : " ";
                if (CALIBRATED)
                    line[LEFT_LABEL -: 12*8] = {"V/DIV ", reading(left_digits[19:0], 1'b1)};
                else
                    line[LEFT_LABEL -: 9*8] = {"C/DIV ", label_scale == 0 ? "256" :
                                                         label_scale == 1 ? "128" : " 64"};
                line[RIGHT_CURSOR -: 8*8] = {scope_focus == Y_CENTER ? ">" : " ", "CTR", center_label(label_center)};
                if (ENABLE_AUTOSET)
                    line[207-(AUTOSET_COL-1)*8 -: 16] = {scope_focus == AUTOSET ? ">" : " ", "A"};
                text_y = y - AXIS_ROW[7:0];
            end else if (y >= 224 && y < 238) begin
                line[31 -: 24] = "- +";
                if (ENABLE_AUTOSET && scope_focus == AUTOSET) begin
                    if (hold) line[LEFT_LABEL -: 19*8] = "AUTOSET NEEDS RUN  ";
                    else if (!autoset_frame) line[LEFT_LABEL -: 19*8] = "AUTOSET WAIT SAMPLE";
                    else if (at_rail) line[LEFT_LABEL -: 19*8] = "AUTOSET RAIL       ";
                    else line[LEFT_LABEL -: 19*8] = "K10 AUTOSET        ";
                end else if (ENABLE_AC_RMS && scope_focus == MEASURE)
                    line[LEFT_LABEL -: 19*8] = "K10 AVG / AC RMS   ";
                else
                    line[LEFT_LABEL -: 19*8] = state == OPTION ? "K10 SET / LONG BACK" :
                                        scope_focus == RUN_HOLD && hold ? "K10 RUN / LONG GEN " :
                                        scope_focus == RUN_HOLD ? "K10 STOP / LONG GEN" :
                                        "K10 EDIT / LONG GEN";
                text_y = y - 8'd224;
            end
        end
    end

    // 像素坐标变化后先锁存字符和上一列样点，再送到 SPI。
    always @(posedge clk) begin
        if (frame_done || (next_pixel && x == 319)) begin
            col <= 0;
            dx <= 0;
        end else if (next_pixel && x >= 8) begin
            if (dx == 11) begin
                col <= col + 1'b1;
                dx <= 0;
            end else dx <= dx + 1'b1;
        end
        letter <= col < 26 ? line[207-col*8 -: 8] : " ";
    end

    wire text_dot = x >= 8 && text_y < 14 && dx < 10 && dots[4-dx[3:1]];
    // 方框跟随字母列和纵轴行，留出边框内的字间距。
    wire autoset_border = ENABLE_AUTOSET && scope &&
        (((y == AXIS_ROW - 2 || y == AXIS_ROW + 15) && x >= AUTOSET_X - 2 && x <= AUTOSET_X + 11) ||
         ((x == AUTOSET_X - 2 || x == AUTOSET_X + 11) && y > AXIS_ROW - 2 && y < AXIS_ROW + 15));
    wire plot = scope && x >= 35 && x <= 285 && y >= 74 && y <= 202;
    wire [8:0] trigger_x = !ENABLE_SCOPE_X || x_pos == 0 ? 9'd35 : x_pos == 1 ? 9'd85 : 9'd135;
    wire trigger_mark = scope && shown_valid && shown_triggered && y >= 70 && y <= 73 &&
                        x >= trigger_x - 9'd2 && x <= trigger_x + 9'd2;
    wire grid = x == 35 || x == 60 || x == 85 || x == 110 ||
                x == 135 || x == 160 || x == 185 || x == 210 ||
                x == 235 || x == 260 || x == 285 ||
                y == 74 || y == 106 || y == 138 || y == 170 || y == 202;
    function [7:0] plot_y(input [9:0] code, input [2:0] center, input [1:0] scale);
        reg signed [10:0] delta, pixels;
        begin
            delta = $signed({1'b0, code}) - $signed({1'b0, center, 7'd0});
            pixels = delta >>> (2'd3 - scale);
            // 保留窗外位置，避免超出显示范围的波形被画成贴边直线。
            if (pixels > 11'sd64) plot_y = 8'd73;
            else if (pixels < -11'sd64) plot_y = 8'd203;
            else plot_y = 8'd138 - pixels[7:0];
        end
    endfunction
    wire [7:0] y_min = plot_y(envelope[9:0], y_center, y_scale);
    wire [7:0] y_max = plot_y(envelope[19:10], y_center, y_scale);
    reg [7:0] prior_y = 0;
    always @(posedge clk) if (next_pixel && x >= 35 && x < 285)
        prior_y <= y_min;
    wire connect = shown_timebase <= 2 && x > 35 &&
                   ((y >= prior_y && y <= y_min) ||
                    (y >= y_min && y <= prior_y));
    wire trace = shown_valid && x != 285 &&
                 ((y >= y_max && y <= y_min) || connect);

    always @(posedge clk) begin
        pixel <= 16'h0841;
        if (plot) begin
            if (trace) pixel <= 16'h07FF;
            else if (grid) pixel <= 16'h52AA;
        end else if (trigger_mark) pixel <= 16'hFDE0;
        else if (text_dot || autoset_border) pixel <= 16'hEF7D;
        else if (y < 25) pixel <= 16'h1926;
    end
endmodule
