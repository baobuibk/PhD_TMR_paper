// E203 directed CPU regression. Self-checking; gp identifies a failing check.
#include "riscv_test.h"
#include "test_macros.h"
RVTEST_RV32U
RVTEST_CODE_BEGIN
    csrw mie, zero
    csrci mstatus, 8
    // DTCM store->load, load-use, ALU dependency and taken branches.
    li s0, 0x90000100
    li t0, 1
    li t1, 100
    li t2, 0
1:  sw t0, 0(s0)
    lw t3, 0(s0)
    add t2, t2, t3
    addi t0, t0, 1
    addi t1, t1, -1
    bnez t1, 1b
    TEST_CASE(2, t2, 5050, nop)
    li t0, 0xabcdef12
    sw t0, 4(s0)
    TEST_CASE(3, t1, 0xef, lbu t1, 5(s0))
    li t0, 0x5678
    sh t0, 6(s0)
    TEST_CASE(4, t1, 0x5678ef12, lw t1, 4(s0))

    TEST_PASSFAIL
RVTEST_CODE_END
.data
RVTEST_DATA_BEGIN
.balign 4
cpu_data: .word 0x12345678, 0, 0, 0
RVTEST_DATA_END
