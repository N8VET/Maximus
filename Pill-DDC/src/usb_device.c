/**
 * TinyUSB OTG_FS device setup, unplug reset, and vendor control dispatch.
 */
#include "usb_device.h"
#include "usb_vendor.h"
#include "usb_descriptors.h"
#include "audio_bridge.h"
#include "fpga_spi.h"
#include "board.h"
#include "tusb.h"
#include "stm32f4xx_hal.h"

#define USB_RESTART_AFTER_MS  500u
#define USB_VBUS_GONE_MS      100u

static volatile bool     s_configured    = false;
static volatile bool     s_suspended     = false;
static volatile bool     s_restart_armed = false;
static volatile uint32_t s_suspend_ms    = 0u;
static bool              s_vbus_seen     = false;
static bool              s_vbus_low      = false;
static uint32_t          s_vbus_low_ms   = 0u;

/* Hooks referenced by TinyUSB 0.21.0 dcd_dwc2.c */
void proficio_ctrl_setup(void) {}
void proficio_ctrl_armed(void) {}
void proficio_ctrl_done(void)  {}
void proficio_ctrl_data(void)  {}

void OTG_FS_IRQHandler(void)
{
    tud_int_handler(0);
}

static void usb_hw_init(void)
{
    GPIO_InitTypeDef g = {0};

    __HAL_RCC_GPIOA_CLK_ENABLE();
    __HAL_RCC_USB_OTG_FS_CLK_ENABLE();

    /* PA11 (DM) and PA12 (DP) only; PA9 is plain GPIO VBUS divider sense */
    g.Pin       = GPIO_PIN_11 | GPIO_PIN_12;
    g.Mode      = GPIO_MODE_AF_PP;
    g.Pull      = GPIO_NOPULL;
    g.Speed     = GPIO_SPEED_FREQ_HIGH;
    g.Alternate = GPIO_AF10_OTG_FS;
    HAL_GPIO_Init(GPIOA, &g);

#ifdef USB_OTG_GCCFG_NOVBUSSENS
    USB_OTG_FS->GCCFG |= USB_OTG_GCCFG_NOVBUSSENS;
#endif
#ifdef USB_OTG_GCCFG_VBUSBSEN
    USB_OTG_FS->GCCFG &= ~USB_OTG_GCCFG_VBUSBSEN;
#endif
#ifdef USB_OTG_GCCFG_VBUSASEN
    USB_OTG_FS->GCCFG &= ~USB_OTG_GCCFG_VBUSASEN;
#endif

    HAL_NVIC_SetPriority(OTG_FS_IRQn, 1, 0);
    HAL_NVIC_EnableIRQ(OTG_FS_IRQn);
}

void usb_device_init(void)
{
    usb_vendor_init();
    board_delay_ms(20);
    usb_hw_init();
    (void)tusb_init();
}

void usb_device_poll(void)
{
    uint32_t now;
    bool unplugged = false;

    tud_task();
    now = board_millis();

    if (board_vbus_present()) {
        s_vbus_seen = true;
        s_vbus_low  = false;
    } else if (s_vbus_seen) {
        if (!s_vbus_low) {
            s_vbus_low    = true;
            s_vbus_low_ms = now;
        } else if ((now - s_vbus_low_ms) >= USB_VBUS_GONE_MS) {
            unplugged = true;
        }
    }

    if (s_suspended && ((now - s_suspend_ms) >= USB_RESTART_AFTER_MS)) {
        unplugged = true;
    }

    if (unplugged && s_restart_armed) {
        usb_vendor_clear_tx_request();
        (void)fpga_set_tx_enable(false);
        NVIC_SystemReset();
    }
}

bool usb_device_configured(void)
{
    return s_configured;
}

void tud_mount_cb(void)
{
    usb_audio_streams_reset();
    audio_bridge_reset();
    s_suspended     = false;
    s_restart_armed = true;
    s_configured    = true;
}

void tud_umount_cb(void)
{
    s_configured = false;
    usb_vendor_clear_tx_request();
    (void)fpga_set_tx_enable(false);
}

void tud_suspend_cb(bool remote_wakeup_en)
{
    (void)remote_wakeup_en;
    usb_vendor_clear_tx_request();
    (void)fpga_set_tx_enable(false);
    s_configured = false;
    usb_audio_streams_reset();
    s_suspend_ms = board_millis();
    s_suspended  = true;
}

void tud_resume_cb(void)
{
    s_suspended  = false;
    s_configured = tud_mounted();
}

bool tud_vendor_control_xfer_cb(uint8_t rhport, uint8_t stage,
                                tusb_control_request_t const *request)
{
    static uint8_t buf[64];
    const bool is_in = (request->bmRequestType & 0x80u) != 0u;

    if (stage == CONTROL_STAGE_SETUP) {
        if (is_in && request->bRequest == MS_OS_20_VENDOR_CODE &&
            request->wIndex == MS_OS_20_DESC_INDEX) {
            extern uint8_t const desc_ms_os_20[];
            return tud_control_xfer(rhport, request, (void *)(uintptr_t)desc_ms_os_20,
                                    MS_OS_20_DESC_LEN);
        }

        usb_vendor_xfer_t x = usb_vendor_setup(
            request->bmRequestType, request->bRequest, request->wValue,
            request->wIndex, request->wLength, buf, sizeof(buf));

        if (!x.handled) {
            return false;
        }
        if (is_in) {
            return tud_control_xfer(rhport, request, buf, x.len);
        }
        if (request->wLength > 0u) {
            uint16_t n = request->wLength > sizeof(buf) ? (uint16_t)sizeof(buf) : request->wLength;
            return tud_control_xfer(rhport, request, buf, n);
        }
        return tud_control_status(rhport, request);
    }

    if (stage == CONTROL_STAGE_DATA) {
        if (!is_in && request->wLength > 0u) {
            uint16_t n = request->wLength > sizeof(buf) ? (uint16_t)sizeof(buf) : request->wLength;
            usb_vendor_complete_out(request->bRequest, buf, n);
        }
        return true;
    }

    return true;
}
