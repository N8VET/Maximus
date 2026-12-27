/**
 * USB vendor opcodes — DG8SAQ/Peaberry + MSCC-AV compatible, plus DDC diagnostics.
 */
#ifndef USBVEND_H
#define USBVEND_H

#define USB_DIR_D2H                 0x80u

/* Standard DG8SAQ / SoftRock / Multus opcodes */
#define CMD_GET_VERSION             0x00u
#define CMD_GET_PIN                 0x02u
#define CMD_GET_POTENTIA_POWER      0x05u
#define CMD_GET_POTENTIA_TEMP       0x06u
#define CMD_SET_SI570               0x20u
#define CMD_SET_FREQ_REG            0x30u
#define CMD_SET_FREQ                0x32u
#define CMD_SET_XTAL_INT            0x33u
#define CMD_SET_PPM                 0x35u
#define CMD_GET_FREQ                0x3Au
#define CMD_SET_XTAL_DEC            0x3Au
#define CMD_GET_STARTUP             0x3Cu
#define CMD_GET_XTAL                0x3Du
#define CMD_GET_SI570               0x3Fu
#define CMD_SET_USRP1               0x50u
#define CMD_GET_CW_KEY              0x51u

#define CMD_GET_PPM_INT             0x94u
#define CMD_GET_PPM_DEC             0x95u
#define DLL_VERSION                 0xA0u
#define CMD_GET_KEY_DOWN            0xA4u
#define CMD_GET_PTT                 0xA5u
#define CMD_SET_RIG_TUNE            0xA6u
#define CMD_SET_TRANSVERTER         0xA9u
#define CMD_GET_TRANSCEIVER_TEMP    0xBFu
#define CMD_CALIBRATION             0xC8u
#define CMD_AUDIO_STATS             0xC9u
#define CMD_SET_HDSDR_STATUS        0xF0u
#define CMD_GET_HDSDR_STATUS        0xF1u
#define CMD_SET_PCB_VERSION         0xF3u
#define CMD_SET_PA_BYPASS           0xF7u
#define CMD_ENTER_BOOTLOADER        0xFEu
#define CMD_STOP_GUI                0xFFu

/* DDC-specific bring-up / register opcodes (0xD0..0xD5, unused by QSE/MSCC) */
#define CMD_DDC_GET_STATUS          0xD0u  /* D2H: 20-byte packed DDC status (Si5351C + FPGA + I2S) */
#define CMD_DDC_SET_RX_SHIFT        0xD1u  /* H2D: wValue = shift (0..31) */
#define CMD_DDC_SET_TX_GAIN         0xD2u  /* H2D: wValue = gain (0..0xFFFF) */
#define CMD_DDC_SET_TEST_TONE       0xD3u  /* H2D: wValue bit0=enable, bit1=gain_scaled */
#define CMD_DDC_FPGA_REG_READ       0xD4u  /* D2H: wValue = reg addr (0..127), returns 4-byte LE u32 */
#define CMD_DDC_FPGA_REG_WRITE      0xD5u  /* H2D: wValue = reg addr (0..127), 4-byte LE u32 payload */

#define SI570_DLL                   0u
#define SI5351_DLL                  1u

#endif /* USBVEND_H */
