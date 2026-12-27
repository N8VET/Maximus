// maximus_ddc_top.v - Maximus MKII DDC, Full 61.44 MHz RX DDC + TX DUC
// Port names follow docs/pin_map.md; register contract follows docs/register_map.md.
module maximus_ddc_top #(
    parameter [10:0]  RESET_CYCLES     = 11'd1024,
    parameter [24:0]  HEARTBEAT_CYCLES = 25'd30720000,
    parameter [10:0]  TX_WAKEUP_CYCLES = 11'd1024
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

    output reg         led_heartbeat = 1'b0, // pin 99, 0.5 s heartbeat
    output reg         led_tx        = 1'b0  // pin 98, STATUS[2] TX active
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
    wire        tx_active;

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
        .tx_active    (tx_active),
        .i2s_running  (i2s_running),
        .control      (control),
        .rx_freq      (rx_freq),
        .tx_freq      (tx_freq),
        .tx_gain      (tx_gain),
        .rx_shift     (rx_shift),
        .activity     (spi_activity)
    );

    // 2-FF synchronized hardware transmit enable (pin 42, active high)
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

    // RX DDC chain: CORDIC -> CIC (/160) -> FIR (/4) -> RX_SHIFT & sat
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

    // Full-duplex Philips I2S master (6.144 MHz BCK, 96 kHz LRCK, Left=I, Right=Q)
    wire               tx_iq_valid;
    wire signed [15:0] tx_iq_i;
    wire signed [15:0] tx_iq_q;

    i2s_master u_i2s (
        .clk         (clk_fpga),
        .rst_n       (rst_n),
        .rx_valid    (rx_iq_valid),
        .rx_i        (rx_iq_i),
        .rx_q        (rx_iq_q),
        .tx_valid    (tx_iq_valid),
        .tx_i        (tx_iq_i),
        .tx_q        (tx_iq_q),
        .i2s_bck     (i2s_bck),
        .i2s_lrck    (i2s_lrck),
        .i2s_rx_sd   (i2s_rx_sd),
        .i2s_tx_sd   (i2s_tx_sd),
        .i2s_running (i2s_running)
    );

    // TX DUC chain: I2S / +1 kHz tone -> TX_GAIN -> FIR (x4) -> CIC (x160) -> CORDIC -> AD9744
    tx_duc #(
        .WAKEUP_CYCLES (TX_WAKEUP_CYCLES)
    ) u_tx_duc (
        .clk             (clk_fpga),
        .rst_n           (rst_n),
        .clk_ok          (clk_ok),
        .tx_en_sync      (tx_en_sync),
        .sw_tx_en        (control[1]),
        .dac_sleep_force (control[3]),
        .tone_en         (control[4]),
        .tone_use_gain   (control[5]),
        .tx_freq         (tx_freq),
        .tx_gain         (tx_gain),
        .i2s_tx_valid    (tx_iq_valid),
        .i2s_tx_i        (tx_iq_i),
        .i2s_tx_q        (tx_iq_q),
        .dac_data        (dac_data),
        .dac_sleep       (dac_sleep),
        .tx_active       (tx_active)
    );

    // ADC serial control remains idle until ADC initialization is added.
    assign adc_sen   = 1'b1;
    assign adc_sclk  = 1'b0;
    assign adc_sdata = 1'b0;
    assign adc_reset = 1'b0;

    // LEDs, active high (docs/register_map.md):
    //   LED2 (pin 99): 0.5 s heartbeat whenever CLK_FPGA runs
    //   LED3 (pin 98): on when STATUS[2] (TX active) = 1
    reg [24:0] heartbeat_count = 25'd0;
    always @(posedge clk_fpga) begin
        if (!rst_n) begin
            heartbeat_count <= 25'd0;
            led_heartbeat   <= 1'b0;
            led_tx          <= 1'b0;
        end else begin
            if (heartbeat_count == HEARTBEAT_CYCLES - 25'd1) begin
                heartbeat_count <= 25'd0;
                led_heartbeat   <= ~led_heartbeat;
            end else begin
                heartbeat_count <= heartbeat_count + 25'd1;
            end

            led_tx <= tx_active;
        end
    end
endmodule
