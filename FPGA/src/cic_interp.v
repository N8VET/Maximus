// cic_interp.v - Single-channel 5th-order CIC interpolator (x160: 384 kHz -> 61.44 MHz)
// N = 5, M = 1, R = 160, W_IN = 20, W_OUT = 20, SHIFT = 30.
// DC gain = R^(N-1) = 160^4 = 655,360,000 (~2^29.288).
// Output gain after SHIFT=30 is 160^4 / 2^30 = 0.6103515625 (compensated in tx_fir_interp4).
// Exact Hogenauer bit widths guarantee zero internal overflow for all 20-bit signed inputs.
module cic_interp #(
    parameter W_IN  = 20,
    parameter W_OUT = 20,
    parameter SHIFT = 30
)(
    input  wire                    clk,
    input  wire                    rst,
    input  wire                    in_valid,   // 1-clock pulse every 160 clocks (384 kHz)
    input  wire signed [W_IN-1:0]  in_data,
    output reg  signed [W_OUT-1:0] out_data = {W_OUT{1'b0}}
);
    // Pipelined 5-stage comb section (runs at 384 kHz rate, 1 stage per clk)
    // Widths: W_IN + 1 .. W_IN + 5 = 21..25 bits
    reg               v1 = 1'b0, v2 = 1'b0, v3 = 1'b0, v4 = 1'b0, v5 = 1'b0;

    reg signed [W_IN-1:0] d1 = {W_IN{1'b0}};
    reg signed [W_IN:0]   c1 = {(W_IN+1){1'b0}};
    reg signed [W_IN:0]   d2 = {(W_IN+1){1'b0}};
    reg signed [W_IN+1:0] c2 = {(W_IN+2){1'b0}};
    reg signed [W_IN+1:0] d3 = {(W_IN+2){1'b0}};
    reg signed [W_IN+2:0] c3 = {(W_IN+3){1'b0}};
    reg signed [W_IN+2:0] d4 = {(W_IN+3){1'b0}};
    reg signed [W_IN+3:0] c4 = {(W_IN+4){1'b0}};
    reg signed [W_IN+3:0] d5 = {(W_IN+4){1'b0}};
    reg signed [W_IN+4:0] c5 = {(W_IN+5){1'b0}};

    // 5-stage integrator section (runs at 61.44 MHz, zero-stuffed by 160)
    // Exact Hogenauer widths for W_IN=20, R=160, N=5: 25, 31, 36, 43, 50 bits
    localparam W_I1 = W_IN + 5;   // 25
    localparam W_I2 = W_IN + 11;  // 31
    localparam W_I3 = W_IN + 16;  // 36
    localparam W_I4 = W_IN + 23;  // 43
    localparam W_I5 = W_IN + 30;  // 50

    reg signed [W_I1-1:0] i1 = {W_I1{1'b0}};
    reg signed [W_I2-1:0] i2 = {W_I2{1'b0}};
    reg signed [W_I3-1:0] i3 = {W_I3{1'b0}};
    reg signed [W_I4-1:0] i4 = {W_I4{1'b0}};
    reg signed [W_I5-1:0] i5 = {W_I5{1'b0}};

    wire signed [W_I5-1:0] rnd_const = {{(W_I5-SHIFT){1'b0}}, 1'b1, {(SHIFT-1){1'b0}}};
    wire signed [W_I5-1:0] i5_rnd    = (i5 + rnd_const) >>> SHIFT;

    always @(posedge clk) begin
        if (rst) begin
            v1 <= 1'b0; v2 <= 1'b0; v3 <= 1'b0; v4 <= 1'b0; v5 <= 1'b0;
            d1 <= 0; c1 <= 0;
            d2 <= 0; c2 <= 0;
            d3 <= 0; c3 <= 0;
            d4 <= 0; c4 <= 0;
            d5 <= 0; c5 <= 0;
            i1 <= 0; i2 <= 0; i3 <= 0; i4 <= 0; i5 <= 0;
            out_data <= {W_OUT{1'b0}};
        end else begin
            // Comb pipeline
            v1 <= in_valid;
            if (in_valid) begin
                c1 <= {in_data[W_IN-1], in_data} - {d1[W_IN-1], d1};
                d1 <= in_data;
            end

            v2 <= v1;
            if (v1) begin
                c2 <= {c1[W_IN], c1} - {d2[W_IN], d2};
                d2 <= c1;
            end

            v3 <= v2;
            if (v2) begin
                c3 <= {c2[W_IN+1], c2} - {d3[W_IN+1], d3};
                d3 <= c2;
            end

            v4 <= v3;
            if (v3) begin
                c4 <= {c3[W_IN+2], c3} - {d4[W_IN+2], d4};
                d4 <= c3;
            end

            v5 <= v4;
            if (v4) begin
                c5 <= {c4[W_IN+3], c4} - {d5[W_IN+3], d5};
                d5 <= c4;
            end

            // Zero-stuffing into 5-stage integrator at 61.44 MHz
            if (v5)
                i1 <= i1 + c5;
            i2 <= i2 + {{(W_I2-W_I1){i1[W_I1-1]}}, i1};
            i3 <= i3 + {{(W_I3-W_I2){i2[W_I2-1]}}, i2};
            i4 <= i4 + {{(W_I4-W_I3){i3[W_I3-1]}}, i3};
            i5 <= i5 + {{(W_I5-W_I4){i4[W_I4-1]}}, i4};

            // Round-to-nearest scaling
            out_data <= i5_rnd[W_OUT-1:0];
        end
    end
endmodule
