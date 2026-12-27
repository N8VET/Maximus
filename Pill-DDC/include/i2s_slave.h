/**
 * Full-Duplex I2S2 SLAVE Driver (STM32F411CEU6 <-> Maximus FPGA).
 *
 * FPGA is I2S master at 6.144 MHz BCK / 96.000 kHz LRCK, Philips 16-bit in
 * 32-bit slots (Left = I, Right = Q). Zero MCLK output (PA3 is CRESET_N!).
 *
 *   PB12 = I2S2_WS (AF5, input)
 *   PB13 = I2S2_CK (AF5, input)
 *   PB15 = SPI2 I2S2_SD (AF5, Slave TX -> FPGA TX_SD)
 *   PB14 = I2S2ext_SD   (AF6, Slave RX <- FPGA RX_SD)
 */
#ifndef I2S_SLAVE_H
#define I2S_SLAVE_H

#include <stdint.h>
#include <stdbool.h>

void     i2s_slave_init(void);
bool     i2s_slave_start(void);
void     i2s_slave_stop(void);
bool     i2s_slave_is_running(void);
uint32_t i2s_slave_irq_count(void);

#endif /* I2S_SLAVE_H */
