module ramp_slopes(
    input [6:0] symmetry,
    output [17:0] up, down
);
    // 斜率系数为 round(200000 / 百分比)，端点单独处理。
    function [17:0] slope(input [6:0] percent);
        begin
            case (percent)
                7'd1: slope = 18'd200000;  7'd2: slope = 18'd100000;  7'd3: slope = 18'd66667;
                7'd4: slope = 18'd50000;  7'd5: slope = 18'd40000;  7'd6: slope = 18'd33333;
                7'd7: slope = 18'd28571;  7'd8: slope = 18'd25000;  7'd9: slope = 18'd22222;
                7'd10: slope = 18'd20000;  7'd11: slope = 18'd18182;  7'd12: slope = 18'd16667;
                7'd13: slope = 18'd15385;  7'd14: slope = 18'd14286;  7'd15: slope = 18'd13333;
                7'd16: slope = 18'd12500;  7'd17: slope = 18'd11765;  7'd18: slope = 18'd11111;
                7'd19: slope = 18'd10526;  7'd20: slope = 18'd10000;  7'd21: slope = 18'd9524;
                7'd22: slope = 18'd9091;  7'd23: slope = 18'd8696;  7'd24: slope = 18'd8333;
                7'd25: slope = 18'd8000;  7'd26: slope = 18'd7692;  7'd27: slope = 18'd7407;
                7'd28: slope = 18'd7143;  7'd29: slope = 18'd6897;  7'd30: slope = 18'd6667;
                7'd31: slope = 18'd6452;  7'd32: slope = 18'd6250;  7'd33: slope = 18'd6061;
                7'd34: slope = 18'd5882;  7'd35: slope = 18'd5714;  7'd36: slope = 18'd5556;
                7'd37: slope = 18'd5405;  7'd38: slope = 18'd5263;  7'd39: slope = 18'd5128;
                7'd40: slope = 18'd5000;  7'd41: slope = 18'd4878;  7'd42: slope = 18'd4762;
                7'd43: slope = 18'd4651;  7'd44: slope = 18'd4545;  7'd45: slope = 18'd4444;
                7'd46: slope = 18'd4348;  7'd47: slope = 18'd4255;  7'd48: slope = 18'd4167;
                7'd49: slope = 18'd4082;  7'd50: slope = 18'd4000;  7'd51: slope = 18'd3922;
                7'd52: slope = 18'd3846;  7'd53: slope = 18'd3774;  7'd54: slope = 18'd3704;
                7'd55: slope = 18'd3636;  7'd56: slope = 18'd3571;  7'd57: slope = 18'd3509;
                7'd58: slope = 18'd3448;  7'd59: slope = 18'd3390;  7'd60: slope = 18'd3333;
                7'd61: slope = 18'd3279;  7'd62: slope = 18'd3226;  7'd63: slope = 18'd3175;
                7'd64: slope = 18'd3125;  7'd65: slope = 18'd3077;  7'd66: slope = 18'd3030;
                7'd67: slope = 18'd2985;  7'd68: slope = 18'd2941;  7'd69: slope = 18'd2899;
                7'd70: slope = 18'd2857;  7'd71: slope = 18'd2817;  7'd72: slope = 18'd2778;
                7'd73: slope = 18'd2740;  7'd74: slope = 18'd2703;  7'd75: slope = 18'd2667;
                7'd76: slope = 18'd2632;  7'd77: slope = 18'd2597;  7'd78: slope = 18'd2564;
                7'd79: slope = 18'd2532;  7'd80: slope = 18'd2500;  7'd81: slope = 18'd2469;
                7'd82: slope = 18'd2439;  7'd83: slope = 18'd2410;  7'd84: slope = 18'd2381;
                7'd85: slope = 18'd2353;  7'd86: slope = 18'd2326;  7'd87: slope = 18'd2299;
                7'd88: slope = 18'd2273;  7'd89: slope = 18'd2247;  7'd90: slope = 18'd2222;
                7'd91: slope = 18'd2198;  7'd92: slope = 18'd2174;  7'd93: slope = 18'd2151;
                7'd94: slope = 18'd2128;  7'd95: slope = 18'd2105;  7'd96: slope = 18'd2083;
                7'd97: slope = 18'd2062;  7'd98: slope = 18'd2041;  7'd99: slope = 18'd2020;
                7'd100: slope = 18'd2000;
                default: slope = 0;
            endcase
        end
    endfunction
    assign up = slope(symmetry);
    assign down = slope(7'd100 - symmetry);
endmodule

module rms_units(
    input [1:0] mode,
    input [6:0] duty_pct,
    output reg [15:0] factor,
    output reg [14:0] inverse
);
    // AC 有效值系数为 Q16，反向换算系数为 Q12。
    wire [6:0] d = duty_pct > 50 ? 7'd100 - duty_pct : duty_pct;
    always @* begin
        case (mode)
            0: begin factor = 16'd23170; inverse = 15'd11585; end
            1: case (d)
                7'd5: begin factor = 16'd14283; inverse = 15'd18794; end
                7'd6: begin factor = 16'd15564; inverse = 15'd17247; end
                7'd7: begin factor = 16'd16721; inverse = 15'd16053; end
                7'd8: begin factor = 16'd17779; inverse = 15'd15098; end
                7'd9: begin factor = 16'd18755; inverse = 15'd14313; end
                7'd10: begin factor = 16'd19661; inverse = 15'd13653; end
                7'd11: begin factor = 16'd20506; inverse = 15'd13091; end
                7'd12: begin factor = 16'd21297; inverse = 15'd12605; end
                7'd13: begin factor = 16'd22040; inverse = 15'd12179; end
                7'd14: begin factor = 16'd22740; inverse = 15'd11804; end
                7'd15: begin factor = 16'd23401; inverse = 15'd11471; end
                7'd16: begin factor = 16'd24026; inverse = 15'd11173; end
                7'd17: begin factor = 16'd24617; inverse = 15'd10904; end
                7'd18: begin factor = 16'd25178; inverse = 15'd10661; end
                7'd19: begin factor = 16'd25710; inverse = 15'd10441; end
                7'd20: begin factor = 16'd26214; inverse = 15'd10240; end
                7'd21: begin factor = 16'd26693; inverse = 15'd10056; end
                7'd22: begin factor = 16'd27148; inverse = 15'd9888; end
                7'd23: begin factor = 16'd27580; inverse = 15'd9733; end
                7'd24: begin factor = 16'd27989; inverse = 15'd9591; end
                7'd25: begin factor = 16'd28378; inverse = 15'd9459; end
                7'd26: begin factor = 16'd28746; inverse = 15'd9338; end
                7'd27: begin factor = 16'd29095; inverse = 15'd9226; end
                7'd28: begin factor = 16'd29426; inverse = 15'd9123; end
                7'd29: begin factor = 16'd29738; inverse = 15'd9027; end
                7'd30: begin factor = 16'd30032; inverse = 15'd8938; end
                7'd31: begin factor = 16'd30310; inverse = 15'd8856; end
                7'd32: begin factor = 16'd30571; inverse = 15'd8781; end
                7'd33: begin factor = 16'd30816; inverse = 15'd8711; end
                7'd34: begin factor = 16'd31045; inverse = 15'd8647; end
                7'd35: begin factor = 16'd31259; inverse = 15'd8588; end
                7'd36: begin factor = 16'd31457; inverse = 15'd8533; end
                7'd37: begin factor = 16'd31641; inverse = 15'd8484; end
                7'd38: begin factor = 16'd31810; inverse = 15'd8439; end
                7'd39: begin factor = 16'd31965; inverse = 15'd8398; end
                7'd40: begin factor = 16'd32106; inverse = 15'd8361; end
                7'd41: begin factor = 16'd32233; inverse = 15'd8328; end
                7'd42: begin factor = 16'd32346; inverse = 15'd8299; end
                7'd43: begin factor = 16'd32445; inverse = 15'd8273; end
                7'd44: begin factor = 16'd32531; inverse = 15'd8252; end
                7'd45: begin factor = 16'd32604; inverse = 15'd8233; end
                7'd46: begin factor = 16'd32663; inverse = 15'd8218; end
                7'd47: begin factor = 16'd32709; inverse = 15'd8207; end
                7'd48: begin factor = 16'd32742; inverse = 15'd8199; end
                7'd49: begin factor = 16'd32761; inverse = 15'd8194; end
                7'd50: begin factor = 16'd32768; inverse = 15'd8192; end
                default: begin factor = 16'd32768; inverse = 15'd8192; end
            endcase
            default: begin factor = 16'd18919; inverse = 15'd14189; end
        endcase
    end
endmodule
