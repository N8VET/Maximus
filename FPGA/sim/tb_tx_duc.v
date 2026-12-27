// End-to-end self-checking testbench for Maximus MKII 61.44 MHz TX DUC + I2S TX
// Tests:
//   1. Hard TX safety interlock (all 5 conditions, 1024-cycle wakeup, immediate drop).
//   2. Full-duplex I2S +10 kHz complex tone (LO=7.040 MHz -> USB 7.050 MHz) + FFT dump.
//   3. TX_GAIN scaling (0xFFFF, 0x7FFF -> -6 dB, 0x0000 -> exact zero & sleep).
//   4. Internal +1 kHz test tone (fixed -20 dBFS even with TX_GAIN=0, and TX_GAIN-scaled).
//   5. Passband flatness sweep across +1, +10, +20, +30, +38, +40 kHz.
`timescale 1ns/1ps
module tb_tx_duc;
    localparam real FS      = 61440000.0;
    localparam real FS_BB   = 96000.0;
    localparam real PI      = 3.14159265358979323846;

    // 7.040 MHz NCO word = round(7.04e6 * 2^32 / 61.44e6) = 492131669 = 32'h1D555555
    localparam [31:0] FREQ_7040 = 32'h1D555555;

    reg clk   = 1'b0;
    reg rst_n = 1'b0;
    always #8.138 clk = ~clk;

    reg        clk_ok          = 1'b1;
    reg        tx_en_sync      = 1'b0;
    reg        sw_tx_en        = 1'b0;
    reg        dac_sleep_force = 1'b0;
    reg        tone_en         = 1'b0;
    reg        tone_use_gain   = 1'b0;
    reg [31:0] tx_freq         = FREQ_7040;
    reg [15:0] tx_gain         = 16'd0;

    wire       i2s_bck, i2s_lrck, i2s_rx_sd, i2s_running;
    reg        i2s_tx_sd = 1'b0;
    wire       i2s_tx_valid;
    wire signed [15:0] i2s_tx_i, i2s_tx_q;

    wire signed [13:0] dac_data;
    wire               dac_sleep;
    wire               tx_active;

    i2s_master u_i2s (
        .clk         (clk),
        .rst_n       (rst_n),
        .rx_valid    (1'b0),
        .rx_i        (16'sd0),
        .rx_q        (16'sd0),
        .tx_valid    (i2s_tx_valid),
        .tx_i        (i2s_tx_i),
        .tx_q        (i2s_tx_q),
        .i2s_bck     (i2s_bck),
        .i2s_lrck    (i2s_lrck),
        .i2s_rx_sd   (i2s_rx_sd),
        .i2s_tx_sd   (i2s_tx_sd),
        .i2s_running (i2s_running)
    );

    tx_duc #(.WAKEUP_CYCLES(11'd1024)) dut (
        .clk             (clk),
        .rst_n           (rst_n),
        .clk_ok          (clk_ok),
        .tx_en_sync      (tx_en_sync),
        .sw_tx_en        (sw_tx_en),
        .dac_sleep_force (dac_sleep_force),
        .tone_en         (tone_en),
        .tone_use_gain   (tone_use_gain),
        .tx_freq         (tx_freq),
        .tx_gain         (tx_gain),
        .i2s_tx_valid    (i2s_tx_valid),
        .i2s_tx_i        (i2s_tx_i),
        .i2s_tx_q        (i2s_tx_q),
        .dac_data        (dac_data),
        .dac_sleep       (dac_sleep),
        .tx_active       (tx_active)
    );

    // Philips I2S slave transmitter driving a programmable complex baseband tone at 96 kHz
    real    bb_freq_hz  = 10000.0;
    real    bb_amp      = 32767.0;
    real    bb_phase    = 0.0;
    integer s_bit_pos   = 0;
    reg     s_prev_lrck = 1'b1;
    reg [31:0] s_word   = 32'd0;
    reg signed [15:0] cur_i = 16'sd0;
    reg signed [15:0] cur_q = 16'sd0;

    always @(negedge i2s_bck) begin
        if (rst_n && i2s_running) begin
            #12;
            if (i2s_lrck !== s_prev_lrck) begin
                i2s_tx_sd = 1'b0; // Philips 1-BCK delay
                if (i2s_lrck === 1'b0) begin
                    cur_i = $rtoi($floor(bb_amp * $cos(bb_phase) + 0.5));
                    cur_q = $rtoi($floor(bb_amp * $sin(bb_phase) + 0.5));
                    bb_phase = bb_phase + 2.0 * PI * bb_freq_hz / FS_BB;
                    if (bb_phase >= 2.0 * PI) bb_phase = bb_phase - 2.0 * PI;
                    s_word = {cur_i, 16'h0000};
                end else begin
                    s_word = {cur_q, 16'h0000};
                end
                s_bit_pos = 0;
                s_prev_lrck = i2s_lrck;
            end else begin
                if (s_bit_pos < 32) begin
                    i2s_tx_sd = s_word[31 - s_bit_pos];
                    s_bit_pos = s_bit_pos + 1;
                end else begin
                    i2s_tx_sd = 1'b0;
                end
            end
        end
    end

    integer errors = 0;
    integer checks = 0;
    integer k, fd;
    real    rms_acc;
    integer peak_abs;
    real    rms_full, rms_half, rms_tone_fix, rms_tone_full;
    real    sweep_rms [0:5];
    real    sweep_freqs [0:5];
    integer si;

    task check_bit;
        input actual;
        input expected;
        input [8*48-1:0] msg;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                $display("FAIL: %0s (got %b, exp %b) at %0t", msg, actual, expected, $time);
                errors = errors + 1;
            end
        end
    endtask

    task measure_dac;
        input integer settle_clks;
        input integer meas_clks;
        output real rms_out;
        output integer peak_out;
        integer n;
        integer v;
        real sum_sq;
        begin
            repeat (settle_clks) @(posedge clk);
            sum_sq   = 0.0;
            peak_out = 0;
            for (n = 0; n < meas_clks; n = n + 1) begin
                @(posedge clk); // AD9744 latches on rising edge of CLK_DAC
                v = dac_data;
                sum_sq = sum_sq + (1.0 * v * v);
                if (v < 0) v = -v;
                if (v > peak_out) peak_out = v;
            end
            rms_out = $sqrt(sum_sq / meas_clks);
        end
    endtask

    initial begin
        sweep_freqs[0] =  1000.0;
        sweep_freqs[1] = 10000.0;
        sweep_freqs[2] = 20000.0;
        sweep_freqs[3] = 30000.0;
        sweep_freqs[4] = 38000.0;
        sweep_freqs[5] = 40000.0;

        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (20) @(posedge clk);

        // =====================================================================
        // TEST 1: Hard TX Safety Interlock
        // =====================================================================
        check_bit(dac_sleep, 1'b1, "Default dac_sleep=1");
        check_bit(tx_active, 1'b0, "Default tx_active=0");
        check_bit(dac_data == 14'sd0, 1'b1, "Default dac_data=0");

        // tx_en=0, sw_tx_en=1, tx_gain=0xFFFF -> must remain asleep
        sw_tx_en = 1'b1; tx_gain = 16'hFFFF; tx_en_sync = 1'b0;
        repeat (20) @(posedge clk);
        check_bit(dac_sleep, 1'b1, "tx_en=0 keeps dac_sleep=1");
        check_bit(tx_active, 1'b0, "tx_en=0 keeps tx_active=0");
        check_bit(dac_data == 14'sd0, 1'b1, "tx_en=0 keeps dac_data=0");

        // tx_en=1, sw_tx_en=0 -> must remain asleep
        sw_tx_en = 1'b0; tx_en_sync = 1'b1;
        repeat (20) @(posedge clk);
        check_bit(dac_sleep, 1'b1, "sw_tx_en=0 keeps dac_sleep=1");
        check_bit(tx_active, 1'b0, "sw_tx_en=0 keeps tx_active=0");

        // tx_en=1, sw_tx_en=1, tx_gain=0 -> must remain asleep
        sw_tx_en = 1'b1; tx_gain = 16'd0;
        repeat (20) @(posedge clk);
        check_bit(dac_sleep, 1'b1, "tx_gain=0 keeps dac_sleep=1");
        check_bit(tx_active, 1'b0, "tx_gain=0 keeps tx_active=0");

        // tx_en=1, sw_tx_en=1, tx_gain=0xFFFF, clk_ok=0 -> must remain asleep
        tx_gain = 16'hFFFF; clk_ok = 1'b0;
        repeat (20) @(posedge clk);
        check_bit(dac_sleep, 1'b1, "clk_ok=0 keeps dac_sleep=1");
        check_bit(tx_active, 1'b0, "clk_ok=0 keeps tx_active=0");

        // tx_en=1, sw_tx_en=1, tx_gain=0xFFFF, clk_ok=1, dac_sleep_force=1 -> must remain asleep
        clk_ok = 1'b1; dac_sleep_force = 1'b1;
        repeat (20) @(posedge clk);
        check_bit(dac_sleep, 1'b1, "CONTROL[3]=1 keeps dac_sleep=1");
        check_bit(tx_active, 1'b0, "CONTROL[3]=1 keeps tx_active=0");

        // Release dac_sleep_force -> verify exact 1024-cycle wakeup sequence!
        dac_sleep_force = 1'b0;
        @(posedge clk); // S_IDLE -> S_WAKEUP
        @(posedge clk); // dac_sleep goes 0
        check_bit(dac_sleep, 1'b0, "Wakeup clears dac_sleep immediately");
        check_bit(tx_active, 1'b0, "Wakeup holds tx_active=0 initially");
        check_bit(dac_data == 14'sd0, 1'b1, "Wakeup holds dac_data=0");
        repeat (1020) @(posedge clk);
        check_bit(tx_active, 1'b0, "tx_active still 0 before 1024 clocks");
        check_bit(dac_data == 14'sd0, 1'b1, "dac_data still 0 before 1024 clocks");
        repeat (10) @(posedge clk);
        check_bit(tx_active, 1'b1, "tx_active=1 after 1024 clocks");
        $display("PASS: Interlock & 1024-cycle DAC wakeup verified.");

        // =====================================================================
        // TEST 2: Full-duplex I2S +10 kHz complex tone (LO=7.040 MHz -> 7.050 MHz USB)
        // =====================================================================
        // Wait 60 baseband samples (38400 clocks) for FIR (32-sample) + CIC to settle completely
        repeat (40000) @(posedge clk);

        // Dump 131072 samples at 61.44 MHz (2.133 ms) for high-res Python FFT
        fd = $fopen("/workspace/maximus-tx-duc/tx_10k_fft.txt", "w");
        rms_acc  = 0.0;
        peak_abs = 0;
        for (k = 0; k < 131072; k = k + 1) begin
            @(posedge clk); // AD9744 latches on rising edge
            $fwrite(fd, "%0d\n", dac_data);
            rms_acc = rms_acc + (1.0 * dac_data * dac_data);
            if (dac_data > peak_abs) peak_abs = dac_data;
            if (-dac_data > peak_abs) peak_abs = -dac_data;
        end
        $fclose(fd);
        rms_full = $sqrt(rms_acc / 131072.0);
        $display("I2S +10 kHz full-scale (0xFFFF): peak=%0d, rms=%.2f (ideal peak=8191, rms=%.2f)",
                 peak_abs, rms_full, 8191.75 / $sqrt(2.0));
        if (peak_abs < 8150 || peak_abs > 8191) begin
            $display("FAIL: Full-scale peak %0d out of range [8150..8191]", peak_abs);
            errors = errors + 1;
        end
        checks = checks + 1;

        // Mid-transmission hardware TX_EN drop -> immediate mute & sleep!
        tx_en_sync = 1'b0;
        repeat (3) @(posedge clk);
        check_bit(dac_sleep, 1'b1, "Mid-TX drop tx_en -> dac_sleep=1");
        check_bit(tx_active, 1'b0, "Mid-TX drop tx_en -> tx_active=0");
        check_bit(dac_data == 14'sd0, 1'b1, "Mid-TX drop tx_en -> dac_data=0");
        $display("PASS: Mid-TX hardware TX_EN drop muted DAC immediately.");

        // =====================================================================
        // TEST 3: TX_GAIN = 0x7FFF (-6.02 dB)
        // =====================================================================
        tx_gain = 16'h7FFF;
        tx_en_sync = 1'b1;
        measure_dac(42000, 32768, rms_half, peak_abs);
        $display("TX_GAIN=0x7FFF: peak=%0d, rms=%.2f (ratio=%.3f dB, ideal=-6.021 dB)",
                 peak_abs, rms_half, 20.0 * $log10(rms_half / rms_full));
        if (20.0 * $log10(rms_half / rms_full) > -5.95 || 20.0 * $log10(rms_half / rms_full) < -6.10) begin
            $display("FAIL: TX_GAIN=0x7FFF gain error out of tolerance");
            errors = errors + 1;
        end
        checks = checks + 1;

        // =====================================================================
        // TEST 4: Internal +1 kHz Test Tone (fixed -20 dBFS with TX_GAIN=0, and full-scale)
        // =====================================================================
        tx_gain = 16'd0;
        tone_en = 1'b1;
        tone_use_gain = 1'b0; // fixed -20 dBFS even with TX_GAIN=0
        measure_dac(42000, 61440, rms_tone_fix, peak_abs);
        check_bit(tx_active, 1'b1, "Fixed -20 dBFS tone active with TX_GAIN=0");
        $display("Internal +1 kHz tone (fixed -20 dBFS): peak=%0d, rms=%.2f (%.2f dBFS, ideal=-20.00 dBFS)",
                 peak_abs, rms_tone_fix, 20.0 * $log10(rms_tone_fix / rms_full));
        if (peak_abs < 810 || peak_abs > 830) begin
            $display("FAIL: Fixed -20 dBFS tone peak %0d out of range [810..830]", peak_abs);
            errors = errors + 1;
        end
        checks = checks + 1;

        // Dump 65536 samples of fixed test tone for frequency check (7.041 MHz)
        fd = $fopen("/workspace/maximus-tx-duc/tx_tone1k_fft.txt", "w");
        for (k = 0; k < 65536; k = k + 1) begin
            @(posedge clk);
            $fwrite(fd, "%0d\n", dac_data);
        end
        $fclose(fd);

        // Gain-scaled internal +1 kHz tone (CONTROL[5]=1, TX_GAIN=0xFFFF)
        tone_use_gain = 1'b1;
        tx_gain = 16'hFFFF;
        measure_dac(42000, 61440, rms_tone_full, peak_abs);
        $display("Internal +1 kHz tone (TX_GAIN=0xFFFF): peak=%0d, rms=%.2f (%.3f dB vs I2S full)",
                 peak_abs, rms_tone_full, 20.0 * $log10(rms_tone_full / rms_full));
        if (peak_abs < 8150 || peak_abs > 8191) begin
            $display("FAIL: Full-scale test tone peak %0d out of range", peak_abs);
            errors = errors + 1;
        end
        checks = checks + 1;

        // =====================================================================
        // TEST 5: Passband Flatness Sweep (+1, +10, +20, +30, +38, +40 kHz)
        // =====================================================================
        tone_en = 1'b0;
        tx_gain = 16'hFFFF;
        for (si = 0; si < 6; si = si + 1) begin
            bb_freq_hz = sweep_freqs[si];
            bb_phase   = 0.0;
            measure_dac(42000, 32768, sweep_rms[si], peak_abs);
            $display("Passband %5.0f Hz: peak=%0d, rms=%.2f, rel=%.4f dB",
                     sweep_freqs[si], peak_abs, sweep_rms[si],
                     20.0 * $log10(sweep_rms[si] / sweep_rms[0]));
            if (20.0 * $log10(sweep_rms[si] / sweep_rms[0]) > 0.05 ||
                20.0 * $log10(sweep_rms[si] / sweep_rms[0]) < -0.05) begin
                $display("FAIL: Passband flatness exceeded +/-0.05 dB at %.0f Hz", sweep_freqs[si]);
                errors = errors + 1;
            end
            checks = checks + 1;
        end

        if (errors == 0)
            $display("ALL PASS: tb_tx_duc (%0d checks, 0 errors)", checks);
        else
            $display("FAILED: tb_tx_duc (%0d errors)", errors);
        $finish;
    end
endmodule
