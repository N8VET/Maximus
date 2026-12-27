// cordic_upconv.v - NCO + complex CORDIC upconverter for Maximus MKII TX DUC
//
// Computes real RF output: rf_out = K * (I * cos(phase) - Q * sin(phase))
// where phase advances by freq_word every clock (f_clk = 61.44 MHz).
// Positive baseband frequency (I = cos(wt), Q = sin(wt)) upconverts to f_LO + f_bb (USB).
//
// Phase accumulator resets ONLY on nco_rst (~rst_n) so retuning or TX keying never
// resets NCO phase (per docs/register_map.md). Pipeline clears cleanly on pipe_rst.
// Latency: STAGES + 1 clocks (19 clocks for STAGES = 18).
module cordic_upconv #(
    parameter IN_W   = 20,
    parameter W      = 22,
    parameter PH_W   = 32,
    parameter STAGES = 18
)(
    input  wire                   clk,
    input  wire                   nco_rst,    // power-on reset only
    input  wire                   pipe_rst,   // clears CORDIC datapath when TX inactive
    input  wire [PH_W-1:0]        freq_word,
    input  wire signed [IN_W-1:0] i_in,
    input  wire signed [IN_W-1:0] q_in,
    output wire signed [W-1:0]    rf_out
);
    // ---------------- phase accumulator (continuous across TX keying & retune) ----------------
    reg [PH_W-1:0] phase = {PH_W{1'b0}};
    always @(posedge clk) begin
        if (nco_rst) phase <= {PH_W{1'b0}};
        else         phase <= phase + freq_word;
    end

    // ---------------- arctan table (units of 2^32 / 2pi) ----------------
    function [PH_W-1:0] atan_lut(input integer i);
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
            default: atan_lut = 32'h00000001;
        endcase
    endfunction

    // ---------------- stage 0: quadrant pre-rotation (+phase) ----------------
    wire signed [W-1:0] i_ext = {{(W-IN_W){i_in[IN_W-1]}}, i_in};
    wire signed [W-1:0] q_ext = {{(W-IN_W){q_in[IN_W-1]}}, q_in};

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
        if (nco_rst || pipe_rst) begin
            x[0] <= {W{1'b0}};
            y[0] <= {W{1'b0}};
            z[0] <= {PH_W{1'b0}};
        end else begin
            if (phase[PH_W-1] ^ phase[PH_W-2]) begin   // |phase| > pi/2
                x[0] <= -i_ext;
                y[0] <= -q_ext;
                z[0] <= phase + {1'b1, {(PH_W-1){1'b0}}}; // phase + pi
            end else begin
                x[0] <= i_ext;
                y[0] <= q_ext;
                z[0] <= phase;
            end
        end
    end

    // ---------------- CORDIC iterations ----------------
    genvar s;
    generate
        for (s = 0; s < STAGES; s = s + 1) begin : stg
            wire [PH_W-1:0] a = atan_lut(s);
            always @(posedge clk) begin
                if (nco_rst || pipe_rst) begin
                    x[s+1] <= {W{1'b0}};
                    y[s+1] <= {W{1'b0}};
                    z[s+1] <= {PH_W{1'b0}};
                end else if (!z[s][PH_W-1]) begin    // z >= 0: rotate CCW (+theta)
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

    assign rf_out = x[STAGES];
endmodule
