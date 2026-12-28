`timescale 1ns/1ps
module tb_wave_dds_ab;
    reg clk = 0, sample = 0, linked = 0;
    reg [1:0] mode_a = 0, mode_b = 1;
    reg [13:0] freq_a = 200, freq_b = 500;
    reg [10:0] vpp_a = 500, vpp_b = 1000;
    reg [6:0] duty_a = 50, duty_b = 25, sym_a = 40, sym_b = 65;
    reg [8:0] lag_deg = 0;
    wire [11:0] a, b, ref_a, ref_b, ref_linked_b;
    wire cs, sclk, din, ref_cs, ref_sclk, ref_din;
    integer errors = 0, independent_pairs = 0, linked_pairs = 0;
    reg done = 0;

    always #10 clk = ~clk;
    wave_dds_ab dut(clk, sample, linked, mode_a, mode_b, freq_a, freq_b,
        vpp_a, vpp_b, duty_a, duty_b, sym_a, sym_b, lag_deg, a, b);
    wave_dds legacy_a(clk, sample, mode_a, freq_a, vpp_a, duty_a, sym_a, lag_deg, ref_a, ref_linked_b);
    wave_dds legacy_b(clk, sample, mode_b, freq_b, vpp_b, duty_b, sym_b, 9'd0, ref_b, );
    tlv5638 out_dac(clk, sample, a, b, cs, sclk, din);
    reg [11:0] send_ref_a = 1024, send_ref_b = 1024;
    tlv5638 reference_dac(clk, sample, send_ref_a, send_ref_b, ref_cs, ref_sclk, ref_din);

    always @(negedge clk) if ({cs,sclk,din} !== {ref_cs,ref_sclk,ref_din}) begin
        if (errors < 10) $display("FAIL %0t serial DAC streams differ", $time);
        errors = errors + 1;
    end

    task check(input bit ok, input string label_text);
        if (!ok) begin
            if (errors < 10) $display("FAIL %0t %s", $time, label_text);
            errors = errors + 1;
        end
    endtask

    task run_pairs(input integer pairs);
        integer i;
        for (i = 0; i < pairs; i = i + 1) begin
            @(negedge clk); sample = 1;
            @(negedge clk); sample = 0;
            repeat (16) @(negedge clk);
            send_ref_a = ref_a;
            send_ref_b = linked ? ref_linked_b : ref_b;
            check(a === send_ref_a && b === send_ref_b, "pair differs from legacy DDS");
            if (linked) linked_pairs = linked_pairs + 1;
            else independent_pairs = independent_pairs + 1;
            repeat (232) @(negedge clk);
        end
    endtask

    reg [31:0] last_b;
    initial begin
        repeat (80) @(negedge clk);
        run_pairs(1000);
        mode_a = 2; mode_b = 3; freq_a = 1234; freq_b = 10000; vpp_a = 700; vpp_b = 0; sym_a = 1;
        repeat (5) @(negedge clk);
        run_pairs(10);
        check(b === 12'd1024, "zero-amplitude B stays at center code");
        vpp_b = 2000; sym_a = 99;
        repeat (5) @(negedge clk);
        run_pairs(80);
        linked = 1; mode_a = 0; freq_a = 200; lag_deg = 90;
        repeat (5) @(negedge clk);
        run_pairs(300);
        lag_deg = 359;
        repeat (5) @(negedge clk);
        run_pairs(80);
        check(dut.phase_b === dut.phase_a - dut.offset, "linked phases keep a fixed offset");

        // 在 A 已锁存而 B 还未计算时改幅度，验证同步档不会拆分一对样点。
        @(negedge clk); sample = 1;
        @(negedge clk); sample = 0;
        repeat (4) @(negedge clk);
        vpp_a = 0;
        repeat (12) @(negedge clk);
        check(dut.vpp_mv === 11'd700, "linked B keeps the A parameters for this pair");
        repeat (232) @(negedge clk);
        send_ref_a = a;
        send_ref_b = b;

        linked = 0;
        last_b = dut.phase_b;
        @(negedge clk); sample = 1;
        @(negedge clk); sample = 0;
        repeat (16) @(negedge clk);
        check(dut.phase_b - last_b === 32'd214748365, "independent B continues from its last linked phase");

        $display("independent_pairs=%0d linked_pairs=%0d errors=%0d done=1",
                 independent_pairs, linked_pairs, errors);
        done = 1;
        $finish;
    end
endmodule
