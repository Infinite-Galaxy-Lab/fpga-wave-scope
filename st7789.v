module st7789 #(
    parameter RESET_TICKS = 500000, WAIT_TICKS = 6000000,
    parameter SPI_HALF = 3, INVERT = 1
)(
    input clk, frame_ready,
    output frame_done,
    output reg [8:0] x = 0,
    output reg [7:0] y = 0,
    output next_pixel,
    input [15:0] pixel,
    output sck, sda,
    output reg rst = 0, dc = 0, cs = 1
);
    localparam [3:0] RESET = 0, BOOT = 1, WAKE = 2, PAUSE = 3, INIT = 4,
               IDLE = 5, WINDOW = 6, DRAW = 7, FINISH = 8;
    localparam TIMER_WIDTH = $clog2((RESET_TICKS > WAIT_TICKS ? RESET_TICKS : WAIT_TICKS)+1);
    reg [3:0] state = RESET, index = 0;
    reg [TIMER_WIDTH-1:0] ticks = 0;
    reg low_byte = 0;
    reg [8:0] packet;
    wire busy;
    wire send = !busy && (state == WAKE || state == INIT || state == WINDOW || state == DRAW);

    spi_byte #(SPI_HALF) serial(clk, send, packet[7:0], busy, sck, sda);
    assign next_pixel = send && state == DRAW && low_byte;
    assign frame_done = state == FINISH && !busy;

    // 每条字节的第 9 位是 DC，0 为命令，1 为数据。
    always @* begin
        packet = 9'h011;
        case (state)
            INIT: case (index)
                0: packet = 9'h03A;
                1: packet = 9'h155;  // RGB565
                2: packet = 9'h036;
                3: packet = 9'h160;  // 横屏 320×240
                4: packet = INVERT ? 9'h021 : 9'h020;
                5: packet = 9'h013;
                6: packet = 9'h029;
                default: ;
            endcase
            WINDOW: case (index)
                0:  packet = 9'h02A;
                3:  packet = 9'h101;
                4:  packet = 9'h13F;  // 列 0～319
                5:  packet = 9'h02B;
                9:  packet = 9'h1EF;  // 行 0～239
                10: packet = 9'h02C;
                default: packet = 9'h100;
            endcase
            DRAW: packet = {1'b1, low_byte ? pixel[7:0] : pixel[15:8]};
            default: ;
        endcase
    end

    always @(posedge clk) begin
        rst <= state != RESET;
        if (send) begin
            dc <= packet[8];
            cs <= 0;
        end else if (!busy) cs <= 1;
        case (state)
            RESET, BOOT, PAUSE: if (!busy) begin
                if (ticks == (state == RESET ? RESET_TICKS-1 : WAIT_TICKS-1)) begin
                    ticks <= 0;
                    state <= state + 1'b1;
                end else ticks <= ticks + 1'b1;
            end
            WAKE: if (send) state <= PAUSE;
            INIT, WINDOW: if (send) begin
                if (index == (state == INIT ? 4'd6 : 4'd10)) begin
                    index <= 0;
                    state <= state + 1'b1;
                end else index <= index + 1'b1;
            end
            IDLE: if (!busy) begin
                // 片选释放后留出四拍，再发下一帧命令。
                if (index != 4) index <= index + 1'b1;
                else if (frame_ready) begin
                    index <= 0;
                    state <= WINDOW;
                end
            end
            DRAW: if (send) begin
                low_byte <= !low_byte;
                if (low_byte) begin
                    if (x != 319) x <= x + 1'b1;
                    else begin
                        x <= 0;
                        if (y != 239) y <= y + 1'b1;
                        else begin
                            y <= 0;
                            state <= FINISH;
                        end
                    end
                end
            end
            FINISH: if (!busy) state <= IDLE;
        endcase
    end
endmodule
