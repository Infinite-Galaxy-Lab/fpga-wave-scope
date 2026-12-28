`timescale 1ns/1ps
module tb_scope_screen;
    integer errors = 0;
    reg done = 0;
    reg clk = 0, frame_done = 0, shown_valid = 0, hold = 1, autoset_frame = 0;
    reg scope_page = 1, next_pixel = 0;
    reg [8:0] x = 100;
    reg [7:0] y = 21;
    reg [1:0] scale = 0;
    reg [2:0] focus = 0, center = 4, state = 0, choice = 0;
    reg [1:0] channel = 0, x_pos = 0;
    reg triggered = 1, ac_view = 0;
    reg [2:0] field = 0;
    reg [9:0] minimum = 400, maximum = 600, mean = 485;
    reg [11:0] period = 0;
    reg [9:0] frequency = 0;
    reg [7:0] duty_bcd = 8'hff;
    reg [19:0] envelope = {10'd600, 10'd400};
    wire [15:0] pixel;

    always #10 clk = ~clk;

    scope_screen dut(
        .clk(clk), .x(x), .y(y), .next_pixel(next_pixel), .frame_done(frame_done),
        .scope_live(scope_page), .hold_live(hold), .scope_focus_live(focus),
        .y_scale_live(scale), .y_center_live(center), .field_live(field),
        .state_live(state), .choice_live(choice), .mode_live(2'd0),
        .freq_live(14'd200), .vpp_live(11'd500), .vrms_live(11'd177),
        .duty_live(7'd50), .symmetry_live(7'd50), .lag_live(9'd0),
        .khz_live(1'b0), .rms_live(1'b0), .error_live(1'b0), .draft_live(28'd0),
        .length_live(3'd0), .token_live(4'd0), .timebase_live(3'd3),
        .shown_timebase(3'd3), .shown_min(minimum), .shown_max(maximum),
        .shown_valid(shown_valid), .shown_triggered(triggered),
        .shown_period_10us(period), .shown_frequency(frequency), .autoset_frame(autoset_frame),
        .envelope(envelope), .pixel(pixel), .channel_live(channel), .x_pos(x_pos), .shown_mean(mean),
        .shown_ac_rms(10'd40), .ac_view_live(ac_view), .shown_duty(duty_bcd)
    );

    task tick;
        begin @(posedge clk); #1; end
    endtask

    task refresh;
        begin frame_done = 1; tick; frame_done = 0; repeat (32) tick; end
    endtask

    task check(input bit ok, input string label_text);
        begin
            if (!ok) begin
                $display("FAIL %0t %s text='%s'", $time, label_text, dut.line);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        refresh;
        check(dut.line === " WAITING FOR SAMPLE       ", "empty acquisition message");
        y = 4; tick;
        check(dut.line === " SCOPE  >HOLD   2 MS/DIV  ", "status and timebase columns");
        focus = 1; state = 1; choice = 7; refresh;
        check(dut.line === " SCOPE   HOLD  >100 MS/DIV", "longest timebase fits the right column");
        y = 21;
        shown_valid = 1;
        repeat (32) tick;
        check(dut.line === " P-P  200   AVG  485 EDGE ", "peak-to-peak and ADC mean");
        ac_view = 1; focus = 5; refresh;
        check(dut.line === " P-P  200  >RMS   40 EDGE ", "AC RMS uses the measured lane on the same HOLD record");
        y = 224; tick;
        check(dut.line === " K10 AVG / AC RMS     - + ", "measurement toggle hint");
        ac_view = 0; y = 21; refresh;
        y = 38;
        repeat (32) tick;
        check(dut.line === " MIN  400   X0  MAX  600  ", "frame extrema readout");
        check(dut.y_min === 8'd152 && dut.y_max === 8'd127, "default mapping matches original plot");

        focus = 2; state = 1; choice = 2; refresh;
        check(dut.line === " MIN  400  >X4  MAX  600  ", "X preview has its own label and cursor");
        y = 72; x = 35; tick;
        check(pixel === 16'hFDE0, "trigger marker stays at X0 until applied");
        x_pos = 2; state = 0; refresh;
        x = 135; tick;
        check(pixel === 16'hFDE0, "applied X4 moves trigger to the fourth division");
        triggered = 0; tick;
        check(pixel === 16'h0841, "timeout frame has no edge marker");
        triggered = 1; x = 100;
        y = 55; tick;
        check(dut.line === " F   -- HZ      T  -- MS  ", "missing period is blank");
        period = 500; frequency = 200;
        repeat (32) tick;
        check(dut.line === " F  200 HZ      T  5.00 MS", "measured frequency and period");
        period = 201; frequency = 499;
        repeat (32) tick;
        check(dut.line === " F  499 HZ      T  2.01 MS", "period display retains 10 us rounding");
        duty_bcd = 8'h34; tick;
        check(dut.line === " F  499 HZ D34% T  2.01 MS", "duty fits between frequency and period");
        duty_bcd = 8'ha0; tick;
        check(dut.line === " F  499 HZ 100% T  2.01 MS", "rounded 100 percent fits the duty slot");
        duty_bcd = 8'hff; tick;

        y = 206;
        focus = 3; state = 1; choice = 2;
        refresh;
        check(dut.line === ">C/DIV  64      CTR 512 A ", "scale preview and visible Autoset");
        check(dut.y_min === 8'd152 && dut.y_max === 8'd127, "preview leaves the plotted samples unchanged");
        scale = 2; state = 0;
        tick;
        check(dut.y_max === 8'd127, "retain original scale until TFT frame boundary");
        refresh;
        check(dut.y_min === 8'd194 && dut.y_max === 8'd94, "apply quarter-span digital zoom on HOLD");

        focus = 4; center = 5;
        refresh;
        check(dut.line === " C/DIV  64     >CTR 640 A ", "vertical center readout");
        check(dut.y_min === 8'd203 && dut.y_max === 8'd158, "move trace down and clip the lower part");
        y = 202;
        tick;
        check(pixel === 16'h07FF, "partly visible envelope reaches the bottom edge");
        envelope = {10'd400, 10'd350};
        tick;
        check(pixel === 16'h52AA, "envelope entirely outside view does not draw an edge line");

        y = 21;
        minimum = 0; maximum = 600;
        repeat (32) tick;
        check(dut.line === " P-P  600   AVG  485 EDGE ", "minimum changes P-P independently of mean");
        y = 55; tick;
        check(dut.line === " F   -- HZ RAIL T  -- MS  ", "low ADC rail suppresses frequency and period");
        y = 21;
        minimum = 400; maximum = 1023;
        repeat (32) tick;
        check(dut.line === " P-P  623   AVG  485 EDGE ", "maximum changes P-P independently of mean");
        y = 55; tick;
        check(dut.line === " F   -- HZ RAIL T  -- MS  ", "high rail text fits with placeholder readings");
        y = 224; focus = 6; refresh;
        check(dut.line === " AUTOSET NEEDS RUN    - + ", "Autoset shows HOLD status");
        hold = 0; refresh;
        check(dut.line === " AUTOSET WAIT SAMPLE  - + ", "Autoset waits for a current frame");
        autoset_frame = 1; refresh;
        check(dut.line === " AUTOSET RAIL         - + ", "Autoset shows rail status");
        maximum = 600; refresh;
        check(dut.line === " K10 AUTOSET          - + ", "Autoset action on a usable frame");

        y = 206; x = 8; tick;
        check(dut.line === " C/DIV  64      CTR 640>A ", "Autoset has the last focus");
        // 按 TFT 的顺序推进 x，检查方框及框内字形。
        for (x = 8; x < 300; x = x + 1'b1) begin
            next_pixel = 1; tick; next_pixel = 0; tick;
            if (x == 294) check(pixel === 16'hEF7D, "left border pixel");
        end
        tick;
        check(pixel === 16'hEF7D, "letter A draws inside the border");
        y = 221; tick;
        check(pixel === 16'hEF7D, "bottom border pixel");
        y = 222; tick;
        check(pixel === 16'h0841, "clear row below the border");
        y = 204; tick;
        check(pixel === 16'hEF7D, "top border pixel");
        scope_page = 0; refresh;
        check(pixel === 16'h0841, "generator page hides the border");
        y = 8; field = 5; state = 1; choice = 2; refresh;
        check(dut.line === "SIGNAL GENERATOR>CHAN LINK", "selected LINK header");
        y = 152; tick;
        check(dut.line[207 -: 88] === "CHAN > B   ", "preview B without applying");
        state = 0; channel = 2; refresh;
        y = 8; tick;
        check(dut.line === "SIGNAL GENERATOR>CHAN B   ", "selected B header");
        y = 122; tick;
        check(dut.line === {26{8'h20}}, "independent view hides link lag");
        y = 56; repeat (32) tick;
        check(dut.line[207 -: 128] === " FREQ    200 HZ ", "generator frequency shares the left numeric conversion");
        y = 78; repeat (32) tick;
        check(dut.line[207 -: 136] === " AMP   0.500 VPP ", "generator amplitude retains three decimal places");
        if (errors == 0) $display("PASS: scope readings, vertical controls, Autoset prompts and boxed focus");
        done = 1;
        $display("errors=%0d done=%0d", errors, done);
        #20 $finish;
    end
endmodule
