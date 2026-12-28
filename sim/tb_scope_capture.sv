`timescale 1ns/1ps
module tb_scope_capture;
    integer errors = 0;
    reg done = 0;
    reg clk = 0;
    reg valid = 0, hold = 0, swap = 0;
    reg [9:0] sample = 0;
    reg [2:0] timebase = 0;
    reg [1:0] x_pos = 0;
    reg scan_slot = 0;
    reg [7:0] column = 0;
    wire [19:0] envelope;
    wire ready, shown_valid, shown_triggered, autoset_frame;
    wire [2:0] shown_timebase;
    wire [9:0] shown_min, shown_max;
    wire [11:0] shown_period_10us;
    wire [9:0] shown_frequency, shown_mean, shown_ac_rms;
    wire [7:0] shown_duty;

    always #10 clk = ~clk;

    scope_capture #(.TIMEOUT_SAMPLES(560)) dut(
        clk, valid, sample, hold, timebase, swap, column,
        envelope, ready, shown_valid, shown_timebase, shown_min, shown_max, shown_triggered,
        shown_period_10us, shown_frequency, autoset_frame, x_pos, scan_slot, shown_mean, shown_ac_rms, shown_duty
    );

    task tick;
        begin @(posedge clk); #1; end
    endtask

    task send_sample(input [9:0] value);
        begin sample=value; valid=1; tick; valid=0; tick; end
    endtask

    task check(input bit ok, input string message);
        begin
            if (!ok) begin
                $display("FAIL %0t %s", $time, message);
                errors = errors + 1;
            end
        end
    endtask

    task publish;
        begin
            swap=1; tick; swap=0; tick;
        end
    endtask

    task check_column(input [1:0] position, input [7:0] col,
                      input [9:0] minimum, input [9:0] maximum);
        begin
            x_pos=position; column=col; repeat (2) tick;
            check(envelope === {maximum, minimum}, $sformatf("X%0d column %0d expected %0d..%0d got %0d..%0d",
                 position * 2, col, minimum, maximum, envelope[9:0], envelope[19:10]));
        end
    endtask

    integer i;
    initial begin
        repeat (3) tick;
        // 等待写指针绕回，保留内容恰好是边沿前最后 20 点。
        repeat (510) send_sample(10'd111);
        for (i=0; i<20; i=i+1) send_sample(10'd460 + i);
        send_sample(10'd600);
        for (i=1; i<50; i=i+1) send_sample(10'd530 + i);
        repeat (10) tick;
        check(!ready && !shown_valid, "staging waits for a spare RAM read slot");
        scan_slot=1; repeat (660) tick; scan_slot=0;
        check(ready && !shown_valid && !autoset_frame, "complete back frame stays hidden");
        publish;
        check(shown_valid && autoset_frame && shown_triggered && shown_timebase==0 &&
              shown_min==460 && shown_max==600 && shown_mean==531 && shown_ac_rms==41,
              "ring frame statistics include exactly the retained history");
        check_column(0, 0, 600, 600);
        check_column(0, 249, 579, 579);
        check_column(1, 0, 470, 470);
        check_column(1, 49, 479, 479);
        check_column(1, 50, 600, 600);
        hold=1; tick;
        check_column(2, 0, 460, 460);
        check_column(2, 99, 479, 479);
        check_column(2, 100, 600, 600);
        check(shown_min==460 && shown_max==600 && shown_mean==531 && shown_ac_rms==41 && !autoset_frame, "HOLD browsing keeps record measurements");

        timebase=3; tick; hold=0; tick;
        check(shown_timebase==0 && !autoset_frame, "old front frame remains until new timebase publishes");
        repeat (199) send_sample(10'd480);
        send_sample(10'd300);
        send_sample(10'd470);
        send_sample(10'd620);
        repeat (497) send_sample(10'd512);
        send_sample(10'd700);
        scan_slot=1; repeat (80) tick; scan_slot=0;
        check(!ready, "scan pauses after a partial read");
        check_column(2, 0, 460, 460);
        scan_slot=1; repeat (810) tick; scan_slot=0;
        check(ready && shown_min==460 && shown_timebase==0, "complete grouped back frame stays hidden");
        publish;
        check(autoset_frame && shown_timebase==3 && shown_triggered &&
              shown_min==300 && shown_max==700 && shown_mean==503 && shown_ac_rms==19,
              "coarse record stats include raw pretrigger and final group samples");
        check_column(2, 99, 300, 480);
        check_column(2, 100, 470, 620);
        check_column(1, 50, 470, 620);
        check_column(0, 249, 512, 700);

        timebase=1; tick;
        repeat (50 + 559) send_sample(10'd0);
        send_sample(10'd200);
        repeat (123) send_sample(10'd200);
        send_sample(10'd1023);
        scan_slot=1; repeat (470) tick; scan_slot=0;
        check(ready, "timeout record completes after history and a screen of samples");
        // HOLD cancels the pending bank and an old swap pulse does not replace the front.
        hold=1; tick; publish;
        check(!ready && shown_timebase==3 && shown_min==300, "HOLD cancels pending timeout frame");
        hold=0; tick; scan_slot=1;
        repeat (50 + 559) send_sample(10'd0);
        repeat (124) send_sample(10'd200);
        send_sample(10'd1023);
        repeat (470) tick; scan_slot=0; publish;
        check(autoset_frame && shown_timebase==1 && !shown_triggered &&
              shown_min==0 && shown_max==1023 && shown_mean==148 && shown_ac_rms==112, "timeout stats include pretrigger and endpoint");
        check_column(2, 99, 0, 0);
        check_column(2, 100, 200, 200);
        check_column(0, 249, 1023, 1023);

        scan_slot=1;
        for (i=0; i<16 && shown_duty==8'hff; i=i+1) begin
            repeat (62) send_sample(10'd400);
            repeat (63) send_sample(10'd600);
            repeat (910) tick;
            if (ready) publish;
        end
        check(shown_period_10us==500 && shown_frequency==200 && shown_duty==8'h50,
              "period, frequency and duty follow the new frame");
        hold=1; tick;
        check_column(2, 100, 600, 600);
        check(shown_period_10us==500 && shown_frequency==200 && shown_duty==8'h50,
              "HOLD browsing preserves period, frequency and duty");

        // 最慢时基、最大输入码，覆盖组和与整条记录累加器的上界。
        timebase=7; hold=0; tick; scan_slot=1;
        repeat (10000 + 559 + 25000) send_sample(10'd1023);
        repeat (1400) tick;
        check(ready, "longest record has time to calculate ADC mean");
        publish;
        check(!shown_triggered && shown_mean==1023 && shown_ac_rms==0 && shown_min==1023 && shown_max==1023,
              "full-scale 35000-sample mean has no accumulator overflow");
        if (errors==0) $display("PASS: ring wrap, X0/X2/X4, timeout, HOLD, eight periods, ADC mean and AC RMS");
        $display("errors=%0d done=1", errors);
        done=1;
        #20 $finish;
    end
endmodule
