# Maximus MKII FPGA register map (draft)

The Black Pill is the SPI master; the FPGA is the slave.

**Pins:** SPI_SCK PB3 → FPGA 45, SPI_MISO FPGA 46 → PB4,
SPI_MOSI PB5 → FPGA 47, SPI_CS PA2 → FPGA 43 (active low).

**Mode:** SPI mode 0 (CPOL 0, CPHA 0), MSB first, up to about 10 MHz.

**Frame:** 40 bits per transfer, CS low for the whole frame.

| Bits | Field |
|---|---|
| 39 | R/W: 1 = read, 0 = write |
| 38–32 | Register address (0–127) |
| 31–0 | Data. On a write the Pill sends it; on a read the FPGA returns it on MISO |

## Registers

| Addr | Name | Access | Bits | Description |
|---|---|---|---|---|
| 0x00 | VERSION | R | 31–16 board ID 0x4D32 ("M2"), 15–0 gateware version | Link check |
| 0x01 | STATUS | R | 0 PLL locked · 1 ADC overload (sticky, cleared on read) · 2 TX active (TX_EN) · 3 I²S running | |
| 0x02 | CONTROL | R/W | 0 RX enable · 1 TX enable (ANDed with TX_EN pin) · 2 ADC test-pattern check · 3 DAC sleep · 4 TX internal test tone · 5 TX tone uses TX_GAIN | Default 0x00000001 |
| 0x03 | RX_FREQ | R/W | 31–0 | RX NCO word = round(f × 2³² / 61.44 MHz) |
| 0x04 | TX_FREQ | R/W | 31–0 | TX NCO word, same formula |
| 0x05 | TX_GAIN | R/W | 15–0 | Digital drive, 0 = off, 0xFFFF = full scale |
| 0x06 | RX_SHIFT | R/W | 4–0 | Output scaling for the 16-bit I²S words (gain in 6 dB steps) |
| 0x07 | ADC_SPI | W | 15–8 ADS4145 register, 7–0 value | FPGA shifts it out to the ADC on SEN/SCLK/SDATA |
| 0x08 | SCRATCH | R/W | 31–0 | Free register for testing the link |
| 0x09 | ADC_ERRORS | R | 31–0 | Test-pattern mismatch count (when CONTROL bit 2 = 1) |

## Example frequency words

| Frequency | Word |
|---|---|
| 136.000 kHz | 0x00911111 |
| 475.000 kHz | 0x01FAAAAB |
| 7.040 MHz | 0x1D555555 |
| 14.074 MHz | 0x3AA44444 |
| 28.200 MHz | 0x75800000 |

## Notes

- TX_EN (PB6 → FPGA 42) is the hardware T/R line. CONTROL bit 1 can only
  allow transmit, never force it, so a firmware bug can't key the radio.
- Open question for Ron: whether frequency changes need to be glitch-free
  mid-transfer (double-buffer the NCO words), or whether a short glitch on
  retune is acceptable.
