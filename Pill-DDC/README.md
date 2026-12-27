# Maximus DDC — Dedicated STM32F411 Black Pill Firmware

> **STOP — HARDWARE SAFETY WARNING**
> **NEVER plug a Black Pill running QSE `9.33` firmware into the Maximus DDC prototype board!**
> QSE `9.33` drives I²S2 as master (colliding with the FPGA I²S master), drives 24.6 MHz `I2S2_MCK` onto `PA3` (which is wired through `R40` 22 Ω to FPGA `CRESET_N` pin 35), and drives `PB4` as an output (which is FPGA `SPI_MISO` pin 46).
> Always flash this dedicated `Pill-DDC` firmware **before** installing the Black Pill on the DDC board.

---

## Architecture Overview

- **MCU:** WeAct Black Pill V3.0 (`STM32F411CEU6`, 25 MHz HSE → 84 MHz SYSCLK / 48 MHz USB).
- **USB:** TinyUSB 0.21.0 composite device (`VID 0x16C0 / PID 0x05DC`, WinUSB Microsoft OS 2.0 — no Zadig required):
  - **UAC2 96 kHz 16-bit stereo full-duplex I/Q** with explicit async feedback (`OUT`) and flow control (`IN`).
  - **DG8SAQ / Peaberry + MSCC-AV vendor control** (`9.50`) — compatible with **MSCC-AV**, **HDSDR**, and **Quisk**.
  - **Direct 1× RF tuning:** Unlike QSE (which multiplied the LO by 4× for a Tayloe detector), `Pill-DDC` tunes the FPGA NCO directly to 1× RF frequency (converting SoftRock 11.21 4×LO commands from HDSDR/Quisk to 1× RF Hz automatically).
- **I²S2 Full-Duplex SLAVE:** FPGA is master (`6.144 MHz` BCK, `96.000 kHz` LRCK, Philips 16-bit in 32-bit slots, Left = I, Right = Q). Zero MCLK output.
- **Si5351C Clock Setup (`U13`, I²C `0x60`):**
  - Reference: `38.400 MHz` TCXO (`U11`) → `74LVC1G04` (`U12`) → `CLKIN` (pin 6, `Reg 15 = 0x0C`).
  - **PLLA VCO:** `737.280000 MHz` exact (`38.4 MHz × 19.2`; `a=19, b=1, c=5`, `P1=1945, P2=3, P3=5`).
  - **`CLK0` (3.3 V → FPGA pin 124):** `737.28 / 12 = 61.440000 MHz` (even integer mode, `MS0_INT=1`).
  - **`CLK1` (3.3 V → AD9744 DAC):** `737.28 / 12 = 61.440000 MHz` (even integer mode; set `-D DDC_DAC_CLK_122M88=1` for future `÷ 6 = 122.88 MHz` DAC testing on the same PLLA).
  - **`CLK4` (1.8 V → ADS4145 ADC):** `737.28 / 12 = 61.440000 MHz` (even integer mode, `MS4_INT=1`).
  - Unused `CLK2, 3, 5, 6, 7` are powered down and held LOW.

---

## Verified Black Pill Pin Map (Sheet 6, Rev 1.0)

| Pill Pin | Net | Mode in `Pill-DDC` | Notes |
|---|---|---|---|
| `PA2` | `SPI_CS` | Output push-pull, **HIGH at boot** | FPGA pin 43 (fit external 10 kΩ pull-up) |
| `PA3` | `CRESET_N` | **Output OPEN-DRAIN, released HIGH** | FPGA pin 35 via R40 22 Ω (shared with U21; NEVER MCLK) |
| `PA5` | `CDONE` | Input, no pull | FPGA configuration done |
| `PA6` | `PTT` | Input, pull-up (active LOW) | J5 pin 3 hardware PTT |
| `PA9` | `USBV+` | Input, no pull | VBUS sense divider (R47 10k / R48 100k) |
| `PA11/PA12` | `USB-/USB+` | AF10 OTG_FS | USB full-speed data |
| `PB0/PB1` | `KEY_0A/KEY_1A` | Input, pull-up (active LOW) | J5 pins 2/1 CW paddle |
| `PB3` | `SPI_SK` | AF5 `SPI1_SCK` (1.3125 MHz, Mode 0) | FPGA pin 45 |
| `PB4` | `SPI_MISO` | AF5 `SPI1_MISO` (**input only**) | FPGA pin 46 |
| `PB5` | `SPI_MOSI` | AF5 `SPI1_MOSI` | FPGA pin 47 |
| `PB6` | `TX_EN` | Output push-pull, **LOW at boot** | FPGA pin 42 (fit external 10 kΩ pull-down) |
| `PB8/PB9` | `SCL/SDA` | AF4 `I2C1` open-drain (100 kHz) | `Si5351C` (`0x60`) + future I²C expander bus |
| `PB12` | `LRCK` | AF5 `I2S2_WS` (slave input) | FPGA pin 38 (96 kHz) |
| `PB13` | `BCK` | AF5 `I2S2_CK` (slave input) | FPGA pin 39 (6.144 MHz) |
| `PB14` | `RX_IQ` | AF6 `I2S2ext_SD` (slave RX) | FPGA pin 40 |
| `PB15` | `TX_IQ` | AF5 `I2S2_SD` (slave TX) | FPGA pin 41 |
| `PC13` | `LED` | Output push-pull (active LOW) | Onboard LED + external `LED1` |

---

## Building & Flashing

```bash
cd Pill-DDC
pio run
```

Flash `.pio/build/blackpill_f411ce/firmware.bin` to address **`0x08000000`** via ST-Link (`pio run -t upload`) or STM32CubeProgrammer USB DFU (hold `BOOT0`, tap `NRST`).

---

## Prototype Bench Bring-Up Checklist

- [ ] **0. Pre-power check:** Confirm 10 kΩ pull-down fitted on `TX_EN` (FPGA pin 42 / PB6) and 10 kΩ pull-up fitted on `SPI_CS` (FPGA pin 43 / PA2). Keep PA and antenna disconnected (DAC wakes briefly during FPGA configuration before `CDONE`).
- [ ] **1. Flash Pill BEFORE installing:** Flash `Pill-DDC` firmware to a Black Pill on the bench, verify USB enumerates as **`Multus IQ`** / **`Multus SDR Control`** (PC13 will fast-blink 5 Hz on a bare Pill since Si5351C/FPGA are not attached).
- [ ] **2. Power rails (no Pill, no FPGA flash yet):** Check `5V`, `3V3_D`, `3V3_A`, `3V3_CLK`, `1V8_D`, `1V8_A`, and `1V2` core rails.
- [ ] **3. Install Pill & verify Si5351C clocks:** Power up and probe `CLK0` (FPGA pin 124, 3.3 V), `CLK1` (AD9744 pin 28, 3.3 V), and `CLK4` (ADS4145 pin 10, 1.8 V) for clean **61.440 MHz** clocks.
- [ ] **4. Program FPGA flash & check LEDs:** Program `FPGA/outflow/FPGA.hex` into the SPI config flash. Confirm `CDONE` goes HIGH, FPGA heartbeat LED (pin 99) blinks at 1 Hz, and Pill `PC13` / `LED1` switches from 5 Hz fast blink to **1 Hz slow blink** (meaning Si5351C locked + `CDONE` HIGH + `VERSION = 0x4D320100` + `SCRATCH` passed + `STATUS.clk_ok = 1`).
- [ ] **5. Verify RX I/Q in HDSDR or MSCC-AV:** Select **`Multus IQ Receive`** (96 kHz stereo) and tune to a known signal or signal generator (e.g., 7.050 MHz with LO at 7.040 MHz → peak at +10 kHz, no image at −10 kHz).
- [ ] **6. Verify TX on Signal Hound Spike (50 Ω load / attenuator):** Enable FPGA internal +1 kHz test tone (vendor opcode `0xD3`, `wValue = 0x0001` for −20 dBFS fixed) and assert PTT; confirm clean single carrier at `TX_FREQ + 1 kHz` and `LED1` + FPGA `led_tx` (pin 98) solid ON.
- [ ] **7. Verify live USB TX I/Q:** Disable test tone (`0xD3`, `wValue = 0`), send 2-tone or single-tone audio from HDSDR/MSCC-AV, and inspect opposite sideband and carrier suppression on Spike.
