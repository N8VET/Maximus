/**
 * USB Vendor Opcode Dispatch for Maximus DDC.
 *
 * 100% compatible with MSCC-AV, HDSDR (ExtIO_Si570), and Quisk (SoftRock):
 *   - SI5351_DLL (MSCC-AV): CMD_SET_FREQ carries direct 1x RF frequency in Hz.
 *   - SI570_DLL  (HDSDR/Quisk): CMD_SET_FREQ carries SoftRock 11.21 fixed-point
 *     MHz of 4x LO -> converted to 1x RF Hz via (val * 1e6) / 2^23 and sent
 *     directly to FPGA RX_FREQ and TX_FREQ (no 4x multiplier!).
 *   - Legacy QSE-only commands return safe no-op ACKs so third-party apps never error.
 *   - DDC diagnostic commands (0xD0..0xD5) expose Si5351C/FPGA status, RX_SHIFT,
 *     TX_GAIN, TX test tone, and raw FPGA register read/write for bench bring-up.
 */
#include "usb_vendor.h"
#include "usbvend.h"
#include "ddc_config.h"
#include "fpga_spi.h"
#include "si5351c_ddc.h"
#include "i2s_slave.h"
#include "board.h"
#include <string.h>

static uint8_t  s_dll_version     = SI570_DLL; /* Default SoftRock (HDSDR/Quisk); MSCC sends SI5351_DLL */
static uint32_t s_last_freq_raw   = 0x070A3D71u; /* 14.08 MHz SoftRock echo default */
static uint32_t s_freq_hz         = DDC_DEFAULT_FREQ_HZ;
static volatile bool s_host_tx    = false;
static uint8_t  s_hdsdr_status    = 0u;
static uint8_t  s_pending_cmd     = 0u;
static uint16_t s_pending_wval    = 0u;

static void put_u32_le(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

static uint32_t get_u32_le(const uint8_t *p)
{
    return ((uint32_t)p[0])       |
           ((uint32_t)p[1] << 8)  |
           ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

static uint8_t emulated_key_register(void)
{
    uint8_t reg = 0u;
    if (s_host_tx) {
        reg |= 0x10u;
    }
    if (board_key0_pressed()) {
        reg |= 0x20u;
    }
    if (board_key1_pressed()) {
        reg |= 0x02u;
    }
    return reg;
}

void usb_vendor_init(void)
{
    s_dll_version   = SI570_DLL;
    s_freq_hz       = DDC_DEFAULT_FREQ_HZ;
    s_last_freq_raw = (uint32_t)((((uint64_t)s_freq_hz << 23) + 500000ULL) / 1000000ULL);
    s_host_tx       = false;
    s_pending_cmd   = 0u;
    s_pending_wval  = 0u;
}

void usb_vendor_poll(void)
{
    /* Reserved for async host tasks */
}

bool usb_vendor_tx_requested(void)
{
    return s_host_tx;
}

void usb_vendor_clear_tx_request(void)
{
    s_host_tx = false;
}

static usb_vendor_xfer_t xfer_in(const void *src, uint16_t n, uint8_t *buf, uint16_t cap)
{
    usb_vendor_xfer_t x = {0};
    if (n > cap) {
        n = cap;
    }
    if (buf && src && n > 0u) {
        memcpy(buf, src, n);
    }
    x.data    = buf;
    x.len     = n;
    x.handled = 1u;
    return x;
}

static usb_vendor_xfer_t xfer_ack(void)
{
    usb_vendor_xfer_t x = {0};
    x.handled = 1u;
    x.len     = 0u;
    return x;
}

static usb_vendor_xfer_t xfer_out(uint8_t cmd, uint16_t wValue, uint16_t len)
{
    usb_vendor_xfer_t x = {0};
    s_pending_cmd  = cmd;
    s_pending_wval = wValue;
    x.len          = len;
    x.handled      = 1u;
    return x;
}

usb_vendor_xfer_t usb_vendor_setup(uint8_t bmRequestType, uint8_t bRequest,
                                   uint16_t wValue, uint16_t wIndex,
                                   uint16_t wLength, uint8_t *buf, uint16_t buf_cap)
{
    uint32_t tmp32;
    uint16_t tmp16;
    uint8_t  tmp8;

    /* ---- Device-to-Host (IN) ---- */
    if ((bmRequestType & USB_DIR_D2H) != 0u) {
        switch (bRequest) {
        case CMD_GET_VERSION:
            tmp16 = FIRMWARE_VERSION;
            return xfer_in(&tmp16, 2u, buf, buf_cap);

        case CMD_GET_PIN:
            tmp8 = emulated_key_register();
            return xfer_in(&tmp8, 1u, buf, buf_cap);

        case CMD_GET_FREQ:
            return xfer_in(&s_last_freq_raw, 4u, buf, buf_cap);

        case CMD_GET_STARTUP:
            /* 14.08 MHz (4x = 56.32 MHz) in SoftRock 11.21 fixed point */
            tmp32 = 0x070A3D71u;
            return xfer_in(&tmp32, 4u, buf, buf_cap);

        case CMD_GET_XTAL:
            s_dll_version = SI570_DLL;
            /* Fake 112.64 MHz Si570 xtal in 2^24 fixed point so ExtIO_Si570 accepts it */
            tmp32 = 0x70A3D70Au;
            return xfer_in(&tmp32, 4u, buf, buf_cap);

        case CMD_SET_USRP1:
            s_host_tx = ((wValue & 0x01u) != 0u);
            __attribute__((fallthrough));
        case CMD_GET_CW_KEY:
            tmp8 = emulated_key_register();
            return xfer_in(&tmp8, 1u, buf, buf_cap);

        case CMD_SET_SI570:
            tmp8 = 0u;
            return xfer_in(&tmp8, 1u, buf, buf_cap);

        case CMD_GET_KEY_DOWN:
            tmp8 = (board_key0_pressed() || board_key1_pressed()) ? 1u : 0u;
            return xfer_in(&tmp8, 1u, buf, buf_cap);

        case CMD_GET_PTT:
            tmp8 = board_ptt_pressed() ? 1u : 0u;
            return xfer_in(&tmp8, 1u, buf, buf_cap);

        case CMD_GET_TRANSCEIVER_TEMP:
        case CMD_GET_POTENTIA_TEMP:
            tmp32 = 25u; /* Placeholder 25 C until board sensors are wired */
            return xfer_in(&tmp32, 4u, buf, buf_cap);

        case CMD_GET_PPM_INT:
        case CMD_GET_PPM_DEC:
            tmp16 = 0u;
            return xfer_in(&tmp16, 2u, buf, buf_cap);

        case CMD_GET_HDSDR_STATUS:
            return xfer_in(&s_hdsdr_status, 1u, buf, buf_cap);

        /* ---- DDC bring-up & diagnostic reads ---- */
        case CMD_DDC_GET_STATUS: {
            const si5351c_status_t *si = si5351c_ddc_get_status();
            const fpga_state_t     *fp = fpga_get_state();
            uint32_t flags = 0u;
            uint32_t fpga_st = fpga_read_status();

            if (si->i2c_ack)      flags |= (1u << 0);
            if (si->clkin_ok)     flags |= (1u << 1);
            if (si->plla_locked)  flags |= (1u << 2);
            if (fp->cdone)        flags |= (1u << 3);
            if (fp->version_ok)   flags |= (1u << 4);
            if (fp->scratch_ok)   flags |= (1u << 5);
            if (fp->ready)        flags |= (1u << 6);
            if (i2s_slave_is_running()) flags |= (1u << 7);
            if (fp->tx_enabled)   flags |= (1u << 8);
            flags |= ((uint32_t)si->last_reg0 << 24);

            if (buf_cap < 20u) {
                return xfer_ack();
            }
            put_u32_le(&buf[0],  flags);
            put_u32_le(&buf[4],  fp->version);
            put_u32_le(&buf[8],  fpga_st);
            put_u32_le(&buf[12], s_freq_hz);
            put_u32_le(&buf[16], i2s_slave_irq_count());
            return xfer_in(buf, 20u, buf, buf_cap);
        }

        case CMD_DDC_FPGA_REG_READ:
            tmp32 = fpga_read_reg((uint8_t)(wValue & 0x7Fu));
            put_u32_le(buf, tmp32);
            return xfer_in(buf, 4u, buf, buf_cap);

        default:
            /* Return zeroed reply for unknown/legacy QSE queries instead of stalling */
            tmp32 = 0u;
            return xfer_in(&tmp32, (wLength > 4u) ? 4u : wLength, buf, buf_cap);
        }
    }

    /* ---- Host-to-Device (OUT) ---- */
    switch (bRequest) {
    case CMD_SET_FREQ:
        return xfer_out(bRequest, wValue, 4u);

    case DLL_VERSION:
        return xfer_out(bRequest, wValue, 1u);

    case CMD_SET_HDSDR_STATUS:
        return xfer_out(bRequest, wValue, 1u);

    case CMD_DDC_SET_RX_SHIFT:
        fpga_set_rx_shift((uint8_t)(wValue & 0x1Fu));
        return xfer_ack();

    case CMD_DDC_SET_TX_GAIN:
        fpga_set_tx_gain(wValue);
        return xfer_ack();

    case CMD_DDC_SET_TEST_TONE:
        fpga_set_tx_test_tone((wValue & 0x01u) != 0u, (wValue & 0x02u) != 0u);
        return xfer_ack();

    case CMD_DDC_FPGA_REG_WRITE:
        return xfer_out(bRequest, wValue, 4u);

    case CMD_STOP_GUI:
        s_host_tx = false;
        (void)fpga_set_tx_enable(false);
        return xfer_ack();

    default:
        /* Accept and safely ignore legacy QSE-only commands (codec/relay/keyer) */
        if (wLength > 0u) {
            return xfer_out(bRequest, wValue, wLength);
        }
        return xfer_ack();
    }
}

void usb_vendor_complete_out(uint8_t bRequest, const uint8_t *buf, uint16_t len)
{
    if (!buf || bRequest != s_pending_cmd) {
        s_pending_cmd = 0u;
        return;
    }

    switch (bRequest) {
    case CMD_SET_FREQ:
        if (len >= 4u) {
            uint32_t raw = get_u32_le(buf);
            uint32_t hz;
            s_last_freq_raw = raw;
            if (s_dll_version == SI570_DLL) {
                /* SoftRock 11.21 fixed-point MHz of 4x LO -> 1x RF Hz */
                hz = (uint32_t)(((uint64_t)raw * 1000000ULL + (1ULL << 22)) >> 23);
            } else {
                /* MSCC-AV (SI5351_DLL): direct 1x RF frequency in Hz */
                hz = raw;
            }
            if (hz >= DDC_MIN_FREQ_HZ && hz <= DDC_MAX_FREQ_HZ) {
                s_freq_hz = hz;
                (void)fpga_set_rx_freq(hz);
                (void)fpga_set_tx_freq(hz);
            }
        }
        break;

    case DLL_VERSION:
        if (len >= 1u) {
            s_dll_version = buf[0];
        }
        break;

    case CMD_SET_HDSDR_STATUS:
        if (len >= 1u) {
            s_hdsdr_status = buf[0];
        }
        break;

    case CMD_DDC_FPGA_REG_WRITE:
        if (len >= 4u) {
            fpga_write_reg((uint8_t)(s_pending_wval & 0x7Fu), get_u32_le(buf));
        }
        break;

    default:
        break;
    }

    s_pending_cmd  = 0u;
    s_pending_wval = 0u;
}
