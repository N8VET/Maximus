// rx_fir_decim4.v - Dual-channel 127-tap symmetric compensating + anti-aliasing FIR
// Decimates by 4 (384 kHz -> 96 kHz). Compensates 5th-order CIC droop over 0..40 kHz
// (+/-0.004 dB) and provides >95 dB stopband rejection at >=56 kHz.
//
// Uses 128x24 simple dual-port RAM per channel (inferred as Trion 5K BRAM) and
// 1 time-multiplexed 25x18 multiplier per channel (2 parallel channels: I and Q).
// Total compute time is 131 clk_fpga cycles (< 160 cycles between 384 kHz samples).
// Output rx_norm_i / rx_norm_q is signed 32-bit, scaled so constant ADC produces
// rx_norm = ADC * 65536 (per docs/register_map.md).
module rx_fir_decim4 (
    input  wire               clk,
    input  wire               rst,
    input  wire               in_valid,
    input  wire signed [23:0] in_i,
    input  wire signed [23:0] in_q,
    output reg                out_valid = 1'b0,
    output reg  signed [31:0] out_i = 32'sd0,
    output reg  signed [31:0] out_q = 32'sd0
);
// Auto-generated 127-tap symmetric compensating + anti-aliasing FIR coefficients
// Fs_in = 384 kHz, D = 4 -> Fs_out = 96 kHz, 18-bit signed, SHIFT_FIR = 12
// Half-length ROM: idx 0..62 are symmetric pairs (h[k] == h[126-k]), idx 63 is center tap h[63].
function signed [17:0] fir_coeff(input [5:0] idx);
    case (idx)
        6'd 0: fir_coeff =  18'sd2;
        6'd 1: fir_coeff =  18'sd8;
        6'd 2: fir_coeff =  18'sd15;
        6'd 3: fir_coeff =  18'sd20;
        6'd 4: fir_coeff =  18'sd17;
        6'd 5: fir_coeff = -18'sd1;
        6'd 6: fir_coeff = -18'sd29;
        6'd 7: fir_coeff = -18'sd54;
        6'd 8: fir_coeff = -18'sd57;
        6'd 9: fir_coeff = -18'sd22;
        6'd10: fir_coeff =  18'sd44;
        6'd11: fir_coeff =  18'sd111;
        6'd12: fir_coeff =  18'sd133;
        6'd13: fir_coeff =  18'sd76;
        6'd14: fir_coeff = -18'sd53;
        6'd15: fir_coeff = -18'sd197;
        6'd16: fir_coeff = -18'sd264;
        6'd17: fir_coeff = -18'sd182;
        6'd18: fir_coeff =  18'sd46;
        6'd19: fir_coeff =  18'sd317;
        6'd20: fir_coeff =  18'sd469;
        6'd21: fir_coeff =  18'sd365;
        6'd22: fir_coeff = -18'sd4;
        6'd23: fir_coeff = -18'sd474;
        6'd24: fir_coeff = -18'sd771;
        6'd25: fir_coeff = -18'sd657;
        6'd26: fir_coeff = -18'sd97;
        6'd27: fir_coeff =  18'sd666;
        6'd28: fir_coeff =  18'sd1196;
        6'd29: fir_coeff =  18'sd1100;
        6'd30: fir_coeff =  18'sd290;
        6'd31: fir_coeff = -18'sd888;
        6'd32: fir_coeff = -18'sd1774;
        6'd33: fir_coeff = -18'sd1746;
        6'd34: fir_coeff = -18'sd620;
        6'd35: fir_coeff =  18'sd1131;
        6'd36: fir_coeff =  18'sd2544;
        6'd37: fir_coeff =  18'sd2664;
        6'd38: fir_coeff =  18'sd1153;
        6'd39: fir_coeff = -18'sd1380;
        6'd40: fir_coeff = -18'sd3560;
        6'd41: fir_coeff = -18'sd3964;
        6'd42: fir_coeff = -18'sd1987;
        6'd43: fir_coeff =  18'sd1612;
        6'd44: fir_coeff =  18'sd4921;
        6'd45: fir_coeff =  18'sd5832;
        6'd46: fir_coeff =  18'sd3302;
        6'd47: fir_coeff = -18'sd1795;
        6'd48: fir_coeff = -18'sd6826;
        6'd49: fir_coeff = -18'sd8662;
        6'd50: fir_coeff = -18'sd5478;
        6'd51: fir_coeff =  18'sd1863;
        6'd52: fir_coeff =  18'sd9768;
        6'd53: fir_coeff =  18'sd13462;
        6'd54: fir_coeff =  18'sd9563;
        6'd55: fir_coeff = -18'sd1612;
        6'd56: fir_coeff = -18'sd15311;
        6'd57: fir_coeff = -18'sd23857;
        6'd58: fir_coeff = -18'sd19962;
        6'd59: fir_coeff = -18'sd389;
        6'd60: fir_coeff =  18'sd31811;
        6'd61: fir_coeff =  18'sd67746;
        6'd62: fir_coeff =  18'sd95846;
        6'd63: fir_coeff =  18'sd106461;
        default: fir_coeff = 18'sd0;
    endcase
endfunction

    // Simple dual-port circular sample buffers (128 x 24-bit each)
    reg signed [23:0] mem_i [0:127];
    reg signed [23:0] mem_q [0:127];

    integer init_k;
    initial begin
        for (init_k = 0; init_k < 128; init_k = init_k + 1) begin
            mem_i[init_k] = 24'sd0;
            mem_q[init_k] = 24'sd0;
        end
    end

    reg [6:0] wr_ptr    = 7'd0;
    reg [6:0] base_ptr  = 7'd0;
    reg [1:0] decim_cnt = 2'd0;

    // MAC address / control FSM
    reg       busy     = 1'b0;
    reg [5:0] pair_idx = 6'd0;
    reg       sub      = 1'b0;   // 0 = x[pair_idx], 1 = x[126 - pair_idx]

    wire [6:0] offset_a = {1'b0, pair_idx};
    wire [6:0] offset_b = 7'd126 - {1'b0, pair_idx};
    wire [6:0] rd_addr  = sub ? (base_ptr - offset_b) : (base_ptr - offset_a);

    // Stage 1: synchronous RAM read outputs
    reg signed [23:0] ram_i = 24'sd0;
    reg signed [23:0] ram_q = 24'sd0;
    reg       s1_valid = 1'b0;
    reg       s1_sub   = 1'b0;
    reg [5:0] s1_pair  = 6'd0;

    // Stage 2: pre-adder (symmetric pair sum) + coefficient register
    reg signed [23:0] hold_i   = 24'sd0;
    reg signed [23:0] hold_q   = 24'sd0;
    reg signed [24:0] s2_sum_i = 25'sd0;
    reg signed [24:0] s2_sum_q = 25'sd0;
    reg signed [17:0] s2_coeff = 18'sd0;
    reg               s2_valid = 1'b0;
    reg               s2_first = 1'b0;
    reg               s2_last  = 1'b0;

    // Stage 3: registered 25x18 signed multipliers
    reg signed [42:0] s3_prod_i = 43'sd0;
    reg signed [42:0] s3_prod_q = 43'sd0;
    reg               s3_valid  = 1'b0;
    reg               s3_first  = 1'b0;
    reg               s3_last   = 1'b0;

    // Stage 4: 48-bit signed accumulators
    reg signed [47:0] acc_i   = 48'sd0;
    reg signed [47:0] acc_q   = 48'sd0;
    reg               s4_done = 1'b0;

    // Round to nearest (ties toward +infinity) with SHIFT_FIR = 12
    wire signed [47:0] rnd_i = (acc_i + 48'sd2048) >>> 12;
    wire signed [47:0] rnd_q = (acc_q + 48'sd2048) >>> 12;

    always @(posedge clk) begin
        // RAM write port
        if (in_valid) begin
            mem_i[wr_ptr] <= in_i;
            mem_q[wr_ptr] <= in_q;
        end

        // RAM read port (always registered)
        ram_i <= mem_i[rd_addr];
        ram_q <= mem_q[rd_addr];

        if (rst) begin
            wr_ptr    <= 7'd0;
            base_ptr  <= 7'd0;
            decim_cnt <= 2'd0;
            busy      <= 1'b0;
            pair_idx  <= 6'd0;
            sub       <= 1'b0;
            s1_valid  <= 1'b0;
            s1_sub    <= 1'b0;
            s1_pair   <= 6'd0;
            hold_i    <= 24'sd0;
            hold_q    <= 24'sd0;
            s2_sum_i  <= 25'sd0;
            s2_sum_q  <= 25'sd0;
            s2_coeff  <= 18'sd0;
            s2_valid  <= 1'b0;
            s2_first  <= 1'b0;
            s2_last   <= 1'b0;
            s3_prod_i <= 43'sd0;
            s3_prod_q <= 43'sd0;
            s3_valid  <= 1'b0;
            s3_first  <= 1'b0;
            s3_last   <= 1'b0;
            acc_i     <= 48'sd0;
            acc_q     <= 48'sd0;
            s4_done   <= 1'b0;
            out_valid <= 1'b0;
            out_i     <= 32'sd0;
            out_q     <= 32'sd0;
        end else begin
            // Input write pointer & decimate-by-4 trigger
            if (in_valid) begin
                wr_ptr <= wr_ptr + 7'd1;
                if (decim_cnt == 2'd3) begin
                    decim_cnt <= 2'd0;
                    base_ptr  <= wr_ptr;
                    busy      <= 1'b1;
                    pair_idx  <= 6'd0;
                    sub       <= 1'b0;
                end else begin
                    decim_cnt <= decim_cnt + 2'd1;
                end
            end

            // MAC address sequencer (runs 127 cycles per 96 kHz output)
            s1_valid <= busy;
            s1_sub   <= sub;
            s1_pair  <= pair_idx;

            if (busy) begin
                if (pair_idx == 6'd63) begin
                    busy     <= 1'b0;
                    pair_idx <= 6'd0;
                    sub      <= 1'b0;
                end else if (!sub) begin
                    sub <= 1'b1;
                end else begin
                    sub      <= 1'b0;
                    pair_idx <= pair_idx + 6'd1;
                end
            end

            // Stage 1 -> Stage 2: pre-add symmetric pairs & look up coefficient
            s2_valid <= 1'b0;
            s2_first <= 1'b0;
            s2_last  <= 1'b0;
            if (s1_valid) begin
                if (s1_pair == 6'd63) begin
                    s2_sum_i <= {ram_i[23], ram_i};
                    s2_sum_q <= {ram_q[23], ram_q};
                    s2_coeff <= fir_coeff(6'd63);
                    s2_valid <= 1'b1;
                    s2_last  <= 1'b1;
                end else if (!s1_sub) begin
                    hold_i <= ram_i;
                    hold_q <= ram_q;
                end else begin
                    s2_sum_i <= {hold_i[23], hold_i} + {ram_i[23], ram_i};
                    s2_sum_q <= {hold_q[23], hold_q} + {ram_q[23], ram_q};
                    s2_coeff <= fir_coeff(s1_pair);
                    s2_valid <= 1'b1;
                    s2_first <= (s1_pair == 6'd0);
                end
            end

            // Stage 2 -> Stage 3: registered 25x18 signed multiply
            s3_valid <= s2_valid;
            s3_first <= s2_first;
            s3_last  <= s2_last;
            if (s2_valid) begin
                s3_prod_i <= s2_sum_i * s2_coeff;
                s3_prod_q <= s2_sum_q * s2_coeff;
            end

            // Stage 3 -> Stage 4: 48-bit signed accumulate
            s4_done <= s3_valid && s3_last;
            if (s3_valid) begin
                if (s3_first) begin
                    acc_i <= {{5{s3_prod_i[42]}}, s3_prod_i};
                    acc_q <= {{5{s3_prod_q[42]}}, s3_prod_q};
                end else begin
                    acc_i <= acc_i + {{5{s3_prod_i[42]}}, s3_prod_i};
                    acc_q <= acc_q + {{5{s3_prod_q[42]}}, s3_prod_q};
                end
            end

            // Output round and register
            out_valid <= s4_done;
            if (s4_done) begin
                out_i <= rnd_i[31:0];
                out_q <= rnd_q[31:0];
            end
        end
    end
endmodule
