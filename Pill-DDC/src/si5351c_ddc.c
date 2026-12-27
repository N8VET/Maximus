/**
 * Si5351C-B-GM Clock Generator Driver for Maximus DDC (Sheet 3, U13).
 *
 * Exact register math (Silicon Labs AN619):
 *   Input: 38.400000 MHz TCXO (U11) -> 74LVC1G04 (U12) -> CLKIN (pin 6)
 *   Reg 15 = 0x0C: CLKIN_DIV = /1 (38.4 MHz PFD), PLLA_SRC = CLKIN, PLLB_SRC = CLKIN
 *
 *   PLLA VCO = 737.280000 MHz = 38.4 MHz * (19 + 1/5):
 *     a = 19, b = 1, c = 5
 *     P1 = 128*19 + floor(128*1/5) - 512 = 2432 + 25 - 512 = 1945 (0x000799)
 *     P2 = 128*1  - 5*25                                    = 3    (0x000003)
 *     P3 = 5                                                = 5    (0x000005)
 *
 *   MultiSynth 0 (CLK0 -> FPGA pin 124, 3.3V):
 *   MultiSynth 1 (CLK1 -> AD9744 DAC,   3.3V):
 *   MultiSynth 4 (CLK4 -> ADS4145 ADC,  1.8V):
 *     Divider = 12 (exact even integer mode, MSx_INT = 1):
 *       737.28 MHz / 12 = 61.440000 MHz exact
 *       P1 = 128*12 - 512 = 1024 (0x000400), P2 = 0, P3 = 1
 *
 *   Optional future 122.88 MHz DAC test (DDC_DAC_CLK_122M88 = 1):
 *     MultiSynth 1 divider = 6 (exact even integer mode, MS1_INT = 1):
 *       737.28 MHz / 6  = 122.880000 MHz exact
 *       P1 = 128*6 - 512 = 256 (0x000100), P2 = 0, P3 = 1
 */
#include "si5351c_ddc.h"
#include "ddc_config.h"
#include "i2c_bus.h"
#include "board.h"
#include <string.h>

/* Si5351C register map */
#define SI_REG_DEVICE_STATUS   0u
#define SI_REG_OUTPUT_ENABLE   3u
#define SI_REG_PLL_INPUT_SRC   15u
#define SI_REG_CLK0_CTRL       16u
#define SI_REG_CLK1_CTRL       17u
#define SI_REG_CLK4_CTRL       20u
#define SI_REG_CLK3_0_DIS      24u
#define SI_REG_CLK7_4_DIS      25u
#define SI_REG_MSNA_BASE       26u
#define SI_REG_MS0_BASE        42u
#define SI_REG_MS1_BASE        50u
#define SI_REG_MS4_BASE        74u
#define SI_REG_PLL_RESET       177u

/* Reg 0 status bits */
#define SI_STAT_SYS_INIT       (1u << 7)
#define SI_STAT_LOL_A          (1u << 5)
#define SI_STAT_LOS_CLKIN      (1u << 4)

/* CLKx_CTRL: PDN=0, MSx_INT=1 (integer), MSx_SRC=PLLA(0), INV=0, SRC=MSx(11), IDRV=4mA(01) */
#define SI_CLK_CTRL_INT_4MA    0x4Du
#define SI_CLK_CTRL_POWERDOWN  0x80u

/* Reg 3 output enable (active LOW): enable ONLY CLK0 (bit 0), CLK1 (bit 1), CLK4 (bit 4) */
#define SI_OEB_CLK0_CLK1_CLK4  ((uint8_t)(~((1u << 0) | (1u << 1) | (1u << 4)))) /* 0xEC */

static si5351c_status_t s_status;

static bool si_write_ms_int_div(uint8_t base_reg, uint32_t div_even)
{
    uint32_t p1 = 128u * div_even - 512u;
    uint8_t regs[8] = {
        0x00u,                        /* P3[15:8] = 0 */
        0x01u,                        /* P3[7:0]  = 1 */
        (uint8_t)((p1 >> 16) & 0x03u),/* R_DIV=0 (/1), DIVBY4=0, P1[17:16] */
        (uint8_t)((p1 >> 8) & 0xFFu), /* P1[15:8] */
        (uint8_t)(p1 & 0xFFu),        /* P1[7:0] */
        0x00u,                        /* P3[19:16] | P2[19:16] */
        0x00u,                        /* P2[15:8] */
        0x00u                         /* P2[7:0] */
    };
    return i2c_write_burst(SI5351C_I2C_ADDR, base_reg, regs, 8u);
}

bool si5351c_ddc_read_status(si5351c_status_t *out)
{
    uint8_t reg0 = 0xFFu;
    bool ack = i2c_read_reg(SI5351C_I2C_ADDR, SI_REG_DEVICE_STATUS, &reg0);
    s_status.i2c_ack     = ack;
    s_status.last_reg0   = reg0;
    s_status.clkin_ok    = ack && ((reg0 & SI_STAT_LOS_CLKIN) == 0u);
    s_status.plla_locked = ack && ((reg0 & SI_STAT_LOL_A) == 0u) && ((reg0 & SI_STAT_SYS_INIT) == 0u);
    if (out) {
        *out = s_status;
    }
    return ack;
}

const si5351c_status_t *si5351c_ddc_get_status(void)
{
    return &s_status;
}

bool si5351c_ddc_init(void)
{
    /* MSNA = 19 + 1/5 -> P1=1945 (0x0799), P2=3, P3=5 -> 737.280000 MHz */
    static const uint8_t msna_737m28[8] = {
        0x00u, 0x05u,       /* P3 = 5 */
        0x00u, 0x07u, 0x99u,/* P1 = 1945 */
        0x00u, 0x00u, 0x03u /* P2 = 3 */
    };
    uint8_t reg0 = 0xFFu;
    uint32_t t0;
    uint8_t ch;
    bool ok = true;

    memset(&s_status, 0, sizeof(s_status));

    if (!i2c_bus_probe(SI5351C_I2C_ADDR)) {
        return false;
    }
    s_status.i2c_ack = true;

    /* Wait up to 30 ms for SYS_INIT bit to clear after power-on */
    t0 = board_millis();
    while ((board_millis() - t0) < 30u) {
        if (i2c_read_reg(SI5351C_I2C_ADDR, SI_REG_DEVICE_STATUS, &reg0) &&
            ((reg0 & SI_STAT_SYS_INIT) == 0u)) {
            break;
        }
        board_delay_ms(1);
    }

    /* 1. Disable all outputs & power down all CLK0..CLK7 during setup */
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_OUTPUT_ENABLE, 0xFFu);
    for (ch = 0u; ch < 8u; ch++) {
        ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, (uint8_t)(SI_REG_CLK0_CTRL + ch), SI_CLK_CTRL_POWERDOWN);
    }
    /* Disabled outputs held LOW */
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_CLK3_0_DIS, 0x00u);
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_CLK7_4_DIS, 0x00u);

    /* 2. Select CLKIN (pin 6, 38.4 MHz, /1) as PLLA & PLLB source */
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_PLL_INPUT_SRC, 0x0Cu);

    /* 3. Program PLLA = 737.280000 MHz */
    ok = ok && i2c_write_burst(SI5351C_I2C_ADDR, SI_REG_MSNA_BASE, msna_737m28, 8u);

    /* 4. Program MS0 (CLK0 -> FPGA), MS1 (CLK1 -> DAC), MS4 (CLK4 -> ADC) */
    ok = ok && si_write_ms_int_div(SI_REG_MS0_BASE, 12u); /* 61.44 MHz */
#if DDC_DAC_CLK_122M88
    ok = ok && si_write_ms_int_div(SI_REG_MS1_BASE, 6u);  /* 122.88 MHz */
#else
    ok = ok && si_write_ms_int_div(SI_REG_MS1_BASE, 12u); /* 61.44 MHz */
#endif
    ok = ok && si_write_ms_int_div(SI_REG_MS4_BASE, 12u); /* 61.44 MHz */

    /* 5. Power up CLK0, CLK1, CLK4 in PLLA integer mode (4 mA drive) */
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_CLK0_CTRL, SI_CLK_CTRL_INT_4MA);
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_CLK1_CTRL, SI_CLK_CTRL_INT_4MA);
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_CLK4_CTRL, SI_CLK_CTRL_INT_4MA);

    /* 6. Reset PLLA and enable CLK0, CLK1, CLK4 */
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_PLL_RESET, 0x20u);
    ok = ok && i2c_write_reg(SI5351C_I2C_ADDR, SI_REG_OUTPUT_ENABLE, SI_OEB_CLK0_CLK1_CLK4);

    if (!ok) {
        return false;
    }

    /* 7. Poll Reg 0 up to 50 ms for CLKIN present & PLLA lock */
    t0 = board_millis();
    while ((board_millis() - t0) < 50u) {
        (void)si5351c_ddc_read_status(NULL);
        if (s_status.clkin_ok && s_status.plla_locked) {
            s_status.ready = true;
            return true;
        }
        board_delay_ms(2);
    }

    (void)si5351c_ddc_read_status(NULL);
    s_status.ready = s_status.clkin_ok && s_status.plla_locked;
    return s_status.ready;
}
