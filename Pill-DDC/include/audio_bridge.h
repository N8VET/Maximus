/**
 * USB UAC2 <-> I2S2 Slave Audio Bridge (96 kHz stereo 16-bit I/Q).
 * Straight channel order: Left = I, Right = Q (matches FPGA RX DDC & TX DUC).
 */
#ifndef AUDIO_BRIDGE_H
#define AUDIO_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>

void audio_bridge_init(void);
void audio_bridge_reset(void);

/* Called from I2S DMA half/complete ISRs (384 bytes = 96 stereo 16-bit frames) */
void audio_bridge_i2s_rx_block(const uint8_t *src);
void audio_bridge_i2s_tx_block(uint8_t *dst);

/* Called from USB UAC2 ISR */
void audio_bridge_usb_out_seen(void);

/* Diagnostics */
uint32_t audio_bridge_rx_dropped(void);
uint32_t audio_bridge_tx_underruns(void);
uint32_t audio_bridge_tx_dropped(void);

#endif /* AUDIO_BRIDGE_H */
