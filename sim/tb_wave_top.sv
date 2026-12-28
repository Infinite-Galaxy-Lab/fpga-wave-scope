`timescale 1ns/1ps
module tb_wave_top;
    integer errors = 0;
    reg done = 0;
    reg clk = 0;
    reg [2:0] key = 0;
    reg adc_dout = 0;
    wire [3:0] led;
    wire dac_cs, dac_sclk, dac_din, adc_cs, adc_sck;
    wire tft_sck, tft_sda, tft_rst, tft_dc, tft_cs;

    always #10 clk = ~clk;

    wave_top #(
        .MS_CYCLES(10), .KEY_STABLE(3), .LONG_MS(4),
        .TFT_RESET_TICKS(5), .TFT_WAIT_TICKS(12), .TFT_SPI_HALF(1),
        .ADC_SPAN_MV(3000)
    ) dut(
        .clk(clk), .key(key), .adc_dout(adc_dout), .led(led),
        .dac_cs(dac_cs), .dac_sclk(dac_sclk), .dac_din(dac_din),
        .adc_cs(adc_cs), .adc_sck(adc_sck),
        .tft_sck(tft_sck), .tft_sda(tft_sda), .tft_rst(tft_rst),
        .tft_dc(tft_dc), .tft_cs(tft_cs)
    );

    task tick;
        begin @(posedge clk); #1; end
    endtask

    task press(input integer index, cycles);
        begin
            key[index]=1;
            repeat (cycles) tick;
            key[index]=0;
            repeat (10) tick;
        end
    endtask

    task check(input bit ok, input string message);
        begin
            if (!ok) begin
                $display("FAIL %0t %s", $time, message);
                errors=errors+1;
            end
        end
    endtask

    integer short_events=0, long_events=0, dac_pairs=0, tft_bytes=0;
    integer adc_frames=0, frames_before;
    localparam integer SINE_PERIOD_SAMPLES=1000;
    localparam integer SINE_TEST_SAMPLES=2*SINE_PERIOD_SAMPLES;
    localparam integer SINE_CENTER_CODE=1024;
    localparam integer GAIN_PER_MV=(906*65536+1000)/2000;
    localparam integer B_GAIN=(250*GAIN_PER_MV+512)/1024;
    localparam integer B_PEAK=(1000*B_GAIN+32768)/65536;
    bit capture_sine=0;
    integer sine_samples=0, sine_min=4095, sine_max=0;
    integer previous_a=0, last_rising=0, rising_crossings=0;
    integer b_min=4095, b_max=0, b_rising=0;
    integer b_previous=1024, b_last_rising=0;
    time last_pair=0;
    reg [15:0] dac_word=0;
    always @(posedge clk) begin
        if (dut.short_ok) short_events=short_events+1;
        if (dut.long_ok) long_events=long_events+1;
    end
    always @(negedge dac_cs) dac_word=0;
    always @(negedge adc_cs) adc_frames=adc_frames+1;
    always @(negedge dac_sclk) if (!dac_cs) dac_word={dac_word[14:0], dac_din};
    // 5 指令缓冲 B，紧接的 C 指令同步提交两路。
    always @(posedge dac_cs) if (dac_word[15:12]==4'h5 && capture_sine && sine_samples<SINE_TEST_SAMPLES) begin
        if (dac_word[11:0]<b_min) b_min=dac_word[11:0];
        if (dac_word[11:0]>b_max) b_max=dac_word[11:0];
        if (sine_samples!=0 && b_previous<1024 && dac_word[11:0]>=1024) begin
            if (b_rising!=0) check(sine_samples-b_last_rising==400, "500 Hz B sine period");
            b_last_rising=sine_samples;
            b_rising=b_rising+1;
        end
        b_previous=dac_word[11:0];
    end
    always @(posedge dac_cs) if (dac_word[15:12]==4'hC) begin
        if (dac_pairs!=0) check($time-last_pair==5000, "DAC pairs remain 5 us apart");
        last_pair=$time;
        dac_pairs=dac_pairs+1;
        if (capture_sine && sine_samples<SINE_TEST_SAMPLES) begin
            // 从 DAC 引脚解码 A 路更新帧，统计峰值及上升穿越间隔。
            if (dac_word[11:0]<sine_min) sine_min=dac_word[11:0];
            if (dac_word[11:0]>sine_max) sine_max=dac_word[11:0];
            if (sine_samples!=0 && previous_a<SINE_CENTER_CODE && dac_word[11:0]>=SINE_CENTER_CODE) begin
                if (rising_crossings!=0)
                    check(sine_samples-last_rising==SINE_PERIOD_SAMPLES, "200 Hz sine period");
                last_rising=sine_samples;
                rising_crossings=rising_crossings+1;
            end
            previous_a=dac_word[11:0];
            sine_samples=sine_samples+1;
        end
    end

    reg [7:0] tft_byte=0;
    reg [2:0] bit_index=0;
    reg display_on=0, ram_write=0;
    always @(posedge tft_sck) if (!tft_cs) begin
        tft_byte={tft_byte[6:0], tft_sda};
        bit_index=bit_index+1'b1;
        if (bit_index==0) begin
            tft_bytes=tft_bytes+1;
            if (!tft_dc && tft_byte==8'h29) display_on=1;
            if (!tft_dc && tft_byte==8'h2C) ram_write=1;
        end
    end

    initial begin
        repeat (2500) tick;
        check(dut.panel_state==0 && !dut.scope, "power-on generator");
        check(dut.data_a==1024 && dut.data_b==1024, "both outputs start at zero amplitude");
        check(adc_frames==0 && adc_cs && !adc_sck, "generator leaves ADC idle");
        key[2]=1; tick; key[2]=0;
        repeat (12) tick;
        check(short_events==0 && long_events==0, "reject a one-clock button bounce");

        press(0, 8);
        press(2, 8);
        check(dut.field==1 && dut.panel_state==2, "enter frequency with board keys");
        repeat (3) press(0, 8);
        press(2, 8);
        repeat (5) press(1, 8);
        press(2, 8);
        check(dut.draft==28'h37 && dut.length==2, "enter 37 with board keys");

        press(2, 55);
        check(dut.panel_state==3 && long_events==1 && short_events==3,
              "end entry once, even on release");
        key[1:0]=2'b11;
        repeat (8) tick;
        key[1:0]=0;
        repeat (12) tick;
        check(dut.panel_state==3 && dut.freq_hz==10000, "simultaneous +/- do not submit");
        press(1, 8);
        check(dut.panel_state==0 && dut.freq_hz==37 && !dut.freq_khz, "K9 submits Hz");

        press(2, 55);
        check(dut.scope && !dut.hold && long_events==2 && short_events==3,
              "open scope without a stray freeze");
        check(dut.y_center === 3'd4 && dut.y_scale === 2'd0, "opening scope preserves the default vertical view");
        press(0, 8);
        check(dut.scope_focus === 3'd1, "RUN advances to timebase");
        press(0, 8);
        check(dut.scope_focus === 3'd3, "timebase advances straight to vertical scale");
        press(1, 8);
        check(dut.scope_focus === 3'd1, "vertical scale returns straight to timebase");
        press(1, 8);
        press(1, 8);
        check(dut.scope_focus === 3'd6, "RUN wraps backwards to Autoset");
        press(1, 8);
        check(dut.scope_focus === 3'd4, "Autoset returns straight to vertical center");
        press(0, 8);
        check(dut.scope_focus === 3'd6, "vertical center advances straight to Autoset");
        press(0, 8);
        check(dut.scope_focus === 3'd0 && dut.shown_x_pos === 2'd0 && !dut.ac_view,
              "Autoset wraps to RUN with a fixed horizontal view and no RMS selection");
        repeat (4600) tick;
        check(adc_frames>=2, "live scope starts ADC conversions");
        press(2, 8);
        check(dut.hold && short_events==4, "short press freezes");
        frames_before=adc_frames;
        repeat (2500) tick;
        check(adc_frames==frames_before && adc_cs && !adc_sck, "frozen scope pauses ADC");
        press(2, 8);
        check(!dut.hold, "short press resumes");
        repeat (4600) tick;
        check(adc_frames>=frames_before+2, "resuming scope restarts ADC conversions");
        press(2, 55);
        check(!dut.scope && long_events==3 && short_events==5, "return without opening editor");
        frames_before=adc_frames;
        repeat (2400) tick;
        check(dac_pairs>=10, "DAC keeps transmitting during UI and SPI traffic");
        check(tft_rst && display_on && ram_write && tft_bytes>25, "TFT init and pixel SPI");
        check(adc_frames==frames_before && adc_cs && !adc_sck, "leaving scope pauses ADC");

        press(2, 8);
        repeat (2) press(0, 8);
        repeat (3) press(2, 8);
        press(2, 55);
        press(1, 8);
        check(dut.freq_hz==200 && !dut.freq_khz, "save 200 Hz");

        press(0, 8);
        press(2, 8);
        press(2, 8);
        repeat (2) press(1, 8);
        press(2, 8);
        repeat (5) press(0, 8);
        repeat (3) press(2, 8);
        press(2, 55);
        press(1, 8);
        check(dut.mode==0 && dut.vpp_mv==500 && !dut.amp_rms, "save 0.500 Vpp sine");

        // 从 AMP 倒退到 CHAN，改用 B 的独立参数。
        repeat (3) press(1, 8);
        check(dut.field==5, "choose CHAN with board keys");
        press(2, 8);
        press(1, 8);
        press(2, 8);
        check(dut.channel==2 && dut.vpp_mv==0, "enable independent B");
        repeat (2) press(0, 8);
        press(2, 8);
        repeat (5) press(0, 8);
        repeat (3) press(2, 8);
        press(2, 55);
        press(1, 8);
        check(dut.freq_hz==500, "save 500 Hz on B");

        press(0, 8);
        press(2, 8);
        repeat (2) press(1, 8);
        press(2, 8);
        repeat (2) press(0, 8);
        press(2, 8);
        repeat (5) press(0, 8);
        press(2, 8);
        press(2, 55);
        press(1, 8);
        check(dut.vpp_mv==250, "save 0.250 Vpp on B");

        repeat (2500) tick;
        capture_sine=1;
        repeat (SINE_TEST_SAMPLES) @(posedge dac_cs iff dac_word[15:12]==4'hC);
        #1;
        check(sine_samples==SINE_TEST_SAMPLES && rising_crossings==2, "capture two sine periods");
        check(sine_min==803 && sine_max==1245, "500 mVpp calibrated sine codes");
        $display("DAA: samples=%0d, rising crossings=%0d, min=%0d, max=%0d, span=%0d",
                 sine_samples, rising_crossings, sine_min, sine_max, sine_max-sine_min);
        check(b_rising>=4 && b_rising<=5 &&
              b_min==SINE_CENTER_CODE-B_PEAK && b_max==SINE_CENTER_CODE+B_PEAK,
              "500 Hz 250 mVpp B serial codes");
        $display("DAB: rising crossings=%0d, min=%0d, max=%0d, span=%0d",
                 b_rising, b_min, b_max, b_max-b_min);

        // 固定屏幕输入，检查课设固件的文字行及触发标记位置。
        force dut.screen.scope = 1'b1;
        force dut.shown_valid = 1'b1;
        force dut.shown_mean = 10'd488;
        force dut.pixel_y = 8'd21;
        repeat (32) tick;
        check(dut.screen.line[111 -: 64] === "AVG  488", "course build shows AVG");
        force dut.pixel_y = 8'd38;
        repeat (32) tick;
        check(dut.screen.line[119 -: 24] === "   " && dut.screen.trigger_x === 9'd35,
              "course build hides horizontal control and keeps the trigger at the left");
        release dut.pixel_y;
        release dut.shown_mean;
        release dut.shown_valid;
        release dut.screen.scope;
        done=1;
        if (errors==0) $display("PASS: board keys, TFT SPI, ADC gating, 5 us DAC pairs, independent 200 Hz and 500 Hz DAC output");
        $display("errors=%0d done=%0d dac_pairs=%0d", errors, done, dac_pairs);
        #20 $finish;
    end
endmodule
