/**
 * Board initialization for Maximus DDC Black Pill (STM32F411CEU6, 25 MHz HSE).
 *
 * Pin safety is enforced BEFORE any peripheral init:
 *   PB6 (TX_EN)    -> output push-pull LOW  (safe RX)
 *   PA2 (FPGA_CS)  -> output push-pull HIGH (SPI deselected)
 *   PA3 (CRESET_N) -> output OPEN-DRAIN HIGH (released; shared with U21; NEVER MCLK!)
 *   PA5 (CDONE)    -> input, no pull
 */
#include "board.h"
#include "board_pins.h"
#include "stm32f4xx_hal.h"

static void system_clock_config(void);
static void error_handler(void);

static void dwt_delay_init(void)
{
    CoreDebug->DEMCR |= CoreDebug_DEMCR_TRCENA_Msk;
    DWT->CYCCNT = 0;
    DWT->CTRL |= DWT_CTRL_CYCCNTENA_Msk;
}

static void safe_gpio_init(void)
{
    GPIO_InitTypeDef g = {0};

    __HAL_RCC_GPIOA_CLK_ENABLE();
    __HAL_RCC_GPIOB_CLK_ENABLE();
    __HAL_RCC_GPIOC_CLK_ENABLE();

    /* Set safe output latch states BEFORE switching pin modes */
    HAL_GPIO_WritePin(PIN_TX_EN_PORT, PIN_TX_EN_PIN, GPIO_PIN_RESET);       /* PB6 LOW = RX safe */
    HAL_GPIO_WritePin(PIN_FPGA_CS_PORT, PIN_FPGA_CS_PIN, GPIO_PIN_SET);     /* PA2 HIGH = CS idle */
    HAL_GPIO_WritePin(PIN_FPGA_CRESET_PORT, PIN_FPGA_CRESET_PIN, GPIO_PIN_SET); /* PA3 OD released */
    HAL_GPIO_WritePin(PIN_LED_PORT, PIN_LED_PIN, GPIO_PIN_SET);             /* PC13 HIGH = LED off */

    /* PB6 TX_EN — push-pull output, LOW */
    g.Pin   = PIN_TX_EN_PIN;
    g.Mode  = GPIO_MODE_OUTPUT_PP;
    g.Pull  = GPIO_NOPULL;
    g.Speed = GPIO_SPEED_FREQ_LOW;
    HAL_GPIO_Init(PIN_TX_EN_PORT, &g);

    /* PA2 FPGA_CS — push-pull output, HIGH */
    g.Pin   = PIN_FPGA_CS_PIN;
    g.Mode  = GPIO_MODE_OUTPUT_PP;
    g.Pull  = GPIO_NOPULL;
    g.Speed = GPIO_SPEED_FREQ_HIGH;
    HAL_GPIO_Init(PIN_FPGA_CS_PORT, &g);

    /* PA3 CRESET_N — OPEN-DRAIN ONLY (shared with U21; never push-pull, never MCLK) */
    g.Pin   = PIN_FPGA_CRESET_PIN;
    g.Mode  = GPIO_MODE_OUTPUT_OD;
    g.Pull  = GPIO_NOPULL;
    g.Speed = GPIO_SPEED_FREQ_LOW;
    HAL_GPIO_Init(PIN_FPGA_CRESET_PORT, &g);

    /* PA5 CDONE — input, no pull */
    g.Pin  = PIN_FPGA_CDONE_PIN;
    g.Mode = GPIO_MODE_INPUT;
    g.Pull = GPIO_NOPULL;
    HAL_GPIO_Init(PIN_FPGA_CDONE_PORT, &g);

    /* PC13 LED — push-pull output, active LOW */
    g.Pin   = PIN_LED_PIN;
    g.Mode  = GPIO_MODE_OUTPUT_PP;
    g.Pull  = GPIO_NOPULL;
    g.Speed = GPIO_SPEED_FREQ_LOW;
    HAL_GPIO_Init(PIN_LED_PORT, &g);

    /* PA6 PTT, PB0 KEY0, PB1 KEY1 — active-LOW inputs with pull-up */
    g.Pin  = PIN_PTT_PIN;
    g.Mode = GPIO_MODE_INPUT;
    g.Pull = GPIO_PULLUP;
    HAL_GPIO_Init(PIN_PTT_PORT, &g);

    g.Pin  = PIN_KEY0_PIN | PIN_KEY1_PIN;
    g.Mode = GPIO_MODE_INPUT;
    g.Pull = GPIO_PULLUP;
    HAL_GPIO_Init(GPIOB, &g);

    /* PA9 USBV+ sense divider — plain GPIO input */
    g.Pin  = PIN_VBUS_PIN;
    g.Mode = GPIO_MODE_INPUT;
    g.Pull = GPIO_NOPULL;
    HAL_GPIO_Init(PIN_VBUS_PORT, &g);
}

void board_init(void)
{
    HAL_Init();
    safe_gpio_init();
    system_clock_config();
    dwt_delay_init();
}

uint32_t board_millis(void)
{
    return HAL_GetTick();
}

void board_delay_ms(uint32_t ms)
{
    HAL_Delay(ms);
}

void board_delay_us(uint32_t us)
{
    uint32_t start = DWT->CYCCNT;
    uint32_t ticks = us * (SystemCoreClock / 1000000u);
    while ((DWT->CYCCNT - start) < ticks) {
        /* busy wait */
    }
}

void board_led_set(bool on)
{
    /* Active LOW on Black Pill PC13 + external LED1 */
    HAL_GPIO_WritePin(PIN_LED_PORT, PIN_LED_PIN, on ? GPIO_PIN_RESET : GPIO_PIN_SET);
}

void board_led_toggle(void)
{
    HAL_GPIO_TogglePin(PIN_LED_PORT, PIN_LED_PIN);
}

bool board_fpga_cdone(void)
{
    return HAL_GPIO_ReadPin(PIN_FPGA_CDONE_PORT, PIN_FPGA_CDONE_PIN) == GPIO_PIN_SET;
}

void board_fpga_creset_pulse(void)
{
    /* Open-drain LOW 1 ms, then release to high-Z */
    HAL_GPIO_WritePin(PIN_FPGA_CRESET_PORT, PIN_FPGA_CRESET_PIN, GPIO_PIN_RESET);
    board_delay_ms(1);
    HAL_GPIO_WritePin(PIN_FPGA_CRESET_PORT, PIN_FPGA_CRESET_PIN, GPIO_PIN_SET);
}

void board_tx_en_set(bool on)
{
    HAL_GPIO_WritePin(PIN_TX_EN_PORT, PIN_TX_EN_PIN, on ? GPIO_PIN_SET : GPIO_PIN_RESET);
}

bool board_tx_en_get(void)
{
    return HAL_GPIO_ReadPin(PIN_TX_EN_PORT, PIN_TX_EN_PIN) == GPIO_PIN_SET;
}

bool board_ptt_pressed(void)
{
    return HAL_GPIO_ReadPin(PIN_PTT_PORT, PIN_PTT_PIN) == GPIO_PIN_RESET;
}

bool board_key0_pressed(void)
{
    return HAL_GPIO_ReadPin(PIN_KEY0_PORT, PIN_KEY0_PIN) == GPIO_PIN_RESET;
}

bool board_key1_pressed(void)
{
    return HAL_GPIO_ReadPin(PIN_KEY1_PORT, PIN_KEY1_PIN) == GPIO_PIN_RESET;
}

bool board_vbus_present(void)
{
    return HAL_GPIO_ReadPin(PIN_VBUS_PORT, PIN_VBUS_PIN) == GPIO_PIN_SET;
}

static void system_clock_config(void)
{
    RCC_OscInitTypeDef osc = {0};
    RCC_ClkInitTypeDef clk = {0};

    __HAL_RCC_PWR_CLK_ENABLE();
    __HAL_PWR_VOLTAGESCALING_CONFIG(PWR_REGULATOR_VOLTAGE_SCALE2);

    /* HSE 25 MHz -> PLLM=25, PLLN=336, PLLP=/4 -> 84 MHz SYSCLK; PLLQ=7 -> 48 MHz USB */
    osc.OscillatorType = RCC_OSCILLATORTYPE_HSE;
    osc.HSEState       = RCC_HSE_ON;
    osc.PLL.PLLState   = RCC_PLL_ON;
    osc.PLL.PLLSource  = RCC_PLLSOURCE_HSE;
    osc.PLL.PLLM       = (uint32_t)(HSE_VALUE / 1000000u);
    osc.PLL.PLLN       = 336u;
    osc.PLL.PLLP       = RCC_PLLP_DIV4;
    osc.PLL.PLLQ       = 7u;
    if (HAL_RCC_OscConfig(&osc) != HAL_OK) {
        error_handler();
    }

    clk.ClockType      = RCC_CLOCKTYPE_HCLK | RCC_CLOCKTYPE_SYSCLK |
                         RCC_CLOCKTYPE_PCLK1 | RCC_CLOCKTYPE_PCLK2;
    clk.SYSCLKSource   = RCC_SYSCLKSOURCE_PLLCLK;
    clk.AHBCLKDivider  = RCC_SYSCLK_DIV1;
    clk.APB1CLKDivider = RCC_HCLK_DIV2;   /* 42 MHz */
    clk.APB2CLKDivider = RCC_HCLK_DIV1;   /* 84 MHz */
    if (HAL_RCC_ClockConfig(&clk, FLASH_LATENCY_2) != HAL_OK) {
        error_handler();
    }
}

void SysTick_Handler(void)
{
    HAL_IncTick();
}

void NMI_Handler(void)        { error_handler(); }
void HardFault_Handler(void)  { error_handler(); }
void MemManage_Handler(void)  { error_handler(); }
void BusFault_Handler(void)   { error_handler(); }
void UsageFault_Handler(void) { error_handler(); }
void SVC_Handler(void)        {}
void DebugMon_Handler(void)   {}
void PendSV_Handler(void)     {}

static void error_handler(void)
{
    board_tx_en_set(false);
    __disable_irq();
    for (;;) {
        /* Halt safely with TX_EN LOW */
    }
}
