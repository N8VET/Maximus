/**
 * Full-Duplex I2S2 SLAVE Driver (STM32F411CEU6 <-> Maximus FPGA).
 *
 * FPGA is master: BCK = 6.144 MHz, LRCK = 96.000 kHz, Philips 16-bit in
 * 32-bit channel slots (Left = I, Right = Q).
 *
 *   PB12 = I2S2_WS    (AF5, input)
 *   PB13 = I2S2_CK    (AF5, input)
 *   PB15 = I2S2_SD    (AF5, SPI2 Slave TX -> FPGA TX_SD pin 41)
 *   PB14 = I2S2ext_SD (AF6, I2S2ext Slave RX <- FPGA RX_SD pin 40)
 *   NO MCLK output! PA3 is FPGA CRESET_N and is never touched here.
 *
 * STM32F411 I2S_DATAFORMAT_16B_EXTENDED (DATLEN=00, CHLEN=1) handles 16-bit
 * samples in 32-bit slots using 16-bit DMA half-words (one half-word per channel).
 */
#include "i2s_slave.h"
#include "audio_bridge.h"
#include "ddc_config.h"
#include "board.h"
#include "board_pins.h"
#include "stm32f4xx_hal.h"
#include <string.h>

#define I2S_HALF_WORDS   ((uint16_t)(DDC_AUDIO_BLOCK_BYTES / 2u)) /* 192 half-words = 96 I/Q frames */
#define I2S_FULL_WORDS   ((uint16_t)(I2S_HALF_WORDS * 2u))        /* 384 half-words (ping-pong) */

static I2S_HandleTypeDef hi2s2;
static DMA_HandleTypeDef hdma_spi2_tx;
static DMA_HandleTypeDef hdma_i2s2ext_rx;

static uint16_t s_tx_dma[I2S_FULL_WORDS];
static uint16_t s_rx_dma[I2S_FULL_WORDS];

static volatile bool     s_running   = false;
static volatile uint32_t s_irq_count = 0u;

static void i2s_gpio_init(void)
{
    GPIO_InitTypeDef g = {0};

    __HAL_RCC_GPIOB_CLK_ENABLE();

    /* PB12 WS, PB13 CK, PB15 SD (TX) -> AF5 SPI2 */
    g.Pin       = PIN_I2S2_WS_PIN | PIN_I2S2_CK_PIN | PIN_I2S2_TX_PIN;
    g.Mode      = GPIO_MODE_AF_PP;
    g.Pull      = GPIO_NOPULL;
    g.Speed     = GPIO_SPEED_FREQ_MEDIUM;
    g.Alternate = GPIO_AF5_SPI2;
    HAL_GPIO_Init(PIN_I2S2_PORT, &g);

    /* PB14 I2S2ext_SD (RX) -> AF6 */
    g.Pin       = PIN_I2S2_RX_PIN;
    g.Mode      = GPIO_MODE_AF_PP;
    g.Pull      = GPIO_NOPULL;
    g.Speed     = GPIO_SPEED_FREQ_MEDIUM;
#ifdef GPIO_AF6_I2S2ext
    g.Alternate = GPIO_AF6_I2S2ext;
#else
    g.Alternate = GPIO_AF6_SPI2;
#endif
    HAL_GPIO_Init(PIN_I2S2_PORT, &g);
}

static void i2s_dma_init(void)
{
    __HAL_RCC_DMA1_CLK_ENABLE();

    /* SPI2_TX = DMA1 Stream 4 Channel 0 */
    hdma_spi2_tx.Instance                 = DMA1_Stream4;
    hdma_spi2_tx.Init.Channel             = DMA_CHANNEL_0;
    hdma_spi2_tx.Init.Direction           = DMA_MEMORY_TO_PERIPH;
    hdma_spi2_tx.Init.PeriphInc           = DMA_PINC_DISABLE;
    hdma_spi2_tx.Init.MemInc              = DMA_MINC_ENABLE;
    hdma_spi2_tx.Init.PeriphDataAlignment = DMA_PDATAALIGN_HALFWORD;
    hdma_spi2_tx.Init.MemDataAlignment    = DMA_MDATAALIGN_HALFWORD;
    hdma_spi2_tx.Init.Mode                = DMA_CIRCULAR;
    hdma_spi2_tx.Init.Priority            = DMA_PRIORITY_HIGH;
    hdma_spi2_tx.Init.FIFOMode            = DMA_FIFOMODE_DISABLE;
    (void)HAL_DMA_Init(&hdma_spi2_tx);
    __HAL_LINKDMA(&hi2s2, hdmatx, hdma_spi2_tx);

    /* I2S2_EXT_RX = DMA1 Stream 3 Channel 3 */
    hdma_i2s2ext_rx.Instance                 = DMA1_Stream3;
    hdma_i2s2ext_rx.Init.Channel             = DMA_CHANNEL_3;
    hdma_i2s2ext_rx.Init.Direction           = DMA_PERIPH_TO_MEMORY;
    hdma_i2s2ext_rx.Init.PeriphInc           = DMA_PINC_DISABLE;
    hdma_i2s2ext_rx.Init.MemInc              = DMA_MINC_ENABLE;
    hdma_i2s2ext_rx.Init.PeriphDataAlignment = DMA_PDATAALIGN_HALFWORD;
    hdma_i2s2ext_rx.Init.MemDataAlignment    = DMA_MDATAALIGN_HALFWORD;
    hdma_i2s2ext_rx.Init.Mode                = DMA_CIRCULAR;
    hdma_i2s2ext_rx.Init.Priority            = DMA_PRIORITY_HIGH;
    hdma_i2s2ext_rx.Init.FIFOMode            = DMA_FIFOMODE_DISABLE;
    (void)HAL_DMA_Init(&hdma_i2s2ext_rx);
    __HAL_LINKDMA(&hi2s2, hdmarx, hdma_i2s2ext_rx);

    HAL_NVIC_SetPriority(DMA1_Stream3_IRQn, 1, 0);
    HAL_NVIC_EnableIRQ(DMA1_Stream3_IRQn);
    HAL_NVIC_SetPriority(DMA1_Stream4_IRQn, 1, 0);
    HAL_NVIC_EnableIRQ(DMA1_Stream4_IRQn);
}

void i2s_slave_init(void)
{
    __HAL_RCC_SPI2_CLK_ENABLE();
    i2s_gpio_init();

    hi2s2.Instance            = SPI2;
    hi2s2.Init.Mode           = I2S_MODE_SLAVE_TX;          /* FPGA is master */
    hi2s2.Init.Standard       = I2S_STANDARD_PHILIPS;
    hi2s2.Init.DataFormat     = I2S_DATAFORMAT_16B_EXTENDED;/* 16-bit in 32-bit slots (64*fS) */
    hi2s2.Init.MCLKOutput     = I2S_MCLKOUTPUT_DISABLE;     /* NEVER drive MCLK on PA3 */
    hi2s2.Init.AudioFreq      = I2S_AUDIOFREQ_96K;
    hi2s2.Init.CPOL           = I2S_CPOL_LOW;
    hi2s2.Init.ClockSource    = I2S_CLOCK_EXTERNAL;
    hi2s2.Init.FullDuplexMode = I2S_FULLDUPLEXMODE_ENABLE;  /* Programs I2S2ext as SLAVE_RX */

    (void)HAL_I2S_Init(&hi2s2);
    i2s_dma_init();

    memset(s_tx_dma, 0, sizeof(s_tx_dma));
    memset(s_rx_dma, 0, sizeof(s_rx_dma));
    s_running = false;
}

bool i2s_slave_start(void)
{
    uint32_t t0;

    if (s_running) {
        return true;
    }

    memset(s_tx_dma, 0, sizeof(s_tx_dma));
    memset(s_rx_dma, 0, sizeof(s_rx_dma));
    s_irq_count = 0u;

    /*
     * RM0383 §20.4.4 I2S slave alignment: wait briefly for WS (PB12) HIGH
     * (Right channel) before enabling the slave so word 0 cleanly latches on
     * the next WS falling edge (Left channel = I). Bounded to 5 ms so boot
     * never blocks if FPGA clocks are absent.
     */
    t0 = board_millis();
    while ((board_millis() - t0) < 5u) {
        if (HAL_GPIO_ReadPin(PIN_I2S2_PORT, PIN_I2S2_WS_PIN) == GPIO_PIN_SET) {
            break;
        }
    }

    if (HAL_I2SEx_TransmitReceive_DMA(&hi2s2, s_tx_dma, s_rx_dma, I2S_FULL_WORDS) != HAL_OK) {
        return false;
    }

    s_running = true;
    return true;
}

void i2s_slave_stop(void)
{
    if (!s_running) {
        return;
    }
    (void)HAL_I2S_DMAStop(&hi2s2);
    s_running = false;
}

bool i2s_slave_is_running(void)
{
    return s_running;
}

uint32_t i2s_slave_irq_count(void)
{
    return s_irq_count;
}

void DMA1_Stream3_IRQHandler(void)
{
    HAL_DMA_IRQHandler(&hdma_i2s2ext_rx);
}

void DMA1_Stream4_IRQHandler(void)
{
    HAL_DMA_IRQHandler(&hdma_spi2_tx);
}

void HAL_I2SEx_TxRxHalfCpltCallback(I2S_HandleTypeDef *hi2s)
{
    if (hi2s->Instance == SPI2) {
        s_irq_count++;
        audio_bridge_i2s_rx_block((const uint8_t *)&s_rx_dma[0]);
        audio_bridge_i2s_tx_block((uint8_t *)&s_tx_dma[0]);
    }
}

void HAL_I2SEx_TxRxCpltCallback(I2S_HandleTypeDef *hi2s)
{
    if (hi2s->Instance == SPI2) {
        s_irq_count++;
        audio_bridge_i2s_rx_block((const uint8_t *)&s_rx_dma[I2S_HALF_WORDS]);
        audio_bridge_i2s_tx_block((uint8_t *)&s_tx_dma[I2S_HALF_WORDS]);
    }
}
