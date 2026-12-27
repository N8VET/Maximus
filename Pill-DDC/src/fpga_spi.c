/**
 * Maximus MKII FPGA SPI1 Register Client (40-bit Mode 0, MSB first).
 *
 * Pins (Sheet 6 & FPGA/docs/pin_map.md):
 *   PA2 = SPI_CS   (GPIO push-pull, active LOW)
 *   PB3 = SPI1_SCK (AF5, 1.3125 MHz = 84 MHz / 64, well below 5 MHz max)
 *   PB4 = SPI1_MISO(AF5, input ONLY — driven by FPGA pin 46)
 *   PB5 = SPI1_MOSI(AF5)
 *   PB6 = TX_EN    (hardware TX interlock, active HIGH)
 */
#include "fpga_spi.h"
#include "ddc_config.h"
#include "board.h"
#include "board_pins.h"
#include "stm32f4xx_hal.h"
#include <string.h>

static SPI_HandleTypeDef hspi1;
static fpga_state_t s_fpga;
static uint32_t s_ctrl_shadow = FPGA_CTRL_RX_ENABLE;

void fpga_spi_init(void)
{
    GPIO_InitTypeDef g = {0};

    __HAL_RCC_GPIOA_CLK_ENABLE();
    __HAL_RCC_GPIOB_CLK_ENABLE();
    __HAL_RCC_SPI1_CLK_ENABLE();

    /* Ensure CS is HIGH and TX_EN is LOW before enabling SPI1 */
    HAL_GPIO_WritePin(PIN_FPGA_CS_PORT, PIN_FPGA_CS_PIN, GPIO_PIN_SET);
    board_tx_en_set(false);

    /* PB3 SCK, PB4 MISO (AF input), PB5 MOSI — AF5 SPI1 */
    g.Pin       = PIN_SPI1_SCK_PIN | PIN_SPI1_MISO_PIN | PIN_SPI1_MOSI_PIN;
    g.Mode      = GPIO_MODE_AF_PP;
    g.Pull      = GPIO_NOPULL;
    g.Speed     = GPIO_SPEED_FREQ_HIGH;
    g.Alternate = GPIO_AF5_SPI1;
    HAL_GPIO_Init(PIN_SPI1_PORT, &g);

    hspi1.Instance               = SPI1;
    hspi1.Init.Mode              = SPI_MODE_MASTER;
    hspi1.Init.Direction         = SPI_DIRECTION_2LINES;
    hspi1.Init.DataSize          = SPI_DATASIZE_8BIT;
    hspi1.Init.CLKPolarity       = SPI_POLARITY_LOW;    /* Mode 0: CPOL = 0 */
    hspi1.Init.CLKPhase          = SPI_PHASE_1EDGE;     /* Mode 0: CPHA = 0 */
    hspi1.Init.NSS               = SPI_NSS_SOFT;
    hspi1.Init.BaudRatePrescaler = SPI_BAUDRATEPRESCALER_64; /* 84 MHz / 64 = 1.3125 MHz */
    hspi1.Init.FirstBit          = SPI_FIRSTBIT_MSB;
    hspi1.Init.TIMode            = SPI_TIMODE_DISABLE;
    hspi1.Init.CRCCalculation    = SPI_CRCCALCULATION_DISABLE;
    hspi1.Init.CRCPolynomial     = 7u;
    (void)HAL_SPI_Init(&hspi1);

    memset(&s_fpga, 0, sizeof(s_fpga));
}

static void fpga_xfer_40(const uint8_t tx[5], uint8_t rx[5])
{
    HAL_GPIO_WritePin(PIN_FPGA_CS_PORT, PIN_FPGA_CS_PIN, GPIO_PIN_RESET);
    board_delay_us(1); /* >= 200 ns CS fall -> first SCK rise */

    (void)HAL_SPI_TransmitReceive(&hspi1, (uint8_t *)tx, rx, 5u, 10u);

    board_delay_us(1); /* >= 200 ns last SCK rise -> CS rise */
    HAL_GPIO_WritePin(PIN_FPGA_CS_PORT, PIN_FPGA_CS_PIN, GPIO_PIN_SET);
    board_delay_us(1); /* >= 200 ns CS high between frames */
}

void fpga_write_reg(uint8_t addr, uint32_t value)
{
    uint8_t tx[5];
    uint8_t rx[5] = {0};

    tx[0] = (uint8_t)(addr & 0x7Fu);
    tx[1] = (uint8_t)(value >> 24);
    tx[2] = (uint8_t)(value >> 16);
    tx[3] = (uint8_t)(value >> 8);
    tx[4] = (uint8_t)(value & 0xFFu);
    fpga_xfer_40(tx, rx);
}

uint32_t fpga_read_reg(uint8_t addr)
{
    uint8_t tx[5] = { (uint8_t)(0x80u | (addr & 0x7Fu)), 0u, 0u, 0u, 0u };
    uint8_t rx[5] = { 0u, 0u, 0u, 0u, 0u };

    fpga_xfer_40(tx, rx);
    return ((uint32_t)rx[1] << 24) |
           ((uint32_t)rx[2] << 16) |
           ((uint32_t)rx[3] << 8)  |
           ((uint32_t)rx[4]);
}

uint32_t fpga_hz_to_ftw(uint32_t hz)
{
    /* NCO word = round(hz * 2^32 / 61,440,000); bit 31 must stay 0 (< 30.72 MHz) */
    uint64_t num = ((uint64_t)hz << 32) + (FPGA_CLK_HZ / 2ULL);
    return (uint32_t)(num / FPGA_CLK_HZ);
}

bool fpga_spi_startup_test(uint32_t cdone_timeout_ms)
{
    uint32_t t0 = board_millis();
    uint32_t ver, rd1, rd2, st;

    s_fpga.cdone      = false;
    s_fpga.version_ok = false;
    s_fpga.scratch_ok = false;
    s_fpga.ready      = false;

    /* 1. Wait for CDONE (PA5) HIGH */
    while ((board_millis() - t0) < cdone_timeout_ms) {
        if (board_fpga_cdone()) {
            s_fpga.cdone = true;
            break;
        }
        board_delay_ms(5);
    }
    if (!s_fpga.cdone) {
        return false;
    }

    /* Small guard after CDONE so internal 16-cycle FPGA reset & ADC init settle */
    board_delay_ms(5);

    /* 2. Read VERSION (0x00) and check "M2" family prefix (0x4D32xxxx) */
    ver = fpga_read_reg(FPGA_REG_VERSION);
    s_fpga.version = ver;
    s_fpga.version_ok = ((ver & FPGA_VERSION_FAMILY_MASK) == FPGA_VERSION_FAMILY_ID);

    /* 3. Write/readback SCRATCH (0x08) with two complementary patterns */
    fpga_write_reg(FPGA_REG_SCRATCH, 0xA55A1234u);
    rd1 = fpga_read_reg(FPGA_REG_SCRATCH);
    fpga_write_reg(FPGA_REG_SCRATCH, 0x5AA5C33Cu);
    rd2 = fpga_read_reg(FPGA_REG_SCRATCH);
    fpga_write_reg(FPGA_REG_SCRATCH, 0x00000000u);
    s_fpga.scratch_ok = (rd1 == 0xA55A1234u) && (rd2 == 0x5AA5C33Cu);

    if (!s_fpga.version_ok || !s_fpga.scratch_ok) {
        return false;
    }

    s_fpga.ready = true;

    /* 4. Read STATUS (0x01) */
    st = fpga_read_status();
    s_fpga.clk_ok      = (st & FPGA_STATUS_CLK_OK) != 0u;
    s_fpga.i2s_running = (st & FPGA_STATUS_I2S_RUNNING) != 0u;

    /* 5. Program safe bring-up defaults (RX enabled, TX disabled, PB6 LOW) */
    board_tx_en_set(false);
    s_fpga.tx_enabled   = false;
    s_fpga.tx_test_tone = false;
    s_ctrl_shadow       = FPGA_CTRL_RX_ENABLE;
    fpga_write_reg(FPGA_REG_CONTROL, s_ctrl_shadow);
    (void)fpga_set_rx_freq(DDC_DEFAULT_FREQ_HZ);
    (void)fpga_set_tx_freq(DDC_DEFAULT_FREQ_HZ);
    fpga_set_rx_shift(DDC_DEFAULT_RX_SHIFT);
    fpga_set_tx_gain(DDC_DEFAULT_TX_GAIN);

    return true;
}

bool fpga_set_rx_freq(uint32_t hz)
{
    uint32_t ftw;
    if (hz < DDC_MIN_FREQ_HZ || hz > DDC_MAX_FREQ_HZ) {
        return false;
    }
    ftw = fpga_hz_to_ftw(hz);
    if ((ftw & 0x80000000u) != 0u) {
        return false;
    }
    s_fpga.rx_freq_hz = hz;
    if (s_fpga.ready) {
        fpga_write_reg(FPGA_REG_RX_FREQ, ftw);
    }
    return true;
}

bool fpga_set_tx_freq(uint32_t hz)
{
    uint32_t ftw;
    if (hz < DDC_MIN_FREQ_HZ || hz > DDC_MAX_FREQ_HZ) {
        return false;
    }
    ftw = fpga_hz_to_ftw(hz);
    if ((ftw & 0x80000000u) != 0u) {
        return false;
    }
    s_fpga.tx_freq_hz = hz;
    if (s_fpga.ready) {
        fpga_write_reg(FPGA_REG_TX_FREQ, ftw);
    }
    return true;
}

void fpga_set_rx_shift(uint8_t shift)
{
    if (shift > 31u) {
        shift = 31u;
    }
    s_fpga.rx_shift = shift;
    if (s_fpga.ready) {
        fpga_write_reg(FPGA_REG_RX_SHIFT, (uint32_t)shift);
    }
}

void fpga_set_tx_gain(uint16_t gain)
{
    s_fpga.tx_gain = gain;
    if (s_fpga.ready) {
        fpga_write_reg(FPGA_REG_TX_GAIN, (uint32_t)gain);
    }
}

bool fpga_set_tx_enable(bool on)
{
    if (!on) {
        /* TX -> RX: drop hardware TX_EN (PB6) FIRST for instant FPGA mute/DAC sleep */
        board_tx_en_set(false);
        s_fpga.tx_enabled = false;
        s_ctrl_shadow &= ~FPGA_CTRL_TX_ENABLE;
        if (s_fpga.ready) {
            fpga_write_reg(FPGA_REG_CONTROL, s_ctrl_shadow);
        }
        return true;
    }

    /* RX -> TX: refuse unless FPGA is verified AND clocks are running */
    if (!s_fpga.ready) {
        board_tx_en_set(false);
        return false;
    }
    if ((fpga_read_status() & FPGA_STATUS_CLK_OK) == 0u) {
        board_tx_en_set(false);
        return false;
    }

    /* Arm SPI CONTROL[1] first, then raise hardware TX_EN (PB6) */
    s_ctrl_shadow |= FPGA_CTRL_TX_ENABLE;
    fpga_write_reg(FPGA_REG_CONTROL, s_ctrl_shadow);
    board_tx_en_set(true);
    s_fpga.tx_enabled = true;
    return true;
}

void fpga_set_tx_test_tone(bool enable, bool gain_scaled)
{
    if (enable) {
        s_ctrl_shadow |= FPGA_CTRL_TX_TEST_TONE;
        if (gain_scaled) {
            s_ctrl_shadow |= FPGA_CTRL_TX_TONE_SCALED;
        } else {
            s_ctrl_shadow &= ~FPGA_CTRL_TX_TONE_SCALED;
        }
    } else {
        s_ctrl_shadow &= ~(FPGA_CTRL_TX_TEST_TONE | FPGA_CTRL_TX_TONE_SCALED);
    }
    s_fpga.tx_test_tone = enable;
    if (s_fpga.ready) {
        fpga_write_reg(FPGA_REG_CONTROL, s_ctrl_shadow);
    }
}

uint32_t fpga_read_status(void)
{
    if (!s_fpga.ready) {
        return 0u;
    }
    s_fpga.last_status = fpga_read_reg(FPGA_REG_STATUS);
    s_fpga.clk_ok      = (s_fpga.last_status & FPGA_STATUS_CLK_OK) != 0u;
    s_fpga.i2s_running = (s_fpga.last_status & FPGA_STATUS_I2S_RUNNING) != 0u;
    return s_fpga.last_status;
}

void fpga_clear_adc_ovr(void)
{
    if (s_fpga.ready) {
        fpga_write_reg(FPGA_REG_STATUS, FPGA_STATUS_ADC_OVR);
    }
}

const fpga_state_t *fpga_get_state(void)
{
    return &s_fpga;
}
