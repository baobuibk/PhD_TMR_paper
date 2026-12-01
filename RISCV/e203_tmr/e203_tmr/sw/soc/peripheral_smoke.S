// SPDX-License-Identifier: Apache-2.0
// F-5: real CPU MMIO fixture; pass/fail observed through x25, phase through x24.
#ifdef SOC_BANK_B
#define GPIO_BASE 0x10040000
#define UART_BASE 0x10023000
#define SPI_BASE  0x10034000
#define I2C_BASE  0x10035000
#define TIMER_BASE 0x10015080
#define IOF_MASK 0x3ff01
#else
#define GPIO_BASE 0x11000000
#ifdef SOC_UART2
#define UART_BASE 0x10033000
#define IOF_MASK 0xcff01
#else
#define UART_BASE 0x10013000
#define IOF_MASK 0x3ff01
#endif
#define SPI_BASE 0x10024000
#define I2C_BASE 0x10025000
#define TIMER_BASE 0x10015000
#endif
.section .text.init
.globl _start
_start:
 la t0,fail
 csrw mtvec,t0
 li s8,1
 li s9,0
 li sp,0x9000ff00
 csrci mstatus,8
 li t0,0x55aa33cc
 csrw mscratch,t0
 csrr t1,mscratch
 bne t0,t1,fail
 li t0,0x90000010
 li t1,0xa55a5aa5
 sw t1,0(t0)
 lw t2,0(t0)
 bne t1,t2,fail
 li t0,0x10012034
 li t1,0x53414645
 sw t1,0(t0)
 // GPIO pinmux: PWM0, SPI1, I2C0, UART0 (external pad model loops TX to RX).
 li s0,GPIO_BASE
 li t0,IOF_MASK
 sw t0,28(s0)
 // UART0: 8N1, divisor 32; transmit and verify the received byte.
 li s8,2
 li s0,UART_BASE
 li t0,0x83
 sw t0,12(s0)
 li t0,32
 sw t0,0(s0)
 sw zero,4(s0)
 li t0,3
 sw t0,12(s0)
 // Discard any RX sample taken before pinmux/divisor initialization.
 li t0,6
 sw t0,8(s0)
 li t0,0x5a
 sw t0,0(s0)
 li t2,20000
1: lw t0,20(s0)
 andi t0,t0,1
 bnez t0,2f
 addi t2,t2,-1
 bnez t2,1b
 j fail
2: lw t0,0(s0)
 li t1,0x5a
 bne t0,t1,fail
 // SPI1: transmit one byte with CS0 selected. Pad monitor checks MOSI byte.
 li s8,3
 li s0,SPI_BASE
 li t0,2
 sw t0,4(s0)
 li t0,0x00080000
 sw t0,16(s0)
 li t0,0xa5000000
 sw t0,24(s0)
 li t0,0x102
 sw t0,0(s0)
 li t2,2000
3: addi t2,t2,-1
 bnez t2,3b
 // I2C0: START + address write + STOP. No slave: expect NACK + completed IRQ.
 li s8,4
 li s0,I2C_BASE
 li t0,32
 sw t0,0(s0)
 li t0,0x80
 sw t0,4(s0)
 li t0,1
 sw t0,20(s0)
 li t0,0xa0
 sw t0,16(s0)
 li t0,0xd0
 sw t0,20(s0)
 li t2,20000
4: lw t0,12(s0)
 andi t1,t0,1
 bnez t1,5f
 addi t2,t2,-1
 bnez t2,4b
 j fail
5: andi t0,t0,0x80
 beqz t0,fail
 li t0,1
 sw t0,20(s0)
 // PWM0: sawtooth [0,15], compare7, SET/RESET at compare/end, enable channel0.
 li s8,5
 li s0,TIMER_BASE
 li t0,0x1000
 sw t0,4(s0)
 li t0,0x000f0000
 sw t0,8(s0)
 li t0,0x20007
 sw t0,12(s0)
 li t0,1
 li t1,0x10015104
#ifdef SOC_BANK_B
 li t2,4
 sw t2,0(t1)
#else
 sw t0,0(t1)
#endif
 sw t0,0(s0)
 // DMA: initialize DTCM source, copy 16 words, verify all destinations + IRQ16.
 li s8,6
 li s0,0x90000100
 li t0,0x12340000
 li t1,16
6: sw t0,0(s0)
 sw zero,256(s0)
 addi s0,s0,4
 addi t0,t0,1
 addi t1,t1,-1
 bnez t1,6b
 li s0,0x10043000
 lw t0,0(s0)
 li t1,0x54444d31
 bne t0,t1,fail
 li t0,0x90000100
 sw t0,12(s0)
 li t0,0x90000200
 sw t0,16(s0)
 li t0,16
 sw t0,20(s0)
 li t0,15
 sw t0,4(s0)
 li t2,20000
7: lw t0,8(s0)
 andi t1,t0,1
 beqz t1,8f
 addi t2,t2,-1
 bnez t2,7b
 j fail
8: li t1,2
 bne t0,t1,fail
 lw t0,28(s0)
 li t1,16
 bne t0,t1,fail
 li s0,0x90000200
 li t0,0x12340000
 li t1,16
9: lw t2,0(s0)
 bne t2,t0,fail
 addi s0,s0,4
 addi t0,t0,1
 addi t1,t1,-1
 bnez t1,9b
 // Exercise both cross-target response paths: DTCM -> UART THR, then RBR -> DTCM.
 li s8,9
 li s1,0x90000300
 li t0,0x69
 sw t0,0(s1)
 li s0,0x10043000
 li t0,0x90000300
 sw t0,12(s0)
 li t0,UART_BASE
 sw t0,16(s0)
 li t0,1
 sw t0,20(s0)
 li t0,7
 sw t0,4(s0)
 li t2,20000
14: lw t0,8(s0)
 andi t1,t0,1
 beqz t1,15f
 addi t2,t2,-1
 bnez t2,14b
 j fail
15: li t1,2
 bne t0,t1,fail
 li s1,UART_BASE
 li t2,20000
16: lw t0,20(s1)
 andi t0,t0,1
 bnez t0,17f
 addi t2,t2,-1
 bnez t2,16b
 j fail
17: li t0,UART_BASE
 sw t0,12(s0)
 li t0,0x90000304
 sw t0,16(s0)
 li t0,11
 sw t0,4(s0)
 li t2,20000
18: lw t0,8(s0)
 andi t1,t0,1
 beqz t1,19f
 addi t2,t2,-1
 bnez t2,18b
 j fail
19: li t1,2
 bne t0,t1,fail
 li s1,0x90000304
 lw t0,0(s1)
 li t1,0x69
 bne t0,t1,fail
 // Source16 priority1 and enablebit16; claim/complete without global MIE.
 li s8,7
 li s0,0x0c000040
 li t0,1
 sw t0,0(s0)
 li s0,0x0c002000
 li t0,0x10000
 sw t0,0(s0)
 li s0,0x0c200000
 sw zero,0(s0)
 li t2,1000
10: lw t0,4(s0)
 li t1,16
 beq t0,t1,11f
 addi t2,t2,-1
 bnez t2,10b
 j fail
11: li t0,0x10043008
 li t1,2
 sw t1,0(t0)
 li t0,16
 sw t0,4(s0)
 fence iorw,iorw
 li s8,8
 li s9,0x600d
12: j 12b
fail:
 slli t0,t0,8
 or s8,s8,t0
 li s9,0xbad
13: j 13b
