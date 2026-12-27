/**
 * I2C1 master bus (PB8 SCL, PB9 SDA, 100 kHz) for Si5351C and future I2C expanders.
 */
#include "i2c_bus.h"
#include "board_pins.h"
#include <string.h>

I2C_HandleTypeDef hi2c1;

void i2c_bus_init(void)
{
    GPIO_InitTypeDef g = {0};

    __HAL_RCC_GPIOB_CLK_ENABLE();
    __HAL_RCC_I2C1_CLK_ENABLE();

    g.Pin       = PIN_I2C1_SCL_PIN | PIN_I2C1_SDA_PIN;
    g.Mode      = GPIO_MODE_AF_OD;
    g.Pull      = GPIO_PULLUP;   /* External 4.7k pull-ups R41/R42 also present on Sheet 6 */
    g.Speed     = GPIO_SPEED_FREQ_VERY_HIGH;
    g.Alternate = GPIO_AF4_I2C1;
    HAL_GPIO_Init(PIN_I2C1_PORT, &g);

    hi2c1.Instance             = I2C1;
    hi2c1.Init.ClockSpeed      = 100000u;
    hi2c1.Init.DutyCycle       = I2C_DUTYCYCLE_2;
    hi2c1.Init.OwnAddress1     = 0u;
    hi2c1.Init.AddressingMode  = I2C_ADDRESSINGMODE_7BIT;
    hi2c1.Init.DualAddressMode = I2C_DUALADDRESS_DISABLE;
    hi2c1.Init.OwnAddress2     = 0u;
    hi2c1.Init.GeneralCallMode = I2C_GENERALCALL_DISABLE;
    hi2c1.Init.NoStretchMode   = I2C_NOSTRETCH_DISABLE;
    (void)HAL_I2C_Init(&hi2c1);
}

bool i2c_bus_probe(uint8_t addr7)
{
    if (HAL_GPIO_ReadPin(PIN_I2C1_PORT, PIN_I2C1_SDA_PIN) == GPIO_PIN_RESET) {
        return false;
    }
    (void)HAL_I2C_DeInit(&hi2c1);
    __HAL_RCC_I2C1_FORCE_RESET();
    __HAL_RCC_I2C1_RELEASE_RESET();
    if (HAL_I2C_Init(&hi2c1) != HAL_OK) {
        return false;
    }
    return HAL_I2C_IsDeviceReady(&hi2c1, (uint16_t)(addr7 << 1), 1, 5) == HAL_OK;
}

bool i2c_ready(uint8_t addr7)
{
    return HAL_I2C_IsDeviceReady(&hi2c1, (uint16_t)(addr7 << 1), 1, 5) == HAL_OK;
}

bool i2c_write_reg(uint8_t addr7, uint8_t reg, uint8_t val)
{
    uint8_t buf[2] = { reg, val };
    return HAL_I2C_Master_Transmit(&hi2c1, (uint16_t)(addr7 << 1), buf, 2, 20) == HAL_OK;
}

bool i2c_write_burst(uint8_t addr7, uint8_t start_reg, const uint8_t *data, uint16_t len)
{
    uint8_t buf[16];
    if (!data || len == 0u || len > 15u) {
        return false;
    }
    buf[0] = start_reg;
    memcpy(&buf[1], data, len);
    return HAL_I2C_Master_Transmit(&hi2c1, (uint16_t)(addr7 << 1), buf, (uint16_t)(len + 1u), 25) == HAL_OK;
}

bool i2c_read_reg(uint8_t addr7, uint8_t reg, uint8_t *val)
{
    if (!val) {
        return false;
    }
    return HAL_I2C_Mem_Read(&hi2c1, (uint16_t)(addr7 << 1), reg,
                            I2C_MEMADD_SIZE_8BIT, val, 1, 20) == HAL_OK;
}
