# Maximus MKII FPGA register map (frozen)

The Black Pill is the SPI master; the FPGA is the slave.
Pin assignments are in [pin_map.md](pin_map.md).

**Pins:** SPI_SCK PB3 → FPGA 45, SPI_MISO FPGA 46 → PB4,
SPI_MOSI PB5 → FPGA 47, SPI_CS PA2 → FPGA 43 (active low).

**Electrical:** 3.3 V LVCMOS, FPGA bank 4B.

**Mode:** SPI mode 0 (CPOL 0, CPHA 0), MSB first.
SCK idles low. Both sides sample on the rising edge of SCK.
Maximum SCK is **5 MHz**; use **1 MHz** for Step 2 bring-up.
The 5 MHz limit replaces the draft's approximate 10 MHz limit so that the
FPGA can sample every SPI input through synchronizers in the 61.44 MHz clock domain.

**Frame:** 40 bits (5 bytes) per transfer, CS low for the whole frame.
One frame accesses one register. There are no dummy bytes and no burst transfers.

| Bits | Field |
|---|---|
| 39 | R/W: 1 = read, 0 = write |
| 38–32 | Register address (0–127) |
| 31–0 | Data. On a write the Pill sends it; on a read the FPGA returns it on MISO |

The first byte is the command: read command = 0x80 | address,
write command = 0x00 | address. The next four bytes are data, most significant
byte first: bits 31–24, 23–16, 15–8, 7–0.

## SPI timing

| Parameter | Requirement |
|---|---|
| SCK frequency | 5 MHz maximum, 40–60% duty cycle |
| CS falling edge to first rising SCK edge | 200 ns minimum |
| Last (40th) rising SCK edge to CS rising edge | 200 ns minimum |
| CS high between frames | 200 ns minimum |
| MOSI setup before rising SCK | 20 ns minimum |
| MOSI hold after rising SCK | 20 ns minimum |

- SCK is low before CS falls and remains low when CS rises.
- The FPGA synchronizes CS, SCK and MOSI into the 61.44 MHz CLK_FPGA domain
  with two-flip-flop synchronizers of equal delay. All SPI and register logic
  runs on CLK_FPGA; SPI_SCK is not used as a fabric clock.
- **CS high:** SPI_MISO is high-impedance. The physical CS rising edge disables
  the MISO output driver immediately, without waiting for the synchronizer.
  Configure SPI_MISO as a bidirectional/tristate GPIO with a weak pull-up.
- **CS low:** the FPGA drives MISO low during the 8 command bits.
- **Write:** the Pill sends 32 data bits on MOSI. The FPGA drives MISO low for
  the entire write frame.
- **Read:** the Pill sends 32 zero bits on MOSI. After the FPGA detects the
  8th rising SCK edge, it captures one coherent 32-bit snapshot of the selected
  register into the MISO shift register on the next CLK_FPGA edge and drives
  data bit 31. This happens before the 9th rising SCK edge.
- During a read, after detecting each of rising edges 9 through 39, the FPGA
  shifts MISO to the next bit on the following CLK_FPGA edge. The synchronized
  detection occurs after the Pill has sampled the current bit, and the next
  bit is stable well before the next rising edge. MISO changes only from its
  output register, so it has no combinational glitches.
- Only a frame with **exactly 40 rising SCK edges** between CS falling and CS
  rising is valid. Any shorter or longer frame is discarded without changing
  a register.
- Every valid write commits atomically on the rising edge of CS, after the
  FPGA synchronizes that edge. The Pill waits the minimum CS-high time before
  starting the next frame.
- Reads of unmapped addresses and of the write-only ADC_SPI register return
  0x00000000. Writes to read-only registers (VERSION, ADC_ERRORS) and unmapped
  addresses are ignored. STATUS is the write-1-to-clear exception described below.
- Reserved bits are written as 0 and read as 0.

## Registers

| Addr | Name | Access | Bits | Reset | Description |
|---|---|---|---|---|---|
| 0x00 | VERSION | R | 31–16 board ID 0x4D32 ("M2"), 15–0 gateware version | 0x4D320001 | Link check |
| 0x01 | STATUS | R / W1C | See below | — | Status and sticky flags |
| 0x02 | CONTROL | R/W | 5–0 | 0x00000001 | RX, TX and test control |
| 0x03 | RX_FREQ | R/W | 31–0 | 0x1D555555 | RX NCO word = round(f × 2³² / 61.44 MHz) |
| 0x04 | TX_FREQ | R/W | 31–0 | 0x1D555555 | TX NCO word, same formula |
| 0x05 | TX_GAIN | R/W | 15–0 | 0x00000000 | Digital drive, 0 = off, 0xFFFF = maximum |
| 0x06 | RX_SHIFT | R/W | 4–0 | 0x00000000 | Output scaling for the 16-bit I²S words (gain in 6 dB steps) |
| 0x07 | ADC_SPI | W | 15–8 ADS4145 register, 7–0 value | — | FPGA shifts it out to the ADC on SEN/SCLK/SDATA |
| 0x08 | SCRATCH | R/W | 31–0 | 0x00000000 | Free register for testing the link |
| 0x09 | ADC_ERRORS | R | 31–0 | 0x00000000 | Test-pattern mismatch count (when CONTROL bit 2 = 1) |

Reset values apply after FPGA configuration and whenever the FPGA is reconfigured.

### STATUS (0x01)

| Bit | Name | Meaning |
|---|---|---|
| 0 | Clocks ready | 1 when CLK_FPGA and ADC CLKOUT are both running and ADC startup initialization is complete. This replaces the draft PLL-locked bit: the FPGA uses both 61.44 MHz clocks directly and does not instantiate a PLL |
| 1 | ADC overload | Sticky, write-1-to-clear |
| 2 | TX active | 1 when the FPGA is outputting an enabled transmit signal; see Safe transmit |
| 3 | I²S running | 1 while the FPGA generates I²S clocks |
| 4 | ADC SPI busy | 1 during ADC startup initialization, an ADC_SPI transfer, or an automatic test-pattern change |
| 5 | ADC SPI write lost | Sticky, write-1-to-clear. Set when an ADC_SPI write arrives while bit 4 = 1; that write is discarded |
| 31–6 | Reserved | 0 |

### CONTROL (0x02)

| Bit | Name | Reset | Meaning |
|---|---|---|---|
| 0 | RX enable | 1 | 1 = send received I/Q to the Pill; 0 = send zero I/Q. I²S clocks continue running |
| 1 | TX enable | 0 | Allows transmit only while the TX_EN pin is also high |
| 2 | ADC test-pattern check | 0 | 1 = run the ADC ramp test |
| 3 | DAC sleep | 0 | 1 = force DAC SLEEP high and mute TX; 0 = DAC sleep is controlled automatically by the transmit state |
| 4 | TX internal test tone | 0 | 1 = transmit the internal 1 kHz test tone instead of I²S TX data |
| 5 | TX tone uses TX_GAIN | 0 | 1 = internal tone is scaled by TX_GAIN; 0 = internal tone has a fixed amplitude of −20 dBFS |
| 31–6 | Reserved | 0 | Write 0 |

## Step 2 bring-up

Step 2 implements VERSION, SCRATCH, the heartbeat LED and safe DAC outputs.

1. Start the Si5351C clocks and wait for CDONE high.
2. Read VERSION with command 0x80: the FPGA returns **0x4D320001**.
3. Write SCRATCH with command 0x08 and data 0xA5A55A5A; read SCRATCH with
   command 0x88 and confirm 0xA5A55A5A.
4. Repeat with 0x5A5AA5A5, then restore SCRATCH to 0x00000000.

In the Step 2 build, other register reads return their reset values (STATUS
returns 0), and writes to other registers are ignored. The full build keeps
the same register addresses and sets VERSION to 0x4D320100.

## Clocking and reset

- CLK_FPGA (pin 124) clocks the register file, NCOs, filters, SPI, I²S and DAC output logic.
- ADC data and OVR are captured on the rising edge of ADC CLKOUT (pin 132)
  and transferred to CLK_FPGA through a small asynchronous FIFO.
- ADC clock presence: the ADC domain toggles a flag every 512 ADC clocks.
  STATUS bit 0 clears if CLK_FPGA sees no synchronized change for 4096 cycles.
- DAC data is launched on the falling edge of CLK_FPGA. The AD9744 latches it
  on the rising edge of CLK_DAC. Constrain both clocks as related 61.44 MHz clocks.
- After configuration, hold the internal reset for 16 CLK_FPGA cycles.

## Frequency updates

NCO word = round(f × 2³² / 61,440,000). The tuning step is 0.014305 Hz.
Valid frequencies are 0 Hz to below 30.72 MHz (word bit 31 = 0).
The Pill sends the actual RF frequency, with no 12 kHz offset.
MSCC Hz commands and HDSDR/Quisk SoftRock 4×LO commands are converted by the
Pill to this same RF frequency.

- The 32-bit SPI frame shift register is the shadow register for RX_FREQ and TX_FREQ writes.
- On CS rising edge after exactly 40 bits, all 32 shadow bits are committed
  together to the selected NCO in one CLK_FPGA cycle.
- An incomplete frame, a frame with extra bits, or a word with bit 31 = 1
  leaves the active frequency unchanged.
- Reading RX_FREQ or TX_FREQ returns the active word.
- RX and TX are independent; each write changes only its own NCO.
- **Retuning never resets NCO phase.** The accumulator continues:
  phase ← phase + frequency word (modulo 2³²). Only FPGA reset clears the phase.

### Mixer conventions

- RX: src/cordic_mixer.v multiplies the real ADC sample by e^(−jθ):
  I = ADC × cos θ, Q = −ADC × sin θ.
  An RF signal above RX_FREQ appears at a positive baseband frequency.
- TX: DAC = I × cos θ − Q × sin θ, using TX_FREQ.
  A positive baseband frequency appears above TX_FREQ.
- src/cordic_mixer.v latency is **21 clocks**: one quadrant pre-rotation stage
  plus 20 CORDIC iterations. The comment in that file saying STAGES + 2 is incorrect.

## RX filtering and RX_SHIFT

RX chain: ADC → cordic_mixer → 5-stage CIC ÷160 → compensating FIR ÷4 → I²S.
The CIC differential delay is 1, and its DC gain is 160⁵.
The FIR is a linear-phase symmetric filter that compensates CIC droop over
±36 kHz and rejects signals that alias into that band.

Remove the CORDIC gain (K = 1.646760) and the CIC gain in the fixed scaling
between the CIC and FIR and in the FIR coefficients.
Define the resulting FIR output as signed 32-bit **rx_norm**, scaled so that
a constant ADC input produces **rx_norm = ADC × 65536**.
Retain at least 24 significant bits through the filter chain.

RX_SHIFT (bits 4–0) is a **left shift**: each increment doubles the amplitude
(+6.02 dB). Valid values are 0–31. **Power-on default = 0.**

~~~
scaled = rx_norm × 2^RX_SHIFT
out16  = saturate_to_int16(round(scaled / 16384))
~~~

- Use signed arithmetic at least 64 bits wide.
- Round to nearest, with ties toward +infinity, then shift right arithmetically.
- Saturate to −32768…+32767; never wrap.
- At the default RX_SHIFT = 0, ADC −8192 maps to −32768 and ADC +8191 maps to
  +32764. A full-scale real RF tone produces I and Q components at half
  amplitude (−6 dBFS), because downconversion splits the real signal into two
  spectral halves. The default therefore does not clip for any in-range ADC input.
- RX_SHIFT changes take effect together for I and Q at the next 96 kHz I²S frame boundary.
- Higher RX_SHIFT values increase digital gain for weak signals; they do not
  change the analog gain ahead of the ADC.

## I²S framing and I/Q order

The FPGA is master; the Pill is slave. No MCLK is used.

| Parameter | Definition |
|---|---|
| Format | Philips I²S, full duplex |
| LRCK | 96 kHz = 61.44 MHz / 640 |
| BCK | 6.144 MHz = 61.44 MHz / 10 = 64 × LRCK |
| Slots | Two 32-bit slots per frame |
| Samples | 16-bit signed two's-complement, MSB first |
| Left slot, LRCK = 0 | **I**, in both RX and TX directions |
| Right slot, LRCK = 1 | **Q**, in both RX and TX directions |

- LRCK and both data signals change on the falling edge of BCK.
  The receiver samples on the rising edge of BCK.
- The MSB is sent one BCK period after the LRCK edge: the first rising BCK
  edge after LRCK changes samples bit 15, and the following 15 rising edges
  sample bits 14 through 0.
- The remaining 16 bits of each slot are driven as zero by the FPGA.
  The FPGA ignores the remaining 16 bits received from the Pill.
- I and Q in one frame are a simultaneous pair.
- I²S clocks start automatically after reset and run continuously.

### Matching the Pill USB stream

The Pill's USB stereo stream is little-endian 16-bit pairs:
**first word (USB left) = I, second word (USB right) = Q**, for both RX and TX.
MSCC interprets left as I and right as Q.

The DDC Pill firmware must align its slave-mode DMA to the physical LRCK slots
and copy I and Q straight through when Audio_IQ_Channels = 0.
Firmware 9.33 contains codec-specific conversions that the DDC firmware removes:

- In 9.33 audio.c, audio_i2s_rx_block() swaps the two received words by default.
- In 9.33 audio.c, tx_block_finish() delays the first TX word by one frame
  because the existing master-mode TX stream is one slot late.
- The DDC firmware removes both conversions. It retains the optional host
  channel-swap controls: Audio_IQ_Channels bit 0x01 swaps RX and bit 0x02 swaps TX.

## ADC overload and ADC control

- Capture ADC OVR on every rising edge of ADC CLKOUT.
- Any high OVR sample sets sticky STATUS bit 1.
- Reading STATUS does **not** clear the flag. This replaces the draft's clear-on-read behavior.
- Write **0x00000002** to STATUS to clear ADC overload.
  Write 0x00000020 to clear ADC SPI write lost, or 0x00000022 to clear both.
  Writing zeros leaves the flags unchanged.
- If an overload occurs in the same cycle as a clear, the flag remains set.
- Transfer overload events across clock domains as a sticky event, so a
  single-cycle OVR pulse is never lost.

### ADC serial interface

The FPGA sends 16 bits, MSB first: 8-bit ADS4145 address followed by 8-bit data.
SEN is active low. SCLK idles low; the FPGA changes SDATA on rising SCLK edges
and the ADC latches SDATA on falling SCLK edges. ADC SCLK = 61.44 MHz / 16 = 3.84 MHz.

Automatic ADC startup:

1. Drive ADC RESET, SCLK and SDATA low and SEN high.
2. Wait 2 ms after CLK_FPGA starts.
3. Pulse ADC RESET high for 6 CLK_FPGA cycles (97.7 ns), then drive it low.
4. Wait at least 1 µs and write ADS4145 register 0x3D = 0x80 (two's complement),
   0x41 = 0xC0 (parallel CMOS), and 0x03 = 0x03 (high-performance mode 1).
5. Clear the startup overload flag and set STATUS bit 0 when both clocks are running.

The Pill polls STATUS bit 4 until it is 0 before writing ADC_SPI.
ADC register 0x00 bit 0 (READOUT) must remain 0, because readout mode turns
OVR_SDOUT into serial readback data. The FPGA discards an ADC_SPI write to
ADC address 0x00 if its data bit 0 is set.

### ADC test pattern

- On a 0 → 1 change of CONTROL bit 2, the FPGA writes ADS4145 0x42 = 0x08
  (enable digital functions), then 0x25 = 0x04 (digital ramp), waits 64 clocks,
  clears ADC_ERRORS, and checks that each captured 14-bit sample equals the
  previous sample + 1 modulo 16384.
- ADC_ERRORS saturates at 0xFFFFFFFF.
- While the test is enabled, the FPGA sends zero RX I/Q to the Pill.
- On a 1 → 0 change, the FPGA writes ADS4145 0x25 = 0x00 and 0x42 = 0x00,
  restoring normal reception. ADC_ERRORS retains its count until the next test starts.

## Safe transmit

TX_EN (PB6 → FPGA 42) is the hardware T/R line, active high.
CONTROL bit 1 can only allow transmit, never force it, so a firmware bug can't key the radio.

The AD9744 MODE pin is tied high, selecting **two's-complement** data.
Differential analog zero is DAC code **0x0000**.

Power-on and reset defaults:

- CONTROL = 0x00000001: RX enabled, TX disabled.
- TX_GAIN = 0.
- DAC data = 0x0000.
- DAC SLEEP (pin 102) = **1**, putting the DAC to sleep.

TX request is true only when all of these are true:

1. CONTROL bit 1 = 1.
2. Synchronized TX_EN = 1.
3. CONTROL bit 3 = 0.
4. STATUS bit 0 = 1.
5. TX_GAIN is nonzero, or the fixed-level internal test tone is selected
   (CONTROL bit 4 = 1 and CONTROL bit 5 = 0).

When TX request becomes true, the FPGA clears the TX filter and buffer state,
drives DAC data to zero, and drives DAC SLEEP low.
After 1024 CLK_FPGA cycles (16.7 µs), it begins sending transmit samples and
sets STATUS bit 2. When any TX request condition becomes false, the FPGA
immediately drives DAC data to 0x0000, drives DAC SLEEP high, clears STATUS bit 2,
and discards buffered TX samples.

TX_GAIN is unsigned. For TX_GAIN = 0 the output is zero.
For TX_GAIN = 1…65535, the scaled sample is
(sample × (TX_GAIN + 1)) >>> 16, so 0xFFFF is unity gain.
Apply TX_GAIN changes at 96 kHz sample boundaries.

TX chain: I²S → FIR ×4 → CIC ×160 → upconverter → AD9744.
Normalize the interpolation filters to unity DC gain.
Convert the final signed 16-bit-equivalent waveform to 14 bits by arithmetic
right shift of 2 bits, with saturation to −8192…+8191.

The internal test tone is a complex +1 kHz tone (I = cosine, Q = sine),
producing TX_FREQ + 1 kHz.
With CONTROL bit 5 = 1, its amplitude before TX_GAIN is 32767.
With CONTROL bit 5 = 0, its fixed amplitude is 3277 (−20 dBFS).
Both modes obey the same CONTROL bit 1 and TX_EN gating.

Pill transmit sequence:

1. Set TX_FREQ and TX_GAIN, then switch the external T/R path to transmit.
2. Set CONTROL bit 1, then drive TX_EN high.
3. To stop, drive TX_EN low, clear CONTROL bit 1, then switch the external T/R path to receive.

## LEDs

- LED2 (pin 99): heartbeat, toggles every 0.5 s whenever CLK_FPGA runs.
- LED3 (pin 98): on when STATUS bit 2 (TX active) = 1.
- Both LEDs are active high.
