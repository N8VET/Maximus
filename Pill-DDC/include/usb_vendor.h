/**
 * USB Vendor Control Request Handler (DG8SAQ/Peaberry + MSCC-AV + DDC).
 */
#ifndef USB_VENDOR_H
#define USB_VENDOR_H

#include <stdint.h>
#include <stdbool.h>

typedef struct {
    uint8_t *data;
    uint16_t len;
    uint8_t  handled;
} usb_vendor_xfer_t;

void usb_vendor_init(void);
void usb_vendor_poll(void);

usb_vendor_xfer_t usb_vendor_setup(uint8_t bmRequestType, uint8_t bRequest,
                                   uint16_t wValue, uint16_t wIndex,
                                   uint16_t wLength, uint8_t *buf, uint16_t buf_cap);
void usb_vendor_complete_out(uint8_t bRequest, const uint8_t *buf, uint16_t len);

/* Desired host TX state (combined with hardware PTT in main loop) */
bool usb_vendor_tx_requested(void);
void usb_vendor_clear_tx_request(void);

#endif /* USB_VENDOR_H */
