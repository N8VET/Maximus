# Maximus MKII FPGA pin map (frozen)

> **Source of truth:** `Maximus DDC prototype.pdf`, Rev 1.0.
> **`T20Q144 schematic symbol pin groups.xlsx` is obsolete and must NOT be used for pin assignments.**

Device: Efinix Trion **T20Q144I4**, schematic reference **U9**.
Resource names and banks were checked against the installed Efinity 2026.2
device database: `C:\Efinity\2026.2\pt\db\package\oph_159x242_b17_d3_144.xml`
and `C:\Efinity\2026.2\pt\db\die\oph_159x242_b17_d3.xml`, selected for T20Q144
by `C:\Efinity\2026.2\pt\db\devicemap.csv`.

Verified: **118 connected pins** (78 signal/configuration pins and 40 power/ground
pins), plus **26 intentionally unconnected pins** = all 144 pins.
Every schematic FPGA pin name matches Efinity. Directions are from the FPGA's point of view.

## Efinity Interface Designer settings

- In `.peri.xml`, put the **Efinity resource** column into `gpio_def`.
  Left and right pins use the short resource name (for example `GPIOR_76`);
  the full pad name (for example `GPIOR_76_PLLIN0`) is listed separately.
- Pill pins 38–43 and 45–47 are LVDS-capable pins used as single-ended 3.3 V GPIO.
  Set `is_lvds_gpio="true"` for these nine pins and `is_lvds_gpio="false"` for
  GPIOL/GPIOR pins. These pins support only a weak pull-up; they have **no
  internal pull-down**, no Schmitt trigger and no variable drive strength.
  Do not configure any LVDS differential pairs on this board.
- Set every bank explicitly as listed below. Efinity's default for the ADC
  banks is 3.3 V, which is wrong for this board.

## I/O banks

| Bank | VCCIO pin(s) | Supply | Efinity I/O standard | Use |
|---|---|---|---|---|
| 1A | 23 | 3V3_D | 3.3 V LVTTL / LVCMOS | Configuration flash, JTAG, CDONE, CRESET_N |
| 1B | 21 | 1V8_D | 1.8 V LVCMOS | ADC serial control |
| 1C | 12 | 1V8_D | 1.8 V LVCMOS | ADC D0–D2 and reset |
| 1D | 12 | 1V8_D | 1.8 V LVCMOS | ADC D3–D5 |
| 1E | 143 | 1V8_D | 1.8 V LVCMOS | ADC D6–D13, OVR, ADC CLKOUT |
| 3A | 122 | 3V3_D | 3.3 V LVTTL / LVCMOS | CLK_FPGA, DAC DB2–DB13 |
| 3B | 95 | 3V3_D | 3.3 V LVTTL / LVCMOS | DAC DB0–DB1, DAC SLEEP |
| 3C | 95 | 3V3_D | 3.3 V LVTTL / LVCMOS | LEDs, J10 |
| 3D | 91 | 3V3_D | 3.3 V LVTTL / LVCMOS | J10 |
| 3E | 88 | 3V3_D | 3.3 V LVTTL / LVCMOS | Configuration straps, J10 |
| 4A | 62, 63 | 3V3_D | 3.3 V LVTTL / LVCMOS | No connected signals |
| 4B | 51, 52 | 3V3_D | 3.3 V LVTTL / LVCMOS | Pill I²S, SPI, TX_EN |

## Clocks

The Si5351C U13 uses the 38.4 MHz reference through U12. Its three 61.44 MHz outputs are CLK0 → FPGA pin 124, CLK1 → AD9744 U18 CLOCK (pin 28) through R10 22 Ω, and CLK4 → ADS4145 U14 CLKP (pin 10) through R7 22 Ω. CLK_DAC does not connect to the FPGA.

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| clk_fpga | 124 | GPIOR_76 | GPIOR_76_PLLIN0 | 3A | 3.3 V LVTTL / LVCMOS | Input | Sheet 4: CLK_FPGA from Si5351C U13 CLK0 (pin 13), through R9 22 Ω | No pull. PLL_TR0/PLL_TR1 reference input; use as the direct 61.44 MHz system clock |
| adc_clkout | 132 | GPIOL_74 | GPIOL_74_PLLIN0 | 1E | 1.8 V LVCMOS | Input | Sheet 4: ADS4145 U14 CLKOUT (pin 5), through RN1 22 Ω | No pull. PLL_TL0/PLL_TL1 reference input; capture ADC data and OVR on its rising edge |

## ADS4145 ADC

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| adc_data[0] | 10 | GPIOL_32 | GPIOL_32_CTRL4_CDI7 | 1C | 1.8 V LVCMOS | Input | Sheet 4: U14 D0 (pin 33), through RN4 22 Ω | No pull; LSB |
| adc_data[1] | 8 | GPIOL_40 | GPIOL_40_CDI8 | 1C | 1.8 V LVCMOS | Input | Sheet 4: U14 D1 (pin 34), through RN4 22 Ω | No pull |
| adc_data[2] | 7 | GPIOL_41 | GPIOL_41_CDI9 | 1C | 1.8 V LVCMOS | Input | Sheet 4: U14 D2 (pin 37), through RN4 22 Ω | No pull |
| adc_data[3] | 6 | GPIOL_46 | GPIOL_46 | 1D | 1.8 V LVCMOS | Input | Sheet 4: U14 D3 (pin 38), through RN4 22 Ω | No pull |
| adc_data[4] | 4 | GPIOL_54 | GPIOL_54_CDI11 | 1D | 1.8 V LVCMOS | Input | Sheet 4: U14 D4 (pin 39), through RN3 22 Ω | No pull |
| adc_data[5] | 3 | GPIOL_53 | GPIOL_53_CDI10 | 1D | 1.8 V LVCMOS | Input | Sheet 4: U14 D5 (pin 40), through RN3 22 Ω | No pull |
| adc_data[6] | 144 | GPIOL_64 | GPIOL_64 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D6 (pin 41), through RN3 22 Ω | No pull |
| adc_data[7] | 142 | GPIOL_66 | GPIOL_66_CDI12 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D7 (pin 42), through RN3 22 Ω | No pull |
| adc_data[8] | 141 | GPIOL_65 | GPIOL_65 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D8 (pin 43), through RN2 22 Ω | No pull |
| adc_data[9] | 140 | GPIOL_67 | GPIOL_67_CDI13 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D9 (pin 44), through RN2 22 Ω | No pull |
| adc_data[10] | 139 | GPIOL_68 | GPIOL_68 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D10 (pin 45), through RN2 22 Ω | No pull |
| adc_data[11] | 138 | GPIOL_69 | GPIOL_69_CBSEL1 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D11 (pin 46), through RN2 22 Ω | No pull |
| adc_data[12] | 137 | GPIOL_70 | GPIOL_70_CBSEL0 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D12 (pin 47), through RN1 22 Ω | No pull |
| adc_data[13] | 135 | GPIOL_72 | GPIOL_72_EXTFB0_CDI14 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 D13 (pin 48), through RN1 22 Ω | No pull; MSB, sign bit |
| adc_ovr | 134 | GPIOL_73 | GPIOL_73_EXTFB1_CDI15 | 1E | 1.8 V LVCMOS | Input | Sheet 4: U14 OVR_SDOUT (pin 3), through RN1 22 Ω | No pull; active high. Keep ADC register 0x00 READOUT = 0 |
| adc_sen | 16 | GPIOL_22 | GPIOL_22_CTRL2 | 1B | 1.8 V LVCMOS | Output | Sheet 4: U14 SEN (pin 27); R14 10 kΩ pull-up to 1V8_D | Active low; idle high |
| adc_sclk | 14 | GPIOL_25 | GPIOL_25_CLK1 | 1B | 1.8 V LVCMOS | Output | Sheet 4: U14 SCLK (pin 29) | Idle low |
| adc_sdata | 15 | GPIOL_24 | GPIOL_24_CLK0 | 1B | 1.8 V LVCMOS | Output | Sheet 4: U14 SDATA (pin 28) | Idle low |
| adc_reset | 11 | GPIOL_31 | GPIOL_31_CLK7_CDI6 | 1C | 1.8 V LVCMOS | Output | Sheet 4: U14 RESET (pin 30) | Active high; idle low |

ADC DFS (U14 pin 6) is set by R12 10 kΩ / R13 6.04 kΩ to 1.8 × 6.04 / 16.04 = 0.678 V, selecting two's-complement parallel CMOS. ADC OE (U14 pin 7) is unconnected and has an internal pull-up, so the ADC outputs are enabled. Neither pin connects to the FPGA.

## AD9744 DAC

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| dac_data[0] | 103 | GPIOR_104 | GPIOR_104_CDI25 | 3B | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB0 (pin 14), through RN8 22 Ω | Reset value 0; LSB |
| dac_data[1] | 105 | GPIOR_95 | GPIOR_95_CDI26 | 3B | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB1 (pin 13), through RN8 22 Ω | Reset value 0 |
| dac_data[2] | 106 | GPIOR_94 | GPIOR_94_CDI27 | 3B | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB2 (pin 12), through RN7 22 Ω | Reset value 0 |
| dac_data[3] | 109 | GPIOR_88 | GPIOR_88_CDI28 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB3 (pin 11), through RN7 22 Ω | Reset value 0 |
| dac_data[4] | 110 | GPIOR_87 | GPIOR_87_CDI29 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB4 (pin 10), through RN7 22 Ω | Reset value 0 |
| dac_data[5] | 111 | GPIOR_85 | GPIOR_85 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB5 (pin 9), through RN7 22 Ω | Reset value 0 |
| dac_data[6] | 112 | GPIOR_86 | GPIOR_86 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB6 (pin 8), through RN6 22 Ω | Reset value 0 |
| dac_data[7] | 113 | GPIOR_84 | GPIOR_84 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB7 (pin 7), through RN6 22 Ω | Reset value 0 |
| dac_data[8] | 114 | GPIOR_83 | GPIOR_83 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB8 (pin 6), through RN6 22 Ω | Reset value 0 |
| dac_data[9] | 115 | GPIOR_82 | GPIOR_82 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB9 (pin 5), through RN6 22 Ω | Reset value 0 |
| dac_data[10] | 116 | GPIOR_81 | GPIOR_81_MREFCLK | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB10 (pin 4), through RN5 22 Ω | Reset value 0 |
| dac_data[11] | 117 | GPIOR_80 | GPIOR_80 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB11 (pin 3), through RN5 22 Ω | Reset value 0 |
| dac_data[12] | 118 | GPIOR_79 | GPIOR_79_EXTFB1_CDI30 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB12 (pin 2), through RN5 22 Ω | Reset value 0 |
| dac_data[13] | 119 | GPIOR_78 | GPIOR_78_EXTFB0_CDI31 | 3A | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 DB13 (pin 1), through RN5 22 Ω | Reset value 0; MSB, sign bit |
| dac_sleep | 102 | GPIOR_105 | GPIOR_105_CDI24 | 3B | 3.3 V LVTTL / LVCMOS | Output | Sheet 5: U18 SLEEP (pin 15); R35 10 kΩ pull-down to GND | Active high. Drive high after configuration until TX is active |

U18 MODE (pin 25) is tied to DVDD (3.3 V), selecting two's-complement input. DAC code 0x0000 is differential zero. U18 CLOCK (pin 28) receives CLK_DAC directly from the Si5351C and latches data on the rising edge.

## STM32 Pill I²S

The FPGA is the I²S master. The Pill is the I²S slave and does not supply MCLK.

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| i2s_lrck | 38 | GPIOB_TXP00 | GPIOB_TXP00 | 4B | 3.3 V LVTTL / LVCMOS | Output | Sheet 6: LRCK through RN12 22 Ω to Pill PB12 | 96 kHz |
| i2s_bck | 39 | GPIOB_TXN00 | GPIOB_TXN00 | 4B | 3.3 V LVTTL / LVCMOS | Output | Sheet 6: BCK through RN12 22 Ω to Pill PB13 | 6.144 MHz |
| i2s_rx_sd | 40 | GPIOB_TXP02 | GPIOB_TXP02 | 4B | 3.3 V LVTTL / LVCMOS | Output | Sheet 6: RX_IQ through RN12 22 Ω to Pill PB14 | FPGA → Pill receive I/Q |
| i2s_tx_sd | 41 | GPIOB_TXN02 | GPIOB_TXN02 | 4B | 3.3 V LVTTL / LVCMOS | Input | Sheet 6: TX_IQ from Pill PB15 through R39 22 Ω | Pill → FPGA transmit I/Q; no pull |

## STM32 Pill SPI and control

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| spi_cs_n | 43 | GPIOB_TXN04 | GPIOB_TXN04 | 4B | 3.3 V LVTTL / LVCMOS | Input | Sheet 6: SPI_CS from Pill PA2 | Active low; weak pull-up. No external pull resistor |
| spi_sck | 45 | GPIOB_TXP06 | GPIOB_TXP06 | 4B | 3.3 V LVTTL / LVCMOS | Input | Sheet 6: SPI_SK from Pill PB3 | Idle low; no pull |
| spi_miso | 46 | GPIOB_TXN06 | GPIOB_TXN06 | 4B | 3.3 V LVTTL / LVCMOS | Tristate output | Sheet 6: SPI_MISO to Pill PB4 | High-Z when SPI_CS is high; weak pull-up |
| spi_mosi | 47 | GPIOB_TXP09 | GPIOB_TXP09 | 4B | 3.3 V LVTTL / LVCMOS | Input | Sheet 6: SPI_MOSI from Pill PB5 | No pull |
| tx_en | 42 | GPIOB_TXP04 | GPIOB_TXP04 | 4B | 3.3 V LVTTL / LVCMOS | Input | Sheet 6: TX_EN from Pill PB6 | Active high; no internal pull. This pin has no internal pull-down and no external pull resistor |
| CDONE | 34 | CDONE | CDONE | 1A | 3.3 V LVTTL / LVCMOS | Dedicated output | Sheet 7: CDONE to Pill PA5 (sheet 6); RN10 10 kΩ pull-up to 3V3_D | High = configuration done. Not a user GPIO |
| CRESET_N | 35 | CRESET_N | CRESET_N | 1A | 3.3 V LVTTL / LVCMOS | Dedicated input | Sheet 7: CRESET_N from Pill PA3 through R40 22 Ω (sheet 6); U21 MCP130T-300I/TT supervisor; J8 pin 5 | Active low; triggers reconfiguration. Pill drives open-drain only. Not a user GPIO |

## Status LEDs

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| led_tx | 98 | GPIOR_117 | GPIOR_117_CTRL14 | 3C | 3.3 V LVTTL / LVCMOS | Output | Sheet 7: R55 1 kΩ → LED3 anode; LED3 cathode to GND | Active high; on while TX is active |
| led_heartbeat | 99 | GPIOR_116 | GPIOR_116_CTRL15 | 3C | 3.3 V LVTTL / LVCMOS | Output | Sheet 7: R54 1 kΩ → LED2 anode; LED2 cathode to GND | Active high; toggles every 30,720,000 clocks (0.5 s), giving a 1 Hz blink |

## Debug header J10

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| debug_j10_1 | 86 | GPIOR_133 | GPIOR_133_CDI18 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 1 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_2 | 87 | GPIOR_132 | GPIOR_132_CDI19 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 2 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_3 | 75 | GPIOR_157 | GPIOR_157_PLLIN | 3E | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 3 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_4 | 89 | GPIOR_129 | GPIOR_129_CTRL10 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 4 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_5 | 76 | GPIOR_155 | GPIOR_155 | 3E | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 5 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_6 | 90 | GPIOR_128 | GPIOR_128_CTRL11 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 6 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_7 | 77 | GPIOR_154 | GPIOR_154 | 3E | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 7 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_8 | 92 | GPIOR_125 | GPIOR_125_CLK10 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 8 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_11 | 81 | GPIOR_139 | GPIOR_139 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 11 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_12 | 93 | GPIOR_123 | GPIOR_123_CLK12_CDI20 | 3C | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 12 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_13 | 82 | GPIOR_138 | GPIOR_138 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 13 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_14 | 97 | GPIOR_122 | GPIOR_122_CLK13_CDI21 | 3C | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 14 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_15 | 83 | GPIOR_136 | GPIOR_136_CDI16 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 15 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_16 | 100 | GPIOR_113 | GPIOR_113_CDI22 | 3C | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 16 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_17 | 84 | GPIOR_135 | GPIOR_135_CDI17 | 3D | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 17 | Leave unassigned in Step 2, or configure as input with weak pull-up |
| debug_j10_18 | 101 | GPIOR_112 | GPIOR_112_CDI23 | 3C | 3.3 V LVTTL / LVCMOS | Input (unused) | Sheet 7: J10 debug header pin 18 | Leave unassigned in Step 2, or configure as input with weak pull-up |

J10 pins 9, 10, 19 and 20 are GND. The J10 signals are spare 3.3 V FPGA I/O.

## Configuration flash and JTAG

Keep these pins reserved for configuration and JTAG. FPGA.xml is set to active x1 boot. Do not assign them as user GPIO.

| Signal | FPGA pin | Efinity resource (gpio_def) | Efinity pad name | Bank | I/O standard | Direction (FPGA) | Schematic connection | Pull / notes |
|---|---:|---|---|---|---|---|---|---|
| FLASH_SS_N | 31 | GPIOL_00 | GPIOL_00_SS_N | 1A | 3.3 V LVTTL / LVCMOS | Configuration output | Sheet 7: U20 W25Q16JVSNIM CS# (pin 1); J8 pin 4; R53 10 kΩ pull-up to 3V3_D | High at reset selects active configuration |
| FLASH_CCK | 30 | GPIOL_01 | GPIOL_01_CCK | 1A | 3.3 V LVTTL / LVCMOS | Configuration output | Sheet 7: U20 CLK (pin 6); J8 pin 1 | Configuration clock |
| FLASH_CDI0 | 29 | GPIOL_08 | GPIOL_08_CDI0 | 1A | 3.3 V LVTTL / LVCMOS | Configuration output | Sheet 7: U20 DI/IO0 (pin 5); J8 pin 2 | FPGA → flash |
| FLASH_CDI1 | 28 | GPIOL_09 | GPIOL_09_CDI1 | 1A | 3.3 V LVTTL / LVCMOS | Configuration input | Sheet 7: U20 DO/IO1 (pin 2); J8 pin 3 | Flash → FPGA |
| CSI | 32 | GPIOL_04 | GPIOL_04_CSI | 1A | 3.3 V LVTTL / LVCMOS | Configuration input | Sheet 7: RN10 10 kΩ pull-up to 3V3_D | Must be high during configuration |
| TEST_N | 74 | GPIOR_158 | GPIOR_158_TEST_N | 3E | 3.3 V LVTTL / LVCMOS | Configuration input | Sheet 7: RN10 10 kΩ pull-up to 3V3_D | High disables test mode |
| CBUS0 | 78 | GPIOR_151 | GPIOR_151_CBUS0 | 3E | 3.3 V LVTTL / LVCMOS | Configuration input | Sheet 7: RN10 10 kΩ pull-up to 3V3_D | CBUS[2:0] = 111 selects x1 |
| CBUS1 | 79 | GPIOR_150 | GPIOR_150_CBUS1 | 3E | 3.3 V LVTTL / LVCMOS | Configuration input | Sheet 7: RN11 10 kΩ pull-up to 3V3_D | CBUS[2:0] = 111 selects x1 |
| CBUS2 | 80 | GPIOR_149 | GPIOR_149_CBUS2 | 3E | 3.3 V LVTTL / LVCMOS | Configuration input | Sheet 7: RN11 10 kΩ pull-up to 3V3_D | CBUS[2:0] = 111 selects x1 |
| TCK | 26 | TCK | TCK | 1A | 3.3 V LVTTL / LVCMOS | Dedicated input | Sheet 7: J9 pin 1 | JTAG |
| TMS | 25 | TMS | TMS | 1A | 3.3 V LVTTL / LVCMOS | Dedicated input | Sheet 7: J9 pin 2; RN9 10 kΩ pull-up to 3V3_D | JTAG |
| TDI | 27 | TDI | TDI | 1A | 3.3 V LVTTL / LVCMOS | Dedicated input | Sheet 7: J9 pin 3; RN9 10 kΩ pull-up to 3V3_D | JTAG |
| TDO | 24 | TDO | TDO | 1A | 3.3 V LVTTL / LVCMOS | Dedicated output | Sheet 7: J9 pin 4; RN9 10 kΩ pull-up to 3V3_D | JTAG |

J9 (JTAG): 1 TCK, 2 TMS, 3 TDI, 4 TDO, 5 GND, 6 3V3_D.
J8 (flash access): 1 CCK, 2 CDI0, 3 CDI1, 4 SS_N, 5 CRESET_N, 6 flash HOLD#/RESET#/IO3 (U20 pin 7), 7 GND, 8 3V3_D.
U20 WP#/IO2 (pin 3) and HOLD#/RESET#/IO3 (pin 7) are pulled up to 3V3_D by R51 and R52 (10 kΩ).

## Power and ground

| Supply | Voltage | FPGA pins | Names |
|---|---|---|---|
| 1V8_D | 1.8 V | 12, 21, 143 | VCCIO1C_1D (12), VCCIO1B (21), VCCIO1E (143) |
| 3V3_D | 3.3 V | 23, 51, 52, 62, 63, 88, 91, 95, 122 | VCCIO1A (23), VCCIO4B (51, 52), VCCIO4A (62, 63), VCCIO3E (88), VCCIO3D (91), VCCIO3B_3C (95), VCCIO3A (122) |
| 1V2_CORE | 1.2 V | 13, 22, 49, 57, 85, 96, 125, 128, 130 | VCC |
| 1V2_PLL | 1.2 V | 2, 73, 107 | VCCA_TL (2), VCCA_BR (73), VCCA_TR (107) |
| GND | 0 V | 1, 5, 9, 37, 44, 50, 64, 94, 104, 108, 120, 121, 126, 127, 129, 133 | GND, sheet 2 |

## Unconnected pins

Leave these FPGA pins unassigned:

| FPGA pins | Function |
|---|---|
| 17, 18, 19, 20 | GPIOL_21, GPIOL_20, GPIOL_13, GPIOL_12 (1.8 V) |
| 131 | GPIOL_75_PLLIN1 (1.8 V) |
| 136 | GPIOL_71_NSTATUS (1.8 V) |
| 33 | GPIOL_05_CSO (3.3 V) |
| 36 | REF_RES; leave floating because no LVDS differential pairs are used |
| 48, 53, 54, 55, 56, 58, 59, 60, 61, 65, 66, 67, 68, 69, 70, 71, 72 | Spare GPIOB pins (3.3 V) |
| 123 | GPIOR_77_PLLIN1 (3.3 V) |

## Pill connections that do not go to the FPGA

- Pill PB8 (SCL) and PB9 (SDA): I²C to the Si5351C, with R41/R42 4.7 kΩ pull-ups to 3V3_A. The planned I²C expander for band filters, relays and the attenuator uses this bus.
- Pill PA1: `RX` T/R control. This is a net label on sheet 6 only; it is not connected to the FPGA.
- Pill PA10 (`DIS_RX`) and PA15 (`DIS_TX`): display UART.

## Bring-up warnings

1. **Do not install a Pill running unchanged 9.33 firmware.** 9.33 drives the I²S clocks as master, which conflicts with the FPGA master. It drives MCLK out on PA3, which connects through R40 (22 Ω) to FPGA CRESET_N (pin 35). It also drives PB3/PB4/PB5; PB4 is now the FPGA's SPI_MISO output. Flash the dedicated DDC Pill firmware before installing the Pill.
2. **TX_EN (pin 42) and SPI_CS (pin 43) have no external pull resistors.** During configuration and whenever the Pill is not driving them, these lines are not held by external resistors. TX_EN has no internal pull-down in the FPGA. Fit a 10 kΩ pull-down from TX_EN to GND and a 10 kΩ pull-up from SPI_CS to 3V3_D. The DDC Pill firmware must drive PB6 low and PA2 high at startup.
3. **The DAC is awake during configuration.** R35 pulls DAC SLEEP low while the FPGA is unconfigured, and the DAC data inputs are not driven to zero. Keep the PA and antenna disconnected for initial bring-up. After configuration, the FPGA drives DAC SLEEP high and DAC data to `0x0000`.
4. **Power sequencing:** U7 (1.2 V core) is fed from U6 (3.3 V digital), so 3.3 V rises before 1.2 V. U6 supplies both the digital 3.3 V loads and the core. Check the rails and CRESET_N at first power-up and check the Efinity power estimate after the full build.
5. **Clocks start under Pill control.** The Pill configures the Si5351C. Start the three 61.44 MHz clocks before accessing FPGA registers over SPI.
6. **CRESET_N is shared with U21.** Drive it only as open-drain: low to reset, released to run.
