module scope_capture #(
    parameter TIMEOUT_SAMPLES = 2500,
    parameter MEASURE_PERIOD = 1,
    parameter ENABLE_AC_RMS = 1,
    parameter ENABLE_DUTY = 1
)(
    input clk,
    input valid,
    input [9:0] sample,
    input hold,
    input [2:0] timebase,
    input swap,
    input [7:0] column,
    output reg [19:0] envelope = 20'd0,
    output reg ready = 1'b0,
    output reg shown_valid = 1'b0,
    output reg [2:0] shown_timebase = 3'd0,
    output reg [9:0] shown_min = 10'd0,
    output reg [9:0] shown_max = 10'd0,
    output reg shown_triggered = 1'b0,
    output reg [11:0] shown_period_10us = 0,
    output reg [9:0] shown_frequency = 0,
    output autoset_frame,
    input [1:0] x_pos,
    input scan_slot,
    output reg [9:0] shown_mean = 0, shown_ac_rms = 0,
    output reg [7:0] shown_duty = 8'hff
);

    localparam [2:0] ST_WAIT = 0, ST_CAPTURE = 1, ST_SCAN = 2, ST_MEAN = 3, ST_RMS = 4;
    localparam TIMEOUT_WIDTH = TIMEOUT_SAMPLES > 1 ? $clog2(TIMEOUT_SAMPLES) : 1;
    localparam integer TIMEOUT_LAST = TIMEOUT_SAMPLES > 1 ? TIMEOUT_SAMPLES - 1 : 0;

    // 每组保存原始样点和、平方和及两端极值，涵盖触发前四格及触发起十格。
    reg [63:0] ram [0:1023];
    reg [63:0] ram_q = 0;
    reg shown_bank = 0;
    reg [1:0] display_state = 0;
    reg fresh_frame = 0, swap_d = 0;
    reg [8:0] shown_start = 0;

    reg [2:0] state = ST_WAIT;
    reg [2:0] frame_timebase = 0;
    reg [8:0] write_addr = 0, record_start = 0, scan_addr = 0;
    reg [6:0] history_count = 0, group_count = 0;
    reg [7:0] post_left = 0;
    reg scan_valid = 0, scan_last = 0;
    reg [TIMEOUT_WIDTH-1:0] timeout_count = 0;
    reg armed = 0, captured_triggered = 0;
    reg [9:0] auto_center = 10'd512;
    reg [9:0] group_min = 0, group_max = 0;
    reg [9:0] frame_min = 10'd1023, frame_max = 0;
    reg [16:0] group_sum = 0;
    reg [26:0] group_squares = 0;
    reg [25:0] frame_sum_codes = 0, mean_dividend = 0;
    reg [35:0] frame_squares = 0;
    reg [9:0] frame_mean = 0;
    reg [11:0] frame_period_10us = 0;
    reg [9:0] frame_frequency = 0;
    reg [7:0] frame_duty = 8'hff;
    wire [11:0] measured_period_10us;
    wire [9:0] measured_frequency;
    wire [7:0] measured_duty;
    generate
        if (MEASURE_PERIOD) begin : period_readout
            scope_period #(.ENABLE_DUTY(ENABLE_DUTY)) measure(
                clk, hold, valid, sample, auto_center, measured_period_10us, measured_frequency, measured_duty
            );
        end else begin : no_period_readout
            assign measured_period_10us = 0;
            assign measured_frequency = 0;
            assign measured_duty = 8'hff;
        end
    endgenerate

    reg [6:0] group_size, history_limit;
    reg [7:0] group_total;
    reg [15:0] record_samples;
    always @* begin
        case (timebase)
            3'd0: begin group_size = 1;   group_total = 50;  history_limit = 20;  end
            3'd1: begin group_size = 1;   group_total = 125; history_limit = 50;  end
            3'd2: begin group_size = 1;   group_total = 250; history_limit = 100; end
            3'd3: begin group_size = 2;   group_total = 250; history_limit = 100; end
            3'd4: begin group_size = 5;   group_total = 250; history_limit = 100; end
            3'd5: begin group_size = 10;  group_total = 250; history_limit = 100; end
            3'd6: begin group_size = 50;  group_total = 250; history_limit = 100; end
            default: begin group_size = 100; group_total = 250; history_limit = 100; end
        endcase
        case (timebase)
            3'd0: record_samples = 70;
            3'd1: record_samples = 175;
            3'd2: record_samples = 350;
            3'd3: record_samples = 700;
            3'd4: record_samples = 1750;
            3'd5: record_samples = 3500;
            3'd6: record_samples = 17500;
            default: record_samples = 35000;
        endcase
    end

    wire do_swap = !hold && ready && timebase == frame_timebase && swap && !swap_d;
    wire restart = hold || timebase != frame_timebase || do_swap;
    assign autoset_frame = fresh_frame && !hold && timebase == shown_timebase;
    wire scan_request = !restart && state == ST_SCAN && scan_slot && !(scan_valid && scan_last);
    reg [7:0] read_column, read_offset, column_q = 0;
    always @* begin
        case (shown_timebase)
            3'd0: begin read_column = column / 8'd5; read_offset = x_pos == 0 ? 8'd20 : 8'd10; end
            3'd1: begin read_column = column >> 1;   read_offset = x_pos == 0 ? 8'd50 : 8'd25; end
            default: begin read_column = column;    read_offset = x_pos == 0 ? 8'd100 : 8'd50; end
        endcase
        if (x_pos == 2)
            read_offset = 0;
    end
    // 列换算和地址加法分两拍，均在 TFT 发送下一个像素前完成。
    wire [8:0] read_addr = shown_start + {1'b0, column_q} + {1'b0, read_offset};

    wire at_low = {1'b0, sample} + 11'd4 <= {1'b0, auto_center};
    wire at_high = {1'b0, sample} >= {1'b0, auto_center} + 11'd4;
    wire edge_found = armed && at_high;
    wire history_full = history_count == history_limit;
    wire start_capture = history_full && (edge_found || timeout_count == TIMEOUT_LAST[TIMEOUT_WIDTH-1:0]);
    wire group_done = group_count == group_size - 7'd1;
    wire [9:0] next_group_min = group_count == 0 || sample < group_min ? sample : group_min;
    wire [9:0] next_group_max = group_count == 0 || sample > group_max ? sample : group_max;
    wire [16:0] next_group_sum = {7'd0, sample} + (group_count == 0 ? 17'd0 : group_sum);
    wire [19:0] square = sample * sample;
    wire [26:0] next_group_squares = {7'd0, square} + (group_count == 0 ? 27'd0 : group_squares);
    wire [26:0] mean_difference = {1'b0, mean_dividend} - {11'd0, record_samples};
    wire [25:0] next_frame_sum = frame_sum_codes + {9'd0, ram_q[36:20]};
    wire [9:0] frame_ac_rms;
    wire rms_done;
    generate
        if (ENABLE_AC_RMS) begin : ac_readout
            scope_ac_rms ac_rms(clk, restart, state == ST_MEAN && mean_difference[26],
                                record_samples, frame_mean, frame_sum_codes, mean_dividend[15:0],
                                frame_squares, frame_ac_rms, rms_done);
        end else begin : no_ac_readout
            assign frame_ac_rms = 0;
            assign rms_done = 1;
        end
    endgenerate
    wire [9:0] next_frame_min = ram_q[9:0] < frame_min ? ram_q[9:0] : frame_min;
    wire [9:0] next_frame_max = ram_q[19:10] > frame_max ? ram_q[19:10] : frame_max;
    wire [10:0] frame_sum = {1'b0, next_frame_max} + {1'b0, next_frame_min};

    always @* begin
        shown_valid = display_state != 0;
        envelope = shown_valid ? ram_q[19:0] : 20'd0;
    end

    always @(posedge clk) begin
        swap_d <= swap;
        if (hold || timebase != shown_timebase)
            fresh_frame <= 0;

        // 图区外借用同一个读口扫描后台整条记录，读数覆盖触发前后。
        column_q <= read_column;
        ram_q <= ram[scan_request ? {~shown_bank, scan_addr} : {shown_bank, read_addr}];
        scan_valid <= scan_request;
        if (scan_request) begin
            scan_last <= scan_addr == write_addr;
            scan_addr <= scan_addr + 1'b1;
        end

        if (do_swap) begin
            // 换屏时一起提交 bank、起点和测量值。
            shown_bank <= ~shown_bank;
            display_state <= display_state == 2'b01 ? 2'b10 : 2'b01;
            shown_start <= record_start;
            shown_timebase <= frame_timebase;
            shown_min <= frame_min;
            shown_max <= frame_max;
            shown_mean <= frame_mean;
            shown_ac_rms <= frame_ac_rms;
            shown_triggered <= captured_triggered;
            shown_period_10us <= frame_period_10us;
            shown_frequency <= frame_frequency;
            shown_duty <= frame_duty;
            fresh_frame <= 1;
        end

        if (restart) begin
            state <= ST_WAIT;
            frame_timebase <= timebase;
            ready <= 0;
            write_addr <= 0;
            history_count <= 0;
            timeout_count <= 0;
            armed <= 0;
            group_count <= 0;
        end else if (!ready) begin
            if (state == ST_SCAN) begin
                if (scan_valid) begin
                    frame_min <= next_frame_min;
                    frame_max <= next_frame_max;
                    frame_sum_codes <= next_frame_sum;
                    frame_squares <= frame_squares + {9'd0, ram_q[63:37]};
                    if (scan_last) begin
                        auto_center <= frame_sum[10:1];
                        mean_dividend <= next_frame_sum + {11'd0, record_samples[15:1]};
                        state <= ST_MEAN;
                    end
                end
            end else if (state == ST_MEAN) begin
                // 每拍减掉一个记录长度，最多 1023 拍得到舍入后的平均码。
                if (mean_difference[26]) begin
                    if (ENABLE_AC_RMS) state <= ST_RMS;
                    else ready <= 1;
                end else begin
                    mean_dividend <= mean_difference[25:0];
                    frame_mean <= frame_mean + 1'b1;
                end
            end else if (state == ST_RMS) begin
                ready <= rms_done;
            end else if (valid) begin
                group_squares <= next_group_squares;
                group_sum <= next_group_sum;
                group_min <= next_group_min;
                group_max <= next_group_max;
                group_count <= group_done ? 7'd0 : group_count + 1'b1;
                if (group_done)
                    ram[{~shown_bank, write_addr}] <= {next_group_squares, next_group_sum, next_group_max, next_group_min};

                if (state == ST_WAIT) begin
                    armed <= at_low || (armed && !at_high);
                    if (group_done && !history_full)
                        history_count <= history_count + 1'b1;
                    if (history_full)
                        timeout_count <= timeout_count + 1'b1;
                    if (start_capture) begin
                        // 边沿落入当前组，保留完整组，触发位置的误差小于一组。
                        captured_triggered <= edge_found;
                        record_start <= write_addr - {2'b0, history_limit};
                        post_left <= group_total - {7'b0, group_done};
                        state <= ST_CAPTURE;
                    end
                end else if (group_done)
                    post_left <= post_left - 1'b1;

                if (group_done) begin
                    if (state == ST_CAPTURE && post_left == 1) begin
                        state <= ST_SCAN;
                        scan_addr <= record_start;
                        frame_min <= 10'd1023;
                        frame_max <= 0;
                        frame_sum_codes <= 0;
                        frame_squares <= 0;
                        frame_mean <= 0;
                        frame_period_10us <= measured_period_10us;
                        frame_frequency <= measured_frequency;
                        frame_duty <= measured_duty;
                    end else
                        write_addr <= write_addr + 1'b1;
                end
            end
        end
    end
endmodule
