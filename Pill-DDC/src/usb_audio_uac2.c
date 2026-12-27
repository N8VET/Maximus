/**
 * TinyUSB 0.21.0 UAC2 96 kHz stereo async IN/OUT + explicit feedback endpoint.
 */
#include "tusb.h"
#include "usb_descriptors.h"
#include "usb_device.h"
#include "audio_bridge.h"
#include "ddc_config.h"

static volatile uint8_t  s_spk_alt     = 0u;
static volatile uint8_t  s_mic_alt     = 0u;
static uint32_t          s_sample_rate = DDC_AUDIO_SAMPLE_RATE;

bool usb_audio_tx_enabled(void) { return s_spk_alt != 0u; }
bool usb_audio_rx_enabled(void) { return s_mic_alt != 0u; }

void usb_audio_streams_reset(void)
{
    s_spk_alt = 0u;
    s_mic_alt = 0u;
}

uint16_t usb_audio_out_available(void)           { return tud_audio_available(); }
uint16_t usb_audio_out_depth(void)               { return CFG_TUD_AUDIO_FUNC_1_EP_OUT_SW_BUF_SZ; }
uint16_t usb_audio_out_read(uint8_t *d, uint16_t n) { return tud_audio_read(d, n); }
void     usb_audio_out_clear(void)               { (void)tud_audio_clear_ep_out_ff(); }

bool usb_audio_in_write(const uint8_t *src, uint16_t n)
{
    tu_fifo_t *ff = tud_audio_get_ep_in_ff();
    if (!ff || tu_fifo_remaining(ff) < n) {
        return false;
    }
    return tud_audio_write(src, n) == n;
}

bool tud_audio_set_itf_cb(uint8_t rhport, tusb_control_request_t const *req)
{
    uint8_t itf = tu_u16_low(tu_le16toh(req->wIndex));
    uint8_t alt = tu_u16_low(tu_le16toh(req->wValue));
    (void)rhport;

    if (itf == ITF_NUM_AUDIO_STREAMING_SPK) {
        s_spk_alt = alt;
    } else if (itf == ITF_NUM_AUDIO_STREAMING_MIC) {
        s_mic_alt = alt;
    }
    return true;
}

bool tud_audio_set_itf_close_ep_cb(uint8_t rhport, tusb_control_request_t const *req)
{
    uint8_t itf = tu_u16_low(tu_le16toh(req->wIndex));
    (void)rhport;

    if (itf == ITF_NUM_AUDIO_STREAMING_SPK) {
        s_spk_alt = 0u;
    } else if (itf == ITF_NUM_AUDIO_STREAMING_MIC) {
        s_mic_alt = 0u;
    }
    return true;
}

bool tud_audio_rx_done_isr(uint8_t rhport, uint16_t n_bytes_received,
                           uint8_t func_id, uint8_t ep_out,
                           uint8_t cur_alt_setting)
{
    (void)rhport; (void)func_id; (void)ep_out; (void)cur_alt_setting;
    if (n_bytes_received > 0u) {
        audio_bridge_usb_out_seen();
    }
    return true;
}

void tud_audio_feedback_params_cb(uint8_t func_id, uint8_t alt_itf,
                                  audio_feedback_params_t *feedback_param)
{
    (void)func_id; (void)alt_itf;
    feedback_param->method      = AUDIO_FEEDBACK_METHOD_FIFO_COUNT;
    feedback_param->sample_freq = s_sample_rate;
}

typedef struct TU_ATTR_PACKED {
    uint8_t  bmRequestType;
    uint8_t  bRequest;
    uint8_t  bChannelNumber;
    uint8_t  bControlSelector;
    uint8_t  bInterface;
    uint8_t  bEntityID;
    uint16_t wLength;
} uac2_request_t;
TU_VERIFY_STATIC(sizeof(uac2_request_t) == sizeof(tusb_control_request_t), "uac2_request_t layout");

bool tud_audio_get_req_entity_cb(uint8_t rhport, tusb_control_request_t const *p_request)
{
    uac2_request_t const *req = (uac2_request_t const *)p_request;

    if (req->bEntityID != UAC2_ENTITY_CLOCK) {
        return false;
    }
    if (req->bControlSelector == AUDIO20_CS_CTRL_SAM_FREQ) {
        if (req->bRequest == AUDIO20_CS_REQ_CUR) {
            audio20_control_cur_4_t cur = { .bCur = (int32_t)tu_htole32(s_sample_rate) };
            return tud_audio_buffer_and_schedule_control_xfer(rhport, p_request, &cur, sizeof(cur));
        }
        if (req->bRequest == AUDIO20_CS_REQ_RANGE) {
            audio20_control_range_4_n_t(1) range = {
                .wNumSubRanges = tu_htole16(1),
                .subrange = {{ .bMin = (int32_t)96000, .bMax = (int32_t)96000, .bRes = 0 }}
            };
            return tud_audio_buffer_and_schedule_control_xfer(rhport, p_request, &range, sizeof(range));
        }
    }
    if (req->bControlSelector == AUDIO20_CS_CTRL_CLK_VALID &&
        req->bRequest == AUDIO20_CS_REQ_CUR) {
        audio20_control_cur_1_t v = { .bCur = 1 };
        return tud_audio_buffer_and_schedule_control_xfer(rhport, p_request, &v, sizeof(v));
    }
    return false;
}

bool tud_audio_set_req_entity_cb(uint8_t rhport, tusb_control_request_t const *p_request,
                                 uint8_t *buf)
{
    uac2_request_t const *req = (uac2_request_t const *)p_request;
    (void)rhport;

    if (req->bEntityID == UAC2_ENTITY_CLOCK &&
        req->bControlSelector == AUDIO20_CS_CTRL_SAM_FREQ &&
        req->bRequest == AUDIO20_CS_REQ_CUR) {
        s_sample_rate = (uint32_t)((audio20_control_cur_4_t const *)buf)->bCur;
        return true;
    }
    return false;
}
