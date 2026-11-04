// =============================================================================
// fi_sum.S -- directed fault-injection (FI) firmware for the E203 TMR SoC
//
// Purpose : Enable HMR auto-recovery, run a computation long enough for the
//           testbench (02_tb/tests/tb_fault_inject.svh) to inject a fault,
//           then check the computation result and read the HMR status /
//           counters. Pass (x3/gp == 1) only if every result is correct.
//
// Build   : 02_tb/sw/fi_tests/build_fi_tests.sh (assembles 3 variants):
//             fi-p-sum   : base test; counters are read into s8..s10 for the
//                          TB to print, but not checked.
//             fi-p-cnt   : -DFI_CHECK_CNT; additionally requires >=1 completed
//                          recovery, >=1 error event, a sticky error bit set,
//                          busy==0, and that a W1C write clears the sticky bits.
//                          Only meaningful when a fault IS injected.
//             fi-p-mask2 : -DFI_MASK=0x4; masks core 2 in HMR_ERROR_MASK and
//                          requires HMR_RCV_CNT==0 and HMR_ERR_CNT==0
//                          (fault must be injected into core 2).
//
// HMR register map (agreed, APB base 0x1001_2000):
//   0x00 HMR_ENABLE     RW  [0]
//   0x04 HMR_ERROR_MASK RW  [2:0] 1 = ignore core k
//   0x08 HMR_STATUS     [2:0] live error RO, [6:4] sticky W1C, [8] busy RO
//   0x0C HMR_ERR_CNT    RO
//   0x10 HMR_RCV_CNT    RO
//
// Register usage (kept stable so the TB can inject into / print them):
//   s0  (x8)  running sum            -- recommended RF FI target (+FI_REG=8)
//   s1  (x9)  loop index i
//   s2  (x18) mscratch read-back
//   s3  (x19) checksum of mscratch reads
//   s4  (x20) checksum of mepc reads
//   s5  (x21) mepc / DTCM read-back
//   s6  (x22) checksum of DTCM reads
//   s8  (x24) HMR_STATUS   (read after the loop)
//   s9  (x25) HMR_ERR_CNT  (read after the loop)
//   s10 (x26) HMR_RCV_CNT  (read after the loop)
//   gp  (x3)  TESTNUM: 1 = pass, (n<<1)|1 = failed at check n
//   a0, t5, t6 are clobbered by the env trap handler; not used in the loop.
//
// Every iteration i (1..FI_N):
//   s2 = mscratch ; s3 += s2        (mscratch holds S(i-1), S(k)=k(k+1)/2)
//   s0 += i       ; mscratch = s0   (S(i))
//   s5 = mepc     ; s4 += s5        (mepc = MEPC_CONST, written once)
//   DTCM[0] = s0  ; s5 = DTCM[0] ; s6 += s5
// so a fault in the RF, in mscratch/mepc, in the PC, or on the DTCM bus of
// one core reaches a voted output (RF write-back / bus) within ~1 iteration.
// =============================================================================

#include "riscv_test.h"
#include "test_macros.h"

#ifndef FI_N
#define FI_N        600
#endif

#define HMR_BASE        0x10012000
#define HMR_ENABLE_OFF  0x00
#define HMR_MASK_OFF    0x04
#define HMR_STATUS_OFF  0x08
#define HMR_ERRCNT_OFF  0x0C
#define HMR_RCVCNT_OFF  0x10

#define DTCM_BASE       0x90000000
#define MEPC_CONST      0x12345670

#define SUM_EXP   ((FI_N * (FI_N + 1)) / 2)
#define MSCR_EXP  (((FI_N - 1) * FI_N * (FI_N + 1)) / 6)
#define DTCM_EXP  ((FI_N * (FI_N + 1) * (FI_N + 2)) / 6)
#define MEPC_EXP  ((FI_N * MEPC_CONST) & 0xFFFFFFFF)

RVTEST_RV32U
RVTEST_CODE_BEGIN

  // No interrupts during the measured body (the env enables MIE on entry).
  csrci mstatus, MSTATUS_MIE

  // ---- 2: enable HMR auto-recovery and read it back --------------------
  li    TESTNUM, 2
  li    t0, HMR_BASE
  li    t1, 1
  sw    t1, HMR_ENABLE_OFF(t0)
  lw    t2, HMR_ENABLE_OFF(t0)
  andi  t2, t2, 1
  bne   t2, t1, fail

  // ---- 3: error mask ----------------------------------------------------
  li    TESTNUM, 3
#ifdef FI_MASK
  li    t1, FI_MASK
  sw    t1, HMR_MASK_OFF(t0)
  lw    t2, HMR_MASK_OFF(t0)
  andi  t2, t2, 7
  bne   t2, t1, fail
#else
  sw    x0, HMR_MASK_OFF(t0)
#endif
  // clear any sticky error bits left from start-up (W1C)
  li    t1, 0x70
  sw    t1, HMR_STATUS_OFF(t0)

  // ---- computation ------------------------------------------------------
  li    a1, DTCM_BASE
  li    a3, MEPC_CONST
  csrw  mepc, a3
  csrw  mscratch, x0
  li    s0, 0
  li    s1, 1
  li    a2, FI_N
  li    s3, 0
  li    s4, 0
  li    s6, 0
fi_loop:
  csrr  s2, mscratch
  add   s3, s3, s2
  add   s0, s0, s1
  csrw  mscratch, s0
  csrr  s5, mepc
  add   s4, s4, s5
  sw    s0, 0(a1)
  lw    s5, 0(a1)
  add   s6, s6, s5
  addi  s1, s1, 1
  ble   s1, a2, fi_loop

  // ---- 4..7: check the results -----------------------------------------
  li    TESTNUM, 4
  li    t1, SUM_EXP
  bne   s0, t1, fail
  li    TESTNUM, 5
  li    t1, MSCR_EXP
  bne   s3, t1, fail
  li    TESTNUM, 6
  li    t1, DTCM_EXP
  bne   s6, t1, fail
  li    TESTNUM, 7
  li    t1, MEPC_EXP
  bne   s4, t1, fail

  // ---- read HMR status / counters (printed by the TB) --------------------
  li    t0, HMR_BASE
  lw    s8,  HMR_STATUS_OFF(t0)
  lw    s9,  HMR_ERRCNT_OFF(t0)
  lw    s10, HMR_RCVCNT_OFF(t0)

#ifdef FI_CHECK_CNT
  // ---- 8..12: a fault was injected -> recovery must be visible ----------
  li    TESTNUM, 8
  beqz  s10, fail                 // >= 1 completed recovery
  li    TESTNUM, 9
  beqz  s9, fail                  // >= 1 error event
  li    TESTNUM, 10
  andi  t1, s8, 0x70
  beqz  t1, fail                  // a sticky per-core error bit is set
  li    TESTNUM, 11
  andi  t1, s8, 0x100
  bnez  t1, fail                  // recovery not busy any more
  li    TESTNUM, 12
  li    t1, 0x70
  sw    t1, HMR_STATUS_OFF(t0)    // W1C
  lw    t2, HMR_STATUS_OFF(t0)
  andi  t2, t2, 0x70
  bnez  t2, fail                  // sticky bits cleared
#endif

#ifdef FI_MASK
  // ---- 8..9: the faulty core is masked -> no recovery, no counted error --
  li    TESTNUM, 8
  bnez  s10, fail
  li    TESTNUM, 9
  bnez  s9, fail
#endif

  RVTEST_PASS

fail:
  RVTEST_FAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

RVTEST_DATA_END
