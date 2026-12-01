// HMR/TMR F-2: real SoC firmware for critical-service/fatal-reset tests.
// DTCM boot counter survives operational reset. s10 marks the critical handler.
#include "riscv_test.h"
#include "test_macros.h"
RVTEST_RV32U
RVTEST_CODE_BEGIN
  csrci mstatus, MSTATUS_MIE
  li s10, 0
  li s9, 0
  li s7, 0
  li t0, 0x90000000
  lw s8, 0(t0)
  addi s8, s8, 1
  sw s8, 0(t0)
  li t0, 0x10012000
  li t1, 7
  sw t1, 0(t0)
  li t1, 20000
  sw t1, 0x14(t0)
  la t0, safety_handler
  csrw mtvec, t0
  li t0, 0x0c000000
  li t1, 1
  sw t1, 60(t0)
  li t1, 3
  sw t1, 64(t0)
  li t0, 0x0c002000
  li t1, 0x18000
  sw t1, 0(t0)
  li t0, 0x0c200000
  sw zero, 0(t0)
  // GPIO B bit 0 represents an active actuator command.
  li t0, 0x10040000
  li t1, 1
  sw t1, 4(t0)
  sw t1, 8(t0)
  // Minimal boot check of scratch RAM and trap-vector readback before ACK.
  li t0, 0x90000010
  li t1, 0x5aa5a55a
  sw t1, 0(t0)
  lw t2, 0(t0)
  bne t1, t2, safety_boot_failed
  la t1, safety_handler
  csrr t2, mtvec
  bne t1, t2, safety_boot_failed
#ifdef SAFETY_AON_BUSY
  // A fresh AON read after reboot checks that the old CDC response was flushed.
  li t0, 0x10000000
  lw t1, 0(t0)
#endif
  // A visible boot qualification interval, executed by all three real cores.
  li t1, 100
1: addi t1, t1, -1
  bnez t1, 1b
#ifndef SAFETY_NO_ACK
  li t0, 0x10012034
#ifdef SAFETY_BAD_ACK
  li t1, 0xdeadbeef
#else
  li t1, 0x53414645
#endif
  sw t1, 0(t0)
#endif
  li s9, 0x1234
  li t0, MIP_MEIP
  csrs mie, t0
  csrsi mstatus, MSTATUS_MIE
2: addi s7, s7, 1
  j 2b
safety_boot_failed:
  j safety_boot_failed

  .balign 4
safety_handler:
  // Main loop only uses s7; reserve temporaries exclusively for this handler.
  li t0, 0x0c200004
  lw t1, 0(t0)
  li t2, 16
  bne t1, t2, 4f
  li s10, 1
  li t2, 2000
3:
#ifdef SAFETY_AON_BUSY
  li t3, 0x10000000
  lw t4, 0(t3)
#endif
  addi t2, t2, -1
  bnez t2, 3b
  li s10, 0
4: sw t1, 0(t0)
  mret
RVTEST_CODE_END
  .data
RVTEST_DATA_BEGIN
RVTEST_DATA_END
