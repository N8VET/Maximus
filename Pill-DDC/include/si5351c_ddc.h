/**
 * Si5351C-B-GM Clock Generator Driver for Maximus DDC (Sheet 3, U13).
 *
 * Reference: 38.400 MHz TCXO (U11) -> 74LVC1G04 (U12) -> CLKIN (pin 6).
 * PLLA VCO:  737.280000 MHz exact (38.4 MHz * 19.2; a=19, b=1, c=5).
 * Outputs:
 *   CLK0 (pin 13, 3.3V) -> FPGA pin 124 (61.44 MHz = 737.28 / 12, integer mode)
 *   CLK1 (pin 12, 3.3V) -> AD9744 DAC   (61.44 MHz = 737.28 / 12, or 122.88 MHz / 6)
 *   CLK4 (pin 19, 1.8V) -> ADS4145 ADC  (61.44 MHz = 737.28 / 12, integer mode)
 *   CLK2, 3, 5, 6, 7    -> Powered down & disabled LOW.
 */
#ifndef SI5351C_DDC_H
#define SI5351C_DDC_H

#include <stdint.h>
#include <stdbool.h>

typedef struct {
    bool    i2c_ack;       /* Si5351C responded at 0x60 */
    bool    clkin_ok;      /* Reg 0 bit 4 (LOS_CLKIN) == 0 */
    bool    plla_locked;   /* Reg 0 bit 5 (LOL_A) == 0 */
    bool    ready;         /* Full init + lock succeeded */
    uint8_t last_reg0;     /* Raw Device Status Register (Reg 0) */
} si5351c_status_t;

bool si5351c_ddc_init(void);
bool si5351c_ddc_read_status(si5351c_status_t *out);
const si5351c_status_t *si5351c_ddc_get_status(void);

#endif /* SI5351C_DDC_H */
