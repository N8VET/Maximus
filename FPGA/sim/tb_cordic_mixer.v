// Testbench: feeds ADC samples from adc_in.txt, writes I/Q to iq_out.txt
`timescale 1ns/1ps
module tb_cordic_mixer;
    parameter N = 65536;
    reg clk = 0, rst = 1;
    reg  [31:0] freq_word;
    reg  signed [13:0] adc;
    wire signed [23:0] i_out, q_out;
    reg  [13:0] mem [0:N-1];
    integer k, f;

    cordic_mixer dut(.clk(clk), .rst(rst), .freq_word(freq_word),
                     .adc(adc), .i_out(i_out), .q_out(q_out));

    always #8.138 clk = ~clk;   // 61.44 MHz

    initial begin
        $readmemh("adc_in.txt", mem);
        if (!$value$plusargs("fw=%d", freq_word)) freq_word = 0;
        f = $fopen("iq_out.txt", "w");
        adc = 0;
        @(posedge clk); @(posedge clk); rst = 0;
        for (k = 0; k < N + 40; k = k + 1) begin
            adc <= (k < N) ? mem[k] : 14'sd0;
            @(posedge clk);
            $fwrite(f, "%0d %0d\n", i_out, q_out);
        end
        $fclose(f);
        $finish;
    end
endmodule
