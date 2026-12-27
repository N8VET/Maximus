// Self-checking testbench for src/spi_slave.v
// iverilog -g2005 -Wall -s tb_spi_slave -o tb_spi_slave.vvp ../src/spi_slave.v tb_spi_slave.v
// vvp tb_spi_slave.vvp
`timescale 1ns/1ps
module tb_spi_slave;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg cs_n = 1'b1;
    reg sck = 1'b0;
    reg mosi = 1'b0;
    reg clk_ok = 1'b0;
    reg ovr_event = 1'b0;
    wire miso_out, miso_oe;
    wire miso = miso_oe ? miso_out : 1'bz;
    wire [5:0] control;
    wire [31:0] rx_freq, tx_freq;
    wire [15:0] tx_gain;
    wire [4:0] rx_shift;
    wire activity;

    real high_time = 100.0;
    real low_time = 100.0;
    integer errors = 0;
    integer checks = 0;
    integer n;

    always #8.138 clk = ~clk;

    spi_slave dut (
        .clk(clk), .rst_n(rst_n),
        .spi_cs_n(cs_n), .spi_sck(sck), .spi_mosi(mosi),
        .spi_miso_out(miso_out), .spi_miso_oe(miso_oe),
        .clk_ok(clk_ok), .ovr_event(ovr_event), .tx_active(1'b0), .i2s_running(1'b0),
        .control(control), .rx_freq(rx_freq), .tx_freq(tx_freq),
        .tx_gain(tx_gain), .rx_shift(rx_shift), .activity(activity)
    );

    task check;
        input [31:0] actual;
        input [31:0] expected;
        input [8*64-1:0] label_text;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL: %0s at %0t: got %h, expected %h", label_text, $time, actual, expected);
            end
        end
    endtask

    // Send nbits bits. For reads, check every returned bit at the rising edge.
    task transfer;
        input [7:0] cmd;
        input [31:0] data;
        input integer nbits;
        input check_read;
        input [31:0] expected;
        output [31:0] result;
        integer k;
            begin
            result = 32'd0;
            cs_n = 1'b0;
            mosi = 1'b0;
            #200;
            check({31'd0, miso_oe}, 32'd1, "MISO enabled while CS low");
            for (k = 0; k < nbits; k = k + 1) begin
                if (k < 8)
                    mosi = cmd[7-k];
                else if (k < 40)
                    mosi = data[39-k];
                else
                    mosi = 1'b1;
                // MOSI changes on the falling edge; the first bit is set here.
                #20;
                sck = 1'b1;
                if (k < 8)
                    check({31'd0, miso}, 32'd0, "MISO low during command");
                else if (k < 40) begin
                    result = {result[30:0], miso};
                    if (check_read)
                        check({31'd0, miso}, {31'd0, expected[39-k]}, "read data bit");
                    if (!cmd[7])
                        check({31'd0, miso}, 32'd0, "MISO low during write");
                end
                # (high_time);
                sck = 1'b0;
                # (low_time - 20.0);
            end
            mosi = 1'b0;
            #200;
            cs_n = 1'b1;
            #1;
            check({31'd0, miso_oe}, 32'd0, "MISO released when CS rises");
            #200;
        end
    endtask

    task wr_n;
        input [6:0] addr;
        input [31:0] data;
        input integer nbits;
        reg [31:0] unused;
        begin
            transfer({1'b0, addr}, data, nbits, 1'b0, 32'd0, unused);
        end
    endtask

    task wr;
        input [6:0] addr;
        input [31:0] data;
        begin
            wr_n(addr, data, 40);
        end
    endtask

    task rd_check;
        input [6:0] addr;
        input [31:0] expected;
        reg [31:0] value;
        begin
            transfer({1'b1, addr}, 32'd0, 40, 1'b1, expected, value);
            check(value, expected, "register read");
        end
    endtask

    task defaults;
        begin
            rd_check(7'h00, 32'h4D320100);
            rd_check(7'h01, 32'h00000000);
            rd_check(7'h02, 32'h00000001);
            rd_check(7'h03, 32'h1D555555);
            rd_check(7'h04, 32'h1D555555);
            rd_check(7'h05, 32'h00000000);
            rd_check(7'h06, 32'h00000000);
            rd_check(7'h07, 32'h00000000);
            rd_check(7'h08, 32'h00000000);
            rd_check(7'h09, 32'h00000000);
            rd_check(7'h7F, 32'h00000000);
        end
    endtask

    task pulse_ovr;
        begin
            @(negedge clk);
            ovr_event = 1'b1;
            @(negedge clk);
            ovr_event = 1'b0;
        end
    endtask

    initial begin
        #300;
        check({31'd0, miso_oe}, 32'd0, "MISO high-Z during reset");
        @(negedge clk);
        rst_n = 1'b1;
        #300;
        defaults;

        // 1 MHz bring-up speed.
        high_time = 500.0;
        low_time = 500.0;
        wr(7'h08, 32'hA5A55A5A);
        rd_check(7'h08, 32'hA5A55A5A);
        wr(7'h08, 32'h5A5AA5A5);
        rd_check(7'h08, 32'h5A5AA5A5);

        // 5 MHz, 50%, 40% and 60% duty cycles.
        high_time = 100.0; low_time = 100.0;
        wr(7'h08, 32'h80000001);
        rd_check(7'h08, 32'h80000001);
        high_time = 80.0; low_time = 120.0;
        wr(7'h08, 32'h01234567);
        rd_check(7'h08, 32'h01234567);
        high_time = 120.0; low_time = 80.0;
        wr(7'h08, 32'hFEDCBA98);
        rd_check(7'h08, 32'hFEDCBA98);
        high_time = 100.0; low_time = 100.0;

        // Register masks and frequency validation.
        wr(7'h02, 32'hFFFFFFFF);
        rd_check(7'h02, 32'h0000003F);
        check({26'd0, control}, 32'h3F, "CONTROL output");
        wr(7'h02, 32'h00000001);
        wr(7'h03, 32'h12345678);
        wr(7'h04, 32'h07654321);
        rd_check(7'h03, 32'h12345678);
        rd_check(7'h04, 32'h07654321);
        wr(7'h03, 32'h80000000);
        wr(7'h04, 32'hFFFFFFFF);
        rd_check(7'h03, 32'h12345678);
        rd_check(7'h04, 32'h07654321);
        wr(7'h05, 32'hFFFFABCD);
        rd_check(7'h05, 32'h0000ABCD);
        wr(7'h06, 32'hFFFFFFE5);
        rd_check(7'h06, 32'h00000005);

        // Read-only and unmapped registers.
        wr(7'h00, 32'h0);
        rd_check(7'h00, 32'h4D320100);
        wr(7'h09, 32'h1234);
        rd_check(7'h09, 32'h0);
        wr(7'h40, 32'hFFFFFFFF);
        rd_check(7'h40, 32'h0);

        // Every incomplete length, plus overlong frames including counter wrap.
        wr(7'h08, 32'hCAFEBABE);
        for (n = 0; n < 40; n = n + 1) begin
            wr_n(7'h08, 32'h11111111, n);
            check(dut.scratch, 32'hCAFEBABE, "short frame discarded");
        end
        wr_n(7'h08, 32'h22222222, 41);
        wr_n(7'h08, 32'h33333333, 64);
        wr_n(7'h08, 32'h44444444, 104);
        wr_n(7'h08, 32'h55555555, 168);
        rd_check(7'h08, 32'hCAFEBABE);

        // SCK activity while CS is high is ignored.
        sck = 1'b1; #100; sck = 1'b0; #100;
        rd_check(7'h08, 32'hCAFEBABE);

        // Status and write-1-to-clear.
        clk_ok = 1'b1;
        rd_check(7'h01, 32'h00000001);
        pulse_ovr;
        rd_check(7'h01, 32'h00000003);
        rd_check(7'h01, 32'h00000003);
        wr(7'h01, 32'h00000000);
        rd_check(7'h01, 32'h00000003);
        wr_n(7'h01, 32'h00000002, 39);
        rd_check(7'h01, 32'h00000003);
        wr(7'h01, 32'h00000002);
        rd_check(7'h01, 32'h00000001);

        // Simultaneous overload and clear: force the clear commit condition
        // by monitoring the DUT's commit cycle.
        pulse_ovr;
        fork
            wr(7'h01, 32'h00000002);
            begin
                @(posedge dut.clear_ovr);
                ovr_event = 1'b1;
                @(posedge clk);
                #1;
                ovr_event = 1'b0;
            end
        join
        rd_check(7'h01, 32'h00000003);
        wr(7'h01, 32'h00000002);

        // Step 2 reports unsupported ADC serial writes as lost.
        wr(7'h07, 32'h00003D80);
        rd_check(7'h07, 32'h00000000);
        rd_check(7'h01, 32'h00000021);
        wr(7'h01, 32'h00000020);
        rd_check(7'h01, 32'h00000001);

        // Reset restores safe defaults.
        clk_ok = 1'b0;
        @(negedge clk);
        rst_n = 1'b0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        #300;
        defaults;

        if (errors == 0)
            $display("PASS: tb_spi_slave, %0d checks", checks);
        else
            $display("FAIL: tb_spi_slave, %0d errors in %0d checks", errors, checks);
        $finish;
    end

    // Verify that SCRATCH changes only after CS has risen (or during reset).
    always @(dut.scratch) begin
        #0.1;
        if (rst_n && !cs_n) begin
            errors = errors + 1;
            $display("FAIL: SCRATCH changed before CS rising at %0t", $time);
        end
    end

    initial begin
        #2000000;
        $display("FAIL: timeout");
        $finish;
    end
endmodule
