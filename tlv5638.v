module tlv5638 #(
    parameter [1:0] REF_SEL = 2'b00  // 00 为外部参考
)(
    input clk, sample,
    input [11:0] data_a, data_b,
    output reg cs = 1, sclk = 1,
    output din
);
    reg [6:0] count = 0;
    reg [15:0] frame = 0;
    reg [11:0] hold_a = 0;
    reg initialized = 0, send_a = 0;
    assign din = frame[15];

    // 50 MHz 下每 4 拍送一位，DAC 在下降沿读数据。
    always @(posedge clk) begin
        if (!cs) begin
            count <= count + 1'b1;
            if (count < 64) begin
                if (count[1:0] == 1) sclk <= 0;
                if (count[1:0] == 3) begin
                    sclk <= 1;
                    frame <= {frame[14:0], 1'b0};
                end
            end else if (count == 65) begin
                cs <= 1;
            end
        end else if (count != 0) begin
            count <= 0;
        end else if (!initialized) begin
            frame <= {4'hD, 10'd0, REF_SEL};
            initialized <= 1;
            cs <= 0;
        end else if (send_a) begin
            // C 写 A，同时把缓冲区的值更新到 B。
            frame <= {4'hC, hold_a};
            send_a <= 0;
            cs <= 0;
        end else if (sample) begin
            // 5 只写 B 的缓冲区，两帧都使用这一次采样值。
            frame <= {4'h5, data_b};
            hold_a <= data_a;
            send_a <= 1;
            cs <= 0;
        end
    end
endmodule
