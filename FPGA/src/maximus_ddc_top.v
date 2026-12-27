// maximus_ddc_top.v - Maximus MKII DDC, Step 3 RX DDC chain
// Port names follow docs/pin_map.md.
// The DAC remains asleep at two's-complement zero regardless of register writes.
module maximus_ddc_top #(
    parameter [10:0]  RESET_CYCLES = 11'd1024,
    parameter [24:0]  HEARTBEAT_CYCLES = 25'd30720000,
    parameter [23:0]  ACTIVITY_CYCLES = 24'd6144000
)(
    input  wire        clk_fpga,       // pin 124, 61.44 MHz
    input  wire        adc_clkout,     // pin 132, 61.44 MHz

    input  wire [13:0] adc_data,
    input  wire        adc_ovr,
    output wire        adc_sen,
    output wire        adc_sclk,
    output wire        adc_sdata,
    output wire        adc_reset,

    output wire [13:0] dac_data,
    output wire        dac_sleep,

    output wire        i2s_lrck,
    output wire        i2s_bck,
    output wire        i2s_rx_sd,
    input  wire        i2s_tx_sd,

    input  wire        spi_cs_n,
    input  wire        spi_sck,
    input  wire        spi_mosi,
    output wire        spi_miso_out,
    output wire        spi_miso_oe,
    input  wire        tx_en,

    output reg         led_heartbeat = 1'b0, // pin 99
    output reg         led_tx = 1'b0         // pin 98, Step 2/3 status LED
);
    // Power-on reset. Registers are initialized by FPGA configuration.
    reg [10:0] reset_count = 11'd0;
    reg        rst_n = 1'b0;
    always @(posedge clk_fpga) begin
        if (!rst_n) begin
            if (reset_count == RESET_CYCLES - 11'd1)
                rst_n <= 1'b1;
            else
                reset_count <= reset_count + 11'd1;
        end
    end

    // ADC clock domain: toggle every 512 ADC clocks.
    reg [9:0] adc_div = 10'd0;
    always @(posedge adc_clkout)
        adc_div <= adc_div + 10'd1;
    wire adc_toggle = adc_div[9];

    (* syn_preserve = 1 *) reg adc_toggle_meta = 1'b0;
    (* syn_preserve = 1 *) reg adc_toggle_sync = 1'b0;
    reg        adc_toggle_prev = 1'b0;
    reg [11:0] adc_timeout = 12'd0;
    reg        clk_ok = 1'b0;

    always @(posedge clk_fpga) begin
        adc_toggle_meta <= adc_toggle;
        adc_toggle_sync <= adc_toggle_meta;
        adc_toggle_prev <= adc_toggle_sync;
        if (!rst_n) begin
            adc_timeout <= 12'd0;
            clk_ok      <= 1'b0;
        end else if (adc_toggle_sync != adc_toggle_prev) begin
            adc_timeout <= 12'd0;
            clk_ok      <= 1'b1;
        end else if (adc_timeout == 12'd4095) begin
            clk_ok <= 1'b0;
        end else begin
            adc_timeout <= adc_timeout + 12'd1;
        end
    end

    // ADC overload: capture every ADC sample and transfer with a four-phase
    // handshake. Overloads arriving during a transfer remain pending.
    reg ack_sys = 1'b0;
    (* syn_preserve = 1 *) reg ack_meta = 1'b0;
    (* syn_preserve = 1 *) reg ack_adc  = 1'b0;
    reg adc_ovr_q   = 1'b0;
    reg ovr_pending = 1'b0;
    reg ovr_req     = 1'b0;

    always @(posedge adc_clkout) begin
        adc_ovr_q <= adc_ovr;
        ack_meta  <= ack_sys;
        ack_adc   <= ack_meta;

        if (!ovr_req && !ack_adc) begin
            if (ovr_pending || adc_ovr_q) begin
                ovr_req     <= 1'b1;
                ovr_pending <= 1'b0;
            end
        end else begin
            if (adc_ovr_q)
                ovr_pending <= 1'b1;
            if (ovr_req && ack_adc)
                ovr_req <= 1'b0;
        end
    end

    (* syn_preserve = 1 *) reg req_meta = 1'b0;
    (* syn_preserve = 1 *) reg req_sync = 1'b0;
    reg ovr_event = 1'b0;
    always @(posedge clk_fpga) begin
        req_meta  <= ovr_req;
        req_sync  <= req_meta;
        ovr_event <= 1'b0;
        if (!rst_n) begin
            // Keep the handshake running across the initial reset.
            if (req_sync && !ack_sys)
                ack_sys <= 1'b1;
            else if (!req_sync && ack_sys)
                ack_sys <= 1'b0;
        end else if (req_sync && !ack_sys) begin
            ack_sys   <= 1'b1;
            ovr_event <= 1'b1;
        end else if (!req_sync && ack_sys) begin
            ack_sys <= 1'b0;
        end
    end

    // SPI register bank
    wire [5:0]  control;
    wire [31:0] rx_freq;
    wire [31:0] tx_freq;
    wire [15:0] tx_gain;
    wire [4:0]  rx_shift;
    wire        spi_activity;
    wire        i2s_running;

    spi_slave u_spi (
        .clk          (clk_fpga),
        .rst_n        (rst_n),
        .spi_cs_n     (spi_cs_n),
        .spi_sck      (spi_sck),
        .spi_mosi     (spi_mosi),
        .spi_miso_out (spi_miso_out),
        .spi_miso_oe  (spi_miso_oe),
        .clk_ok       (clk_ok),
        .ovr_event    (ovr_event),
        .i2s_running  (i2s_running),
        .control      (control),
        .rx_freq      (rx_freq),
        .tx_freq      (tx_freq),
        .tx_gain      (tx_gain),
        .rx_shift     (rx_shift),
        .activity     (spi_activity)
    );

    // Synchronized hardware transmit request, reserved for the TX chain.
    (* syn_preserve = 1 *) reg tx_en_meta = 1'b0;
    (* syn_preserve = 1 *) reg tx_en_sync = 1'b0;
    always @(posedge clk_fpga) begin
        tx_en_meta <= tx_en;
        tx_en_sync <= tx_en_meta;
    end

    // ADC capture & Gray-coded dual-clock CDC FIFO (adc_clkout -> clk_fpga)
    wire [14:0] adc_fifo_data;
    wire        adc_fifo_valid;
    wire signed [13:0] adc_sample_sys = adc_fifo_data[13:0];

    adc_cdc_fifo #(
        .DATA_W (15),
        .ADDR_W (4)
    ) u_adc_cdc (
        .wr_clk   (adc_clkout),
        .wr_data  ({adc_ovr, adc_data}),
        .rd_clk   (clk_fpga),
        .rst_n    (rst_n),
        .clk_ok   (clk_ok),
        .rd_data  (adc_fifo_data),
        .rd_valid (adc_fifo_valid)
    );

    // Step 3 RX DDC chain: CORDIC -> CIC (/160) -> FIR (/4) -> RX_SHIFT & sat
    wire               rx_iq_valid;
    wire signed [15:0] rx_iq_i;
    wire signed [15:0] rx_iq_q;

    rx_ddc u_rx_ddc (
        .clk       (clk_fpga),
        .rst_n     (rst_n),
        .adc_valid (adc_fifo_valid),
        .adc_data  (adc_sample_sys),
        .rx_freq   (rx_freq),
        .rx_shift  (rx_shift),
        .rx_enable (control[0]),
        .out_valid (rx_iq_valid),
        .out_i     (rx_iq_i),
        .out_q     (rx_iq_q)
    );

    // Philips I2S master (6.144 MHz BCK, 96 kHz LRCK, Left=I, Right=Q)
    i2s_master u_i2s (
        .clk         (clk_fpga),
        .rst_n       (rst_n),
        .rx_valid    (rx_iq_valid),
        .rx_i        (rx_iq_i),
        .rx_q        (rx_iq_q),
        .i2s_bck     (i2s_bck),
        .i2s_lrck    (i2s_lrck),
        .i2s_rx_sd   (i2s_rx_sd),
        .i2s_running (i2s_running)
    );

    // Safe TX outputs until TX DUC step. Register writes cannot enable TX.
    assign dac_data  = 14'b00000000000000;
    assign dac_sleep = 1'b1;

    // ADC serial control remains idle until ADC initialization is added.
    assign adc_sen   = 1'b1;
    assign adc_sclk  = 1'b0;
    assign adc_sdata = 1'b0;
    assign adc_reset = 1'b0;

    // LEDs, active high.
    reg [24:0] heartbeat_count = 25'd0;
    reg [23:0] activity_count = 24'd0;
    always @(posedge clk_fpga) begin
        if (!rst_n) begin
            heartbeat_count <= 25'd0;
            led_heartbeat   <= 1'b0;
            activity_count  <= 24'd0;
            led_tx          <= 1'b0;
        end else begin
            if (heartbeat_count == HEARTBEAT_CYCLES - 25'd1) begin
                heartbeat_count <= 25'd0;
                led_heartbeat   <= ~led_heartbeat;
            end else begin
                heartbeat_count <= heartbeat_count + 25'd1;
            end

            if (spi_activity)
                activity_count <= ACTIVITY_CYCLES;
            else if (activity_count != 24'd0)
                activity_count <= activity_count - 24'd1;

            // Step 2/3 status: steady on when both clocks run; inverted for
            // 100 ms after SPI activity. Later TX builds restore TX indication.
            led_tx <= clk_ok ^ (activity_count != 24'd0);
        end
    end
endmodule
