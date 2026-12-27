// rx_ddc.v - Complete Maximus MKII RX DDC chain
// ADC (61.44 MSPS) -> CORDIC mixer -> 5th-order CIC (/160 -> 384 kHz)
// -> 127-tap compensating FIR (/4 -> 96 kHz) -> RX_SHIFT scaling & saturation -> 16-bit I/Q.
module rx_ddc (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               adc_valid,
    input  wire signed [13:0] adc_data,
    input  wire [31:0]        rx_freq,
    input  wire [4:0]         rx_shift,
    input  wire               rx_enable,

    output reg                out_valid = 1'b0,
    output reg  signed [15:0] out_i = 16'sd0,
    output reg  signed [15:0] out_q = 16'sd0
);
    wire rst = ~rst_n;

    // 1. NCO + CORDIC complex down-mixer (I = ADC*cos(theta), Q = -ADC*sin(theta))
    wire signed [23:0] mix_i;
    wire signed [23:0] mix_q;
    cordic_mixer #(
        .IN_W   (14),
        .W      (24),
        .PH_W   (32),
        .STAGES (20)
    ) u_mixer (
        .clk       (clk),
        .rst       (rst),
        .freq_word (rx_freq),
        .adc       (adc_valid ? adc_data : 14'sd0),
        .i_out     (mix_i),
        .q_out     (mix_q)
    );

    // 2. Dual-channel 5th-order CIC decimator (/160: 61.44 MHz -> 384 kHz)
    wire               cic_valid_i, cic_valid_q;
    wire signed [23:0] cic_i, cic_q;

    cic_decim #(.W_IN(24), .R(160), .W_OUT(24), .SHIFT(36)) u_cic_i (
        .clk       (clk),
        .rst       (rst),
        .in_valid  (1'b1),
        .in_data   (mix_i),
        .out_valid (cic_valid_i),
        .out_data  (cic_i)
    );

    cic_decim #(.W_IN(24), .R(160), .W_OUT(24), .SHIFT(36)) u_cic_q (
        .clk       (clk),
        .rst       (rst),
        .in_valid  (1'b1),
        .in_data   (mix_q),
        .out_valid (cic_valid_q),
        .out_data  (cic_q)
    );

    // 3. Dual-channel 127-tap symmetric compensating/anti-aliasing FIR (/4: 384 kHz -> 96 kHz)
    wire               fir_valid;
    wire signed [31:0] rx_norm_i;
    wire signed [31:0] rx_norm_q;

    rx_fir_decim4 u_fir (
        .clk       (clk),
        .rst       (rst),
        .in_valid  (cic_valid_i),
        .in_i      (cic_i),
        .in_q      (cic_q),
        .out_valid (fir_valid),
        .out_i     (rx_norm_i),
        .out_q     (rx_norm_q)
    );

    // 4. RX_SHIFT left-shift, round-to-nearest (ties toward +inf), and 16-bit signed saturation.
    // docs/register_map.md:
    //   scaled = rx_norm * 2^RX_SHIFT  (>=64-bit signed)
    //   out16  = saturate_to_int16(round(scaled / 16384))
    // Pipeline into 2 stages so the 64-bit barrel shifter + adder closes timing easily.
    reg               sc_valid   = 1'b0;
    reg               sc_enable  = 1'b0;
    reg signed [63:0] sc_i       = 64'sd0;
    reg signed [63:0] sc_q       = 64'sd0;

    wire signed [63:0] norm_i_ext = {{32{rx_norm_i[31]}}, rx_norm_i};
    wire signed [63:0] norm_q_ext = {{32{rx_norm_q[31]}}, rx_norm_q};

    wire signed [63:0] rnd_i = (sc_i + 64'sd8192) >>> 14;
    wire signed [63:0] rnd_q = (sc_q + 64'sd8192) >>> 14;

    function signed [15:0] sat16(input signed [63:0] v);
        begin
            if (v > 64'sd32767)
                sat16 = 16'sd32767;
            else if (v < -64'sd32768)
                sat16 = -16'sd32768;
            else
                sat16 = v[15:0];
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            sc_valid  <= 1'b0;
            sc_enable <= 1'b0;
            sc_i      <= 64'sd0;
            sc_q      <= 64'sd0;
            out_valid <= 1'b0;
            out_i     <= 16'sd0;
            out_q     <= 16'sd0;
        end else begin
            // Stage 1: latch rx_shift and rx_enable coherently for I and Q at 96 kHz boundary
            sc_valid <= fir_valid;
            if (fir_valid) begin
                sc_enable <= rx_enable;
                sc_i      <= norm_i_ext <<< rx_shift;
                sc_q      <= norm_q_ext <<< rx_shift;
            end

            // Stage 2: round, saturate, and gate with RX enable
            out_valid <= sc_valid;
            if (sc_valid) begin
                if (sc_enable) begin
                    out_i <= sat16(rnd_i);
                    out_q <= sat16(rnd_q);
                end else begin
                    out_i <= 16'sd0;
                    out_q <= 16'sd0;
                end
            end
        end
    end
endmodule
