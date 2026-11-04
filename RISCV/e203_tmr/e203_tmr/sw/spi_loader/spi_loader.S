// =============================================================================
// spi_loader.S -- loader for the SPI load case (tb_top.v, `ifdef SPI_LOAD)
//
// The CPU starts at the flash reset vector 0x2000_0000 and executes this code
// directly from the SPI flash on QSPI0 (each fetch is one SPI READ).
//
// Flash layout (flash offset = CPU address - 0x2000_0000), written by tb_top.v:
//   0x0000  this loader
//   0x0FFC  length of the program image in bytes (multiple of 8)
//   0x1000  program image, linked for the ITCM at 0x8000_0000
//
// Stage 1 (runs from the flash):
//   1. set the SPI clock divider (QSPI0 sckdiv) to SPI_SCKDIV, so that the
//      following flash reads are faster than with the reset value 3;
//   2. copy stage 2 to the top of the ITCM (STAGE2_VMA) and jump to it.
// Stage 2 (runs from the ITCM, so only the data comes from the flash):
//   3. copy the program image from the flash to the ITCM base;
//   4. jump to the ITCM base 0x8000_0000.
//
// SPI clock divider: measured in simulation on 2026-10-08 with tb_spi_flash.svh.
// Dividers 0 and 1 return every word shifted by one bit (the controller
// samples the data input later than the flash model changes it); divider 2
// and the reset value 3 read correctly.
//
// The image must end below STAGE2_VMA. Stage 2 stays in the ITCM after the jump.
// No compressed instructions: every instruction is one aligned 32-bit read.
// Registers used: t0-t3, a0-a2. Nothing else is touched.
// =============================================================================

#ifndef SPI_SCKDIV
#define SPI_SCKDIV   2            // SPI clock = core clock / (2 * (SPI_SCKDIV + 1)); 0 and 1 read wrong data (see below)
#endif

#define QSPI0_BASE   0x10014000   // QSPI0 control registers; sckdiv at offset 0
#define FLASH_BASE   0x20000000
#define PAYLOAD_OFF  0x00001000
#define ITCM_BASE    0x80000000
#define STAGE2_VMA   0x8000FF00   // last 256 bytes of the 64 KB ITCM

        .option norvc
        .section .text
        .globl  _start
_start:
        li      t0, QSPI0_BASE
        li      t1, SPI_SCKDIV
        sw      t1, 0(t0)               // QSPI0 sckdiv

        la      a0, stage2_begin        // source: stage 2 in the flash
        la      a2, stage2_end
        li      a1, STAGE2_VMA          // destination: top of the ITCM
1:      lw      t2, 0(a0)
        sw      t2, 0(a1)
        addi    a0, a0, 4
        addi    a1, a1, 4
        bltu    a0, a2, 1b

        li      t3, STAGE2_VMA
        jr      t3

        .balign 8
stage2_begin:                           // position independent
        li      a0, FLASH_BASE + PAYLOAD_OFF
        lw      a2, -4(a0)              // image length in bytes
        li      a1, ITCM_BASE
        add     a2, a2, a0              // end of the image in the flash
2:      lw      t2, 0(a0)
        sw      t2, 0(a1)
        addi    a0, a0, 4
        addi    a1, a1, 4
        bltu    a0, a2, 2b

        li      t3, ITCM_BASE
        jr      t3                      // start the program

        .balign 8
stage2_end:
