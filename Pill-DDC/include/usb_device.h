/**
 * USB Device & UAC2 FIFO Interface.
 */
#ifndef USB_DEVICE_H
#define USB_DEVICE_H

#include <stdint.h>
#include <stdbool.h>

void     usb_device_init(void);
void     usb_device_poll(void);
bool     usb_device_configured(void);

/* UAC2 audio stream helpers */
bool     usb_audio_tx_enabled(void);
bool     usb_audio_rx_enabled(void);
void     usb_audio_streams_reset(void);
uint16_t usb_audio_out_available(void);
uint16_t usb_audio_out_depth(void);
uint16_t usb_audio_out_read(uint8_t *dst, uint16_t n);
void     usb_audio_out_clear(void);
bool     usb_audio_in_write(const uint8_t *src, uint16_t n);

#endif /* USB_DEVICE_H */
