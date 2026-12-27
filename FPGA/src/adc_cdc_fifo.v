// adc_cdc_fifo.v - Gray-coded dual-clock async FIFO for ADS4145 ADC -> clk_fpga
// Transfers 14-bit signed ADC samples + OVR from adc_clkout (61.44 MHz)
// to clk_fpga (61.44 MHz). Both clocks are mesochronous (Si5351C).
// Starts reading once half-full (>= 6 of 16 entries) so fixed phase offset
// never causes underflow or overflow in steady state.
module adc_cdc_fifo #(
    parameter DATA_W = 15,   // {adc_ovr, adc_data[13:0]}
    parameter ADDR_W = 4     // 16 entries
)(
    // Write domain: adc_clkout (61.44 MHz)
    input  wire              wr_clk,
    input  wire [DATA_W-1:0] wr_data,

    // Read domain: clk_fpga (61.44 MHz)
    input  wire              rd_clk,
    input  wire              rst_n,      // active-low reset in rd_clk domain
    input  wire              clk_ok,     // both 61.44 MHz clocks alive
    output reg  [DATA_W-1:0] rd_data = {DATA_W{1'b0}},
    output reg               rd_valid = 1'b0
);
    localparam DEPTH = (1 << ADDR_W);
    localparam [ADDR_W:0] START_LEVEL = 5'd6;

    // Combined active-low reset for FIFO (resets cleanly if either clock drops)
    wire fifo_rst_n = rst_n && clk_ok;

    // Async-assert, sync-deassert reset into wr_clk domain
    (* syn_preserve = 1 *) reg wr_rst_meta = 1'b0;
    (* syn_preserve = 1 *) reg wr_rst_n    = 1'b0;
    always @(posedge wr_clk or negedge fifo_rst_n) begin
        if (!fifo_rst_n) begin
            wr_rst_meta <= 1'b0;
            wr_rst_n    <= 1'b0;
        end else begin
            wr_rst_meta <= 1'b1;
            wr_rst_n    <= wr_rst_meta;
        end
    end

    // Storage array (small 16x15 register file)
    reg [DATA_W-1:0] mem [0:DEPTH-1];

    // Binary / Gray conversion helpers
    function [ADDR_W:0] bin2gray(input [ADDR_W:0] b);
        bin2gray = b ^ (b >> 1);
    endfunction

    function [ADDR_W:0] gray2bin(input [ADDR_W:0] g);
        integer k;
        begin
            gray2bin[ADDR_W] = g[ADDR_W];
            for (k = ADDR_W - 1; k >= 0; k = k - 1)
                gray2bin[k] = gray2bin[k+1] ^ g[k];
        end
    endfunction

    // ---------------- Write domain (adc_clkout) ----------------
    reg [DATA_W-1:0] wr_data_q = {DATA_W{1'b0}};
    reg [ADDR_W:0]   wr_bin    = {(ADDR_W+1){1'b0}};
    reg [ADDR_W:0]   wr_gray   = {(ADDR_W+1){1'b0}};

    (* syn_preserve = 1 *) reg [ADDR_W:0] rd_gray_w1 = {(ADDR_W+1){1'b0}};
    (* syn_preserve = 1 *) reg [ADDR_W:0] rd_gray_w2 = {(ADDR_W+1){1'b0}};

    wire [ADDR_W:0] wr_bin_next  = wr_bin + {{ADDR_W{1'b0}}, 1'b1};
    wire [ADDR_W:0] wr_gray_next = bin2gray(wr_bin_next);
    wire wr_full = (wr_gray_next == {~rd_gray_w2[ADDR_W:ADDR_W-1], rd_gray_w2[ADDR_W-2:0]});

    always @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_data_q  <= {DATA_W{1'b0}};
            wr_bin     <= {(ADDR_W+1){1'b0}};
            wr_gray    <= {(ADDR_W+1){1'b0}};
            rd_gray_w1 <= {(ADDR_W+1){1'b0}};
            rd_gray_w2 <= {(ADDR_W+1){1'b0}};
        end else begin
            // Register ADC pins directly on rising edge of adc_clkout
            wr_data_q  <= wr_data;
            rd_gray_w1 <= rd_gray;
            rd_gray_w2 <= rd_gray_w1;

            if (!wr_full) begin
                mem[wr_bin[ADDR_W-1:0]] <= wr_data_q;
                wr_bin  <= wr_bin_next;
                wr_gray <= wr_gray_next;
            end
        end
    end

    // ---------------- Read domain (clk_fpga) ----------------
    reg [ADDR_W:0] rd_bin  = {(ADDR_W+1){1'b0}};
    reg [ADDR_W:0] rd_gray = {(ADDR_W+1){1'b0}};
    reg            rd_active = 1'b0;

    (* syn_preserve = 1 *) reg [ADDR_W:0] wr_gray_r1 = {(ADDR_W+1){1'b0}};
    (* syn_preserve = 1 *) reg [ADDR_W:0] wr_gray_r2 = {(ADDR_W+1){1'b0}};

    wire [ADDR_W:0] wr_bin_sync = gray2bin(wr_gray_r2);
    wire [ADDR_W:0] used_count  = wr_bin_sync - rd_bin;
    wire rd_empty = (wr_gray_r2 == rd_gray);
    wire [ADDR_W:0] rd_bin_next  = rd_bin + {{ADDR_W{1'b0}}, 1'b1};
    wire [ADDR_W:0] rd_gray_next = bin2gray(rd_bin_next);

    always @(posedge rd_clk) begin
        if (!fifo_rst_n) begin
            rd_bin     <= {(ADDR_W+1){1'b0}};
            rd_gray    <= {(ADDR_W+1){1'b0}};
            wr_gray_r1 <= {(ADDR_W+1){1'b0}};
            wr_gray_r2 <= {(ADDR_W+1){1'b0}};
            rd_active  <= 1'b0;
            rd_data    <= {DATA_W{1'b0}};
            rd_valid   <= 1'b0;
        end else begin
            wr_gray_r1 <= wr_gray;
            wr_gray_r2 <= wr_gray_r1;

            if (!rd_active) begin
                rd_valid <= 1'b0;
                if (used_count >= START_LEVEL)
                    rd_active <= 1'b1;
            end else if (!rd_empty) begin
                rd_data  <= mem[rd_bin[ADDR_W-1:0]];
                rd_valid <= 1'b1;
                rd_bin   <= rd_bin_next;
                rd_gray  <= rd_gray_next;
            end else begin
                // Underflow protection: re-prime to half-full
                rd_active <= 1'b0;
                rd_valid  <= 1'b0;
            end
        end
    end
endmodule
