#!/usr/bin/env python3
"""Generate a test tone, run the CORDIC mixer sim, and measure the result.

Usage: python3 check_cordic.py [tune_MHz] [tone_offset_Hz]
"""
import subprocess, sys
import numpy as np

FS = 61.44e6
N = 65536
f_tune = float(sys.argv[1]) * 1e6 if len(sys.argv) > 1 else 7.040e6
f_off = float(sys.argv[2]) if len(sys.argv) > 2 else 12e3
fw = int(round(f_tune * 2**32 / FS)) & 0xFFFFFFFF

# ADC input: tone at f_tune + f_off, -1 dBFS, quantized to 14 bits
n = np.arange(N)
amp = 8191 * 10 ** (-1 / 20)
adc = np.round(amp * np.cos(2 * np.pi * (f_tune + f_off) / FS * n)).astype(int)
with open("adc_in.txt", "w") as fh:
    for v in adc:
        fh.write("%04x\n" % (v & 0x3FFF))

subprocess.run(["iverilog", "-g2012", "-o", "tb.vvp", "tb_cordic_mixer.v",
                "../src/cordic_mixer.v"], check=True)
subprocess.run(["vvp", "-n", "tb.vvp", "+fw=%d" % fw], check=True,
               stdout=subprocess.DEVNULL)

rows = []
for line in open("iq_out.txt"):
    a, b = line.split()
    rows.append((int(a) if "x" not in a else 0, int(b) if "x" not in b else 0))
iq = np.array(rows, float)
lat = 22  # STAGES + 2
z = iq[lat + 1: lat + 1 + N, 0] + 1j * iq[lat + 1: lat + 1 + N, 1]

# Reference: ideal mixer output, compare amplitude
# 7-term Blackman-Harris window: sidelobes below -160 dB, so the
# measurement floor is set by the design, not by the window
c = [0.27105140069342, 0.43329793923448, 0.21812299954311,
     0.06592544638803, 0.01081174209837, 0.00077658482522, 0.00001388721735]
k = np.arange(N) / N
w = sum((-1) ** i * ci * np.cos(2 * np.pi * i * k) for i, ci in enumerate(c))
spec = np.fft.fftshift(np.fft.fft(z * w))
p = 20 * np.log10(np.abs(spec) + 1e-12)
p -= p.max()
freqs = np.fft.fftshift(np.fft.fftfreq(N, 1 / FS))

pk = np.argmin(np.abs(freqs - f_off))  # wanted tone (image has equal size)
print("Tune %.4f MHz (word 0x%08X), tone +%.0f Hz" % (f_tune / 1e6, fw, f_off))
print("Wanted output at %.1f Hz (expected %.1f Hz)" % (freqs[pk], f_off))

# Mask the wanted tone and its image (sum frequency) +/- 12 bins
mask = np.ones(N, bool)
img = -(2 * f_tune + f_off)
img = (img + FS / 2) % FS - FS / 2
for f0 in (freqs[pk], img):
    i0 = np.argmin(np.abs(freqs - f0))
    mask[max(0, i0 - 20): i0 + 21] = False
sfdr = -p[mask].max()
print("Worst spur: %.1f dBc at %.3f MHz" % (-sfdr, freqs[mask][np.argmax(p[mask])] / 1e6))

# Same measurement on an ideal floating-point mixer fed the same 14-bit samples
ph = (fw * (n.astype(np.uint64))) % 2**32 / 2**32 * 2 * np.pi
zr = adc * np.exp(-1j * ph)
pr = 20 * np.log10(np.abs(np.fft.fftshift(np.fft.fft(zr * w))) + 1e-12)
pr -= pr.max()
print("Ideal mixer, same input: worst spur %.1f dBc (14-bit ADC limit)" % pr[mask].max())
