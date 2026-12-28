module spi_byte #(parameter HALF_TICKS = 3)(
    input clk, send,
    input [7:0] data,
    output reg busy = 0, sck = 0,
    output sda
);
    reg [7:0] shift = 0;
    reg [2:0] bit_no = 0;
    reg [$clog2(HALF_TICKS+1)-1:0] ticks = 0;
    assign sda = shift[7];

    // 上升沿供屏幕读数据，下降沿切换到下一位。
    always @(posedge clk) begin
        if (send && !busy) begin
            shift <= data;
            bit_no <= 0;
            busy <= 1;
        end else if (busy) begin
            if (ticks == HALF_TICKS-1) begin
                ticks <= 0;
                sck <= !sck;
                if (sck) begin
                    shift <= {shift[6:0], 1'b0};
                    bit_no <= bit_no + 1'b1;
                    if (bit_no == 7) busy <= 0;
                end
            end else ticks <= ticks + 1'b1;
        end
    end
endmodule
