// =============================================================================
// fi_irq.S -- F-1 firmware: interrupt-driven TMR recovery through the PLIC
//
// Purpose : Configure HMR in interrupt-driven mode (RCV_MODE=1, IRQ_EN=1) and
//           the PLIC (hmr_plic_init, spec REQ-F1.9), then run a checked
//           computation while the testbench injects a fault. Recovery starts
//           in hardware when the trap handler claims PLIC ID 15. The handler
//           logs every claimed ID in s11 (s11 = s11<<5 | id), so the order of
//           IO and HMR interrupts can be checked. Pass (gp == 1) only if the
//           result, the HMR counters and the claim order are correct.
//
// Build   : 02_tb/sw/fi_tests/build_fi_tests.sh
//   fi-irq-single : HMR fault only.                        expect log = 15
//   fi-irq-nested : IO IRQ (ID 16) handler is running when
//                   the HMR error is raised (+FI_IO_IRQ).   expect log = 16,15
//   fi-irq-prio   : MIE kept off until both IO and HMR are
//                   pending; HMR prio 1 < IO prio 2.         expect log = 16,15
//   fi-irq-prioeq : as fi-irq-prio but equal priority 1;
//                   ID 15 wins the tie (spec REQ-F1.3).      expect log = 15,16
//   fi-irq-wfi    : immediate mode (HMR_ENABLE=1); the cores sleep in WFI, a PC
//                   fault is injected meanwhile, the IO IRQ wakes them. expect log = 16
//   fi-irq-tmo    : MIE never enabled; the watchdog starts
//                   recovery after HMR_IRQ_TIMEOUT cycles.   expect log = 0,
//                                                            TIMEOUT=1, TMO_CNT=1
//   fi-irq-prio3  : three priority levels, GPIO 3 > HMR 2 > UART 1. MIE kept
//                   off until GPIO (ID 16), HMR (ID 15) and UART0 (ID 3) are
//                   all pending (+FI_IO_IRQ, +FI_UART_IRQ).  expect log = 16,15,3
//                   (UART has the lowest ID, so only the priority registers
//                   can put it last.)
//
// HMR register map (APB base 0x1001_2000, spec v0.6 F-1.4):
//   0x00 HMR_ENABLE  [0] RCV_EN [1] RCV_MODE [2] IRQ_EN
//   0x08 HMR_STATUS  [2:0] live, [6:4] sticky W1C, [8] busy, [9] IRQ_PEND W1C,
//                    [10] TIMEOUT W1C
//   0x0C ERR_CNT  0x10 RCV_CNT  0x14 IRQ_TIMEOUT (reset 10000)  0x18 TMO_CNT
// PLIC (base 0x0C00_0000): prio 4*id, enable +0x2000, threshold 0x0C20_0000,
//   claim/complete 0x0C20_0004.  HMR = ID 15, gpioB = ID 16, uart0 = ID 3.
//
// Register usage:
//   s0 (x8) running sum  (testbench RF fault target, +FI_REG=8)
//   s1 loop index, s6 DTCM checksum, s7 mtvec checksum (CSR fault target,
//   +FI_REG=mtvec), s11 claim log, gp TESTNUM
//   t0-t2 are saved/restored by the trap handler (t0 via mscratch)
// =============================================================================

#include "riscv_test.h"
#include "test_macros.h"

#ifndef FI_N
#define FI_N        600
#endif
#ifndef FI_EXP_LOG
#define FI_EXP_LOG  15
#endif
#ifndef FI_HMR_PRIO
#define FI_HMR_PRIO 1
#endif
#ifndef FI_IO_PRIO
#define FI_IO_PRIO  2
#endif
#ifndef FI_HMR_MODE
#define FI_HMR_MODE 7            // RCV_EN | RCV_MODE | IRQ_EN (1 = immediate mode)
#endif
#ifndef FI_IO_SPIN
#define FI_IO_SPIN  300          // IO handler busy loop (iterations)
#endif
// FI_UART_PRIO (no default): when defined, UART0 (ID 3) is a third interrupt
// source with this priority. Without it the code is unchanged.
#ifndef FI_UART_SPIN
#define FI_UART_SPIN 100         // UART handler busy loop (iterations)
#endif

#define HMR_BASE        0x10012000
#define HMR_ENABLE_OFF  0x00
#define HMR_STATUS_OFF  0x08
#define HMR_ERRCNT_OFF  0x0C
#define HMR_RCVCNT_OFF  0x10
#define HMR_TMO_OFF     0x14
#define HMR_TMOCNT_OFF  0x18

#define PLIC_BASE       0x0C000000
#define PLIC_ENABLE0    0x0C002000
#define PLIC_THRESH0    0x0C200000
#define PLIC_CLAIM0     0x0C200004
#define HMR_IRQ_ID      15
#define IO_IRQ_ID       16
#define UART_IRQ_ID     3

#define DTCM_BASE       0x90000000
#define SUM_EXP   ((FI_N * (FI_N + 1)) / 2)
#define DTCM_EXP  ((FI_N * (FI_N + 1) * (FI_N + 2)) / 6)

RVTEST_RV32U
RVTEST_CODE_BEGIN

  csrci mstatus, MSTATUS_MIE
  li    s11, 0

  // ---- 2: HMR interrupt-driven mode: RCV_EN | RCV_MODE | IRQ_EN ---------
  li    TESTNUM, 2
  li    t0, HMR_BASE
  li    t1, FI_HMR_MODE
  sw    t1, HMR_ENABLE_OFF(t0)
  lw    t2, HMR_ENABLE_OFF(t0)
  bne   t2, t1, fail

  // ---- 3: watchdog default is 10000 cycles (REQ-F1.8) ------------------
  li    TESTNUM, 3
  lw    t2, HMR_TMO_OFF(t0)
  li    t1, 10000
  bne   t2, t1, fail

  // ---- hmr_plic_init (REQ-F1.9) ----------------------------------------
  li    t0, PLIC_BASE
  li    t1, FI_HMR_PRIO
  sw    t1, (4*HMR_IRQ_ID)(t0)          // HMR priority (lowest)
  li    t1, FI_IO_PRIO
  sw    t1, (4*IO_IRQ_ID)(t0)           // IO priority (higher than HMR)
  li    t0, PLIC_THRESH0
  sw    zero, 0(t0)                     // threshold 0
#ifdef FI_UART_PRIO
  li    t0, PLIC_BASE
  li    t1, FI_UART_PRIO
  sw    t1, (4*UART_IRQ_ID)(t0)         // UART priority (third source)
  li    t0, PLIC_ENABLE0
  li    t1, ((1 << HMR_IRQ_ID) | (1 << IO_IRQ_ID) | (1 << UART_IRQ_ID))
  sw    t1, 0(t0)                       // enable ID 3, 15 and 16
#else
  li    t0, PLIC_ENABLE0
  li    t1, ((1 << HMR_IRQ_ID) | (1 << IO_IRQ_ID))
  sw    t1, 0(t0)                       // enable ID 15 and 16
#endif
  la    t0, irq_handler
  csrw  mtvec, t0
  li    t0, MIP_MEIP
  csrs  mie, t0                         // machine external interrupt enable
#if !defined(FI_NO_MIE) && !defined(FI_MIE_LATE)
  csrsi mstatus, MSTATUS_MIE
#endif

#ifdef FI_WFI
  // ---- WFI: sleep; the testbench injects a fault while the cores sleep and
  //      later pulses the IO interrupt (ID 16) to wake them. A spurious
  //      wake-up after the recovery is allowed, so wait for the IO handler.
  wfi
  li    t1, 200000
7:
  bnez  s11, 8f
  addi  t1, t1, -1
  bnez  t1, 7b
8:
#endif

  // ---- computation ------------------------------------------------------
  li    s0, 0
  li    s1, 1
  li    s6, 0
  li    s7, 0
  li    t3, DTCM_BASE
  li    t4, FI_N
loop:
  add   s0, s0, s1                      // S(i)
  sw    s0, 0(t3)
  lw    t5, 0(t3)
  add   s6, s6, t5                      // sum of S(k)
  csrr  t5, mtvec
  add   s7, s7, t5                      // mtvec checksum (CSR fault target)
#ifdef FI_MIE_LATE
  li    t6, (FI_N / 2)
  bne   s1, t6, 1f
  csrsi mstatus, MSTATUS_MIE            // both IRQs pending by now
1:
#endif
  addi  s1, s1, 1
  ble   s1, t4, loop

#ifdef FI_NO_MIE
  // ---- wait for the watchdog recovery (MIE stays off) -------------------
  li    t0, HMR_BASE
  li    t1, 200000
2:
  lw    t2, HMR_RCVCNT_OFF(t0)
  bnez  t2, 3f
  addi  t1, t1, -1
  bnez  t1, 2b
3:
#endif

  // ---- 4/5: computation results ----------------------------------------
  li    TESTNUM, 4
  li    t1, SUM_EXP
  bne   s0, t1, fail
  li    TESTNUM, 5
  li    t1, DTCM_EXP
  bne   s6, t1, fail

  // ---- 6: exactly one recovery ------------------------------------------
  li    TESTNUM, 6
  li    t0, HMR_BASE
  lw    t2, HMR_RCVCNT_OFF(t0)
  li    t1, 1
  bne   t2, t1, fail

  // ---- 7: claim order ----------------------------------------------------
  li    TESTNUM, 7
  li    t1, FI_EXP_LOG
  bne   s11, t1, fail

  // ---- 8: IRQ_PEND cleared by the recovery (REQ-F1.7) ---------------------
  li    TESTNUM, 8
  lw    t2, HMR_STATUS_OFF(t0)
  andi  t2, t2, 0x200
  bnez  t2, fail

  // ---- 9/10: watchdog status ---------------------------------------------
  lw    t2, HMR_STATUS_OFF(t0)
  srli  t2, t2, 10
  andi  t2, t2, 1
  lw    t5, HMR_TMOCNT_OFF(t0)
#ifdef FI_NO_MIE
  li    TESTNUM, 9
  li    t1, 1
  bne   t2, t1, fail                    // TIMEOUT flag set
  li    TESTNUM, 10
  bne   t5, t1, fail                    // TMO_CNT == 1
#else
  li    TESTNUM, 9
  bnez  t2, fail                        // no timeout
  li    TESTNUM, 10
  bnez  t5, fail
#endif

  // ---- 11: mtvec checksum (FI_N reads of the handler address) ------------
  li    TESTNUM, 11
  li    t1, FI_N
  la    t2, irq_handler
  mul   t1, t1, t2
  bne   s7, t1, fail

#ifdef FI_NO_MIE
  // ---- 12: K-25, no spurious HMR interrupt after a watchdog recovery ------
  li    TESTNUM, 12
  csrsi mstatus, MSTATUS_MIE
  li    t1, 40
9:
  addi  t1, t1, -1
  bnez  t1, 9b
  csrci mstatus, MSTATUS_MIE
  bnez  s11, fail                       // no interrupt may have been taken
#endif

  // ---- 13: no drain timeout, no core masked, no unrecoverable flag --------
  li    TESTNUM, 13
  li    t0, HMR_BASE
  lw    t2, HMR_STATUS_OFF(t0)
  srli  t2, t2, 11
  andi  t2, t2, 0x1f
  bnez  t2, fail

  RVTEST_PASS

fail:
  RVTEST_FAIL

// -----------------------------------------------------------------------------
// Machine-external interrupt handler (installed in mtvec).
// Claiming ID 15 starts the TMR recovery in hardware: the claim load is
// in flight when recovery starts, and the drain phase lets it write back
// before the shadow freezes (spec REQ-F1.5), so t1 holds 15 afterwards.
// -----------------------------------------------------------------------------
  .align 6
irq_handler:
  csrw  mscratch, t0
  csrr  t0, mcause
  bltz  t0, 6f                          // interrupt -> PLIC handler below
  csrr  t0, mscratch                    // exception (e.g. ecall of RVTEST_PASS):
  j     trap_vector                     //   hand over to the env trap handler
6:
  la    t0, irq_save
  sw    t1, 0(t0)
  sw    t2, 4(t0)
  li    t0, PLIC_CLAIM0
  lw    t1, 0(t0)                       // claim (ID 15 -> recovery starts)
  slli  s11, s11, 5
  or    s11, s11, t1                    // log the claimed ID
  li    t2, IO_IRQ_ID
#ifdef FI_UART_PRIO
  beq   t1, t2, 7f
  li    t2, UART_IRQ_ID
  bne   t1, t2, 5f                      // HMR: the claim itself started the recovery
  li    t2, FI_UART_SPIN                // UART handler work
  j     4f
7:
  li    t2, FI_IO_SPIN                  // IO (GPIO) handler work
#else
  bne   t1, t2, 5f
  li    t2, FI_IO_SPIN                  // IO handler work
#endif
4:
  addi  t2, t2, -1
  bnez  t2, 4b
5:
  sw    t1, 0(t0)                       // complete
  la    t0, irq_save
  lw    t1, 0(t0)
  lw    t2, 4(t0)
  csrr  t0, mscratch
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

  .align 2
irq_save:
  .word 0
  .word 0

RVTEST_DATA_END
