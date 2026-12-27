/**
 * Maximus DDC — STM32F411 Black Pill Firmware Configuration
 */
#ifndef DDC_CONFIG_H
#define DDC_CONFIG_H

#include <stdint.h>
#include <stdbool.h>

#define DDC_FW_NAME             "Maximus-DDC-F411"

/*
 * Firmware version reported to host via CMD_GET_VERSION (0x00).
 * Major 9 = Maximus family; Minor 50+ = Maximus DDC prototype series
 * (cleanly distinct from QSE 9.32/9.33 while recognized by MSCC-AV).
 */
#define FIRMWARE_VERSION_MAJOR  9u
#define FIRMWARE_VERSION_MINOR  50u
#define FIRMWARE_VERSION        ((uint16_t)((((FIRMWARE_VERSION_MINOR) << 8) & 0xFF00u) | \
                                            ((FIRMWARE_VERSION_MAJOR) & 0x00FFu)))

/* Si5351C-B-GM (Sheet 3, U13): 7-bit I2C address */
#define SI5351C_I2C_ADDR        0x60u

/* Reference & system clocks */
#define SI5351C_CLKIN_HZ        38400000ULL   /* U11 7Z-38.400MBG-T -> U12 -> CLKIN pin 6 */
#define SI5351C_PLLA_VCO_HZ     737280000ULL  /* 38.4 MHz * 19.2 (exact: a=19, b=1, c=5) */
#define FPGA_CLK_HZ             61440000ULL   /* 737.28 MHz / 12 (even integer mode) */

/* Set to 1 in a future 122.88 MHz DAC experiment (CLK1 = 737.28 MHz / 6 = 122.88 MHz) */
#ifndef DDC_DAC_CLK_122M88
#define DDC_DAC_CLK_122M88      0
#endif

/* FPGA VERSION family prefix ("M2") and expected full RX+TX build */
#define FPGA_VERSION_FAMILY_MASK 0xFFFF0000u
#define FPGA_VERSION_FAMILY_ID   0x4D320000u  /* "M2" */
#define FPGA_VERSION_EXPECTED    0x4D320100u

/* Default bring-up parameters */
#define DDC_DEFAULT_FREQ_HZ     7074000u      /* 40 m default (1x RF frequency) */
#define DDC_MIN_FREQ_HZ         100000u       /* 100 kHz (covers 2200 m & 630 m) */
#define DDC_MAX_FREQ_HZ         30700000u     /* Below Nyquist (30.72 MHz) */
#define DDC_DEFAULT_RX_SHIFT    0u            /* 0 dB default (0..31, +6.02 dB/step) */
#define DDC_DEFAULT_TX_GAIN     0x4000u       /* Safe moderate default (-12 dB FS) */

/* Audio geometry: 96 kHz stereo 16-bit (96 frames = 384 bytes = 1 ms per DMA half) */
#define DDC_AUDIO_SAMPLE_RATE   96000u
#define DDC_AUDIO_FRAMES_MS     96u
#define DDC_AUDIO_BLOCK_BYTES   (DDC_AUDIO_FRAMES_MS * 4u)  /* 384 bytes */
#define DDC_AUDIO_EP_SZ_MAX     ((DDC_AUDIO_FRAMES_MS + 1u) * 4u) /* 388 bytes (async +1 frame) */

#endif /* DDC_CONFIG_H */
