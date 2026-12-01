/* SPDX-License-Identifier: Apache-2.0 */
/* F-5: software-visible ABI for the shared open-peripheral TMR SoC. */
#ifndef TMRO_SOC_H
#define TMRO_SOC_H
#include <stdint.h>
#define TMRO_HMR_BASE   UINT32_C(0x10012000)
#define TMRO_GPIOA_BASE UINT32_C(0x11000000)
#define TMRO_GPIOB_BASE UINT32_C(0x10040000)
#define TMRO_UART0_BASE UINT32_C(0x10013000)
#define TMRO_UART1_BASE UINT32_C(0x10023000)
#define TMRO_UART2_BASE UINT32_C(0x10033000)
#define TMRO_SPI1_BASE  UINT32_C(0x10024000)
#define TMRO_SPI2_BASE  UINT32_C(0x10034000)
#define TMRO_I2C0_BASE  UINT32_C(0x10025000)
#define TMRO_I2C1_BASE  UINT32_C(0x10035000)
#define TMRO_PWM_BASE   UINT32_C(0x10015000)
#define TMRO_DMA_BASE   UINT32_C(0x10043000)
#define TMRO_SHARED_IRQ 16u /* GPIO-A, GPIO-B, I2C1 and DMA: inspect all status sources. */
#define TMRO_GPIO_IOF 0x1cu
#define TMRO_DMA_ID 0x00u
#define TMRO_DMA_CTRL 0x04u
#define TMRO_DMA_STATUS 0x08u
#define TMRO_DMA_SOURCE 0x0cu
#define TMRO_DMA_DESTINATION 0x10u
#define TMRO_DMA_WORDS 0x14u
#define TMRO_DMA_REMAINING 0x18u
#define TMRO_DMA_COMPLETED 0x1cu
#define TMRO_DMA_START 1u
#define TMRO_DMA_IRQ_EN 2u
#define TMRO_DMA_SRC_INC 4u
#define TMRO_DMA_DST_INC 8u
#define TMRO_DMA_ABORT 16u
#define TMRO_DMA_BUSY 1u
#define TMRO_DMA_DONE 2u
#define TMRO_DMA_ERROR 4u
#define TMRO_DMA_ABORTED 8u
static inline volatile uint32_t *tmro_mmio(uint32_t base, uint32_t offset)
{ return (volatile uint32_t *)(uintptr_t)(base+offset); }
/* Caller must own the channel and ensure buffers do not overlap, unless using
 * forward-copy semantics intentionally. Peripheral FIFO requests need pacing. */
static inline void tmro_dma_start(uint32_t source, uint32_t destination,
                                  uint32_t words, uint32_t flags)
{
    *tmro_mmio(TMRO_DMA_BASE,TMRO_DMA_SOURCE)=source;
    *tmro_mmio(TMRO_DMA_BASE,TMRO_DMA_DESTINATION)=destination;
    *tmro_mmio(TMRO_DMA_BASE,TMRO_DMA_WORDS)=words;
    __asm__ volatile ("fence iorw,iorw" ::: "memory");
    *tmro_mmio(TMRO_DMA_BASE,TMRO_DMA_CTRL)=(flags&14u)|TMRO_DMA_START;
}
static inline uint32_t tmro_dma_status(void)
{
    uint32_t status=*tmro_mmio(TMRO_DMA_BASE,TMRO_DMA_STATUS);
    __asm__ volatile ("fence iorw,iorw" ::: "memory");
    return status;
}
#endif
