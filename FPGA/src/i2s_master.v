// i2s_master.v - Philips I2S master for Maximus MKII (FPGA master, Pill slave)
// clk = 61.44 MHz -> BCK = 6.144 MHz (/10, 50% duty), LRCK = 96.000 kHz (/640).
// Two 32-bit slots per frame: Left (LRCK=0) = I, Right (LRCK=1) = Q.
// 16-bit signed MSB-first with 1-BCK Philips offset; lower 16 bits driven zero.
// LRCK and RX_SD update on the falling edge of BCK; receiver samples on rising edge.
module i2s_master (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               rx_valid,
    input  wire signed [15:0] rx_i,
    input  wire signed [15:0] rx_q,

    output reg                i2s_bck     = 1'b0,
    output reg                i2s_lrck    = 1'b0,
    output reg                i2s_rx_sd   = 1'b0,
    output reg                i2s_running = 1'b0
);
    // Hold latest coherent (I, Q) pair from rx_ddc
    reg [15:0] hold_i = 16'd0;
    reg [15:0] hold_q = 16'd0;

    // Frame-latched I and Q words shifted out during the 64-BCK frame
    reg [15:0] frame_i = 16'd0;
    reg [15:0] frame_q = 16'd0;

    reg [3:0] bck_div = 4'd0;   // 0..9 (0..4 => BCK=0, 5..9 => BCK=1)
    reg [5:0] bit_idx = 6'd0;   // 0..63 BCK cycles per 96 kHz frame

    // Next bit index on falling edge of BCK (when bck_div == 9)
    wire [5:0] next_bit = (bit_idx == 6'd63) ? 6'd0 : (bit_idx + 6'd1);

    // Combinational data lookup for next_bit using the appropriate I/Q word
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
            bck_div     <= 4'd0;
            bit_idx     <= 6'd0;
            i2s_bck     <= 1'b0;
            i2s_lrck    <= 1'b0;
            i2s_rx_sd   <= 1'b0;
            i2s_running <= 1'b0;
        end else begin
            i2s_running <= 1'b1;

            if (rx_valid) begin
                hold_i <= rx_i;
                hold_q <= rx_q;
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
