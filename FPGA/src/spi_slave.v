// spi_slave.v - Maximus MKII 40-bit SPI mode 0 register slave
// Contract: docs/register_map.md. MSB first; command bit 7: 1 = read, 0 = write.
// All protocol logic runs on the 61.44 MHz system clock.
module spi_slave (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        spi_cs_n,
    input  wire        spi_sck,
    input  wire        spi_mosi,
    output reg         spi_miso_out = 1'b0,
    output wire        spi_miso_oe,

    input  wire        clk_ok,
    input  wire        ovr_event,
    input  wire        tx_active,
    input  wire        i2s_running,
    output reg  [5:0]  control = 6'h01,
    output reg  [31:0] rx_freq = 32'h1D555555,
    output reg  [31:0] tx_freq = 32'h1D555555,
    output reg  [15:0] tx_gain = 16'd0,
    output reg  [4:0]  rx_shift = 5'd0,
    output reg         activity = 1'b0
);
    localparam [6:0] A_VERSION    = 7'h00;
    localparam [6:0] A_STATUS     = 7'h01;
    localparam [6:0] A_CONTROL    = 7'h02;
    localparam [6:0] A_RX_FREQ    = 7'h03;
    localparam [6:0] A_TX_FREQ    = 7'h04;
    localparam [6:0] A_TX_GAIN    = 7'h05;
    localparam [6:0] A_RX_SHIFT   = 7'h06;
    localparam [6:0] A_ADC_SPI    = 7'h07;
    localparam [6:0] A_SCRATCH    = 7'h08;
    localparam [6:0] A_ADC_ERRORS = 7'h09;

    // Two-flip-flop synchronizers with equal delay, followed by edge history.
    (* syn_preserve = 1 *) reg cs_meta   = 1'b1;
    (* syn_preserve = 1 *) reg cs_sync   = 1'b1;
    (* syn_preserve = 1 *) reg sck_meta  = 1'b0;
    (* syn_preserve = 1 *) reg sck_sync  = 1'b0;
    (* syn_preserve = 1 *) reg mosi_meta = 1'b0;
    (* syn_preserve = 1 *) reg mosi_sync = 1'b0;
    reg cs_prev  = 1'b1;
    reg sck_prev = 1'b0;

    always @(posedge clk) begin
        cs_meta   <= spi_cs_n;
        cs_sync   <= cs_meta;
        cs_prev   <= cs_sync;
        sck_meta  <= spi_sck;
        sck_sync  <= sck_meta;
        sck_prev  <= sck_sync;
        mosi_meta <= spi_mosi;
        mosi_sync <= mosi_meta;
    end

    wire cs_fall  =  cs_prev && !cs_sync;
    wire cs_rise  = !cs_prev &&  cs_sync;
    wire sck_rise = !sck_prev && sck_sync;

    // docs/register_map.md: release MISO as soon as the physical CS rises.
    assign spi_miso_oe = ~spi_cs_n & rst_n;

    reg        active = 1'b0;
    reg [6:0]  bit_count = 7'd0;       // saturates; cannot wrap back to 40
    reg [7:0]  command = 8'd0;
    reg [31:0] write_data = 32'd0;
    reg        read_load = 1'b0;
    reg        read_shift = 1'b0;
    reg [30:0] read_data = 31'd0;

    reg [31:0] scratch = 32'd0;
    reg        ovr_sticky = 1'b0;
    reg        adc_lost = 1'b0;

    // Full RX+TX build: STATUS[2] = tx_active, STATUS[3] = i2s_running.
    wire [31:0] status = {26'd0, adc_lost, 1'b0, i2s_running, tx_active, ovr_sticky, clk_ok};

    reg [31:0] read_mux;
    always @(*) begin
        case (command[6:0])
            A_VERSION:    read_mux = 32'h4D320100;
            A_STATUS:     read_mux = status;
            A_CONTROL:    read_mux = {26'd0, control};
            A_RX_FREQ:    read_mux = rx_freq;
            A_TX_FREQ:    read_mux = tx_freq;
            A_TX_GAIN:    read_mux = {16'd0, tx_gain};
            A_RX_SHIFT:   read_mux = {27'd0, rx_shift};
            A_SCRATCH:    read_mux = scratch;
            A_ADC_ERRORS: read_mux = 32'd0;
            default:      read_mux = 32'd0; // ADC_SPI is write-only
        endcase
    end

    wire commit = cs_rise && active && (bit_count == 7'd40) && !command[7];
    wire clear_ovr  = commit && (command[6:0] == A_STATUS) && write_data[1];
    wire clear_lost = commit && (command[6:0] == A_STATUS) && write_data[5];
    wire adc_write  = commit && (command[6:0] == A_ADC_SPI);

    always @(posedge clk) begin
        if (!rst_n) begin
            active       <= 1'b0;
            bit_count    <= 7'd0;
            command      <= 8'd0;
            write_data   <= 32'd0;
            read_load    <= 1'b0;
            read_shift   <= 1'b0;
            read_data    <= 31'd0;
            spi_miso_out <= 1'b0;
            control      <= 6'h01;
            rx_freq      <= 32'h1D555555;
            tx_freq      <= 32'h1D555555;
            tx_gain      <= 16'd0;
            rx_shift     <= 5'd0;
            scratch      <= 32'd0;
            ovr_sticky   <= 1'b0;
            adc_lost     <= 1'b0;
            activity     <= 1'b0;
        end else begin
            read_load  <= 1'b0;
            read_shift <= 1'b0;
            activity   <= 1'b0;

            if (read_load) begin
                spi_miso_out <= read_mux[31];
                read_data    <= read_mux[30:0];
            end else if (read_shift) begin
                spi_miso_out <= read_data[30];
                read_data    <= {read_data[29:0], 1'b0};
            end

            if (cs_fall) begin
                active       <= 1'b1;
                bit_count    <= 7'd0;
                command      <= 8'd0;
                write_data   <= 32'd0;
                read_load    <= 1'b0;
                read_shift   <= 1'b0;
                spi_miso_out <= 1'b0;
                activity     <= 1'b1;
            end else if (cs_rise) begin
                active       <= 1'b0;
                bit_count    <= 7'd0;
                read_load    <= 1'b0;
                read_shift   <= 1'b0;
                spi_miso_out <= 1'b0;
                if (commit) begin
                    case (command[6:0])
                        A_CONTROL:  control  <= write_data[5:0];
                        A_RX_FREQ:  if (!write_data[31]) rx_freq <= write_data;
                        A_TX_FREQ:  if (!write_data[31]) tx_freq <= write_data;
                        A_TX_GAIN:  tx_gain  <= write_data[15:0];
                        A_RX_SHIFT: rx_shift <= write_data[4:0];
                        A_SCRATCH:  scratch  <= write_data;
                        default: ;
                    endcase
                end
            end else if (active && !cs_sync && sck_rise) begin
                if (bit_count != 7'd127)
                    bit_count <= bit_count + 7'd1;

                if (bit_count < 7'd8) begin
                    command <= {command[6:0], mosi_sync};
                    if (bit_count == 7'd7 && command[6])
                        read_load <= 1'b1;
                end else if (bit_count < 7'd40) begin
                    write_data <= {write_data[30:0], mosi_sync};
                    if (command[7] && bit_count < 7'd39)
                        read_shift <= 1'b1;
                end
            end

            // A new overload wins over a simultaneous write-1-to-clear.
            if (ovr_event)
                ovr_sticky <= 1'b1;
            else if (clear_ovr)
                ovr_sticky <= 1'b0;

            // ADC serial commands not yet implemented; report discarded writes.
            if (adc_write)
                adc_lost <= 1'b1;
            else if (clear_lost)
                adc_lost <= 1'b0;
        end
    end
endmodule
