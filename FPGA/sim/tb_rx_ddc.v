// Self-checking end-to-end testbench for Maximus MKII RX DDC chain
// Tests: adc_cdc_fifo (mesochronous phase offset) -> cordic_mixer -> cic_decim
//        -> rx_fir_decim4 -> rx_ddc (RX_SHIFT + saturation + rx_enable) -> i2s_master.
`timescale 1ns/1ps
module tb_rx_ddc;
    localparam real FS     = 61440000.0;
    localparam real TWO_PI = 6.283185307179586;

    // Two 61.44 MHz clocks with arbitrary fixed phase offset (5.0 ns skew)
    reg clk_fpga   = 1'b0;
    reg adc_clkout = 1'b0;
    always #8.138 clk_fpga = ~clk_fpga;
    initial begin
        #5.0;
        forever #8.138 adc_clkout = ~adc_clkout;
    end

    reg rst_n     = 1'b0;
    reg clk_ok    = 1'b0;
    reg [31:0] rx_freq  = 32'd0;
    reg [4:0]  rx_shift = 5'd0;
    reg        rx_enable = 1'b1;

    // Stimulus generator in adc_clkout domain
    integer mode = 0;       // 0 = DC, 1 = sine tone
    real    dc_val   = 0.0;
    real    tone_f   = 0.0;
    real    tone_amp = 0.0;
    integer sample_n = 0;
    reg signed [13:0] adc_data = 14'sd0;
    reg               adc_ovr  = 1'b0;

    real v_real;
    integer v_int;
    always @(posedge adc_clkout) begin
        if (mode == 0) begin
            v_int = dc_val;
        end else begin
            v_real = tone_amp * $cos(TWO_PI * tone_f * sample_n / FS);
            v_int = (v_real >= 0.0) ? $rtoi(v_real + 0.5) : -$rtoi(-v_real + 0.5);
        end
        if (v_int > 8191)       adc_data <= 14'sd8191;
        else if (v_int < -8192) adc_data <= -14'sd8192;
        else                    adc_data <= v_int[13:0];
        sample_n = sample_n + 1;
    end

    // DUT: adc_cdc_fifo -> rx_ddc -> i2s_master
    wire [14:0] fifo_data;
    wire        fifo_valid;
    adc_cdc_fifo u_cdc (
        .wr_clk   (adc_clkout),
        .wr_data  ({adc_ovr, adc_data}),
        .rd_clk   (clk_fpga),
        .rst_n    (rst_n),
        .clk_ok   (clk_ok),
        .rd_data  (fifo_data),
        .rd_valid (fifo_valid)
    );

    wire               rx_valid;
    wire signed [15:0] rx_i, rx_q;
    rx_ddc u_ddc (
        .clk       (clk_fpga),
        .rst_n     (rst_n),
        .adc_valid (fifo_valid),
        .adc_data  (fifo_data[13:0]),
        .rx_freq   (rx_freq),
        .rx_shift  (rx_shift),
        .rx_enable (rx_enable),
        .out_valid (rx_valid),
        .out_i     (rx_i),
        .out_q     (rx_q)
    );

    wire i2s_bck, i2s_lrck, i2s_rx_sd, i2s_running;
    i2s_master u_i2s (
        .clk         (clk_fpga),
        .rst_n       (rst_n),
        .rx_valid    (rx_valid),
        .rx_i        (rx_i),
        .rx_q        (rx_q),
        .i2s_bck     (i2s_bck),
        .i2s_lrck    (i2s_lrck),
        .i2s_rx_sd   (i2s_rx_sd),
        .i2s_tx_sd   (1'b0),
        .i2s_running (i2s_running)
    );

    // Philips I2S receiver to verify end-to-end serial output matches rx_ddc
    reg        i2s_prev_lrck = 1'b1;
    reg [31:0] i2s_l_sr = 32'd0, i2s_r_sr = 32'd0;
    reg signed [15:0] i2s_got_i = 16'sd0, i2s_got_q = 16'sd0;
    reg        i2s_frame_done = 1'b0;
    always @(posedge i2s_bck) begin
        i2s_frame_done <= 1'b0;
        if (rst_n && i2s_running) begin
            if (i2s_lrck !== i2s_prev_lrck) begin
                if (i2s_lrck === 1'b0) begin
                    i2s_r_sr  = {i2s_r_sr[30:0], i2s_rx_sd};
                    i2s_got_q = i2s_r_sr[31:16];
                    i2s_frame_done <= 1'b1;
                end else begin
                    i2s_l_sr  = {i2s_l_sr[30:0], i2s_rx_sd};
                    i2s_got_i = i2s_l_sr[31:16];
                end
            end else begin
                if (i2s_lrck === 1'b0) i2s_l_sr = {i2s_l_sr[30:0], i2s_rx_sd};
                else                   i2s_r_sr = {i2s_r_sr[30:0], i2s_rx_sd};
            end
            i2s_prev_lrck <= i2s_lrck;
        end
    end

    // Helper: wait N 96-kHz output samples
    task wait_samples(input integer n);
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk_fpga);
                while (!rx_valid) @(posedge clk_fpga);
            end
        end
    endtask

    // Helper: measure RMS complex magnitude over N samples after settling
    task measure_tone(input real f_rf, input real amp, input integer settle, input integer n_meas, output real rms_mag, output real peak_i);
        integer k;
        real sum_sq, mi, mq, mag, pk;
        begin
            mode     = 1;
            tone_f   = f_rf;
            tone_amp = amp;
            wait_samples(settle);
            sum_sq = 0.0;
            pk     = 0.0;
            for (k = 0; k < n_meas; k = k + 1) begin
                @(posedge clk_fpga);
                while (!rx_valid) @(posedge clk_fpga);
                mi  = rx_i;
                mq  = rx_q;
                mag = $sqrt(mi*mi + mq*mq);
                sum_sq = sum_sq + (mi*mi + mq*mq);
                if (mi > pk)  pk = mi;
                if (-mi > pk) pk = -mi;
            end
            rms_mag = $sqrt(sum_sq / n_meas);
            peak_i  = pk;
        end
    endtask

    integer errors = 0;
    integer fd, k;
    real rms_m, pk_m, ref_rms, db_val;
    real sweep_freqs [0:5];
    real stop_freqs  [0:2];
    integer saw_pos_sat, saw_neg_sat;
    reg signed [15:0] prev_rx_i, prev_rx_q, prev2_rx_i, prev2_rx_q;
    integer i2s_match_cnt;

    // LO = 7.040 MHz: round(7.04e6 * 2^32 / 61.44e6) = 492,131,669 = 32'h1D555555
    localparam [31:0] LO_7M04 = 32'h1D555555;

    initial begin
        sweep_freqs[0] = 7041000.0; // +1 kHz
        sweep_freqs[1] = 7050000.0; // +10 kHz
        sweep_freqs[2] = 7060000.0; // +20 kHz
        sweep_freqs[3] = 7070000.0; // +30 kHz
        sweep_freqs[4] = 7078000.0; // +38 kHz
        sweep_freqs[5] = 7080000.0; // +40 kHz

        stop_freqs[0]  = 7100000.0; // +60 kHz (FIR stopband)
        stop_freqs[1]  = 7140000.0; // +100 kHz (FIR stopband)
        stop_freqs[2]  = 7414000.0; // +374 kHz = 384 kHz - 10 kHz (CIC alias!)

        repeat (20) @(posedge clk_fpga);
        rst_n  = 1'b1;
        clk_ok = 1'b1;

        // ---------------- TEST 1: DC calibration ----------------
        rx_freq   = 32'd0;
        rx_shift  = 5'd0;
        rx_enable = 1'b1;
        mode      = 0;
        dc_val    = 8191.0;
        wait_samples(45);
        $display("TEST 1a (DC +8191, RX_SHIFT=0): I=%0d Q=%0d (expected +32764, 0)", rx_i, rx_q);
        if (rx_i < 32762 || rx_i > 32766 || rx_q < -2 || rx_q > 2) begin
            $display("FAIL TEST 1a");
            errors = errors + 1;
        end

        dc_val = -8192.0;
        wait_samples(45);
        $display("TEST 1b (DC -8192, RX_SHIFT=0): I=%0d Q=%0d (expected -32768, 0)", rx_i, rx_q);
        if (rx_i < -32768 || rx_i > -32766 || rx_q < -2 || rx_q > 2) begin
            $display("FAIL TEST 1b");
            errors = errors + 1;
        end

        // ---------------- TEST 2: Single RF tone 7.050 MHz (LO 7.040 MHz -> +10 kHz) ----------------
        rx_freq = LO_7M04;
        mode     = 1;
        tone_f   = 7050000.0;
        tone_amp = 8191.0;
        wait_samples(50);

        fd = $fopen("rx_tone_10k.txt", "w");
        i2s_match_cnt = 0;
        for (k = 0; k < 256; k = k + 1) begin
            @(posedge clk_fpga);
            while (!rx_valid) @(posedge clk_fpga);
            $fwrite(fd, "%0d %0d\n", rx_i, rx_q);
            // Check no clipping at RX_SHIFT = 0
            if (rx_i == 16'sd32767 || rx_i == -16'sd32768 || rx_q == 16'sd32767 || rx_q == -16'sd32768) begin
                $display("FAIL TEST 2: clipped at RX_SHIFT=0! I=%0d Q=%0d", rx_i, rx_q);
                errors = errors + 1;
            end
            // End-to-end I2S check against 2-frame pipeline delay (hold + shift)
            if (k >= 2 && ((i2s_got_i == prev_rx_i && i2s_got_q == prev_rx_q) || (i2s_got_i == prev2_rx_i && i2s_got_q == prev2_rx_q)))
                i2s_match_cnt = i2s_match_cnt + 1;
            prev2_rx_i = prev_rx_i;
            prev2_rx_q = prev_rx_q;
            prev_rx_i  = rx_i;
            prev_rx_q  = rx_q;
        end
        $fclose(fd);
        $display("TEST 2: Captured 256 I/Q samples at +10 kHz (I2S frame matches: %0d/254)", i2s_match_cnt);
        if (i2s_match_cnt !== 254) begin
            $display("FAIL TEST 2: I2S end-to-end mismatch (%0d/254)", i2s_match_cnt);
            errors = errors + 1;
        end

        // ---------------- TEST 3: Passband flatness sweep ----------------
        measure_tone(sweep_freqs[0], 8191.0, 45, 48, ref_rms, pk_m);
        $display("TEST 3 Passband sweep (ref @ +1 kHz: RMS=%.2f, peakI=%.1f):", ref_rms, pk_m);
        for (k = 0; k < 6; k = k + 1) begin
            measure_tone(sweep_freqs[k], 8191.0, 45, 48, rms_m, pk_m);
            db_val = 20.0 * $log10(rms_m / ref_rms);
            $display("  f = +%0.0f kHz: RMS=%.2f, rel=%.4f dB", (sweep_freqs[k]-7040000.0)/1000.0, rms_m, db_val);
            if (db_val > 0.25 || db_val < -0.25) begin
                $display("FAIL TEST 3: flatness exceeded +/-0.25 dB");
                errors = errors + 1;
            end
        end

        // ---------------- TEST 4: Stopband & CIC alias rejection ----------------
        // Use RX_SHIFT=6 (+36.12 dB) so sub-LSB stopband leakage is measurable above 16-bit floor.
        rx_shift = 5'd6;
        $display("TEST 4 Stopband & CIC alias rejection (measured at RX_SHIFT=6, adjusted -36.12 dB):");
        for (k = 0; k < 3; k = k + 1) begin
            measure_tone(stop_freqs[k], 8191.0, 45, 48, rms_m, pk_m);
            db_val = (rms_m > 0.0) ? (20.0 * $log10(rms_m / (ref_rms * 64.0))) : -130.0;
            $display("  f = +%0.0f kHz: RMS@shift6=%.3f, true atten=%.2f dB", (stop_freqs[k]-7040000.0)/1000.0, rms_m, db_val);
            if (db_val > -90.0) begin
                $display("FAIL TEST 4: insufficient stopband/alias attenuation");
                errors = errors + 1;
            end
        end
        rx_shift = 5'd0;

        // ---------------- TEST 5: RX_SHIFT gain steps, saturation, and RX mute ----------------
        rx_shift = 5'd0;
        measure_tone(7050000.0, 256.0, 45, 32, ref_rms, pk_m);
        rx_shift = 5'd1;
        measure_tone(7050000.0, 256.0, 5, 32, rms_m, pk_m);
        db_val = 20.0 * $log10(rms_m / ref_rms);
        $display("TEST 5a (RX_SHIFT 0->1): RMS %.2f -> %.2f (%+.3f dB, expected +6.02 dB)", ref_rms, rms_m, db_val);
        if (db_val < 5.9 || db_val > 6.15) begin
            $display("FAIL TEST 5a");
            errors = errors + 1;
        end

        rx_shift = 5'd2;
        measure_tone(7050000.0, 256.0, 5, 32, rms_m, pk_m);
        db_val = 20.0 * $log10(rms_m / ref_rms);
        $display("TEST 5b (RX_SHIFT 0->2): RMS %.2f -> %.2f (%+.3f dB, expected +12.04 dB)", ref_rms, rms_m, db_val);
        if (db_val < 11.9 || db_val > 12.15) begin
            $display("FAIL TEST 5b");
            errors = errors + 1;
        end

        // Saturation test (RX_SHIFT=8 on amp=256 => peak ~131072 -> must saturate cleanly at +/-32767/-32768)
        rx_shift = 5'd8;
        wait_samples(5);
        saw_pos_sat = 0;
        saw_neg_sat = 0;
        for (k = 0; k < 32; k = k + 1) begin
            @(posedge clk_fpga);
            while (!rx_valid) @(posedge clk_fpga);
            if (rx_i == 16'sd32767)  saw_pos_sat = 1;
            if (rx_i == -16'sd32768) saw_neg_sat = 1;
        end
        $display("TEST 5c (Saturation @ RX_SHIFT=8): pos_sat=%0d neg_sat=%0d", saw_pos_sat, saw_neg_sat);
        if (!saw_pos_sat || !saw_neg_sat) begin
            $display("FAIL TEST 5c: expected clean +/- saturation");
            errors = errors + 1;
        end

        // RX mute (CONTROL[0] = 0)
        rx_enable = 1'b0;
        wait_samples(5);
        if (rx_i !== 16'sd0 || rx_q !== 16'sd0 || !i2s_running) begin
            $display("FAIL TEST 5d (RX mute): I=%0d Q=%0d i2s_running=%0d", rx_i, rx_q, i2s_running);
            errors = errors + 1;
        end else begin
            $display("TEST 5d (RX mute): I=0 Q=0, i2s_running=1 PASS");
        end

        if (errors == 0)
            $display("ALL PASS: tb_rx_ddc (0 errors)");
        else
            $display("FAILED: tb_rx_ddc (%0d errors)", errors);
        $finish;
    end
endmodule
