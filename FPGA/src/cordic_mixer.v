// cordic_mixer.v - NCO + complex down-mixer for the Maximus MKII RX DDC
//
// Multiplies the real ADC sample by e^(-j*phase), producing baseband I/Q.
// The phase accumulator advances by FREQ_WORD every clock:
//     f_tune = FREQ_WORD * f_clk / 2^32      (f_clk = 61.44 MHz)
//     FREQ_WORD = round(f_tune * 2^32 / 61.44e6)
//
// Pipelined CORDIC in rotation mode, one sample per clock.
// Latency: STAGES + 1 clocks (21 clocks for STAGES = 20: 1 quadrant
// pre-rotation + 20 CORDIC iterations). CORDIC gain K ~= 1.6468 is left in
// the output (it is absorbed later by the CIC/FIR gain settings).

module cordic_mixer #(
    parameter IN_W   = 14,  // ADC width (ADS4145)
    parameter W      = 24,  // internal / output width of I and Q
    parameter PH_W   = 32,  // phase accumulator width
    parameter STAGES = 20   // CORDIC iterations
)(
    input  wire                   clk,
    input  wire                   rst,
    input  wire [PH_W-1:0]        freq_word,
    input  wire signed [IN_W-1:0] adc,
    output wire signed [W-1:0]    i_out,
    output wire signed [W-1:0]    q_out
);

    // ---------------- phase accumulator ----------------
    reg [PH_W-1:0] phase = {PH_W{1'b0}};
    always @(posedge clk)
        if (rst) phase <= {PH_W{1'b0}};
        else     phase <= phase + freq_word;

    // ---------------- arctan table (units of 2^PH_W / 2pi) ----------------
    function [PH_W-1:0] atan_lut(input integer i);
        // round(atan(2^-i) / (2*pi) * 2^32), i = 0..31
        case (i)
            0:  atan_lut = 32'h20000000; 1:  atan_lut = 32'h12E4051E;
            2:  atan_lut = 32'h09FB385B; 3:  atan_lut = 32'h051111D4;
            4:  atan_lut = 32'h028B0D43; 5:  atan_lut = 32'h0145D7E1;
            6:  atan_lut = 32'h00A2F61E; 7:  atan_lut = 32'h00517C55;
            8:  atan_lut = 32'h0028BE53; 9:  atan_lut = 32'h00145F2F;
            10: atan_lut = 32'h000A2F98; 11: atan_lut = 32'h000517CC;
            12: atan_lut = 32'h00028BE6; 13: atan_lut = 32'h000145F3;
            14: atan_lut = 32'h0000A2FA; 15: atan_lut = 32'h0000517D;
            16: atan_lut = 32'h000028BE; 17: atan_lut = 32'h0000145F;
            18: atan_lut = 32'h00000A30; 19: atan_lut = 32'h00000518;
            20: atan_lut = 32'h0000028C; 21: atan_lut = 32'h00000146;
            22: atan_lut = 32'h000000A3; 23: atan_lut = 32'h00000051;
            24: atan_lut = 32'h00000029; 25: atan_lut = 32'h00000014;
            26: atan_lut = 32'h0000000A; 27: atan_lut = 32'h00000005;
            28: atan_lut = 32'h00000003; 29: atan_lut = 32'h00000001;
            default: atan_lut = 32'h00000001;
        endcase
    endfunction

    // ---------------- stage 0: quadrant pre-rotation ----------------
    // Rotate by phi = -phase. CORDIC converges for |phi| < pi/2, so for
    // the other half-circle negate the input and add pi to phi.
    wire [PH_W-1:0] phi = -phase;
    wire signed [W-1:0] adc_ext = $signed(adc) <<< (W - IN_W - 2); // 2 bits headroom

    reg signed [W-1:0]    x [0:STAGES];
    reg signed [W-1:0]    y [0:STAGES];
    reg signed [PH_W-1:0] z [0:STAGES];

    integer init_s;
    initial begin
        for (init_s = 0; init_s <= STAGES; init_s = init_s + 1) begin
            x[init_s] = {W{1'b0}};
            y[init_s] = {W{1'b0}};
            z[init_s] = {PH_W{1'b0}};
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            x[0] <= {W{1'b0}};
            y[0] <= {W{1'b0}};
            z[0] <= {PH_W{1'b0}};
        end else begin
            if (phi[PH_W-1] ^ phi[PH_W-2]) begin   // |phi| > pi/2
                x[0] <= -adc_ext;
                z[0] <= phi + {1'b1, {(PH_W-1){1'b0}}};  // phi + pi
            end else begin
                x[0] <= adc_ext;
                z[0] <= phi;
            end
            y[0] <= {W{1'b0}};
        end
    end

    // ---------------- CORDIC iterations ----------------
    genvar s;
    generate
        for (s = 0; s < STAGES; s = s + 1) begin : stg
            wire [PH_W-1:0] a = atan_lut(s);
            always @(posedge clk) begin
                if (rst) begin
                    x[s+1] <= {W{1'b0}};
                    y[s+1] <= {W{1'b0}};
                    z[s+1] <= {PH_W{1'b0}};
                end else if (!z[s][PH_W-1]) begin    // z >= 0: rotate CCW
                    x[s+1] <= x[s] - (y[s] >>> s);
                    y[s+1] <= y[s] + (x[s] >>> s);
                    z[s+1] <= z[s] - a;
                end else begin                       // z < 0: rotate CW
                    x[s+1] <= x[s] + (y[s] >>> s);
                    y[s+1] <= y[s] - (x[s] >>> s);
                    z[s+1] <= z[s] + a;
                end
            end
        end
    endgenerate

    assign i_out = x[STAGES];
    assign q_out = y[STAGES];

endmodule
