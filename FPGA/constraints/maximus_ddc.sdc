# Maximus MKII DDC - Full RX DDC + TX DUC timing constraints
# Pin names follow docs/pin_map.md. clk_fpga is FPGA pin 124.
create_clock -name clk_61m44 -period 16.276 [get_ports {clk_fpga}]
create_clock -name adc_clkout -period 16.276 [get_ports {adc_clkout}]

# Virtual clock representing Si5351C CLK1 -> AD9744 CLOCK (related in-phase 61.44 MHz clock).
create_clock -name clk_dac -period 16.276

# The two 61.44 MHz domains (clk_61m44/clk_dac vs adc_clkout) communicate only
# through synchronizers and the Gray-coded ADC CDC FIFO.
set_clock_groups -asynchronous -group {clk_61m44 clk_dac} -group {adc_clkout}

# Asynchronous / 2-FF synchronized Pill inputs.
set_false_path -from [get_ports {spi_cs_n spi_sck spi_mosi tx_en i2s_tx_sd}]

# ADS4145 parallel CMOS: minimum setup 3.1 ns, minimum hold 3.2 ns.
# input delay max = period - setup; input delay min = hold.
set_input_delay -clock adc_clkout -max 13.176 [get_ports {adc_data[*] adc_ovr}]
set_input_delay -clock adc_clkout -min 3.200 [get_ports {adc_data[*] adc_ovr}]

# AD9744 parallel CMOS DAC: t_S = 2.0 ns, t_H = 1.5 ns.
# Launched on posedge clk_61m44 (pin 124 ~8.0 ns clock-tree delay centers data for posedge clk_dac).
set_output_delay -clock clk_dac -max 2.000 [get_ports {dac_data[*]}]
set_output_delay -clock clk_dac -min -1.500 [get_ports {dac_data[*]}]

# Slow, constant, or asynchronous outputs.
set_false_path -to [get_ports {led_heartbeat led_tx dac_sleep i2s_lrck i2s_bck i2s_rx_sd adc_sen adc_sclk adc_sdata adc_reset spi_miso_out spi_miso_oe}]
