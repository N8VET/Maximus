// Self-checking testbench for src/i2s_master.v
// iverilog -g2005 -Wall -s tb_i2s_master -o tb_i2s_master.vvp ../src/i2s_master.v tb_i2s_master.v
// vvp tb_i2s_master.vvp
`timescale 1ns/1ps
module tb_i2s_master;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg rx_valid = 1'b0;
    reg signed [15:0] rx_i = 16'sd0;
    reg signed [15:0] rx_q = 16'sd0;

    wire bck, lrck, rx_sd, running;

    // 61.44 MHz clock (period 16.276 ns)
    always #8.138 clk = ~clk;

    i2s_master dut (
        .clk         (clk),
        .rst_n       (rst_n),
        .rx_valid    (rx_valid),
        .rx_i        (rx_i),
        .rx_q        (rx_q),
        .i2s_bck     (bck),
        .i2s_lrck    (lrck),
        .i2s_rx_sd   (rx_sd),
        .i2s_running (running)
    );

    integer errors = 0;
    integer checks = 0;

    // Verify BCK timing (5 clocks low, 5 clocks high) and glitch-free LRCK/SD
    reg prev_bck = 1'b0;
    reg prev_lrck = 1'b0;
    reg prev_sd = 1'b0;
    integer bck_high_cnt = 0;
    integer bck_low_cnt = 0;
    integer lrck_bck_cnt = 0;
    integer started = 0;

    always @(posedge clk) begin
        if (rst_n && running) begin
            // LRCK and SD must only change on falling edge of BCK (prev_bck==1 && bck==0)
            if (started) begin
                if ((lrck !== prev_lrck) && !(prev_bck === 1'b1 && bck === 1'b0)) begin
                    $display("FAIL: LRCK changed outside BCK falling edge at %t", $time);
                    errors = errors + 1;
                end
                if ((rx_sd !== prev_sd) && !(prev_bck === 1'b1 && bck === 1'b0)) begin
                    $display("FAIL: RX_SD changed outside BCK falling edge at %t", $time);
                    errors = errors + 1;
                end
            end

            if (bck) begin
                if (!prev_bck && started) begin
                    if (bck_low_cnt !== 5) begin
                        $display("FAIL: BCK low cycles = %0d (expected 5)", bck_low_cnt);
                        errors = errors + 1;
                    end
                    checks = checks + 1;
                    bck_low_cnt = 0;
                end
                bck_high_cnt = bck_high_cnt + 1;
            end else begin
                if (prev_bck && started) begin
                    if (bck_high_cnt !== 5) begin
                        $display("FAIL: BCK high cycles = %0d (expected 5)", bck_high_cnt);
                        errors = errors + 1;
                    end
                    checks = checks + 1;
                    bck_high_cnt = 0;
                end
                bck_low_cnt = bck_low_cnt + 1;
            end

            if (bck && !prev_bck && !started) begin
                started = 1;
                bck_low_cnt = 0;
            end
        end
        prev_bck  <= bck;
        prev_lrck <= lrck;
        prev_sd   <= rx_sd;
    end

    // Independent Philips I2S slave receiver (samples on rising edge of BCK)
    reg        rx_prev_lrck = 1'b1;
    integer    slot_bit = 0;
    reg [31:0] left_shift = 32'd0;
    reg [31:0] right_shift = 32'd0;
    reg [15:0] got_i = 16'd0;
    reg [15:0] got_q = 16'd0;
    integer    frames_rx = 0;

    // Expected test vectors
    reg [15:0] exp_i [0:7];
    reg [15:0] exp_q [0:7];

    always @(posedge bck) begin
        if (rst_n && running) begin
            if (lrck !== rx_prev_lrck) begin
                // First rising edge after LRCK edge: Philips 1-BCK offset (LSB of previous slot)
                if (lrck === 1'b0 && frames_rx > 0) begin
                    // Finished previous Right slot (bits 1..31 already captured, bit 32 is current rx_sd)
                    right_shift = {right_shift[30:0], rx_sd};
                    got_q = right_shift[31:16];
                    if (right_shift[15:0] !== 16'h0000) begin
                        $display("FAIL frame %0d: Right lower 16 bits = %04h (expected 0000)", frames_rx-1, right_shift[15:0]);
                        errors = errors + 1;
                    end
                    if (got_i !== exp_i[frames_rx-1] || got_q !== exp_q[frames_rx-1]) begin
                        $display("FAIL frame %0d: got I=%04h Q=%04h, expected I=%04h Q=%04h",
                                 frames_rx-1, got_i, got_q, exp_i[frames_rx-1], exp_q[frames_rx-1]);
                        errors = errors + 1;
                    end else begin
                        $display("PASS frame %0d: I=%04h Q=%04h", frames_rx-1, got_i, got_q);
                    end
                    checks = checks + 2;
                end else if (lrck === 1'b1) begin
                    // Finished Left slot (bits 1..31 already captured, bit 32 is current rx_sd)
                    left_shift = {left_shift[30:0], rx_sd};
                    got_i = left_shift[31:16];
                    if (left_shift[15:0] !== 16'h0000) begin
                        $display("FAIL frame %0d: Left lower 16 bits = %04h (expected 0000)", frames_rx, left_shift[15:0]);
                        errors = errors + 1;
                    end
                    checks = checks + 1;
                    frames_rx = frames_rx + 1;
                end

                if (slot_bit !== 0 && slot_bit !== 32) begin
                    $display("FAIL: LRCK half-period was %0d BCK cycles (expected 32)", slot_bit);
                    errors = errors + 1;
                end
                slot_bit = 1;
            end else begin
                if (lrck === 1'b0)
                    left_shift  = {left_shift[30:0], rx_sd};
                else
                    right_shift = {right_shift[30:0], rx_sd};
                slot_bit = slot_bit + 1;
            end
            rx_prev_lrck <= lrck;
        end
    end

    integer f;
    initial begin
        exp_i[0] = 16'h0000; exp_q[0] = 16'h0000; // initial frame before first rx_valid
        exp_i[1] = 16'h7FFF; exp_q[1] = 16'h8000;
        exp_i[2] = 16'hA55A; exp_q[2] = 16'h5AA5;
        exp_i[3] = 16'h1234; exp_q[3] = 16'hFEDC;
        exp_i[4] = 16'hFFFF; exp_q[4] = 16'h0001;
        exp_i[5] = 16'h4000; exp_q[5] = 16'hC000;

        repeat (10) @(posedge clk);
        rst_n = 1'b1;

        // Feed one new (I, Q) pair every 640 clocks (mid-frame, clock 200)
        for (f = 1; f <= 5; f = f + 1) begin
            repeat (200) @(posedge clk);
            rx_i     <= exp_i[f];
            rx_q     <= exp_q[f];
            rx_valid <= 1'b1;
            @(posedge clk);
            rx_valid <= 1'b0;
            repeat (439) @(posedge clk);
        end

        // Wait 2 more frames to finish receiving frame 5
        repeat (1280) @(posedge clk);

        if (frames_rx < 6) begin
            $display("FAIL: only received %0d frames", frames_rx);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("ALL PASS: tb_i2s_master (%0d checks, 0 errors)", checks);
        else
            $display("FAILED: tb_i2s_master (%0d errors)", errors);
        $finish;
    end
endmodule
