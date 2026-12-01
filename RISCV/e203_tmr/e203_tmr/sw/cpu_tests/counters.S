// E203 directed CPU regression. Self-checking; gp identifies a failing check.
#include "riscv_test.h"
#include "test_macros.h"
RVTEST_RV32U
RVTEST_CODE_BEGIN
    csrw mie, zero
    csrci mstatus, 8
    // E203 counterstop CSR 0xbff: bit 0 cycle, bit 2 instret.
    csrr s0, 0xbff
    li t0, 5
    csrw 0xbff, t0
    li t0, 0x12345678
    csrw mcycle, t0
    csrw minstret, t0
    li t0, 0x42
    csrw mcycleh, t0
    csrw minstreth, t0
    TEST_CASE(2, t1, 0x12345678, csrr t1, mcycle)
    TEST_CASE(3, t1, 0x12345678, csrr t1, minstret)
    TEST_CASE(4, t1, 0x42, csrr t1, mcycleh)
    TEST_CASE(5, t1, 0x42, csrr t1, minstreth)
    // Enable and require progress without assuming a fixed CPI.
    csrw 0xbff, zero
    csrr s1, mcycle
    csrr s2, minstret
    .rept 16
      addi t0, t0, 1
    .endr
    csrr t1, mcycle
    csrr t2, minstret
    li gp, 6
    bleu t1, s1, fail
    li gp, 7
    bleu t2, s2, fail
    // Exercise carry into both high halves.
    li t0, 5
    csrw 0xbff, t0
    csrw mcycleh, zero
    csrw minstreth, zero
    li t0, -8
    csrw mcycle, t0
    csrw minstret, t0
    csrw 0xbff, zero
    .rept 32
      addi t0, t0, 1
    .endr
    TEST_CASE(8, t1, 1, csrr t1, mcycleh)
    TEST_CASE(9, t1, 1, csrr t1, minstreth)
    csrw 0xbff, s0

    TEST_PASSFAIL
RVTEST_CODE_END
.data
RVTEST_DATA_BEGIN
.balign 4
cpu_data: .word 0x12345678, 0, 0, 0
RVTEST_DATA_END
