module wave_panel #(
    parameter [10:0] START_VPP_MV = 11'd2000,
    parameter ENABLE_AUTOSET = 1,
    parameter ENABLE_CHANNELS = 1,
    parameter ENABLE_AC_RMS = 1,
    parameter ENABLE_SCOPE_X = 1
)(
    input clk, less, more, short_ok, long_ok,
    input autoset_frame,
    input [9:0] shown_min, shown_max,
    input [11:0] shown_period_10us,
    output reg scope = 0, hold = 0,
    output reg [2:0] scope_focus = 0,
    output reg [1:0] y_scale = 0,
    output [2:0] y_center,
    output reg [2:0] timebase = 1,
    output reg [2:0] state = 0, field = 0,
    output reg [2:0] choice = 0,
    output [1:0] mode,
    output [13:0] freq_hz,
    output [10:0] vpp_mv,
    output [6:0] duty_pct, symmetry_pct,
    output reg [8:0] lag_deg = 0,
    output freq_khz, amp_rms,
    output reg [10:0] vrms_mv = (START_VPP_MV * 707 + 1000) / 2000,
    output reg [27:0] draft = 0,
    output reg [2:0] length = 0,
    output reg [3:0] token = 0,
    output reg error = 0,
    output reg [1:0] channel = 0,
    output [40:0] dds_a, dds_b,
    output [1:0] x_pos,
    output ac_view
);
    reg [1:0] x_selection = 0;
    reg rms_selected = 0;
    assign x_pos = ENABLE_SCOPE_X ? x_selection : 2'd0;
    assign ac_view = ENABLE_AC_RMS && rms_selected;
    localparam [2:0] BROWSE = 0, OPTION = 1, NUMBER = 2, UNIT = 3,
                     PARSE = 4, SCALE = 5, CONVERT = 6, APPLY = 7;
    localparam [2:0] WAVE = 0, FREQ = 1, AMP = 2, SHAPE = 3, PHASE = 4, CHAN = 5;
    localparam [1:0] LINK = 0, EDIT_A = 1, EDIT_B = 2;
    localparam [2:0] RUN_HOLD = 0, TIMEBASE = 1, X_POS = 2, Y_SCALE = 3, Y_CENTER = 4, MEASURE = 5, AUTOSET = 6;
    localparam [2:0] BEFORE_AUTOSET = ENABLE_AC_RMS ? MEASURE : Y_CENTER;
    localparam [2:0] LAST_SCOPE_FOCUS = ENABLE_AUTOSET ? AUTOSET : BEFORE_AUTOSET;
    localparam [3:0] DOT = 10, BACK = 11;

    // LINK 和 A 编辑同一组参数，切回 LINK 时保留 B 的独立设定。
    wire edit_b = ENABLE_CHANNELS && channel == EDIT_B;
    wire linked = channel == LINK;
    wire [2:0] last_field = ENABLE_CHANNELS ? CHAN : PHASE;
    reg [1:0] wave_bank [0:1];
    reg [13:0] freq_bank [0:1];
    reg [10:0] amp_bank [0:1];
    reg [6:0] duty_bank [0:1], sym_bank [0:1];
    reg [1:0] unit_bank [0:1];

    initial begin
        wave_bank[0] = 0; wave_bank[1] = 0;
        freq_bank[0] = 0; freq_bank[1] = 0;
        amp_bank[0] = START_VPP_MV; amp_bank[1] = 0;
        duty_bank[0] = 0; duty_bank[1] = 0;
        sym_bank[0] = 0; sym_bank[1] = 0;
        unit_bank[0] = 0; unit_bank[1] = 0;
    end

    // 用全零寄存器初值表示默认频率与波形比例。
    assign dds_a = {wave_bank[0], freq_bank[0] ^ 14'd10000, amp_bank[0],
                    duty_bank[0] ^ 7'd50, sym_bank[0] ^ 7'd50};
    assign dds_b = {wave_bank[1], freq_bank[1] ^ 14'd10000, amp_bank[1],
                    duty_bank[1] ^ 7'd50, sym_bank[1] ^ 7'd50};
    assign {mode, freq_hz, vpp_mv, duty_pct, symmetry_pct} = edit_b ? dds_b : dds_a;
    assign {freq_khz, amp_rms} = unit_bank[edit_b];

    // 配置后全零对应中档，避免依赖高电平寄存器初值。
    reg [2:0] y_center_offset = 3'd0;
    assign y_center = y_center_offset ^ 3'd4;

    // 中点舍入到现有 128 码档，纵格选择同时给两端留边。
    wire [11:0] rounded_center = {2'd0, shown_min} + {2'd0, shown_max} + 12'd128;
    wire [2:0] auto_center = rounded_center[11] ? 3'd7 : rounded_center[10:8];
    wire [10:0] center_code = {1'b0, auto_center, 7'd0};
    wire [10:0] min_code = {1'b0, shown_min}, max_code = {1'b0, shown_max};
    wire fit_64 = min_code + 11'd112 >= center_code && max_code <= center_code + 11'd112;
    wire fit_128 = min_code + 11'd224 >= center_code && max_code <= center_code + 11'd224;
    wire auto_allowed = ENABLE_AUTOSET && !hold && autoset_frame && shown_min != 0 && shown_max != 1023;

    // 取最短且约能容纳两周期的一档，边界给边沿计数抖动留余量。
    wire [2:0] auto_timebase = shown_period_10us <= 112 ? 3'd0 :
                               shown_period_10us <= 280 ? 3'd1 :
                               shown_period_10us <= 560 ? 3'd2 :
                               shown_period_10us <= 1120 ? 3'd3 :
                               shown_period_10us <= 2800 ? 3'd4 : 3'd5;
    reg auto_pending = 0;
    wire key_event = less || more || short_ok || long_ok;
    wire auto_request = scope && state == BROWSE && scope_focus == AUTOSET && short_ok && !long_ok;
    wire auto_change_timebase = shown_period_10us != 0 && timebase != auto_timebase;

    wire adjust = less || more;
    wire units = field == FREQ || field == AMP;
    wire has_shape = mode == 1 || mode == 2;
    wire [3:0] edit_token = draft[3:0];
    reg [2:0] digits = 0, fraction = 0;
    reg dot = 0, secondary = 0;
    reg [27:0] remaining = 0;
    reg [2:0] to_read = 0;
    reg [19:0] value = 0;
    reg [19:0] normalized = 0;
    reg [13:0] converted = 0;
    wire [3:0] parse_token = remaining[27:24];
    wire [15:0] rms_factor;
    wire [14:0] inverse;
    wire [26:0] rms_product = vpp_mv * rms_factor + 27'd32768;
    wire [25:0] vpp_product = normalized[10:0] * inverse + 26'd2048;
    rms_units scale_rms(mode, duty_pct, rms_factor, inverse);
    reg accepted;
    always @* begin
        case (field)
            FREQ: accepted = normalized >= 1 && normalized <= 10000;
            AMP: accepted = normalized <= 2000 && (!secondary || converted <= 2000);
            SHAPE: accepted = mode == 2 ? normalized <= 100 :
                              normalized >= 5 && normalized <= 95;
            PHASE: accepted = normalized <= 359;
            default: accepted = 0;
        endcase
    end

    always @(posedge clk) begin
        vrms_mv <= rms_product[26:16];
        if (key_event || autoset_frame)
            auto_pending <= 0;
        // 换时基后等完整新帧再定纵轴，避免用半个波形的极值放大。
        if (auto_allowed && ((auto_pending && !key_event) || (auto_request && !auto_change_timebase))) begin
            y_center_offset <= auto_center ^ 3'd4;
            y_scale <= fit_64 ? 2'd2 : fit_128 ? 2'd1 : 2'd0;
        end
        case (state)
            BROWSE: begin
                if (long_ok) scope <= !scope;
                else if (short_ok) begin
                    if (scope) begin
                        case (scope_focus)
                            RUN_HOLD: hold <= !hold;
                            TIMEBASE: begin choice <= timebase; state <= OPTION; end
                            X_POS: if (ENABLE_SCOPE_X) begin choice <= {1'b0, x_pos}; state <= OPTION; end
                            Y_SCALE: begin choice <= {1'b0, y_scale}; state <= OPTION; end
                            Y_CENTER: begin choice <= y_center; state <= OPTION; end
                            MEASURE: if (ENABLE_AC_RMS) rms_selected <= !rms_selected;
                            AUTOSET: if (auto_allowed && auto_change_timebase) begin
                                timebase <= auto_timebase;
                                auto_pending <= 1;
                            end
                            default: ;
                        endcase
                    end else if (field == WAVE || field == CHAN) begin
                        choice <= {1'b0, field == CHAN ? channel : mode};
                        state <= OPTION;
                    end else begin
                        draft <= 0;
                        length <= 0;
                        digits <= 0;
                        fraction <= 0;
                        dot <= 0;
                        token <= 0;
                        error <= 0;
                        state <= NUMBER;
                    end
                end else if (adjust) begin
                    if (scope) begin
                        if (more) scope_focus <= scope_focus == LAST_SCOPE_FOCUS ? RUN_HOLD :
                                                scope_focus == BEFORE_AUTOSET ? AUTOSET :
                                                !ENABLE_SCOPE_X && scope_focus == TIMEBASE ? Y_SCALE : scope_focus + 3'd1;
                        else scope_focus <= scope_focus == RUN_HOLD ? LAST_SCOPE_FOCUS :
                                            scope_focus == AUTOSET ? BEFORE_AUTOSET :
                                            !ENABLE_SCOPE_X && scope_focus == Y_SCALE ? TIMEBASE : scope_focus - 3'd1;
                    end
                    else if (more) begin
                        if (field == last_field) field <= WAVE;
                        else if (field == AMP && !has_shape) field <= linked ? PHASE : CHAN;
                        else if (field == SHAPE && !linked) field <= CHAN;
                        else field <= field + 3'd1;
                    end else begin
                        if (field == WAVE) field <= last_field;
                        else if (field == CHAN && !linked) field <= has_shape ? SHAPE : AMP;
                        else if (field == PHASE && !has_shape) field <= AMP;
                        else field <= field - 3'd1;
                    end
                end
            end
            OPTION: begin
                if (long_ok) state <= BROWSE;
                else if (short_ok) begin
                    if (!scope) begin
                        if (field == CHAN) channel <= choice[1:0];
                        else wave_bank[edit_b] <= choice[1:0];
                    end
                    else case (scope_focus)
                        TIMEBASE: timebase <= choice;
                        X_POS: if (ENABLE_SCOPE_X) x_selection <= choice[1:0];
                        Y_SCALE: y_scale <= choice[1:0];
                        Y_CENTER: y_center_offset <= choice ^ 3'd4;
                        default: ;
                    endcase
                    state <= BROWSE;
                end else if (adjust) begin
                    if (!scope && field == CHAN) begin
                        if (more) choice <= choice == EDIT_B ? 3'd0 : choice + 3'd1;
                        else choice <= choice == LINK ? 3'd2 : choice - 3'd1;
                    end else if (!scope)
                        choice <= {1'b0, (more ? choice[1:0] + 2'd1 : choice[1:0] - 2'd1)};
                    // 显示参数在 HOLD 中也可编辑，K10 短按应用。
                    else if (ENABLE_SCOPE_X && scope_focus == X_POS) begin
                        if (more && choice < 2) choice <= choice + 1'b1;
                        if (less && !more && choice != 0) choice <= choice - 1'b1;
                    end else if (scope_focus == Y_SCALE) begin
                        if (more) choice <= choice == 2 ? 3'd0 : choice + 3'd1;
                        else choice <= choice == 0 ? 3'd2 : choice - 3'd1;
                    end else choice <= more ? choice + 3'd1 : choice - 3'd1;
                end
            end
            NUMBER: begin
                if (long_ok) begin
                    if ((units && length == 0) || (digits != 0 && edit_token != DOT)) begin
                        state <= UNIT;
                        error <= 0;
                    end else if (length == 0) state <= BROWSE;
                    else error <= 1;
                end else if (short_ok) begin
                    if (token == BACK) begin
                        if (length != 0) begin
                            draft <= draft >> 4;
                            length <= length - 1'b1;
                            if (edit_token == DOT) dot <= 0;
                            else begin
                                digits <= digits - 1'b1;
                                if (dot) fraction <= fraction - 1'b1;
                            end
                        end
                        error <= 0;
                    end else if ((token == DOT && dot) ||
                                 (token < 10 && (digits == 6 || (dot && fraction == 3)))) begin
                        error <= 1;
                    end else begin
                        draft <= {draft[23:0], token};
                        length <= length + 1'b1;
                        token <= 0;
                        if (token == DOT) dot <= 1;
                        else begin
                            digits <= digits + 1'b1;
                            if (dot) fraction <= fraction + 1'b1;
                        end
                        error <= 0;
                    end
                end else if (adjust) begin
                    if (more && token == BACK) token <= 0;
                    else if (more) token <= !units && token == 9 ? BACK : token + 4'd1;
                    else if (token == 0) token <= BACK;
                    else token <= !units && token == BACK ? 4'd9 : token - 4'd1;
                end
            end
            UNIT: begin
                if (long_ok) state <= BROWSE;
                else if (short_ok) state <= NUMBER;
                else if (adjust && (units || less)) begin
                    if (length == 0) begin
                        // 空草稿只切显示单位，输出数值保持原精度。
                        if (field == FREQ) unit_bank[edit_b][1] <= more;
                        else if (field == AMP) unit_bank[edit_b][0] <= more;
                        state <= BROWSE;
                    end else begin
                        secondary <= more;
                        remaining <= draft << ((3'd7 - length) * 4);
                        to_read <= length;
                        value <= 0;
                        state <= PARSE;
                    end
                end
            end
            PARSE: begin
                if (to_read == 0) state <= SCALE;
                else begin
                    if (parse_token != DOT) value <= value * 4'd10 + {16'd0, parse_token};
                    remaining <= remaining << 4;
                    to_read <= to_read - 1'b1;
                end
            end
            SCALE: begin
                if (field == AMP || (field == FREQ && secondary)) begin
                    // 缩放前限幅，避免较长的草稿在定点计算时折回合法范围。
                    case (fraction)
                        0: normalized <= value <= 10 ? value[3:0] * 12'd1000 : 20'hFFFFF;
                        1: normalized <= value <= 100 ? value[6:0] * 10'd100 : 20'hFFFFF;
                        2: normalized <= value <= 1000 ? value[9:0] * 7'd10 : 20'hFFFFF;
                        3: normalized <= value;
                    endcase
                end else if (dot) normalized <= 20'hFFFFF;
                else normalized <= value;
                state <= CONVERT;
            end
            CONVERT: begin
                converted <= vpp_product[25:12];
                state <= APPLY;
            end
            APPLY: begin
                state <= accepted ? BROWSE : NUMBER;
                error <= !accepted;
                if (accepted) case (field)
                    FREQ: begin
                        freq_bank[edit_b] <= normalized[13:0] ^ 14'd10000;
                        unit_bank[edit_b][1] <= secondary;
                    end
                    AMP: begin
                        amp_bank[edit_b] <= secondary ? converted[10:0] : normalized[10:0];
                        unit_bank[edit_b][0] <= secondary;
                    end
                    SHAPE: if (mode == 2)
                        sym_bank[edit_b] <= normalized[6:0] ^ 7'd50;
                    else duty_bank[edit_b] <= normalized[6:0] ^ 7'd50;
                    PHASE: lag_deg <= normalized[8:0];
                    default: ;
                endcase
            end
        endcase
    end
endmodule
