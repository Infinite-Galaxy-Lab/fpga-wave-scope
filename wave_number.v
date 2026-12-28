module wave_number(
    input clk,
    input [13:0] value,
    input fixed3,
    output reg [23:0] digits
);
    reg [13:0] binary = 0;
    reg [19:0] bcd = 0, shown = 0, adjusted;
    reg [3:0] count = 0;
    integer i, j;

    // 每拍转换一位二进制，得到五位十进制数。
    always @* begin
        adjusted = bcd;
        for (i=0; i<5; i=i+1)
            if (bcd[i*4 +: 4] >= 5)
                adjusted[i*4 +: 4] = bcd[i*4 +: 4] + 4'd3;
    end
    wire [19:0] shifted = {adjusted[18:0], binary[13]};
    always @(posedge clk) begin
        if (count == 0) begin
            binary <= value;
            bcd <= 0;
            count <= 14;
        end else begin
            binary <= binary << 1;
            bcd <= shifted;
            count <= count - 1'b1;
            if (count == 1) shown <= shifted;
        end
    end

    always @* begin
        digits = {4'hF, shown};
        for (j=4; j>=1; j=j-1)
            if (j >= (fixed3 ? 4 : 1) && digits[j*4 +: 4] == 0 && digits[(j+1)*4 +: 4] == 15)
                digits[j*4 +: 4] = 15;
    end
endmodule