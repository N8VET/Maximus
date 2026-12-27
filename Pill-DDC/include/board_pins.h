/**
 * Maximus DDC Prototype — Black Pill STM32F411CEU6 Pin Map (Sheet 6, Rev 1.0)
 *
 * CRITICAL SAFETY NOTES (do NOT violate):
 *  - PA3 = CRESET_N (shared with U21): drive ONLY as OPEN-DRAIN (released HIGH).
 *          NEVER configure PA3 as I2S2_MCK!
 *  - PB4 = SPI1_MISO (FPGA pin 46 output -> Pill input): NEVER drive as GPIO output!
 *  - PA2 = SPI1_CS (FPGA pin 43): drive HIGH immediately at boot before SPI1 init.
 *  - PB6 = TX_EN (FPGA pin 42): drive LOW immediately at boot (safe RX state).
 *  - PB12/13/14/15 = I2S2 SLAVE full-duplex (FPGA is I2S master; zero MCLK).
 */
#ifndef BOARD_PINS_H
#define BOARD_PINS_H

#include "stm32f4xx_hal.h"

/* Status LED — PC13 (active LOW; drives onboard Black Pill LED + external LED1) */
#define PIN_LED_PORT            GPIOC
#define PIN_LED_PIN             GPIO_PIN_13

/* FPGA configuration & control */
#define PIN_FPGA_CS_PORT        GPIOA
#define PIN_FPGA_CS_PIN         GPIO_PIN_2    /* -> FPGA pin 43 (active LOW) */

#define PIN_FPGA_CRESET_PORT    GPIOA
#define PIN_FPGA_CRESET_PIN     GPIO_PIN_3    /* -> FPGA pin 35 via R40 22R (OPEN-DRAIN ONLY!) */

#define PIN_FPGA_CDONE_PORT     GPIOA
#define PIN_FPGA_CDONE_PIN      GPIO_PIN_5    /* <- FPGA CDONE (input) */

#define PIN_TX_EN_PORT          GPIOB
#define PIN_TX_EN_PIN           GPIO_PIN_6    /* -> FPGA pin 42 (active HIGH; LOW at boot) */

/* FPGA SPI1 Master (Mode 0, <= 5 MHz, AF5) */
#define PIN_SPI1_PORT           GPIOB
#define PIN_SPI1_SCK_PIN        GPIO_PIN_3    /* -> FPGA pin 45 */
#define PIN_SPI1_MISO_PIN       GPIO_PIN_4    /* <- FPGA pin 46 (INPUT ONLY!) */
#define PIN_SPI1_MOSI_PIN       GPIO_PIN_5    /* -> FPGA pin 47 */

/* I2S2 Full-Duplex SLAVE (FPGA is master: 6.144 MHz BCK, 96 kHz LRCK) */
#define PIN_I2S2_PORT           GPIOB
#define PIN_I2S2_WS_PIN         GPIO_PIN_12   /* <- FPGA pin 38 (LRCK, AF5) */
#define PIN_I2S2_CK_PIN         GPIO_PIN_13   /* <- FPGA pin 39 (BCK, AF5) */
#define PIN_I2S2_RX_PIN         GPIO_PIN_14   /* <- FPGA pin 40 (RX_IQ, I2S2ext_SD, AF6) */
#define PIN_I2S2_TX_PIN         GPIO_PIN_15   /* -> FPGA pin 41 (TX_IQ, SPI2 I2S2_SD, AF5) */

/* I2C1 Master (AF4 open-drain, external 4.7k pull-ups R41/R42 to 3V3_A) */
#define PIN_I2C1_PORT           GPIOB
#define PIN_I2C1_SCL_PIN        GPIO_PIN_8    /* -> Si5351C U13 pin 4 + I2C expander bus */
#define PIN_I2C1_SDA_PIN        GPIO_PIN_9    /* -> Si5351C U13 pin 5 + I2C expander bus */

/* Hardware PTT & CW paddle inputs (J5, active LOW with pull-up) */
#define PIN_PTT_PORT            GPIOA
#define PIN_PTT_PIN             GPIO_PIN_6    /* J5 pin 3 */
#define PIN_KEY0_PORT           GPIOB
#define PIN_KEY0_PIN            GPIO_PIN_0    /* J5 pin 2 */
#define PIN_KEY1_PORT           GPIOB
#define PIN_KEY1_PIN            GPIO_PIN_1    /* J5 pin 1 */

/* Auxiliary Sheet 6 pins */
#define PIN_VBUS_PORT           GPIOA
#define PIN_VBUS_PIN            GPIO_PIN_9    /* USBV+ sense divider (R47 10k / R48 100k) */
#define PIN_RX_CTRL_PORT        GPIOA
#define PIN_RX_CTRL_PIN         GPIO_PIN_1    /* Sheet 6 net 'RX' (reserved) */
#define PIN_FAN_PORT            GPIOA
#define PIN_FAN_PIN             GPIO_PIN_4    /* Sheet 6 Fan Control J3 (reserved) */
#define PIN_BOOT_HDR_PORT       GPIOA
#define PIN_BOOT_HDR_PIN        GPIO_PIN_8    /* Sheet 6 J4 BOOT header */

/* Display UART (J7, reserved for future use) */
#define PIN_DIS_RX_PORT         GPIOA
#define PIN_DIS_RX_PIN          GPIO_PIN_10
#define PIN_DIS_TX_PORT         GPIOA
#define PIN_DIS_TX_PIN          GPIO_PIN_15

#endif /* BOARD_PINS_H */
