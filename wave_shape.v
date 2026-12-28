module wave_shape(
    input clk,
    input [31:0] phase,
    input [1:0] mode,
    input [12:0] duty_limit, sym_limit,
    input [17:0] up_slope, down_slope,
    input [15:0] gain,
    output reg [11:0] code = 1024
);
    // 四分之一周期查表，利用象限对称得到完整正弦波。
    function [9:0] sine_quarter(input [6:0] index);
        begin
            case (index)
                7'd0: sine_quarter = 10'd0;  7'd1: sine_quarter = 10'd25;  7'd2: sine_quarter = 10'd49;
                7'd3: sine_quarter = 10'd74;  7'd4: sine_quarter = 10'd98;  7'd5: sine_quarter = 10'd122;
                7'd6: sine_quarter = 10'd147;  7'd7: sine_quarter = 10'd171;  7'd8: sine_quarter = 10'd195;
                7'd9: sine_quarter = 10'd219;  7'd10: sine_quarter = 10'd243;  7'd11: sine_quarter = 10'd267;
                7'd12: sine_quarter = 10'd290;  7'd13: sine_quarter = 10'd314;  7'd14: sine_quarter = 10'd337;
                7'd15: sine_quarter = 10'd360;  7'd16: sine_quarter = 10'd383;  7'd17: sine_quarter = 10'd405;
                7'd18: sine_quarter = 10'd428;  7'd19: sine_quarter = 10'd450;  7'd20: sine_quarter = 10'd471;
                7'd21: sine_quarter = 10'd493;  7'd22: sine_quarter = 10'd514;  7'd23: sine_quarter = 10'd535;
                7'd24: sine_quarter = 10'd556;  7'd25: sine_quarter = 10'd576;  7'd26: sine_quarter = 10'd596;
                7'd27: sine_quarter = 10'd615;  7'd28: sine_quarter = 10'd634;  7'd29: sine_quarter = 10'd653;
                7'd30: sine_quarter = 10'd672;  7'd31: sine_quarter = 10'd690;  7'd32: sine_quarter = 10'd707;
                7'd33: sine_quarter = 10'd724;  7'd34: sine_quarter = 10'd741;  7'd35: sine_quarter = 10'd757;
                7'd36: sine_quarter = 10'd773;  7'd37: sine_quarter = 10'd788;  7'd38: sine_quarter = 10'd803;
                7'd39: sine_quarter = 10'd818;  7'd40: sine_quarter = 10'd831;  7'd41: sine_quarter = 10'd845;
                7'd42: sine_quarter = 10'd858;  7'd43: sine_quarter = 10'd870;  7'd44: sine_quarter = 10'd882;
                7'd45: sine_quarter = 10'd893;  7'd46: sine_quarter = 10'd904;  7'd47: sine_quarter = 10'd914;
                7'd48: sine_quarter = 10'd924;  7'd49: sine_quarter = 10'd933;  7'd50: sine_quarter = 10'd942;
                7'd51: sine_quarter = 10'd950;  7'd52: sine_quarter = 10'd957;  7'd53: sine_quarter = 10'd964;
                7'd54: sine_quarter = 10'd970;  7'd55: sine_quarter = 10'd976;  7'd56: sine_quarter = 10'd981;
                7'd57: sine_quarter = 10'd985;  7'd58: sine_quarter = 10'd989;  7'd59: sine_quarter = 10'd992;
                7'd60: sine_quarter = 10'd995;  7'd61: sine_quarter = 10'd997;  7'd62: sine_quarter = 10'd999;
                7'd63: sine_quarter = 10'd1000;  7'd64: sine_quarter = 10'd1000;
                default: sine_quarter = 0;
            endcase
        end
    endfunction

    wire [11:0] p = phase[31:20];
    wire [6:0] q = phase[30] ? 7'd64 - {1'b0, phase[29:24]} : {1'b0, phase[29:24]};
    wire signed [11:0] sine = phase[31] ? -$signed({2'b0, sine_quarter(q)}) : $signed({2'b0, sine_quarter(q)});
    wire rising = {1'b0, p} < sym_limit;
    wire [12:0] distance = (mode == 3 || rising) ? {1'b0, p} : 13'd4096 - {1'b0, p};
    wire [17:0] slope = mode == 3 ? 18'd2000 : (rising ? up_slope : down_slope);
    reg [30:0] product = 0;
    wire [18:0] ramp = product[30:12];
    reg signed [11:0] value = 0;
    wire [11:0] magnitude = value[11] ? -value : value;
    reg [27:0] scaled = 0;
    reg negative = 0;
    wire [11:0] amplitude = scaled[27:16];

    // 波形计算、幅度校准分拍完成，两路数据在下一采样前稳定。
    always @(posedge clk) begin
        product <= distance * slope + 31'd2048;
        case (mode)
            0: value <= sine;
            1: value <= ({1'b0, p} < duty_limit) ? 12'sd1000 : -12'sd1000;
            default: value <= (ramp > 2000) ? 12'sd1000 : $signed({1'b0, ramp[10:0]}) - 12'sd1000;
        endcase
        scaled <= magnitude * gain + 28'd32768;
        negative <= value[11];
        code <= negative ? 12'd1024 - amplitude : 12'd1024 + amplitude;
    end
endmodule
