// =============================================================================
// fi_mem.S -- firmware for the TMR memories (three ITCM and three DTCM copies)
//
// Purpose : Enable the memory-error interrupt of the HMR controller (PLIC
//           ID 14), run a checked computation that executes and reads fixed
//           memory words, and repair a memory error in the interrupt handler.
//           The testbench flips one bit in ONE RAM copy (+FI_TARGET=itcm|dtcm
//           +FI_CORE=<copy> +FI_ADDR=<offset> +FI_BIT=<n>). The wrong copy is
//           outvoted by tcm_voter, so the program result must stay correct
//           and no core recovery may start.
//
// Fixed target words (offsets inside the memory, used as +FI_ADDR):
//   ITCM 0x0800  first instructions of the work loop (executed every pass)
//   ITCM 0x0900  constant read by the work loop through the load/store port
//   DTCM 0x0100  word written once and read by the work loop
//   ITCM 0x3000  word that the program never touches (scrubber variant)
//
// Build   : 02_tb/sw/fi_tests/build_fi_tests.sh
//   fi-mem            one memory error expected, repaired by rewriting the
//                     word: the handler loads it (the load returns the
//                     majority) and stores it (the store reaches all copies)
//   fi-mem-nofault    -DFI_MEM_EXP_IRQ=0: control run, no error expected
//   fi-mem-scrub      -DFI_MEM_SCRUB: the scrubber is on; the error is in a
//                     word the program never touches and must be found by the
//                     scrubber (SCRUB_HIT); also waits for one full pass
//   fi-mem-scrubclean -DFI_MEM_SCRUB -DFI_MEM_EXP_IRQ=0: scrubber on, no error
//   fi-mem-ctl        -DFI_MEM_CTRL: the fault is an upset in one memory
//                     controller copy (+FI_TARGET=tcmctl). TCM_CTRL_ERR must be
//                     set, one copy flagged, and all flags must stay clear
//                     after the handler (the copy is back in step)
//   fi-mem-core       -DFI_MEM_HMR_MODE=1 -DFI_MEM_EXP_RCV=1: a memory error
//                     AND a core error (+FI_TARGET=rf ... +FI_MEM2=...). The
//                     core recovery is immediate; exactly one core recovery
//                     and one memory interrupt are expected
//   fi-mem-reload     -DFI_MEM_RELOAD_FLASH: SPI load flow only. The handler
//                     reloads the 64-bit word from the code image in the SPI
//                     flash (0x2000_1000 + offset) instead of rewriting it
//   fi-mem-reloadall  -DFI_MEM_RELOAD_FLASH -DFI_MEM_RELOAD_ALL: SPI load
//                     flow only. The handler reloads the whole image
//
// HMR registers used (APB base 0x1001_2000):
//   0x00 HMR_ENABLE   0x08 HMR_STATUS   0x10 HMR_RCV_CNT
//   0x1C HMR_MEM_CTRL    [0] MEM_IRQ_EN [1] SCRUB_EN [31:16] SCRUB_INTERVAL
//   0x20 HMR_MEM_STATUS  [2:0] ITCM_ERR [3] ITCM_MULTI [6:4] DTCM_ERR
//                        [7] DTCM_MULTI [8] TCM_CTRL_ERR [9] SCRUB_HIT
//                        [10] MEM_IRQ (read only); write 1 to clear
//   0x24 HMR_ITCM_ERR_ADDR  0x28 HMR_DTCM_ERR_ADDR
//   0x2C HMR_MEM_ERR_CNT    0x30 HMR_SCRUB_CNT
// PLIC (base 0x0C00_0000): memory interrupt = ID 14.
//
// Register usage:
//   s0 running sum, s1 loop index, s6 sum of the ITCM constant, s7 sum of the
//   DTCM word, s8 last claimed ID, s9 error address seen by the handler,
//   s10 OR of HMR_MEM_STATUS seen by the handler, s11 number of memory
//   interrupts, gp TESTNUM. t0-t3 are saved/restored by the handler.
// =============================================================================

#include "riscv_test.h"
#include "test_macros.h"

#ifndef FI_N
#define FI_N            600
#endif
#ifndef FI_MEM_EXP_IRQ
#define FI_MEM_EXP_IRQ  1
#endif
#ifndef FI_MEM_HMR_MODE
#define FI_MEM_HMR_MODE 7        // HMR_ENABLE: 7 = interrupt-driven core recovery, 1 = immediate
#endif
#ifndef FI_MEM_EXP_RCV
#define FI_MEM_EXP_RCV  0        // expected number of core recoveries
#endif
#ifndef FI_SCRUB_INTERVAL
#define FI_SCRUB_INTERVAL 2
#endif

#define HMR_BASE          0x10012000
#define HMR_ENABLE_OFF    0x00
#define HMR_STATUS_OFF    0x08
#define HMR_RCVCNT_OFF    0x10
#define HMR_MEMCTRL_OFF   0x1C
#define HMR_MEMSTAT_OFF   0x20
#define HMR_ITCMADDR_OFF  0x24
#define HMR_DTCMADDR_OFF  0x28
#define HMR_MEMCNT_OFF    0x2C
#define HMR_SCRUBCNT_OFF  0x30

#define PLIC_BASE         0x0C000000
#define PLIC_ENABLE0      0x0C002000
#define PLIC_THRESH0      0x0C200000
#define PLIC_CLAIM0       0x0C200004
#define MEM_IRQ_ID        14

#define ITCM_BASE         0x80000000
#define DTCM_BASE         0x90000000
#define FLASH_IMAGE       0x20001000    // code image in the SPI flash (SPI load flow)


#define TGT_CODE_OFF      0x0800
#define TGT_CONST_OFF     0x0900
#define TGT_DTCM_OFF      0x0100
#define TGT_SCRUB_OFF     0x3000

#define MEM_CONST         0x5A5A1234
#define DTCM_CONST        0x0F0F4321
#define SUM_EXP           ((FI_N * (FI_N + 1)) / 2)

#ifdef FI_MEM_SCRUB
#define MEM_CTRL_VAL      ((FI_SCRUB_INTERVAL << 16) | 3)   // MEM_IRQ_EN | SCRUB_EN
#else
#define MEM_CTRL_VAL      ((64 << 16) | 1)                   // MEM_IRQ_EN, interval = reset value
#endif

RVTEST_RV32U
RVTEST_CODE_BEGIN

  csrci mstatus, MSTATUS_MIE
  li    s8, 0
  li    s9, 0
  li    s10, 0
  li    s11, 0

  // ---- 2: HMR on (interrupt-driven core recovery), memory interrupt on ----
  li    TESTNUM, 2
  li    t0, HMR_BASE
  li    t1, FI_MEM_HMR_MODE
  sw    t1, HMR_ENABLE_OFF(t0)          // first HMR write: arms the testbench
  li    t1, MEM_CTRL_VAL
  sw    t1, HMR_MEMCTRL_OFF(t0)
  lw    t2, HMR_MEMCTRL_OFF(t0)
  bne   t2, t1, fail

  // ---- 3: no memory flag set before the test -----------------------------
  li    TESTNUM, 3
  lw    t2, HMR_MEMSTAT_OFF(t0)
  bnez  t2, fail

  // ---- PLIC: memory interrupt ID 14, priority 1, threshold 0 --------------
  li    t0, PLIC_BASE
  li    t1, 1
  sw    t1, (4*MEM_IRQ_ID)(t0)
  li    t0, PLIC_THRESH0
  sw    zero, 0(t0)
  li    t0, PLIC_ENABLE0
  li    t1, (1 << MEM_IRQ_ID)
  sw    t1, 0(t0)
  la    t0, irq_handler
  csrw  mtvec, t0
  li    t0, MIP_MEIP
  csrs  mie, t0
  csrsi mstatus, MSTATUS_MIE

  // ---- prepare the DTCM target word ---------------------------------------
  li    t3, DTCM_BASE
  li    t5, DTCM_CONST
  sw    t5, TGT_DTCM_OFF(t3)

  li    s0, 0
  li    s1, 1
  li    s6, 0
  li    s7, 0
  li    t4, FI_N
  la    t6, mem_target_const
  j     mem_target_code

  // ---- work loop at ITCM offset 0x0800 (fault target: executed code) ------
  .balign TGT_CODE_OFF                 // first multiple of 0x800 (the code above is shorter)
mem_target_code:
  add   s0, s0, s1                      // running sum
  lw    t5, 0(t6)                       // ITCM constant (fault target 0x0900)
  add   s6, s6, t5
  lw    t5, TGT_DTCM_OFF(t3)            // DTCM word (fault target 0x0100)
  add   s7, s7, t5
  addi  s1, s1, 1
  ble   s1, t4, mem_target_code
  j     mem_after_loop

  // ---- constant at ITCM offset 0x0900 (fault target: data in the ITCM) ----
  .balign 0x100                        // next multiple of 0x100 = 0x0900
mem_target_const:
  .word MEM_CONST
  .word 0

  .balign 8
mem_after_loop:
#ifdef FI_MEM_SCRUB
  // ---- wait for the scrubber: one full pass (and the error, if expected) --
  li    t0, HMR_BASE
  li    t1, 400000
1:
  lw    t2, HMR_SCRUBCNT_OFF(t0)
  bnez  t2, 2f
  addi  t1, t1, -1
  bnez  t1, 1b
2:
  li    TESTNUM, 14
  lw    t2, HMR_SCRUBCNT_OFF(t0)
  beqz  t2, fail                        // at least one full pass
#endif

  // ---- 4/5/6: computation results (the wrong copy must be outvoted) -------
  li    TESTNUM, 4
  li    t1, SUM_EXP
  bne   s0, t1, fail
  li    TESTNUM, 5
  li    t1, MEM_CONST
  li    t2, FI_N
  mul   t1, t1, t2
  bne   s6, t1, fail
  li    TESTNUM, 6
  li    t1, DTCM_CONST
  li    t2, FI_N
  mul   t1, t1, t2
  bne   s7, t1, fail

  // ---- 7: number of memory interrupts ---------------------------------------
  li    TESTNUM, 7
#ifdef FI_MEM_CTRL
  // A controller copy that is out of step is flagged until the hardware has
  // resynchronised it (K-29). The interrupt is a level, so it can be taken
  // again if the first handler finishes before the resync: 1 to 3 interrupts.
  beqz  s11, fail
  li    t1, 4
  bgeu  s11, t1, fail
#else
  li    t1, FI_MEM_EXP_IRQ
  bne   s11, t1, fail
#endif

#if FI_MEM_EXP_IRQ != 0
  // ---- 8: the claimed ID was 14 ----------------------------------------------
  li    TESTNUM, 8
  li    t1, MEM_IRQ_ID
  bne   s8, t1, fail

  // ---- 9: status seen by the handler: exactly one copy of one memory,
  //         no MULTI, no controller error ------------------------------------
  li    TESTNUM, 9
  andi  t1, s10, 0x88                   // ITCM_MULTI | DTCM_MULTI
  bnez  t1, fail
  andi  t1, s10, 0x100                  // TCM_CTRL_ERR
#ifdef FI_MEM_CTRL
  beqz  t1, fail                        // controller upset expected
#else
  bnez  t1, fail
#endif
  andi  t1, s10, 0x7                    // ITCM_ERR
  srli  t2, s10, 4
  andi  t2, t2, 0x7                     // DTCM_ERR
  beqz  t1, 3f
  bnez  t2, fail                        // not both memories
  j     4f
3:
  beqz  t2, fail                        // one of the two memories is flagged
  mv    t1, t2                          // t1 = the group that is set
4:
  addi  t2, t1, -1
  and   t2, t2, t1
  bnez  t2, fail                        // one-hot: exactly one copy

#ifndef FI_MEM_CTRL
  // ---- 10: error address is one of the target words --------------------------
  li    TESTNUM, 10
  andi  t1, s9, -8
  andi  t2, s10, 0x7
  beqz  t2, 5f
#ifdef FI_MEM_SCRUB
  li    t2, TGT_SCRUB_OFF
  bne   t1, t2, fail
#else
  li    t2, TGT_CODE_OFF
  beq   t1, t2, 6f
  li    t2, TGT_CONST_OFF
  bne   t1, t2, fail
#endif
  j     6f
5:
  li    t2, TGT_DTCM_OFF
  bne   t1, t2, fail
6:
#endif
  // ---- 11: SCRUB_HIT only in the scrubber variant ------------------------------
  li    TESTNUM, 11
  srli  t1, s10, 9
  andi  t1, t1, 1
#ifdef FI_MEM_SCRUB
  beqz  t1, fail
#else
  bnez  t1, fail
#endif
#endif

  // ---- 12: all memory flags are clear now (repaired, no new error) -----------
  li    TESTNUM, 12
  li    t0, HMR_BASE
  lw    t2, HMR_MEMSTAT_OFF(t0)
  bnez  t2, fail

  // ---- 13: no core error and no core recovery ---------------------------------
  li    TESTNUM, 13
  lw    t2, HMR_RCVCNT_OFF(t0)
  li    t1, FI_MEM_EXP_RCV
  bne   t2, t1, fail
  lw    t2, HMR_STATUS_OFF(t0)
  li    t1, 0xFE00                      // IRQ_PEND, TIMEOUT, DRAIN_TMO, PERM, UNREC (the sticky bits can be X in simulation after reset)
  and   t2, t2, t1
  bnez  t2, fail

  // ---- 15: the error counter moved if and only if an error was expected ------
  li    TESTNUM, 15
  lw    t2, HMR_MEMCNT_OFF(t0)
#if FI_MEM_EXP_IRQ != 0
  beqz  t2, fail
#else
  bnez  t2, fail
#endif

  RVTEST_PASS

fail:
  RVTEST_FAIL

// -----------------------------------------------------------------------------
// Machine-external interrupt handler (installed in mtvec).
// Memory interrupt (ID 14): read the flags and the address, repair the word,
// clear the flags, complete. The flags are cleared AFTER the repair, because
// the repair itself reads the wrong word once more.
// -----------------------------------------------------------------------------
  .align 6
irq_handler:
  csrw  mscratch, t0
  csrr  t0, mcause
  bltz  t0, 6f                          // interrupt -> below
  csrr  t0, mscratch                    // exception (e.g. ecall of RVTEST_PASS):
  j     trap_vector                     //   hand over to the env trap handler
6:
  la    t0, irq_save
  sw    t1, 0(t0)
  sw    t2, 4(t0)
  sw    t3, 8(t0)
  li    t0, PLIC_CLAIM0
  lw    t1, 0(t0)                       // claim
  mv    s8, t1
  addi  s11, s11, 1

  li    t0, HMR_BASE
  lw    t2, HMR_MEMSTAT_OFF(t0)
  or    s10, s10, t2

  // ---- ITCM error: repair the 64-bit word ---------------------------------
  andi  t1, t2, 0x7
  beqz  t1, 2f
  lw    t1, HMR_ITCMADDR_OFF(t0)
  mv    s9, t1
#if defined(FI_MEM_RELOAD_FLASH) && defined(FI_MEM_RELOAD_ALL)
  // reload the code (ITCM base .. mem_code_end) from the SPI flash. The data
  // of the program also lives in the ITCM and must not be reloaded.
  la    t3, mem_code_end
  li    t2, ITCM_BASE
  sub   t3, t3, t2                      // length of the code in bytes
  li    t1, FLASH_IMAGE
  add   t3, t3, t1                      // end of the code in the flash
1:
  lw    t0, 0(t1)
  sw    t0, 0(t2)
  addi  t1, t1, 4
  addi  t2, t2, 4
  bltu  t1, t3, 1b
#else
  andi  t1, t1, -8                      // start of the 64-bit word
  li    t3, ITCM_BASE
  add   t3, t3, t1                      // destination in the ITCM
#ifdef FI_MEM_RELOAD_FLASH
  li    t2, FLASH_IMAGE
  add   t2, t2, t1                      // source: code image in the SPI flash
#else
  mv    t2, t3                          // source: the ITCM itself (majority)
#endif
  lw    t1, 0(t2)
  sw    t1, 0(t3)
  lw    t1, 4(t2)
  sw    t1, 4(t3)
#endif
2:
  // ---- DTCM error: rewrite the 32-bit word ---------------------------------
  li    t0, HMR_BASE
  lw    t2, HMR_MEMSTAT_OFF(t0)
  or    s10, s10, t2
  srli  t1, t2, 4
  andi  t1, t1, 0x7
  beqz  t1, 3f
  lw    t1, HMR_DTCMADDR_OFF(t0)
  mv    s9, t1
  andi  t1, t1, -4
  li    t3, DTCM_BASE
  add   t3, t3, t1
  lw    t1, 0(t3)                       // majority
  sw    t1, 0(t3)                       // all three copies
3:
  // ---- clear the flags (after the repair), complete -------------------------
  li    t0, HMR_BASE
  lw    t2, HMR_MEMSTAT_OFF(t0)
  or    s10, s10, t2
  sw    t2, HMR_MEMSTAT_OFF(t0)         // write 1 to clear
  li    t0, PLIC_CLAIM0
  sw    s8, 0(t0)                       // complete
  la    t0, irq_save
  lw    t1, 0(t0)
  lw    t2, 4(t0)
  lw    t3, 8(t0)
  csrr  t0, mscratch
  mret

  .balign 8
mem_code_end:

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 2
irq_save:
  .word 0
  .word 0
  .word 0
RVTEST_DATA_END
