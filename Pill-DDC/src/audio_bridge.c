/**
 * USB UAC2 <-> I2S2 Slave Audio Bridge (96 kHz stereo 16-bit I/Q).
 *
 * Straight channel order:
 *   Left (channel 0) = I, Right (channel 1) = Q.
 * Matches FPGA RX DDC (I = ADC*cos, Q = -ADC*sin; +f_bb = RF > RX_FREQ)
 * and FPGA TX DUC (DAC = I*cos - Q*sin; +f_bb = RF > TX_FREQ).
 */
#include "audio_bridge.h"
#include "ddc_config.h"
#include "usb_device.h"
#include <string.h>

static volatile bool     s_tx_primed   = false;
static volatile uint32_t s_rx_dropped  = 0u;
static volatile uint32_t s_tx_underrun = 0u;
static volatile uint32_t s_tx_dropped  = 0u;
static uint8_t s_tx_discard[DDC_AUDIO_BLOCK_BYTES];

void audio_bridge_init(void)
{
    s_tx_primed   = false;
    s_rx_dropped  = 0u;
    s_tx_underrun = 0u;
    s_tx_dropped  = 0u;
}

void audio_bridge_reset(void)
{
    s_tx_primed = false;
}

void audio_bridge_usb_out_seen(void)
{
    /* Reserved for host-activity tracking */
}

void audio_bridge_i2s_rx_block(const uint8_t *src)
{
    if (!usb_device_configured() || !usb_audio_rx_enabled()) {
        return;
    }
    if (!usb_audio_in_write(src, DDC_AUDIO_BLOCK_BYTES)) {
        s_rx_dropped++;
    }
}

void audio_bridge_i2s_tx_block(uint8_t *dst)
{
    uint16_t avail;
    uint16_t depth;

    if (!usb_device_configured() || !usb_audio_tx_enabled()) {
        s_tx_primed = false;
        memset(dst, 0, DDC_AUDIO_BLOCK_BYTES);
        return;
    }

    avail = usb_audio_out_available();
    depth = usb_audio_out_depth();

    /* Re-align if a frame boundary was ever split */
    if ((avail & 3u) != 0u) {
        usb_audio_out_clear();
        s_tx_primed = false;
        memset(dst, 0, DDC_AUDIO_BLOCK_BYTES);
        return;
    }

    if (!s_tx_primed) {
        if (avail < (uint16_t)(depth / 2u)) {
            memset(dst, 0, DDC_AUDIO_BLOCK_BYTES);
            return;
        }
        s_tx_primed = true;
    }

    if (avail < DDC_AUDIO_BLOCK_BYTES) {
        s_tx_primed = false;
        s_tx_underrun++;
        memset(dst, 0, DDC_AUDIO_BLOCK_BYTES);
        return;
    }

    /* Prevent overflow if host ignores feedback endpoint */
    if (avail > (uint16_t)(depth - 2u * DDC_AUDIO_EP_SZ_MAX)) {
        (void)usb_audio_out_read(s_tx_discard, DDC_AUDIO_BLOCK_BYTES);
        s_tx_dropped++;
    }

    if (usb_audio_out_read(dst, DDC_AUDIO_BLOCK_BYTES) != DDC_AUDIO_BLOCK_BYTES) {
        s_tx_primed = false;
        s_tx_underrun++;
        memset(dst, 0, DDC_AUDIO_BLOCK_BYTES);
    }
}

uint32_t audio_bridge_rx_dropped(void)   { return s_rx_dropped; }
uint32_t audio_bridge_tx_underruns(void) { return s_tx_underrun; }
uint32_t audio_bridge_tx_dropped(void)   { return s_tx_dropped; }
