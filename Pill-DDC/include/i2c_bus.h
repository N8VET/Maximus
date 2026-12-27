/**
 * I2C1 master bus (PB8 SCL, PB9 SDA, 100 kHz) for Si5351C and future I2C expanders.
 */
#ifndef I2C_BUS_H
#define I2C_BUS_H

#include <stdint.h>
#include <stdbool.h>

void i2c_bus_init(void);
bool i2c_bus_probe(uint8_t addr7);
bool i2c_ready(uint8_t addr7);
bool i2c_write_reg(uint8_t addr7, uint8_t reg, uint8_t val);
bool i2c_write_burst(uint8_t addr7, uint8_t start_reg, const uint8_t *data, uint16_t len);
bool i2c_read_reg(uint8_t addr7, uint8_t reg, uint8_t *val);

#endif /* I2C_BUS_H */
