`timescale 1ns/1ns
module tb_dds;
    reg clk=0, sample=0;
    always #10 clk=~clk;
    reg [1:0] mode=0;
    reg [13:0] freq_hz=10000;
    reg [10:0] vpp_mv=2000;
    reg [6:0] duty_pct=50, symmetry_pct=50;
    reg [8:0] lag_deg=0;
    wire [11:0] a,b;
    wave_dds dut(clk,sample,mode,freq_hz,vpp_mv,duty_pct,symmetry_pct,lag_deg,a,b);
    integer errors=0, words=0, pairs=0, wraps=0;
    reg done=0;

    task check(input bit ok, input string info);
        if (!ok) begin
            if (errors < 20) $display("FAIL %0t %s",$time,info);
            errors=errors+1;
        end
    endtask

    function [31:0] ref_step(input integer f);
        reg [63:0] product;
        begin
            product = 64'd4294967296 * f + 100000;
            ref_step = product / 200000;
        end
    endfunction

    function integer reference(input [31:0] p);
        real x, rise, raw, scaled;
        integer threshold;
        begin
            x = $itor({20'd0,p[31:20]}) / 4096.0;
            rise = $itor(int'(symmetry_pct))/100.0;
            threshold = (4096 * int'(duty_pct) + 50) / 100;
            case (mode)
                0: raw = 1000.0 * $sin(6.283185307179586 * $itor({24'd0,p[31:24]}) / 256.0);
                1: raw = p[31:20] < threshold ? 1000.0 : -1000.0;
                2: if (symmetry_pct == 0) raw=1000.0-2000.0*x;
                   else if (symmetry_pct == 100) raw=-1000.0+2000.0*x;
                   else if (x < rise) raw=-1000.0+2000.0*x/rise;
                   else raw=-1000.0+2000.0*(1.0-x)/(1.0-rise);
                3: raw=-1000.0+2000.0*x;
            endcase
            scaled=raw*906.0/1024.0*$itor(int'(vpp_mv))/2000.0;
            reference=1024+$rtoi(scaled+(scaled<0.0?-0.5:0.5));
        end
    endfunction

    function integer abs_int(input integer x);
        abs_int=x<0?-x:x;
    endfunction

    task tick(input integer spacing);
        reg [31:0] before_phase, delta, step, expected_offset;
        reg [63:0] lag_math;
        integer ea,eb;
        begin
            @(negedge clk);
            before_phase=dut.phase;
            sample=1;
            @(negedge clk) sample=0;
            repeat(6) @(negedge clk);
            delta=dut.phase-before_phase;
            step=ref_step(freq_hz);
            check(delta===step || delta===step+1 || delta===step-1,"wrong phase increment");
            if(dut.phase<before_phase) wraps=wraps+1;
            lag_math=64'd4294967296*lag_deg+180;
            expected_offset=lag_math/360;
            check(abs_int($signed(dut.offset-expected_offset))<=180,"wrong phase offset");
            check(dut.phase_b===dut.phase-dut.offset,"wrong B phase");
            ea=reference(dut.phase); eb=reference(dut.phase_b);
            check((^a!==1'bx) && (^b!==1'bx) && abs_int(int'(a)-ea)<=3 && abs_int(int'(b)-eb)<=3,
                  $sformatf("mode=%0d f=%0d gain=%0d duty=%0d sym=%0d lag=%0d A/B=%0d/%0d expected=%0d/%0d",mode,freq_hz,vpp_mv,duty_pct,symmetry_pct,lag_deg,a,b,ea,eb));
            pairs=pairs+1;
            repeat(spacing-8) @(negedge clk);
            check(dut.phase===before_phase+delta,"phase advanced without sample enable");
        end
    endtask

    integer f,m,i,old_wraps;
    reg [31:0] expected;
    initial begin
        repeat(8) @(negedge clk);
        // 实际 DAC 采样间隔，查看四种波形、幅度及两路相位。
        freq_hz=10000; vpp_mv=1500; duty_pct=35; symmetry_pct=25; lag_deg=90;
        for(m=0;m<4;m=m+1) begin
            @(negedge clk) mode=m;
            repeat(4) @(negedge clk);
            repeat(42) tick(250);
        end
        // 全范围频率字独立计算，允许定点近似相差一个最低位。
        for(f=1;f<=10000;f=f+1) begin
            @(negedge clk) freq_hz=f;
            @(negedge clk);
            expected=ref_step(f);
            check(dut.tuning[44:16]===expected || dut.tuning[44:16]===expected+1 || dut.tuning[44:16]===expected-1,
                  $sformatf("frequency word failed at %0d Hz",f));
            words=words+1;
        end
        // 37 Hz 经过一个完整周期，自然回绕。此段加速采样使能。
        @(negedge clk); mode=0; freq_hz=37; lag_deg=123; vpp_mv=2000;
        repeat(4) @(negedge clk); old_wraps=wraps;
        repeat(5407) tick(8);
        check(wraps>old_wraps,"37 Hz phase did not wrap");
        // 1 Hz、任意非预设频率、幅度和极端形状。
        @(negedge clk); freq_hz=1; vpp_mv=0; lag_deg=359;
        repeat(4) @(negedge clk); repeat(12) tick(8);
        check(a===12'd1024 && b===12'd1024,"zero Vpp is not center code");
        @(negedge clk); freq_hz=1234; vpp_mv=500; mode=1; duty_pct=5;
        repeat(4) @(negedge clk); repeat(180) tick(8);
        @(negedge clk); duty_pct=95; repeat(4) @(negedge clk); repeat(180) tick(8);
        @(negedge clk); mode=2; vpp_mv=1000; symmetry_pct=0;
        repeat(4) @(negedge clk); repeat(180) tick(8);
        @(negedge clk); symmetry_pct=100; repeat(4) @(negedge clk); repeat(180) tick(8);
        @(negedge clk); symmetry_pct=1; repeat(4) @(negedge clk); repeat(180) tick(8);
        @(negedge clk); symmetry_pct=99; repeat(4) @(negedge clk); repeat(180) tick(8);
        $display("DDS: frequency words=%0d waveform pairs=%0d wraps=%0d errors=%0d",words,pairs,wraps,errors);
        done=1;
        $finish;
    end
endmodule