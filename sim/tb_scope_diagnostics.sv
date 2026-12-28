`timescale 1ns/1ps

module tb_scope_diagnostics;
    reg clk = 0, hold = 0, valid = 0, frame_done = 0;
    reg [9:0] code = 0;
    reg [3:0] request = 0;
    wire [3:0] profile, result;
    wire busy, refresh, dac_hold;
    integer n, test_profile, settle_samples, writes = 0;
    integer errors = 0;
    reg done = 0;
    always #10 clk = ~clk;

    scope_diagnostics dut(clk, hold, valid, code, frame_done,
                          request, profile, result, busy, refresh, dac_hold);

    always @(posedge clk) if (dut.samples.wren_a) begin
        case (writes % 4096)
            0: if (dut.samples.address_a != 4095 || dut.samples.data_a != 0)
                         $fatal(1, "Missing capture invalidation");
            4095: if (dut.samples.address_a != 4095 || dut.samples.data_a != 10'h2D3)
                      $fatal(1, "Missing capture completion marker");
            default: begin
                if (dut.samples.address_a != ((writes % 4096) - refresh))
                    $fatal(1, "Wrong address for write number %0d", writes);
                if (dut.samples.data_a !== code || !valid)
                    $fatal(1, "RAM did not get the raw valid sample");
                if (dac_hold !== (profile >= 4 && profile <= 7))
                    $fatal(1, "Wrong DAC write mode during capture");
            end
        endcase
        writes <= writes + 1;
    end

    task sample(input [9:0] value, input bit expected_refresh);
        @(negedge clk);
        if (refresh !== expected_refresh) $fatal(1, "Unexpected TFT refresh at %0t", $time);
        code = value;
        valid = 1;
        @(negedge clk);
        valid = 0;
    endtask

    task capture(input integer base, input integer settle);
        for (n = 0; n < 2047; n = n + 1) sample(n[9:0], 1);
        sample(10'h321, 1);  // Additional input while waiting for end of TFT frame.
        frame_done = 1;
        @(negedge clk);
        frame_done = 0;
        for (n = 0; n < settle; n = n + 1) sample(10'h123, 0);
        if (writes != base + 2048) $fatal(1, "Samples written before TFT settled");
        for (n = 0; n < 2047; n = n + 1) sample(~n[9:0], 0);
        repeat (5) @(negedge clk);
        if (!refresh) $fatal(1, "TFT refresh did not resume");
        if (dac_hold) $fatal(1, "DAC updates did not resume");
        if (writes != base + 4096) $fatal(1, "Incorrect total writes: %0d", writes);
    endtask

    initial begin
        repeat (3) @(negedge clk);
        hold = 1;
        repeat (3) @(negedge clk);
        capture(0, 100);
        if (busy || profile != 0 || result != 0) $fatal(1, "Manual capture changed PC state");
        request = 1;
        repeat (3) @(negedge clk);
        if (!busy || profile != 1 || result != 0) $fatal(1, "PC capture failed to start");
        for (n = 0; n < 100; n = n + 1) sample(10'h123, 1);
        if (writes != 4097) $fatal(1, "PC capture did not wait before sampling");
        frame_done = 1;
        @(negedge clk);
        frame_done = 0;
        capture(4096, 100);
        if (busy || profile != 0 || result != 1) $fatal(1, "PC result or output restoration wrong");
        repeat (3) @(negedge clk);
        if (writes != 8192 || busy) $fatal(1, "Held PC request retriggered");
        request = 0;
        repeat (3) @(negedge clk);
        if (result != 0) $fatal(1, "Result did not acknowledge reset");
        for (test_profile = 4; test_profile <= 9; test_profile = test_profile + 1) begin
            request = test_profile[3:0];
            settle_samples = test_profile == 7 ? 80 : 100;
            repeat (3) @(negedge clk);
            if (!busy || profile != request || writes != (test_profile - 2) * 4096 + 1 || dac_hold)
                $fatal(1, "Capture did not start with normal DAC writes");
            for (n = 0; n < settle_samples / 2 - 1; n = n + 1) sample(10'h123, 1);
            if (dac_hold) $fatal(1, "DAC writes stopped before the center code settled");
            for (n = settle_samples / 2 - 1; n < settle_samples; n = n + 1) sample(10'h123, 1);
            if (dac_hold !== (test_profile <= 7) || writes != (test_profile - 2) * 4096 + 1)
                $fatal(1, "Wrong DAC write mode after settling");
            frame_done = 1;
            @(negedge clk);
            frame_done = 0;
            capture((test_profile - 2) * 4096, settle_samples);
            if (busy || profile != 0 || result != request)
                $fatal(1, "DAC hold did not complete and restore output");
            request = 0;
            repeat (3) @(negedge clk);
        end
        request = 10;
        repeat (3) @(negedge clk);
        if (busy || profile != 0 || result != 0 || writes != 8 * 4096)
            $fatal(1, "Unsupported request started a capture");
        done = 1;
        $display("PASS: manual capture, DAC hold and sweep profiles, 2047 active/quiet pairs");
        $finish;
    end

    initial begin
        #1600000;
        $fatal(1, "Diagnostic capture timed out");
    end
endmodule
