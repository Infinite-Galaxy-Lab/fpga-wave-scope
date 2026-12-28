`timescale 1ns/1ps
module tb_tlv1549;
    integer errors = 0;
    reg done = 0;

    reg clk = 0;
    reg [1:0] timing = 0;
    reg pause = 0;
    wire paused;
    wire cs, sck, valid;
    wire [9:0] sample;
    wire dout;

    tlv1549 dut(
        .clk(clk),
        .dout(dout),
        .timing(timing),
        .pause(pause),
        .paused(paused),
        .cs(cs),
        .sck(sck),
        .valid(valid),
        .sample(sample)
    );

    always #10 clk = ~clk;

    initial begin
        #55000 timing = 1;
        #40000 timing = 2;
        #40000 timing = 3;
        #95000 timing = 0;
    end

    // 独立器件模型：按 SLAS071C Mode 1 和最大开关延迟驱动 DATA OUT。
    reg model_dout = 1'bz;
    reg [9:0] device_prev = 10'h3A5;  // 上电首帧无效数据。
    integer device_falls = 0;
    integer device_conversions = 0;

    assign dout = model_dout;

    function automatic [9:0] analog_code(input integer index);
        begin
            case (index)
                0: analog_code = 10'h26D;  // MSB=1, LSB=1
                1: analog_code = 10'h192;  // MSB=0, LSB=0
                2: analog_code = 10'h001;  // 仅 LSB 为 1
                3: analog_code = 10'h200;  // 仅 MSB 为 1
                default: analog_code = 10'h000;
            endcase
        end
    endfunction

    always @(negedge cs) begin
        device_falls = 0;
        #1300;  // tPZH, tPZL 最大值。
        if (!cs) model_dout = device_prev[9];
    end

    always @(posedge cs) begin
        #180;  // tPHZ, tPLZ 最大值。
        if (cs) model_dout = 1'bz;
    end

    always @(negedge sck) begin
        if (!cs) begin
            device_falls = device_falls + 1;
            if (device_falls <= 9) begin
                #240;  // td(I/O-DATA) 最大值。
                if (!cs) model_dout = device_prev[9 - device_falls];
            end else if (device_falls == 10) begin
                #240;
                if (!cs) model_dout = 1'b0;
                #20760;  // 第 10 个下降沿后 21 us 完成转换。
                device_prev = analog_code(device_conversions);
                device_conversions = device_conversions + 1;
            end
        end
    end

    task automatic signal_error;
        input [8*80-1:0] message;
        begin
            errors = errors + 1;
            $display("ERROR @ %0t ns: %0s", $time, message);
        end
    endtask

    task automatic check;
        input condition;
        input [8*80-1:0] message;
        begin
            if (condition !== 1'b1) signal_error(message);
        end
    endtask

    reg monitors_enabled = 0;
    integer frame_count = 0;
    integer frame_rises = 0;
    integer frame_falls = 0;
    integer valid_count = 0;
    reg last_valid = 0;

    time prev_frame_start = 0;
    time frame_start = 0;
    time last_sck_rise = 0;
    time last_sck_fall = 0;
    time last_tenth_fall = 0;
    time cs_rise_time = 0;
    time resume_time = 0;
    time expected_half = 500;
    time expected_setup = 1440;

    initial begin
        #1;
        monitors_enabled = 1;
        check(cs === 1'b1, "CS must be high at startup");
        check(sck === 1'b0, "SCK must be low at startup");
        check(valid === 1'b0, "valid must be low at startup");
        check(sample === 10'd0, "sample must be zero at startup");
    end

    always @(negedge cs) begin
        if (monitors_enabled) begin
            frame_count = frame_count + 1;
            frame_start = $time;
            frame_rises = 0;
            frame_falls = 0;
            expected_half = frame_count == 3 ? 800 : 500;
            expected_setup = frame_count == 2 ? 7140 : 1440;

            if (frame_count == 1) begin
                check($time >= 1425, "initial CS high time must be >= 1.425 us");
            end else begin
                if (frame_count == 8)
                    check(($time - resume_time) == 39990, "Wrong first-frame delay after resume");
                else
                    check(($time - prev_frame_start) == (frame_count == 5 || frame_count == 6 ? 50000 : 40000),
                          "Wrong frame interval for the selected timing");
                check(($time - cs_rise_time) >= 1425,
                      "CS high time must be >= 1.425 us");
                check(($time - last_tenth_fall) >= 21000,
                      "conversion interval must be >= 21 us");
            end
            prev_frame_start = $time;
        end
    end

    always @(posedge sck) begin
        if (monitors_enabled) begin
            check(cs === 1'b0, "SCK must only rise while CS is low");
            check(frame_count > 0, "SCK rose before the first frame");
            frame_rises = frame_rises + 1;
            check(frame_rises <= 10, "more than 10 SCK rising edges in one frame");

            if (frame_rises == 1) begin
                check(($time - frame_start) == expected_setup,
                      "CS setup does not match the selected timing");
            end else begin
                check(($time - last_sck_rise) == 2 * expected_half,
                      "Wrong SCK period");
                check(($time - last_sck_fall) == expected_half,
                      "Wrong SCK low pulse");
            end
            last_sck_rise = $time;
        end
    end

    always @(negedge sck) begin
        if (monitors_enabled) begin
            check(cs === 1'b0, "SCK must only fall while CS is low");
            check(frame_count > 0, "SCK fell before the first frame");
            frame_falls = frame_falls + 1;
            check(frame_falls <= 10, "more than 10 SCK falling edges in one frame");
            check(($time - last_sck_rise) == expected_half, "Wrong SCK high pulse");
            if (frame_falls == 3)
                check(($time - frame_start) == expected_setup + 5 * expected_half,
                      "Wrong acquisition start");
            if (frame_falls == 10) begin
                check(($time - frame_start) == (frame_count == 2 || frame_count == 3 ? 16640 : 10940),
                      "Wrong acquisition end");
                last_tenth_fall = $time;
            end
            last_sck_fall = $time;
        end
    end

    always @(posedge cs) begin
        if (monitors_enabled) begin
            check(frame_count > 0, "CS rose before any frame");
            check(frame_rises == 10,
                  "frame must contain exactly 10 SCK rising edges");
            check(frame_falls == 10,
                  "frame must contain exactly 10 SCK falling edges");
            check(sck === 1'b0, "SCK must be low when CS rises");
            check(($time - last_sck_fall) >= 0,
                  "CS hold after last SCK fall must be >= 0 ns");
            cs_rise_time = $time;

            if (frame_count == 1) begin
                #1;
                check(valid === 1'b0, "first frame must not assert valid");
                check(sample === 10'd0, "first frame must be discarded");
            end
            if (frame_count == 8) begin
                #1;
                check(!valid, "first frame after pause must be discarded");
            end
        end
    end

    always @(posedge clk) begin
        #1;
        if (monitors_enabled) begin
            check((valid === 1'b0) || (valid === 1'b1),
                  "valid must not be unknown");

            if (valid === 1'b1) begin
                check(!last_valid, "valid must be a one-cycle pulse");
                valid_count = valid_count + 1;
                check(frame_count == valid_count + (frame_count >= 8 ? 2 : 1),
                      "valid asserted in an unexpected frame");

                case (valid_count)
                    1: check(sample === 10'h26D, "MSB/LSB mixed pattern mismatch");
                    2: check(sample === 10'h192, "complement pattern mismatch");
                    3: check(sample === 10'h001, "LSB position mismatch");
                    4: check(sample === 10'h200, "MSB position mismatch");
                    5, 6, 7: check(sample === 0, "Expected zero after boundary patterns");
                    default: signal_error("unexpected extra valid pulse");
                endcase
            end
            last_valid = (valid === 1'b1);
        end
    end

    initial begin
        wait (frame_count == 7);
        @(posedge sck);
        @(negedge clk);
        pause = 1;
        check(!paused && !cs, "pause must let an in-progress frame finish");
        @(posedge cs);
        repeat (3000) begin
            @(negedge clk);
            check(paused && cs && !sck && frame_count == 7, "unexpected ADC activity while paused");
        end
        resume_time = $time;
        pause = 0;
        wait (frame_count == 9);
        @(posedge cs);
        repeat (3) @(posedge clk);
        #2;

        check(frame_count == 9, "expected exactly 9 frames");
        check(valid_count == 7, "expected exactly 7 valid samples");

        done = 1;
        if (errors == 0)
            $display("PASS: errors=%0d done=%0d, frame timing, pause and resume", errors, done);
        else
            $display("FAIL: errors=%0d done=%0d", errors, done);
        #1;
        $finish;
    end

    initial begin
        #550000;
        if (!done) begin
            signal_error("simulation timeout");
            done = 1;
            $finish;
        end
    end
endmodule

