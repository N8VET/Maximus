// cic_decim.v - 5th-order CIC decimator (N=5, M=1, R=160)
// Exact Hogenauer bit-growth width: W_ACC = W_IN + ceil(5 * log2(160)) = 24 + 37 = 61 bits.
// Comb stages are pipelined (1 register per stage) for >120 MHz Fmax on Trion T20.
// Output is rounded to nearest (ties toward +infinity) after arithmetic right shift by SHIFT.
module cic_decim #(
    parameter W_IN  = 24,
    parameter R     = 160,
    parameter W_OUT = 24,
    parameter SHIFT = 36
)(
    input  wire                   clk,
    input  wire                   rst,
    input  wire                   in_valid,
    input  wire signed [W_IN-1:0] in_data,
    output reg                    out_valid = 1'b0,
    output reg  signed [W_OUT-1:0] out_data = {W_OUT{1'b0}}
);
    // 5 * log2(160) = 36.6096 -> 37 bits growth -> 61-bit accumulators
    localparam W_ACC = W_IN + 37;
    localparam signed [W_ACC-1:0] ROUND_CONST = {{(W_ACC-SHIFT){1'b0}}, 1'b1, {(SHIFT-1){1'b0}}};

    // 5 integrator stages running at input rate (61.44 MHz)
    reg signed [W_ACC-1:0] int1 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] int2 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] int3 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] int4 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] int5 = {W_ACC{1'b0}};

    reg [7:0] decim_cnt = 8'd0;
    reg       decim_ce  = 1'b0;
    reg signed [W_ACC-1:0] decim_sample = {W_ACC{1'b0}};

    wire signed [W_ACC-1:0] in_ext = {{(W_ACC-W_IN){in_data[W_IN-1]}}, in_data};

    always @(posedge clk) begin
        if (rst) begin
            int1         <= {W_ACC{1'b0}};
            int2         <= {W_ACC{1'b0}};
            int3         <= {W_ACC{1'b0}};
            int4         <= {W_ACC{1'b0}};
            int5         <= {W_ACC{1'b0}};
            decim_cnt    <= 8'd0;
            decim_ce     <= 1'b0;
            decim_sample <= {W_ACC{1'b0}};
        end else begin
            decim_ce <= 1'b0;
            if (in_valid) begin
                int1 <= int1 + in_ext;
                int2 <= int2 + int1;
                int3 <= int3 + int2;
                int4 <= int4 + int3;
                int5 <= int5 + int4;

                if (decim_cnt == R - 1) begin
                    decim_cnt    <= 8'd0;
                    decim_ce     <= 1'b1;
                    decim_sample <= int5 + int4;
                end else begin
                    decim_cnt <= decim_cnt + 8'd1;
                end
            end
        end
    end

    // 5 pipelined comb stages (1 register per stage, advances on delayed decim_ce)
    reg [4:0] comb_v = 5'd0;
    reg signed [W_ACC-1:0] c1_d = {W_ACC{1'b0}}, c1 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] c2_d = {W_ACC{1'b0}}, c2 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] c3_d = {W_ACC{1'b0}}, c3 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] c4_d = {W_ACC{1'b0}}, c4 = {W_ACC{1'b0}};
    reg signed [W_ACC-1:0] c5_d = {W_ACC{1'b0}}, c5 = {W_ACC{1'b0}};

    wire signed [W_ACC-1:0] c5_round = (c5 + ROUND_CONST) >>> SHIFT;

    always @(posedge clk) begin
        if (rst) begin
            comb_v    <= 5'd0;
            c1_d      <= {W_ACC{1'b0}}; c1 <= {W_ACC{1'b0}};
            c2_d      <= {W_ACC{1'b0}}; c2 <= {W_ACC{1'b0}};
            c3_d      <= {W_ACC{1'b0}}; c3 <= {W_ACC{1'b0}};
            c4_d      <= {W_ACC{1'b0}}; c4 <= {W_ACC{1'b0}};
            c5_d      <= {W_ACC{1'b0}}; c5 <= {W_ACC{1'b0}};
            out_valid <= 1'b0;
            out_data  <= {W_OUT{1'b0}};
        end else begin
            comb_v <= {comb_v[3:0], decim_ce};

            if (decim_ce) begin
                c1   <= decim_sample - c1_d;
                c1_d <= decim_sample;
            end
            if (comb_v[0]) begin
                c2   <= c1 - c2_d;
                c2_d <= c1;
            end
            if (comb_v[1]) begin
                c3   <= c2 - c3_d;
                c3_d <= c2;
            end
            if (comb_v[2]) begin
                c4   <= c3 - c4_d;
                c4_d <= c3;
            end
            if (comb_v[3]) begin
                c5   <= c4 - c5_d;
                c5_d <= c4;
            end

            out_valid <= comb_v[4];
            if (comb_v[4])
                out_data <= c5_round[W_OUT-1:0];
        end
    end
endmodule
