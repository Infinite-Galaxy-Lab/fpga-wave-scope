`timescale 1ns/1ps
module tb_wave_panel;
    integer errors = 0;
    reg done = 0;
    reg clk = 0;
    reg less = 0, more = 0, short_ok = 0, long_ok = 0;
    reg autoset_frame = 0;
    reg [9:0] minimum = 0, maximum = 0;
    reg [11:0] period = 0;

    wire scope, hold, freq_khz, amp_rms, error;
    wire [1:0] y_scale, x_pos;
    wire [2:0] scope_focus, y_center;
    wire [2:0] timebase, state, field, choice;
    wire [1:0] mode;
    wire [13:0] freq_hz;
    wire [10:0] vpp_mv, vrms_mv;
    wire [6:0] duty_pct, symmetry_pct;
    wire [8:0] lag_deg;
    wire [10:0] unused_vrms = vrms_mv;
    wire [27:0] draft;
    wire [2:0] length;
    wire [1:0] channel;
    wire [40:0] dds_a, dds_b;
    wire [3:0] token;

    reg manual_less = 0, manual_more = 0, manual_short = 0, manual_long = 0;
    wire manual_scope, manual_hold, ac_view, manual_ac_view;
    wire [2:0] manual_focus, manual_state, manual_center;

    always #10 clk = ~clk;

    wave_panel dut(
        clk, less, more, short_ok, long_ok, autoset_frame, minimum, maximum, period,
        scope, hold, scope_focus, y_scale, y_center, timebase, state, field, choice,
        mode, freq_hz, vpp_mv, duty_pct, symmetry_pct, lag_deg,
        freq_khz, amp_rms, vrms_mv, draft, length, token, error, channel, dds_a, dds_b, x_pos, ac_view
    );

    wave_panel #(.ENABLE_AUTOSET(0)) manual_panel(
        .clk(clk), .less(manual_less), .more(manual_more), .short_ok(manual_short), .long_ok(manual_long),
        .autoset_frame(1'b1), .shown_min(10'd400), .shown_max(10'd600), .shown_period_10us(12'd500),
        .scope(manual_scope), .hold(manual_hold), .scope_focus(manual_focus),
        .state(manual_state), .y_center(manual_center), .ac_view(manual_ac_view)
    );

    task tick;
        begin @(posedge clk); #1; end
    endtask

    task press_less;
        begin less=1; tick; less=0; tick; end
    endtask

    task press_more;
        begin more=1; tick; more=0; tick; end
    endtask

    task press_short;
        begin short_ok=1; tick; short_ok=0; tick; end
    endtask

    task press_long;
        begin long_ok=1; tick; long_ok=0; tick; end
    endtask

    task enter_digit(input integer digit);
        integer i;
        begin
            for (i=0; i<digit; i=i+1) press_more;
            press_short;
        end
    endtask

    task enter_dot;
        integer i;
        begin
            for (i=0; i<10; i=i+1) press_more;
            press_short;
        end
    endtask

    task check(input bit valid, input string label_text);
        begin
            if (!valid) begin
                $display("FAIL %0t %s", $time, label_text);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        repeat (3) tick;
        check(state == 0 && field == 0 && freq_hz == 10000, "power-on state");
        check(y_center === 3'd4 && y_scale === 2'd0, "scope starts at 512 codes and 256 codes per division");
        press_short;
        check(state == 1, "open waveform choice");
        press_more;
        press_short;
        check(mode == 1 && state == 0, "select square wave");

        press_more;
        check(field == 1, "move to frequency");
        press_short;
        check(state == 2, "open frequency editor");
        enter_digit(3);
        enter_digit(7);
        check(length == 2, "enter 37");
        press_long;
        check(state == 3, "open unit choice after long press");
        press_less;
        repeat (8) tick;
        check(freq_hz == 37 && !freq_khz && state == 0,
              "save 37 Hz through unit key");

        press_short;
        enter_digit(1); enter_dot; enter_digit(2); enter_digit(3); enter_digit(4);
        press_long;
        press_less;
        repeat (12) tick;
        check(freq_hz == 37 && error && state == 2 && length == 5,
              "fractional Hz rejection preserves draft");
        press_long;
        press_more;
        repeat (12) tick;
        check(freq_hz == 1234 && freq_khz && !error, "save 1.234 kHz");

        // 空草稿只切显示单位。
        press_short;
        check(state == 2 && field == 1, "reopen frequency");
        press_long;
        check(state == 3, "open empty-draft unit choice");
        press_less;
        check(freq_hz == 1234 && !freq_khz, "unit-only display change");

        press_more;
        press_short;
        enter_dot; enter_digit(5);
        press_long;
        press_more;
        repeat (10) tick;
        check(vpp_mv == 1000 && amp_rms, "save .5 Vrms on 50% square wave");
        press_short;
        enter_digit(3);
        press_long; press_long;
        check(state == 0 && vpp_mv == 1000 && !scope, "cancel draft without changing output");

        press_more;
        press_short;
        enter_digit(3); enter_digit(5);
        press_long;
        press_more;
        check(state == 3 && duty_pct == 50, "unused unit key cannot commit an integer");
        press_less;
        repeat (10) tick;
        check(duty_pct == 35 && state == 0, "save duty");
        press_more;
        press_short;
        enter_digit(1); enter_digit(2); enter_digit(4);
        press_less; press_short;
        // 退格后从 DELETE 往前一格为 9。
        press_less;
        repeat (6) press_less;
        press_short;
        press_long; press_less;
        repeat (10) tick;
        check(lag_deg == 123 && state == 0, "backspace and save phase");

        repeat (2) press_more;
        press_short; press_more; press_short;
        check(mode == 2 && field == 0, "select triangle");
        repeat (3) press_more;
        press_short;
        enter_digit(1); enter_digit(0); enter_digit(0);
        press_long; press_less;
        repeat (10) tick;
        check(symmetry_pct == 100 && duty_pct == 35 && state == 0,
              "shape parameters remain independent");

        press_long;
        check(scope == 1, "long press from browse opens scope");
        press_short;
        check(hold == 1, "freeze scope");
        press_short;
        check(hold == 0, "resume scope");
        press_more; press_short;
        check(state == 1 && scope_focus == 1, "open timebase");
        press_more;
        press_short;
        check(state == 0 && timebase == 2, "save timebase");
        press_less; press_short;
        check(hold, "freeze before adjusting vertical view");
        press_less;
        check(scope_focus == 6, "browse backwards to Autoset");
        autoset_frame = 1; minimum = 400; maximum = 600; period = 200;
        press_short;
        check(hold && state == 0 && timebase == 2 && y_center == 4 && y_scale == 0,
              "Autoset leaves HOLD untouched");
        autoset_frame = 0;
        press_less; press_short;
        check(scope_focus == 5 && hold && ac_view, "toggle to AC RMS on the same HOLD record");
        press_short;
        check(!ac_view && hold && state == 0, "return to AVG without resuming");
        press_less;
        check(scope_focus == 4, "browse backwards to vertical center");
        press_short; press_more;
        check(choice == 5 && y_center == 4 && hold, "vertical center preview during HOLD");
        press_short;
        check(y_center == 5 && hold && timebase == 2, "apply center without leaving HOLD");
        press_less; press_short; press_less;
        check(scope_focus == 3 && choice == 2 && y_scale == 0, "vertical scale wraps over three choices");
        press_long;
        check(scope && state == 0 && y_scale == 0, "cancel vertical scale edit");
        press_short; press_more; press_short;
        check(y_scale == 1 && hold && timebase == 2, "apply vertical scale without changing acquisition");
        press_less;
        check(scope_focus == 2, "navigate to X while holding a capture");
        press_short; press_less;
        check(choice == 0 && x_pos == 0, "X position saturates at the left endpoint");
        repeat (3) press_more;
        check(choice == 2 && x_pos == 0, "X position preview saturates at the right endpoint");
        press_long;
        check(state == 0 && x_pos == 0 && hold, "cancel horizontal preview");
        press_short; press_more; press_short;
        check(x_pos == 1 && hold && timebase == 2, "commit X position without restarting acquisition");
        repeat (5) press_more;
        press_short;
        check(!hold && scope_focus == 0, "resume using RUN/HOLD focus");

        press_less;
        press_short;
        check(scope_focus == 6 && y_center == 5 && y_scale == 1 && timebase == 2,
              "Autoset waits for a current RUN frame");
        autoset_frame = 1; minimum = 400; maximum = 600; period = 500;
        press_short;
        check(state == 0 && y_center == 4 && y_scale == 2 && timebase == 2,
              "200 Hz applies vertical fit immediately at matching timebase");
        minimum = 0; maximum = 500; period = 200;
        press_short;
        check(y_center == 4 && y_scale == 2 && timebase == 2, "reject low rail");
        minimum = 400; maximum = 1023;
        press_short;
        check(y_center == 4 && y_scale == 2 && timebase == 2, "reject high rail");

        minimum = 480; maximum = 500; period = 200;
        short_ok = 1; tick; short_ok = 0; autoset_frame = 0; tick;
        check(timebase == 1 && y_center == 4 && y_scale == 2,
              "500 Hz selects 0.5 ms per division and awaits a complete frame");
        minimum = 600; maximum = 950; autoset_frame = 1; tick;
        check(y_center == 6 && y_scale == 1, "delayed vertical fit uses reacquired extrema");

        period = 100;
        short_ok = 1; tick; short_ok = 0; autoset_frame = 0; tick;
        check(timebase == 0, "1 kHz selects 0.2 ms per division");
        press_more;
        minimum = 100; maximum = 140; autoset_frame = 1; tick;
        check(scope_focus == 0 && y_center == 6 && y_scale == 1, "navigation cancels pending fit");

        press_less;
        minimum = 440; maximum = 500; period = 500;
        short_ok = 1; tick; short_ok = 0; autoset_frame = 0; tick;
        check(timebase == 2 && y_center == 6 && y_scale == 1,
              "200 Hz selects 1 ms per division from a faster timebase");
        minimum = 377; maximum = 600; autoset_frame = 1; tick;
        check(y_center == 4 && y_scale == 1, "vertical fit gives both extrema room");

        minimum = 895; maximum = 907; period = 0;
        press_short;
        check(y_center == 7 && y_scale == 2 && timebase == 2, "missing period only fits the vertical axis");
        minimum = 970; maximum = 1018;
        press_short;
        check(y_center == 7 && y_scale == 1 && timebase == 2, "upper center saturates to 896");

        press_long;
        check(scope == 0, "return to generator");

        repeat (2) press_more;
        check(field == 5 && channel == 0, "CHAN follows the linked phase field");
        press_short; press_less; press_long;
        check(state == 0 && channel == 0, "cancel selection leaves LINK active");
        press_short; press_less; press_short;
        check(channel == 2 && mode == 0 && vpp_mv == 0, "B opens with its own zero amplitude");
        press_more; press_short; press_more; press_short;
        check(mode == 1, "select square on B only");
        press_more; press_short;
        enter_digit(5); enter_digit(0); enter_digit(0);
        press_long; press_less; repeat (10) tick;
        check(freq_hz == 500 && dds_a[38:25] == 1234, "B frequency leaves A unchanged");
        press_more; press_short;
        enter_dot; enter_digit(5);
        press_long; press_less; repeat (10) tick;
        check(vpp_mv == 500 && !amp_rms && dds_a[24:14] == 1000, "B amplitude and unit are independent");
        press_more; press_short;
        enter_digit(6); enter_digit(0);
        press_long; press_less; repeat (10) tick;
        check(duty_pct == 60 && dds_a[13:7] == 35, "B shape leaves A unchanged");
        press_more;
        check(field == 5, "independent mode skips the linked phase field");
        press_short; press_more; press_short;
        check(channel == 0 && mode == 2 && amp_rms && lag_deg == 123, "return to LINK restores A view and lag");
        press_short; press_less; press_short;
        check(channel == 2 && freq_hz == 500 && vpp_mv == 500 && duty_pct == 60,
              "return to B restores saved independent settings");
        press_short; press_less; press_short;
        check(channel == 1 && mode == 2 && freq_hz == 1234 && vpp_mv == 1000,
              "independent A reuses the LINK parameters");

        manual_long = 1; tick; manual_long = 0;
        manual_less = 1; tick; manual_less = 0;
        check(manual_scope && manual_focus == 5, "disabled Autoset wraps directly to Measure");
        manual_short = 1; tick; manual_short = 0;
        check(manual_ac_view, "AC RMS is available with Autoset disabled");
        manual_less = 1; tick; manual_less = 0;
        manual_short = 1; tick; manual_short = 0;
        check(manual_state == 1 && manual_center == 4, "disabled Autoset retains manual editing");
        manual_long = 1; tick; manual_long = 0;
        repeat (2) begin manual_more = 1; tick; manual_more = 0; tick; end
        check(manual_focus == 0 && manual_state == 0, "disabled Autoset wraps forward to RUN/HOLD");
        manual_short = 1; tick; manual_short = 0;
        check(manual_hold, "disabled Autoset retains HOLD");

        if (errors == 0) $display("PASS: generator input, scope controls and Autoset");
        $display("errors=%0d done=%0d", errors, 1);
        done = 1;
        #20 $finish;
    end
endmodule

