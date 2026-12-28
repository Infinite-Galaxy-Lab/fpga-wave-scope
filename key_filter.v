module key_filter #(parameter STABLE = 500000)(
    input clk, key,
    output reg down = 0, press = 0
);
    reg sync1 = 0, sync2 = 0;
    reg [$clog2(STABLE + 1)-1:0] count = 0;

    // 新电平连续稳定后才更新，只有按下发一拍脉冲。
    always @(posedge clk) begin
        sync1 <= key;
        sync2 <= sync1;
        press <= 0;
        if (sync2 == down) begin
            count <= 0;
        end else if (count == STABLE - 1) begin
            count <= 0;
            down <= sync2;
            press <= sync2;
        end else begin
            count <= count + 1'b1;
        end
    end
endmodule
