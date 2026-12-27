/**
 * Maximus DDC — STM32F411CEU6 Black Pill Main Entry.
 *
 * Boot sequence:
 *   1. board_init()        : safe GPIO first (PB6 TX_EN=LOW, PA2 CS=HIGH, PA3 CRESET_N OD=HIGH), 84 MHz clock.
 *   2. i2c_bus_init()      : I2C1 on PB8/PB9 (100 kHz).
 *   3. si5351c_ddc_init()  : 38.4 MHz CLKIN -> 737.28 MHz PLLA -> 61.44 MHz on CLK0/CLK1/CLK4.
 *   4. fpga_spi_init()     : SPI1 Mode 0 (1.3125 MHz) + startup CDONE/VERSION/SCRATCH self-test.
 *   5. i2s_slave_init/start: Full-duplex I2S2 SLAVE DMA (PB12/13/14/15, 16B_EXTENDED, NO MCLK).
 *   6. usb_device_init()   : TinyUSB UAC2 96 kHz stereo async + DG8SAQ/MSCC-AV vendor control.
 *
 * PC13 LED status (active LOW, drives onboard LED + external LED1):
 *   - Solid ON     : TX active
 *   - Slow blink   : Healthy (1 Hz — Si5351C locked + FPGA verified + clocks live)
 *   - Fast blink   : Fault (5 Hz — Si5351C or FPGA CDONE/SPI/clock check failed)
 */
#include "board.h"
#include "ddc_config.h"
#include "i2c_bus.h"
#include "si5351c_ddc.h"
#include "fpga_spi.h"
#include "i2s_slave.h"
#include "audio_bridge.h"
#include "usb_device.h"
#include "usb_vendor.h"

int main(void)
{
    uint32_t last_led_ms    = 0u;
    uint32_t last_poll_ms   = 0u;
    bool     led_state      = false;
    bool     si_ok          = false;
    bool     fpga_ok        = false;
    bool     prev_tx_active = false;

    /* 1. Safe GPIO & 84 MHz / 48 MHz USB clocks */
    board_init();

    /* 2. Start I2C1 and bring up Si5351C 61.44 MHz clocks BEFORE touching FPGA SPI */
    i2c_bus_init();
    si_ok = si5351c_ddc_init();

    /* 3. Init SPI1 & verify FPGA CDONE + VERSION + SCRATCH + STATUS */
    fpga_spi_init();
    fpga_ok = fpga_spi_startup_test(1000u);

    /* 4. Start I2S2 full-duplex SLAVE DMA & audio bridge */
    audio_bridge_init();
    i2s_slave_init();
    (void)i2s_slave_start();

    /* 5. Bring up USB UAC2 + DG8SAQ/MSCC-AV vendor control */
    usb_device_init();

    for (;;) {
        uint32_t now = board_millis();

        /* Service TinyUSB device & unplug monitor */
        usb_device_poll();
        usb_vendor_poll();

        /* Periodic TX interlock + fault-recovery check (every 10 ms) */
        if ((now - last_poll_ms) >= 10u) {
            bool want_tx = usb_vendor_tx_requested() || board_ptt_pressed();
            last_poll_ms = now;

            if (want_tx != prev_tx_active) {
                if (want_tx) {
                    prev_tx_active = fpga_set_tx_enable(true);
                } else {
                    (void)fpga_set_tx_enable(false);
                    prev_tx_active = false;
                }
            }
        }

        /* PC13 status LED */
        if (prev_tx_active) {
            board_led_set(true);  /* Solid ON while transmitting */
        } else {
            const fpga_state_t *fp = fpga_get_state();
            bool healthy = si_ok && fpga_ok && fp->clk_ok;
            uint32_t half_period = healthy ? 500u : 100u; /* 1 Hz OK, 5 Hz fault */
            if ((now - last_led_ms) >= half_period) {
                last_led_ms = now;
                led_state = !led_state;
                board_led_set(led_state);
            }
        }
    }
}
