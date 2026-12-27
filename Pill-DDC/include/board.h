/**
 * Board initialization, system clock (84 MHz / 48 MHz USB), LED, and safe GPIO.
 */
#ifndef BOARD_H
#define BOARD_H

#include <stdint.h>
#include <stdbool.h>

void     board_init(void);
uint32_t board_millis(void);
void     board_delay_ms(uint32_t ms);
void     board_delay_us(uint32_t us);

/* PC13 LED (active LOW) */
void     board_led_set(bool on);
void     board_led_toggle(void);

/* FPGA configuration pins */
bool     board_fpga_cdone(void);
void     board_fpga_creset_pulse(void); /* Open-drain LOW 1 ms -> released HIGH */

/* Safe TX_EN hardware interlock pin (PB6) */
void     board_tx_en_set(bool on);
bool     board_tx_en_get(void);

/* Hardware inputs */
bool     board_ptt_pressed(void);
bool     board_key0_pressed(void);
bool     board_key1_pressed(void);
bool     board_vbus_present(void);

#endif /* BOARD_H */
