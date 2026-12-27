// tx_fir_interp4.v - Dual-channel 128-tap symmetric polyphase interpolating FIR (x4)
// Interpolates 96 kHz -> 384 kHz (4 phases, 32 taps per phase).
// Compensates 5th-order CIC droop across 0..40 kHz (+/-0.005 dB) and achieves
// >91.9 dB stopband rejection at >=56 kHz (combined FIR*CIC).
// Also absorbs exact CIC (160^4 / 2^30) and CORDIC (K = 1.646760) scaling for unity DC gain.
//
// Uses 32x18 delay RAM per channel and 1 time-multiplexed 18x18 multiplier per channel.
// Each 384 kHz phase completes in 35 clk_fpga cycles (< 160 cycles between 384 kHz samples).
module tx_fir_interp4 (
    input  wire               clk,
    input  wire               rst,
    input  wire               in_valid,
    input  wire signed [17:0] in_i,
    input  wire signed [17:0] in_q,
    output reg                out_valid = 1'b0,
    output reg  signed [19:0] out_i = 20'sd0,
    output reg  signed [19:0] out_q = 20'sd0
);
    // Half-length symmetric coefficient ROM (h[n] == h[127-n]), 18-bit signed, SHIFT_FIR = 16
    function signed [17:0] fir_coeff(input [5:0] idx);
        case (idx)
        6'd 0: fir_coeff =  18'sd3;
        6'd 1: fir_coeff =  18'sd9;
        6'd 2: fir_coeff =  18'sd17;
        6'd 3: fir_coeff =  18'sd23;
        6'd 4: fir_coeff =  18'sd21;
        6'd 5: fir_coeff =  18'sd7;
        6'd 6: fir_coeff = -18'sd17;
        6'd 7: fir_coeff = -18'sd42;
        6'd 8: fir_coeff = -18'sd51;
        6'd 9: fir_coeff = -18'sd31;
        6'd10: fir_coeff =  18'sd17;
        6'd11: fir_coeff =  18'sd73;
        6'd12: fir_coeff =  18'sd104;
        6'd13: fir_coeff =  18'sd80;
        6'd14: fir_coeff = -18'sd4;
        6'd15: fir_coeff = -18'sd114;
        6'd16: fir_coeff = -18'sd188;
        6'd17: fir_coeff = -18'sd166;
        6'd18: fir_coeff = -18'sd31;
        6'd19: fir_coeff =  18'sd163;
        6'd20: fir_coeff =  18'sd311;
        6'd21: fir_coeff =  18'sd304;
        6'd22: fir_coeff =  18'sd105;
        6'd23: fir_coeff = -18'sd214;
        6'd24: fir_coeff = -18'sd480;
        6'd25: fir_coeff = -18'sd514;
        6'd26: fir_coeff = -18'sd235;
        6'd27: fir_coeff =  18'sd257;
        6'd28: fir_coeff =  18'sd704;
        6'd29: fir_coeff =  18'sd816;
        6'd30: fir_coeff =  18'sd447;
        6'd31: fir_coeff = -18'sd280;
        6'd32: fir_coeff = -18'sd990;
        6'd33: fir_coeff = -18'sd1238;
        6'd34: fir_coeff = -18'sd774;
        6'd35: fir_coeff =  18'sd262;
        6'd36: fir_coeff =  18'sd1345;
        6'd37: fir_coeff =  18'sd1816;
        6'd38: fir_coeff =  18'sd1262;
        6'd39: fir_coeff = -18'sd175;
        6'd40: fir_coeff = -18'sd1782;
        6'd41: fir_coeff = -18'sd2602;
        6'd42: fir_coeff = -18'sd1981;
        6'd43: fir_coeff = -18'sd24;
        6'd44: fir_coeff =  18'sd2321;
        6'd45: fir_coeff =  18'sd3691;
        6'd46: fir_coeff =  18'sd3056;
        6'd47: fir_coeff =  18'sd414;
        6'd48: fir_coeff = -18'sd3012;
        6'd49: fir_coeff = -18'sd5278;
        6'd50: fir_coeff = -18'sd4751;
        6'd51: fir_coeff = -18'sd1157;
        6'd52: fir_coeff =  18'sd3976;
        6'd53: fir_coeff =  18'sd7849;
        6'd54: fir_coeff =  18'sd7763;
        6'd55: fir_coeff =  18'sd2726;
        6'd56: fir_coeff = -18'sd5577;
        6'd57: fir_coeff = -18'sd13050;
        6'd58: fir_coeff = -18'sd14789;
        6'd59: fir_coeff = -18'sd7351;
        6'd60: fir_coeff =  18'sd9323;
        6'd61: fir_coeff =  18'sd31349;
        6'd62: fir_coeff =  18'sd52076;
        6'd63: fir_coeff =  18'sd64613;
            default: fir_coeff = 18'sd0;
        endcase
    endfunction

    // 32-entry circular delay line per channel
    reg signed [17:0] ram_i [0:31];
    reg signed [17:0] ram_q [0:31];

    integer init_k;
    initial begin
        for (init_k = 0; init_k < 32; init_k = init_k + 1) begin
            ram_i[init_k] = 18'sd0;
            ram_q[init_k] = 18'sd0;
        end
    end

    // Clear pointer wipes all 32 entries during rst (<=32 clocks; TX_WAKEUP is 1024 clocks)
    reg [4:0] clr_ptr   = 5'd0;
    reg [4:0] wr_ptr    = 5'd0;
    reg [4:0] newest_ptr = 5'd0;

    // 4-phase scheduler: 0, 160, 320, 480 clocks after in_valid
    reg       sched_active = 1'b0;
    reg [1:0] phase_idx    = 2'd0;
    reg [7:0] sub_cnt      = 8'd0;

    // MAC engine state
    reg       mac_run      = 1'b0;
    reg [4:0] tap_cnt      = 5'd0;
    reg [1:0] mac_phase    = 2'd0;
    reg [4:0] mac_base     = 5'd0;

    // Pipeline stage 1: RAM read & coeff lookup
    reg               s1_valid = 1'b0;
    reg               s1_first = 1'b0;
    reg               s1_last  = 1'b0;
    reg signed [17:0] s1_di    = 18'sd0;
    reg signed [17:0] s1_dq    = 18'sd0;
    reg signed [17:0] s1_c     = 18'sd0;

    // Pipeline stage 2: 18x18 signed multiply
    reg               s2_valid = 1'b0;
    reg               s2_first = 1'b0;
    reg               s2_last  = 1'b0;
    reg signed [35:0] s2_pi    = 36'sd0;
    reg signed [35:0] s2_pq    = 36'sd0;

    // Pipeline stage 3: 41-bit accumulator
    reg signed [40:0] acc_i    = 41'sd0;
    reg signed [40:0] acc_q    = 41'sd0;

    // Symmetric coefficient address: n = 4*tap_cnt + mac_phase (0..127)
    wire [6:0] coeff_full = {tap_cnt, mac_phase};
    wire [5:0] coeff_sym  = coeff_full[6] ? (7'd127 - coeff_full) : coeff_full[5:0];
    wire [4:0] rd_addr    = mac_base - tap_cnt;

    wire signed [40:0] next_acc_i = (s2_first ? 41'sd0 : acc_i) + {{5{s2_pi[35]}}, s2_pi};
    wire signed [40:0] next_acc_q = (s2_first ? 41'sd0 : acc_q) + {{5{s2_pq[35]}}, s2_pq};
    wire signed [40:0] rnd_i      = (next_acc_i + 41'sd32768) >>> 16;
    wire signed [40:0] rnd_q      = (next_acc_q + 41'sd32768) >>> 16;

    always @(posedge clk) begin
        if (rst) begin
            ram_i[clr_ptr] <= 18'sd0;
            ram_q[clr_ptr] <= 18'sd0;
            clr_ptr        <= clr_ptr + 5'd1;
            wr_ptr         <= 5'd0;
            newest_ptr     <= 5'd0;
            sched_active   <= 1'b0;
            phase_idx      <= 2'd0;
            sub_cnt        <= 8'd0;
            mac_run        <= 1'b0;
            tap_cnt        <= 5'd0;
            mac_phase      <= 2'd0;
            mac_base       <= 5'd0;
            s1_valid       <= 1'b0;
            s1_first       <= 1'b0;
            s1_last        <= 1'b0;
            s1_di          <= 18'sd0;
            s1_dq          <= 18'sd0;
            s1_c           <= 18'sd0;
            s2_valid       <= 1'b0;
            s2_first       <= 1'b0;
            s2_last        <= 1'b0;
            s2_pi          <= 36'sd0;
            s2_pq          <= 36'sd0;
            acc_i          <= 41'sd0;
            acc_q          <= 41'sd0;
            out_valid      <= 1'b0;
            out_i          <= 20'sd0;
            out_q          <= 20'sd0;
        end else begin
            out_valid <= 1'b0;

            // Sample arrival at 96 kHz: write to delay RAM and kick off 4-phase schedule
            if (in_valid) begin
                ram_i[wr_ptr] <= in_i;
                ram_q[wr_ptr] <= in_q;
                newest_ptr    <= wr_ptr;
                wr_ptr        <= wr_ptr + 5'd1;
                sched_active  <= 1'b1;
                phase_idx     <= 2'd0;
                sub_cnt       <= 8'd0;
            end else if (sched_active) begin
                if (sub_cnt == 8'd159) begin
                    sub_cnt <= 8'd0;
                    if (phase_idx == 2'd3) begin
                        sched_active <= 1'b0;
                    end else begin
                        phase_idx <= phase_idx + 2'd1;
                    end
                end else begin
                    sub_cnt <= sub_cnt + 8'd1;
                end
            end

            // Launch MAC on sub_cnt == 1 (1 cycle after in_valid so RAM write has settled)
            // for phase 0, and on sub_cnt == 1 for phases 1, 2, 3 -> exact 160-clock spacing!
            if (sched_active && (sub_cnt == 8'd1)) begin
                mac_run   <= 1'b1;
                tap_cnt   <= 5'd0;
                mac_phase <= phase_idx;
                mac_base  <= newest_ptr;
            end else if (mac_run) begin
                if (tap_cnt == 5'd31)
                    mac_run <= 1'b0;
                else
                    tap_cnt <= tap_cnt + 5'd1;
            end

            // Stage 1: synchronous RAM read + coeff lookup
            s1_valid <= mac_run;
            s1_first <= mac_run && (tap_cnt == 5'd0);
            s1_last  <= mac_run && (tap_cnt == 5'd31);
            if (mac_run) begin
                s1_di <= ram_i[rd_addr];
                s1_dq <= ram_q[rd_addr];
                s1_c  <= fir_coeff(coeff_sym);
            end

            // Stage 2: 18x18 signed multiply
            s2_valid <= s1_valid;
            s2_first <= s1_first;
            s2_last  <= s1_last;
            if (s1_valid) begin
                s2_pi <= s1_di * s1_c;
                s2_pq <= s1_dq * s1_c;
            end

            // Stage 3: accumulate and emit 20-bit rounded output
            if (s2_valid) begin
                acc_i <= next_acc_i;
                acc_q <= next_acc_q;
                if (s2_last) begin
                    out_valid <= 1'b1;
                    out_i     <= rnd_i[19:0];
                    out_q     <= rnd_q[19:0];
                end
            end
        end
    end
endmodule
