/**
 * Maximus MKII FPGA SPI1 Register Client (40-bit Mode 0, MSB first).
 * Matches FPGA/docs/register_map.md (frozen).
 */
#ifndef FPGA_SPI_H
#define FPGA_SPI_H

#include <stdint.h>
#include <stdbool.h>

/* Register addresses (FPGA/docs/register_map.md) */
#define FPGA_REG_VERSION      0x00u
#define FPGA_REG_STATUS       0x01u
#define FPGA_REG_CONTROL      0x02u
#define FPGA_REG_RX_FREQ      0x03u
#define FPGA_REG_TX_FREQ      0x04u
#define FPGA_REG_TX_GAIN      0x05u
#define FPGA_REG_RX_SHIFT     0x06u
#define FPGA_REG_ADC_SPI      0x07u
#define FPGA_REG_SCRATCH      0x08u
#define FPGA_REG_ADC_ERRORS   0x09u

/* STATUS (0x01) bits */
#define FPGA_STATUS_CLK_OK         (1u << 0)
#define FPGA_STATUS_ADC_OVR        (1u << 1)
#define FPGA_STATUS_TX_ACTIVE      (1u << 2)
#define FPGA_STATUS_I2S_RUNNING    (1u << 3)
#define FPGA_STATUS_ADC_SPI_BUSY   (1u << 4)
#define FPGA_STATUS_ADC_SPI_LOST   (1u << 5)

/* CONTROL (0x02) bits */
#define FPGA_CTRL_RX_ENABLE        (1u << 0)
#define FPGA_CTRL_TX_ENABLE        (1u << 1)
#define FPGA_CTRL_ADC_TEST_PAT     (1u << 2)
#define FPGA_CTRL_DAC_SLEEP        (1u << 3)
#define FPGA_CTRL_TX_TEST_TONE     (1u << 4)
#define FPGA_CTRL_TX_TONE_SCALED   (1u << 5)

typedef struct {
    bool     cdone;
    bool     version_ok;
    bool     scratch_ok;
    bool     clk_ok;
    bool     i2s_running;
    bool     ready;           /* CDONE + VERSION + SCRATCH all passed */
    uint32_t version;
    uint32_t last_status;
    uint32_t rx_freq_hz;
    uint32_t tx_freq_hz;
    uint16_t tx_gain;
    uint8_t  rx_shift;
    bool     tx_enabled;
    bool     tx_test_tone;
} fpga_state_t;

void     fpga_spi_init(void);
bool     fpga_spi_startup_test(uint32_t cdone_timeout_ms);

/* Low-level 40-bit Mode 0 register access */
void     fpga_write_reg(uint8_t addr, uint32_t value);
uint32_t fpga_read_reg(uint8_t addr);

/* High-level DDC control API */
uint32_t fpga_hz_to_ftw(uint32_t hz);
bool     fpga_set_rx_freq(uint32_t hz);
bool     fpga_set_tx_freq(uint32_t hz);
void     fpga_set_rx_shift(uint8_t shift);
void     fpga_set_tx_gain(uint16_t gain);
bool     fpga_set_tx_enable(bool on);
void     fpga_set_tx_test_tone(bool enable, bool gain_scaled);
uint32_t fpga_read_status(void);
void     fpga_clear_adc_ovr(void);

const fpga_state_t *fpga_get_state(void);

#endif /* FPGA_SPI_H */
