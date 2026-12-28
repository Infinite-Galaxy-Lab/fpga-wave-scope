// TLV1549 模式 1，每帧 10 个时钟，帧间释放 CS。
module tlv1549 #(
    parameter PERIOD = 2000,
    parameter HALF = 25
)(
    input clk,
    input dout,
    input [1:0] timing,
    input pause,
    output paused,
    output reg cs = 1,
    output reg sck = 0,
    output reg valid = 0,
    output reg [9:0] sample = 0
);
    localparam [1:0] WAIT = 2'd0;
    localparam [1:0] SETUP = 2'd1;
    localparam [1:0] SHIFT = 2'd2;
    localparam [1:0] FINISH = 2'd3;

    // 50 MHz 下 72 拍为 1.44 us，满足 tsu(CS) >= 1.425 us。
    localparam integer SETUP_TICKS = 72;
    localparam integer LONG_HALF = HALF + 15;
    // 延迟档与加长档的第 10 个下降沿对齐，便于比较采样窗口。
    localparam integer LATE_SETUP_TICKS = SETUP_TICKS + 19 * (LONG_HALF - HALF);
    // CS 低电平覆盖建立等待、19 个半周期和末位后的 1 拍保持。
    localparam integer LOW_TICKS = SETUP_TICKS + 19 * HALF + 1;
    localparam integer WAIT_RELOAD = PERIOD - LOW_TICKS;
    localparam integer ADJUSTED_RELOAD = PERIOD - (SETUP_TICKS + 19 * LONG_HALF + 1);
    // 20 kS/s 档只增加 CS 高电平的帧间等待。
    localparam integer SLOW_PERIOD = PERIOD + 500;
    localparam integer SLOW_RELOAD = SLOW_PERIOD - LOW_TICKS;

    localparam integer WAIT_W = $clog2(SLOW_PERIOD + 1);
    localparam integer SETUP_W = $clog2(LATE_SETUP_TICKS);
    localparam integer HALF_W = $clog2(LONG_HALF);
    localparam integer SETUP_LAST = SETUP_TICKS - 1;
    localparam integer LATE_SETUP_LAST = LATE_SETUP_TICKS - 1;
    localparam integer HALF_LAST = HALF - 1;
    localparam integer LONG_HALF_LAST = LONG_HALF - 1;

    reg [1:0] state = WAIT;
    reg [1:0] frame_timing = 0;
    reg [WAIT_W-1:0] wait_count = PERIOD[WAIT_W-1:0];
    reg [SETUP_W-1:0] setup_count = 0;
    reg [HALF_W-1:0] phase_count = 0;
    reg [3:0] bit_count = 0;
    reg [9:0] shift = 0;
    reg discard = 1;
    assign paused = pause && state == WAIT;

    wire [SETUP_W-1:0] setup_last = frame_timing == 1 ? LATE_SETUP_LAST[SETUP_W-1:0]
                                                    : SETUP_LAST[SETUP_W-1:0];
    wire [HALF_W-1:0] phase_last = frame_timing == 2 ? LONG_HALF_LAST[HALF_W-1:0]
                                                    : HALF_LAST[HALF_W-1:0];

    always @(posedge clk) begin
        valid <= 0;

        case (state)
            WAIT: begin
                if (pause) begin
                    // 帧结束后停在 CS 高、SCK 低，恢复时丢弃第一帧旧数据。
                    wait_count <= PERIOD[WAIT_W-1:0];
                    discard <= 1;
                end else if (wait_count == 1) begin
                    cs <= 0;
                    frame_timing <= timing;
                    setup_count <= 0;
                    state <= SETUP;
                end else begin
                    wait_count <= wait_count - 1'b1;
                end
            end

            SETUP: begin
                if (setup_count == setup_last) begin
                    // 首个 SCK 上升沿采样 MSB。
                    sck <= 1;
                    shift <= {shift[8:0], dout};
                    bit_count <= 1;
                    phase_count <= 0;
                    state <= SHIFT;
                end else begin
                    setup_count <= setup_count + 1'b1;
                end
            end

            SHIFT: begin
                if (phase_count == phase_last) begin
                    phase_count <= 0;
                    if (sck) begin
                        sck <= 0;
                        if (bit_count == 10) begin
                            state <= FINISH;
                        end
                    end else begin
                        // 第 10 个 SCK 上升沿采样 LSB。
                        sck <= 1;
                        shift <= {shift[8:0], dout};
                        bit_count <= bit_count + 1'b1;
                    end
                end else begin
                    phase_count <= phase_count + 1'b1;
                end
            end

            FINISH: begin
                // 第 10 个 SCK 下降沿后保持 CS 低 1 拍，再结束本帧。
                cs <= 1;
                if (!discard) begin
                    sample <= shift;
                    valid <= 1;
                end
                discard <= 0;
                case (frame_timing)
                    1, 2: wait_count <= ADJUSTED_RELOAD[WAIT_W-1:0];
                    3: wait_count <= SLOW_RELOAD[WAIT_W-1:0];
                    default: wait_count <= WAIT_RELOAD[WAIT_W-1:0];
                endcase
                state <= WAIT;
            end
        endcase
    end
endmodule
