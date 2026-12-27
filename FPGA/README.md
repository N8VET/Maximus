# Maximus MKII FPGA

Gateware for the Efinix **Trion T20Q144** (timing model **I4**) on the
Maximus DDC/DUC board. The FPGA moves samples; the Black Pill is in charge.

```
ADS4145 ─► cordic_mixer ─► CIC ÷160 ─► FIR ÷4 ─► I²S master ─► Black Pill ─► USB ─► MSCC
AD9744  ◄─ cordic_mixer ◄─ CIC ×160 ◄─ FIR ×4 ◄─ I²S master ◄─ Black Pill ◄─ USB ◄─ MSCC
                         ▲
                SPI slave register file ◄── Black Pill (frequency, mode, drive)
```

Clock: 61.44 MHz from the Si5351C (CLK_FPGA, pin 124) → 96 kHz I/Q (÷640).

## Folders

| Folder | Contents |
|---|---|
| `FPGA.xml` etc. | Efinity project (created in Efinity) |
| `src/` | Verilog modules |
| `sim/` | Testbenches and Python checks (run on the PC, no hardware needed) |
| `docs/` | Register map and design notes |

## Status

| Module | What it does | Status |
|---|---|---|
| `src/cordic_mixer.v` | NCO + complex down-mixer (RX) | ✅ Simulated: spurs at the 14-bit ADC limit (about −108 to −113 dBc) |
| CIC decimator ÷160 | First decimation stage | To do |
| FIR ÷4 + compensation | Final filtering to 96 kHz | To do |
| I²S master | BCK 6.144 MHz, LRCK 96 kHz, RX/TX I/Q | To do |
| SPI slave | Register file for the Pill (`docs/register_map.md`) | To do |
| ADS4145 setup | Startup SPI writes to the ADC | To do |
| TX chain | FIR ×4, CIC ×160, mixer, AD9744 | To do |
| Top level + pins | Interface Designer pin assignments | To do |

## Running the simulations

Needs **Icarus Verilog** (`iverilog`) and **Python 3 with numpy**.

```
cd sim
python3 check_cordic.py 7.040 12000     # tune MHz, tone offset Hz
```

The script makes a 14-bit test tone, runs the Verilog, and compares the
spectrum with an ideal floating-point mixer fed the same samples.

## Bring-up order (board in hand)

1. Rails, then 61.44 MHz on CLK_FPGA
2. Configure from flash: CDONE high, LED heartbeat
3. Pill reads the VERSION register over SPI
4. ADC test pattern checked in the FPGA
5. I²S test tone through the Pill to MSCC (no slips)
6. Full DDC: a band on the waterfall
7. DAC: internal tone, then I/Q from MSCC
