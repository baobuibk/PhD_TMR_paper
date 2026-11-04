// =============================================================================
// fi_rom.S -- recovery while the cores execute from the mask ROM
//
// Purpose : Every other fault-injection test executes from the ITCM only.
//           Here the fault is injected while the cores fetch from the mask
//           ROM (0x0000_1000), which they reach through the BIU and the
//           system memory bus instead of the ITCM port. This checks that the
//           recovery (drain, core pipeline reset, PC reload) is also correct
//           when the fetch that is in flight at the freeze point is a bus
//           transaction.
//
// Flow    : pass 1: set pass_flag, enable HMR in immediate mode (the testbench
//                   arms on this write), a few nops, then jump to 0x1000.
//                   The ROM holds two instructions (auipc t0,0x7ffff ; jr t0)
//                   and jumps back to _start (0x8000_0000).
//           pass 2: the reset code runs again, the test body sees pass_flag
//                   set and checks HMR_RCV_CNT == 1 and no error flag.
//           The testbench injects a PC fault FI_TIME cycles after the HMR
//           write; a sweep of FI_TIME places the recovery before, inside and
//           after the two ROM instructions.
//
// Build   : 02_tb/sw/fi_tests/build_fi_tests.sh (image fi-rom). Suite cases
//           rom-pc-c1-t6 and rom-pc-c1-t8 (K-27).
// Limitations: only the mask ROM is reachable through the bus in this SoC
//           (QSPI flash has no model in the testbench), so only a fast bus
//           slave is exercised.
// =============================================================================

#include "riscv_test.h"
#include "test_macros.h"

#define HMR_BASE        0x10012000
#define HMR_ENABLE_OFF  0x00
#define HMR_STATUS_OFF  0x08
#define HMR_RCVCNT_OFF  0x10
#define MROM_BASE       0x00001000

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la    t1, pass_flag
  lw    t2, 0(t1)
  bnez  t2, second_pass

  // ---- pass 1 -----------------------------------------------------------
  li    t2, 1
  sw    t2, 0(t1)
  li    TESTNUM, 2
  li    t0, HMR_BASE
  li    t1, 1                           // RCV_EN, immediate hardware recovery
  sw    t1, HMR_ENABLE_OFF(t0)          // the testbench arms on this write
  li    t0, MROM_BASE
  nop
  nop
  nop
  nop
  nop
  nop
  nop
  nop
  jr    t0                              // ROM: auipc t0,0x7ffff ; jr t0 -> _start

  // ---- pass 2 -----------------------------------------------------------
second_pass:
  li    TESTNUM, 3
  li    t0, HMR_BASE
  lw    t2, HMR_RCVCNT_OFF(t0)
  li    t1, 1
  bne   t2, t1, fail                    // exactly one recovery

  li    TESTNUM, 4
  lw    t2, HMR_STATUS_OFF(t0)
  srli  t2, t2, 11
  andi  t2, t2, 0x1f
  bnez  t2, fail                        // no drain timeout, no PERM, no UNREC

  RVTEST_PASS

fail:
  RVTEST_FAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

  .align 2
pass_flag:
  .word 0

RVTEST_DATA_END
