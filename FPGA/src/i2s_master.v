// i2s_master.v - Full-duplex Philips I2S master for Maximus MKII (FPGA master, Pill slave)
// clk = 61.44 MHz -> BCK = 6.144 MHz (/10, 50% duty), LRCK = 96.000 kHz (/640).
// Two 32-bit slots per frame: Left (LRCK=0) = I, Right (LRCK=1) = Q.
// 16-bit signed MSB-first with 1-BCK Philips offset; lower 16 bits driven zero / ignored.
// LRCK and RX_SD update on the falling edge of BCK; TX_SD is 2-FF synchronized and sampled
// after the rising edge of BCK, emitting a coherent (tx_i, tx_q) pair once per 96 kHz frame.
module i2s_master (
    input  wire               clk,
    input  wire               rst_n,

    // RX baseband input (from rx_ddc -> Pill via i2s_rx_sd)
    input  wire               rx_valid,
    input  wire signed [15:0] rx_i,
    input  wire signed [15:0] rx_q,

    // TX baseband output (from Pill via i2s_tx_sd -> tx_duc)
    output reg                tx_valid = 1'b0,
    output reg  signed [15:0] tx_i     = 16'sd0,
    output reg  signed [15:0] tx_q     = 16'sd0,

    // Physical I2S pins
    output reg                i2s_bck     = 1'b0,
    output reg                i2s_lrck    = 1'b0,
    output reg                i2s_rx_sd   = 1'b0,
    input  wire               i2s_tx_sd,
    output reg                i2s_running = 1'b0
);
    // 2-FF synchronizer for incoming Pill TX serial data
    (* syn_preserve = 1 *) reg tx_sd_meta = 1'b0;
    (* syn_preserve = 1 *) reg tx_sd_sync = 1'b0;
    always @(posedge clk) begin
        tx_sd_meta <= i2s_tx_sd;
        tx_sd_sync <= tx_sd_meta;
    end

    // Hold latest coherent (I, Q) pair from rx_ddc
    reg [15:0] hold_i = 16'd0;
    reg [15:0] hold_q = 16'd0;

    // Frame-latched RX I and Q words shifted out during the 64-BCK frame
    reg [15:0] frame_i = 16'd0;
    reg [15:0] frame_q = 16'd0;

    // Shift registers for incoming TX I and Q words
    reg [15:0] shift_tx_i = 16'd0;
    reg [15:0] shift_tx_q = 16'd0;

    reg [3:0] bck_div = 4'd0;   // 0..9 (0..4 => BCK=0, 5..9 => BCK=1)
    reg [5:0] bit_idx = 6'd0;   // 0..63 BCK cycles per 96 kHz frame

    // Next bit index on falling edge of BCK (when bck_div == 9)
    wire [5:0] next_bit = (bit_idx == 6'd63) ? 6'd0 : (bit_idx + 6'd1);

    // Combinational data lookup for next_bit using the appropriate RX I/Q word
    wire [15:0] src_i = (next_bit == 6'd0) ? hold_i : frame_i;
    wire [15:0] src_q = (next_bit == 6'd0) ? hold_q : frame_q;

    reg next_sd;
    always @(*) begin
        if (next_bit >= 6'd1 && next_bit <= 6'd16)
            next_sd = src_i[16 - next_bit];        // bit 1 -> I[15], ..., bit 16 -> I[0]
        else if (next_bit >= 6'd33 && next_bit <= 6'd48)
            next_sd = src_q[48 - next_bit];        // bit 33 -> Q[15], ..., bit 48 -> Q[0]
        else
            next_sd = 1'b0;                        // 1-BCK Philips offset & lower 16 bits
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            hold_i      <= 16'd0;
            hold_q      <= 16'd0;
            frame_i     <= 16'd0;
            frame_q     <= 16'd0;
            shift_tx_i  <= 16'd0;
            shift_tx_q  <= 16'd0;
            tx_valid    <= 1'b0;
            tx_i        <= 16'sd0;
            tx_q        <= 16'sd0;
            bck_div     <= 4'd0;
            bit_idx     <= 6'd0;
            i2s_bck     <= 1'b0;
            i2s_lrck    <= 1'b0;
            i2s_rx_sd   <= 1'b0;
            i2s_running <= 1'b0;
        end else begin
            i2s_running <= 1'b1;
            tx_valid    <= 1'b0;

            if (rx_valid) begin
                hold_i <= rx_i;
                hold_q <= rx_q;
            end

            // Sample 2-FF synchronized i2s_tx_sd at bck_div == 7 (captures pin state
            // at bck_div == 5, right after rising BCK edge, with ~50 ns setup/hold margin).
            if (bck_div == 4'd7) begin
                if (bit_idx >= 6'd1 && bit_idx <= 6'd16) begin
                    shift_tx_i <= {shift_tx_i[14:0], tx_sd_sync};
                end else if (bit_idx >= 6'd33 && bit_idx <= 6'd48) begin
                    shift_tx_q <= {shift_tx_q[14:0], tx_sd_sync};
                    if (bit_idx == 6'd48) begin
                        tx_i     <= shift_tx_i;
                        tx_q     <= {shift_tx_q[14:0], tx_sd_sync};
                        tx_valid <= 1'b1;
                    end
                end
            end

            if (bck_div == 4'd9) begin
                // Falling edge of BCK: advance bit_idx, update LRCK and RX_SD
                bck_div   <= 4'd0;
                i2s_bck   <= 1'b0;
                bit_idx   <= next_bit;
                i2s_lrck  <= next_bit[5];  // 0 for bits 0..31 (Left=I), 1 for 32..63 (Right=Q)
                i2s_rx_sd <= next_sd;
                if (next_bit == 6'd0) begin
                    frame_i <= rx_valid ? rx_i : hold_i;
                    frame_q <= rx_valid ? rx_q : hold_q;
                end
            end else begin
                bck_div <= bck_div + 4'd1;
                if (bck_div == 4'd4)
                    i2s_bck <= 1'b1;       // Rising edge of BCK
            end
        end
    end
endmodule
