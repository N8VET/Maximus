// tx_duc.v - Complete Maximus MKII 61.44 MHz TX DUC chain + Safe TX Interlock
// Contract: docs/register_map.md ("Safe transmit" & "Mixer conventions").
//
// Chain: I2S / +1 kHz test tone (96 kHz) -> TX_GAIN (16.2 fixed-pt) ->
//        128-tap polyphase FIR (x4 -> 384 kHz) -> 5th-order CIC (x160 -> 61.44 MHz) ->
//        18-stage CORDIC upconverter (I*cos - Q*sin) -> 14-bit signed sat ->
//        falling-edge AD9744 launch register.
module tx_duc #(
    parameter [10:0] WAKEUP_CYCLES = 11'd1024
)(
    input  wire               clk,
    input  wire               rst_n,

    // Safe transmit interlock inputs
    input  wire               clk_ok,
    input  wire               tx_en_sync,       // 2-FF synchronized hardware TX_EN (pin 42)
    input  wire               sw_tx_en,         // CONTROL[1]
    input  wire               dac_sleep_force,  // CONTROL[3]
    input  wire               tone_en,          // CONTROL[4]
    input  wire               tone_use_gain,    // CONTROL[5]

    // Tuning & gain
    input  wire [31:0]        tx_freq,
    input  wire [15:0]        tx_gain,

    // 96 kHz I2S TX baseband input
    input  wire               i2s_tx_valid,
    input  wire signed [15:0] i2s_tx_i,
    input  wire signed [15:0] i2s_tx_q,

    // DAC & status outputs
    output reg  signed [13:0] dac_data  = 14'sd0, // registered on posedge clk for AD9744
    output reg                dac_sleep = 1'b1,   // 1 = DAC asleep (safe default)
    output reg                tx_active = 1'b0    // STATUS[2] & LED3 (pin 98)
);
    wire nco_rst = ~rst_n;

    // -------------------------------------------------------------------------
    // 1. Safe Transmit Interlock State Machine (docs/register_map.md)
    // -------------------------------------------------------------------------
    // TX request is true ONLY when ALL 5 conditions hold:
    //   1. CONTROL[1] (sw_tx_en) == 1
    //   2. Synchronized TX_EN == 1
    //   3. CONTROL[3] (dac_sleep_force) == 0
    //   4. STATUS[0] (clk_ok) == 1
    //   5. TX_GAIN != 0 OR fixed-level test tone (CONTROL[4]==1 && CONTROL[5]==0)
    wire fixed_tone = tone_en && !tone_use_gain;
    wire tx_req     = sw_tx_en && tx_en_sync && !dac_sleep_force && clk_ok &&
                      ((tx_gain != 16'd0) || fixed_tone);

    localparam [1:0] S_IDLE   = 2'd0;
    localparam [1:0] S_WAKEUP = 2'd1;
    localparam [1:0] S_RUN    = 2'd2;

    reg [1:0]  tx_state   = S_IDLE;
    reg [10:0] wakeup_cnt = 11'd0;
    wire       tx_pipe_rst = ~rst_n || (tx_state != S_RUN);

    always @(posedge clk) begin
        if (!rst_n || !tx_req) begin
            tx_state   <= S_IDLE;
            wakeup_cnt <= 11'd0;
            dac_sleep  <= 1'b1;
            tx_active  <= 1'b0;
        end else begin
            case (tx_state)
                S_IDLE: begin
                    tx_state   <= S_WAKEUP;
                    wakeup_cnt <= 11'd0;
                    dac_sleep  <= 1'b0;   // Wake DAC while data is held at zero
                    tx_active  <= 1'b0;
                end
                S_WAKEUP: begin
                    dac_sleep <= 1'b0;
                    if (wakeup_cnt == WAKEUP_CYCLES - 11'd1) begin
                        tx_state  <= S_RUN;
                        tx_active <= 1'b1;
                    end else begin
                        wakeup_cnt <= wakeup_cnt + 11'd1;
                        tx_active  <= 1'b0;
                    end
                end
                S_RUN: begin
                    dac_sleep <= 1'b0;
                    tx_active <= 1'b1;
                end
                default: begin
                    tx_state  <= S_IDLE;
                    dac_sleep <= 1'b1;
                    tx_active <= 1'b0;
                end
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 2. Internal +1 kHz Complex Test Tone (96 samples/cycle at 96 kHz, exact)
    // -------------------------------------------------------------------------
    // Quarter-wave cosine LUT (0..24 => 0..90 deg), amplitude = 32767.
    function signed [15:0] cos_qtr(input [4:0] idx);
        case (idx)
            5'd 0: cos_qtr = 16'sd32767;
            5'd 1: cos_qtr = 16'sd32697;
            5'd 2: cos_qtr = 16'sd32487;
            5'd 3: cos_qtr = 16'sd32137;
            5'd 4: cos_qtr = 16'sd31650;
            5'd 5: cos_qtr = 16'sd31028;
            5'd 6: cos_qtr = 16'sd30273;
            5'd 7: cos_qtr = 16'sd29388;
            5'd 8: cos_qtr = 16'sd28377;
            5'd 9: cos_qtr = 16'sd27245;
            5'd10: cos_qtr = 16'sd25996;
            5'd11: cos_qtr = 16'sd24636;
            5'd12: cos_qtr = 16'sd23170;
            5'd13: cos_qtr = 16'sd21605;
            5'd14: cos_qtr = 16'sd19947;
            5'd15: cos_qtr = 16'sd18204;
            5'd16: cos_qtr = 16'sd16384;
            5'd17: cos_qtr = 16'sd14493;
            5'd18: cos_qtr = 16'sd12539;
            5'd19: cos_qtr = 16'sd10532;
            5'd20: cos_qtr = 16'sd8481;
            5'd21: cos_qtr = 16'sd6393;
            5'd22: cos_qtr = 16'sd4277;
            5'd23: cos_qtr = 16'sd2143;
            default: cos_qtr = 16'sd0;
        endcase
    endfunction

    function signed [15:0] cos96(input [6:0] k);
        reg [6:0] q;
        begin
            if (k < 7'd24) begin
                q     = k;
                cos96 = cos_qtr(q[4:0]);
            end else if (k < 7'd48) begin
                q     = 7'd48 - k;
                cos96 = -cos_qtr(q[4:0]);
            end else if (k < 7'd72) begin
                q     = k - 7'd48;
                cos96 = -cos_qtr(q[4:0]);
            end else begin
                q     = 7'd96 - k;
                cos96 = cos_qtr(q[4:0]);
            end
        end
    endfunction

    reg [6:0] tone_idx = 7'd0;
    wire [6:0] sin_idx = (tone_idx >= 7'd24) ? (tone_idx - 7'd24) : (tone_idx + 7'd72);
    wire signed [15:0] tone_i = cos96(tone_idx);
    wire signed [15:0] tone_q = cos96(sin_idx);

    // -------------------------------------------------------------------------
    // 3. Source Mux & TX_GAIN Scaling at 96 kHz Sample Boundary
    // -------------------------------------------------------------------------
    // Output is 18-bit signed (16.2 fixed-point, i.e., scaled_sample * 4) so low
    // TX_GAIN settings retain +12 dB extra precision before interpolation.
    // Fixed -20 dBFS tone uses eff_gain = 6553 -> 32767 * 6554 / 65536 = 3277.
    wire signed [15:0] src_i    = tone_en ? tone_i : i2s_tx_i;
    wire signed [15:0] src_q    = tone_en ? tone_q : i2s_tx_q;
    wire [15:0]        eff_gain = fixed_tone ? 16'd6553 : tx_gain;
    wire [16:0]        gain_p1  = (eff_gain == 16'd0) ? 17'd0 : ({1'b0, eff_gain} + 17'd1);

    reg               g_s1_valid = 1'b0;
    reg signed [15:0] g_s1_i     = 16'sd0;
    reg signed [15:0] g_s1_q     = 16'sd0;
    reg signed [17:0] g_s1_mult  = 18'sd0;  // signed positive 0..65536

    reg               g_s2_valid = 1'b0;
    reg signed [33:0] g_s2_pi    = 34'sd0;
    reg signed [33:0] g_s2_pq    = 34'sd0;

    reg               fir_in_valid = 1'b0;
    reg signed [17:0] fir_in_i     = 18'sd0;
    reg signed [17:0] fir_in_q     = 18'sd0;

    wire signed [33:0] g_rnd_i = (g_s2_pi + 34'sd8192) >>> 14;
    wire signed [33:0] g_rnd_q = (g_s2_pq + 34'sd8192) >>> 14;

    always @(posedge clk) begin
        if (tx_pipe_rst) begin
            tone_idx     <= 7'd0;
            g_s1_valid   <= 1'b0;
            g_s1_i       <= 16'sd0;
            g_s1_q       <= 16'sd0;
            g_s1_mult    <= 18'sd0;
            g_s2_valid   <= 1'b0;
            g_s2_pi      <= 34'sd0;
            g_s2_pq      <= 34'sd0;
            fir_in_valid <= 1'b0;
            fir_in_i     <= 18'sd0;
            fir_in_q     <= 18'sd0;
        end else begin
            // Stage 1: latch sample & gain coherently at 96 kHz boundary
            g_s1_valid <= i2s_tx_valid;
            if (i2s_tx_valid) begin
                g_s1_i    <= src_i;
                g_s1_q    <= src_q;
                g_s1_mult <= {1'b0, gain_p1};
                if (tone_idx == 7'd95)
                    tone_idx <= 7'd0;
                else
                    tone_idx <= tone_idx + 7'd1;
            end

            // Stage 2: 16x18 signed multiply
            g_s2_valid <= g_s1_valid;
            if (g_s1_valid) begin
                g_s2_pi <= g_s1_i * g_s1_mult;
                g_s2_pq <= g_s1_q * g_s1_mult;
            end

            // Stage 3: round to 18-bit signed (16.2 fixed-point)
            fir_in_valid <= g_s2_valid;
            if (g_s2_valid) begin
                fir_in_i <= g_rnd_i[17:0];
                fir_in_q <= g_rnd_q[17:0];
            end
        end
    end

    // -------------------------------------------------------------------------
    // 4. Polyphase Compensating + Anti-Imaging FIR x4 (96 kHz -> 384 kHz)
    // -------------------------------------------------------------------------
    wire               fir_out_valid;
    wire signed [19:0] fir_out_i;
    wire signed [19:0] fir_out_q;

    tx_fir_interp4 u_tx_fir (
        .clk       (clk),
        .rst       (tx_pipe_rst),
        .in_valid  (fir_in_valid),
        .in_i      (fir_in_i),
        .in_q      (fir_in_q),
        .out_valid (fir_out_valid),
        .out_i     (fir_out_i),
        .out_q     (fir_out_q)
    );

    // -------------------------------------------------------------------------
    // 5. Dual-Channel 5th-Order CIC Interpolator x160 (384 kHz -> 61.44 MHz)
    // -------------------------------------------------------------------------
    wire signed [19:0] cic_out_i;
    wire signed [19:0] cic_out_q;

    cic_interp #(.W_IN(20), .W_OUT(20), .SHIFT(30)) u_tx_cic_i (
        .clk      (clk),
        .rst      (tx_pipe_rst),
        .in_valid (fir_out_valid),
        .in_data  (fir_out_i),
        .out_data (cic_out_i)
    );

    cic_interp #(.W_IN(20), .W_OUT(20), .SHIFT(30)) u_tx_cic_q (
        .clk      (clk),
        .rst      (tx_pipe_rst),
        .in_valid (fir_out_valid),
        .in_data  (fir_out_q),
        .out_data (cic_out_q)
    );

    // -------------------------------------------------------------------------
    // 6. TX NCO + 18-Stage CORDIC Upconverter (I*cos - Q*sin)
    // -------------------------------------------------------------------------
    wire signed [21:0] rf_22;

    cordic_upconv #(
        .IN_W   (20),
        .W      (22),
        .PH_W   (32),
        .STAGES (18)
    ) u_tx_upconv (
        .clk       (clk),
        .nco_rst   (nco_rst),
        .pipe_rst  (tx_pipe_rst),
        .freq_word (tx_freq),
        .i_in      (cic_out_i),
        .q_in      (cic_out_q),
        .rf_out    (rf_22)
    );

    // -------------------------------------------------------------------------
    // 7. 14-Bit Signed Round, Saturate, Safe Gating, & Falling-Edge DAC Launch
    // -------------------------------------------------------------------------
    // rf_22 is in 16.2 fixed-point (full-scale 16-bit = 4*32767 = 131068).
    // >>> 4 converts 16.2 -> 14-bit signed (-8192..+8191).
    wire signed [21:0] rf_rnd = (rf_22 + 22'sd8) >>> 4;

    function signed [13:0] sat14(input signed [21:0] v);
        begin
            if (v > 22'sd8191)
                sat14 = 14'sd8191;
            else if (v < -22'sd8192)
                sat14 = -14'sd8192;
            else
                sat14 = v[13:0];
        end
    endfunction

    // Register DAC data directly on posedge clk_fpga.
    // On T20Q144 pin 124, clk_fpga has ~8.0 ns (~180 deg) internal clock-tree delay,
    // which naturally centers posedge-launched dac_data in the AD9744 capture window.
    always @(posedge clk) begin
        if (!rst_n || !tx_req || !tx_active)
            dac_data <= 14'sd0;
        else
            dac_data <= sat14(rf_rnd);
    end
endmodule
