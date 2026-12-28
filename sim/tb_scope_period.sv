`timescale 1ns/1ps
module tb_scope_period;
    integer errors = 0;
    reg done = 0;
    reg clk = 0, hold = 0, valid = 0;
    reg [9:0] sample = 512, center = 512;
    wire [11:0] period;
    wire [9:0] frequency;
    wire [7:0] duty_bcd;

    always #10 clk = ~clk;
    scope_period dut(clk, hold, valid, sample, center, period, frequency, duty_bcd);

    task tick;
        begin @(posedge clk); #1; end
    endtask

    task send(input [9:0] code);
        begin
            sample = code; valid = 1; tick; valid = 0;
            repeat (19) tick;
        end
    endtask

    task check(input bit ok, input string label_text);
        if (!ok) begin
            $display("FAIL %s: period=%0d frequency=%0d duty=%02h", label_text, period, frequency, duty_bcd);
            errors = errors + 1;
        end
    endtask

    task square(input integer length);
        begin
            repeat (length/2) send(400);
            repeat (length-length/2) send(600);
        end
    endtask

    task cycle_with_jitter(input integer length);
        begin
            repeat (12) send(400);
            repeat (length-12) send(600);
        end
    endtask

    task restart;
        begin hold=1; tick; hold=0; tick; end
    endtask

    task check_duty(input integer high_width, input [7:0] expected);
        begin
            restart;
            repeat (9) begin
                repeat (50-high_width) send(400);
                repeat (high_width) send(600);
            end
            repeat (105) tick;
            check(period == 200 && frequency == 500 && duty_bcd == expected,
                  $sformatf("500 Hz high width %0d samples expects duty %02h", high_width, expected));
            $display("DUTY: high width %0d/50 samples reads %02h%%", high_width, duty_bcd);
        end
    endtask

    task replay(input string filename, input integer target, input integer samples_per_period);
        integer file, count, index, active, quiet, scanned, stable, total, column;
        integer min_frequency, max_frequency;
        reg [511:0] header;
        begin
            for (column = 0; column < 2; column = column + 1) begin
                file = $fopen({"../../../diagnostics/results/", filename}, "r");
                if (file != 0) begin
                    scanned = $fgets(header, file);
                    count = 0; total = 0; stable = 0;
                    min_frequency = 1023; max_frequency = 0;
                    restart;
                    while ($fscanf(file, "%d,%d,%d", index, active, quiet) == 3) begin
                        send(column == 0 ? active[9:0] : quiet[9:0]);
                        if (count >= 10 * samples_per_period) begin
                            total = total + 1;
                            if (frequency < min_frequency) min_frequency = frequency;
                            if (frequency > max_frequency) max_frequency = frequency;
                            if (target == 0 ? frequency == 0 :
                                frequency >= target-target/20 && frequency <= target+target/20)
                                stable = stable + 1;
                        end
                        count = count + 1;
                    end
                    $display("REPLAY %s column=%0d matching=%0d/%0d, range=%0d..%0d Hz",
                             filename, column, stable, total, min_frequency, max_frequency);
                    check(count == 2047, "complete archived window");
                    check(target == 0 ? stable == total : stable * 10 >= total * 8, filename);
                    if (target == 500)
                        check(min_frequency >= 499 && max_frequency <= 501,
                              "500 Hz replay stays within one displayed Hz after acquisition");
                    $fclose(file);
                end else begin
                    $display("REPLAY unavailable: %s", filename);
                end
            end
        end
    endtask

    initial begin
        restart;
        repeat (9) square(25);
        check(period == 100 && frequency == 1000, "1000 Hz fast limit");
        restart;
        cycle_with_jitter(24);
        repeat (8) cycle_with_jitter(25);
        check(period == 100 && frequency == 1005, "one-point edge error remains measurable at 1 kHz");
        restart;
        repeat (9) square(1000);
        check(period == 4000 && frequency == 25, "25 Hz slow limit");
        restart;
        repeat (9) square(37);
        check(period == 148 && frequency == 676, "rounded non-integer quotient");
        square(80);
        check(period == 0 && frequency == 0, "frequency change invalidates old period");
        repeat (9) square(80);
        check(period == 320 && frequency == 313, "eight consistent periods restore the readout");
        repeat (1002) send(512);
        check(period == 0 && frequency == 0, "missing edge times out");
        restart;
        repeat (12) begin
            repeat (120) send(480);
            send(620);
        end
        check(frequency == 0, "single-sample spikes do not count as edges");

        restart;
        repeat (3) begin
            cycle_with_jitter(49); cycle_with_jitter(49);
            cycle_with_jitter(52); cycle_with_jitter(50);
        end
        check(period == 200 && frequency == 500, "balanced 49 to 52-point jitter yields 500 Hz");
        $display("JITTER balanced: %0d Hz, period in 10 us=%0d", frequency, period);

        restart;
        cycle_with_jitter(49);
        repeat (8) cycle_with_jitter(50);
        check(period == 200 && frequency == 501, "399 points over eight periods");
        $display("JITTER span 399: %0d Hz, period in 10 us=%0d", frequency, period);

        restart;
        cycle_with_jitter(51);
        repeat (8) cycle_with_jitter(50);
        check(period == 201 && frequency == 499, "401 points preserve sub-sample period");
        $display("JITTER span 401: %0d Hz, period in 10 us=%0d", frequency, period);
        restart;
        check(period == 0 && frequency == 0, "HOLD clears unfinished measurements");
        repeat (8) square(50);
        check(period == 0 && frequency == 0, "wait for the eighth complete period");
        square(50);
        check(period == 200 && frequency == 500, "publish after eight complete periods");

        check_duty(10, 8'h20);
        check_duty(17, 8'h34);
        check_duty(25, 8'h50);
        check_duty(40, 8'h80);
        repeat (1003) send(512);
        check(duty_bcd == 8'hff, "missing edge clears duty");
        check_duty(25, 8'h50);
        restart;
        check(duty_bcd == 8'hff, "HOLD clears the live duty measurement");

        center = 490;
        replay("sine-frequency-02/sine-200-hz-01.csv", 200, 125);
        replay("sine-frequency-02/sine-500-hz-01.csv", 500, 50);
        replay("sine-frequency-02/sine-1000-hz-01.csv", 1000, 25);
        replay("sine-frequency-02/dc-check.csv", 0, 0);
        center = 4;
        replay("ain-ground/ground-01.csv", 0, 0);
        if (errors == 0) $display("PASS: period, frequency, duty, bounds, timeout, and spike rejection");
        done = 1;
        $display("errors=%0d done=%0d", errors, done);
        #20 $finish;
    end
endmodule
