# Maximus MKII DDC - Step 3 timing constraints
# Pin names follow docs/pin_map.md. clk_fpga is FPGA pin 124.
create_clock -name clk_61m44 -period 16.276 [get_ports {clk_fpga}]
create_clock -name adc_clkout -period 16.276 [get_ports {adc_clkout}]

# The two domains communicate only through synchronizers and the Gray-coded ADC CDC FIFO.
set_clock_groups -asynchronous -group {clk_61m44} -group {adc_clkout}

# Asynchronous Pill inputs. SPI data and clock are synchronized in the core.
set_false_path -from [get_ports {spi_cs_n spi_sck spi_mosi tx_en}]

# ADS4145 parallel CMOS: minimum setup 3.1 ns, minimum hold 3.2 ns.
# input delay max = period - setup; input delay min = hold.
set_input_delay -clock adc_clkout -max 13.176 [get_ports {adc_data[*] adc_ovr}]
set_input_delay -clock adc_clkout -min 3.200 [get_ports {adc_data[*] adc_ovr}]

# Slow, constant, or asynchronous outputs.
set_false_path -to [get_ports {led_heartbeat led_tx dac_sleep dac_data[*] i2s_lrck i2s_bck i2s_rx_sd adc_sen adc_sclk adc_sdata adc_reset spi_miso_out spi_miso_oe}]
