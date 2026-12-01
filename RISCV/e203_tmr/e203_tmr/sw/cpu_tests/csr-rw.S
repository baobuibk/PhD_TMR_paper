// E203 directed CPU regression. Self-checking; gp identifies a failing check.
#include "riscv_test.h"
#include "test_macros.h"
RVTEST_RV32U
RVTEST_CODE_BEGIN
    csrw mie, zero
    csrci mstatus, 8
    csrr s0, mscratch
    li t0, 0x12345678
    csrw mscratch, t0
    TEST_CASE(2, t1, 0x12345678, csrr t1, mscratch)
    li t0, 0x55
    TEST_CASE(3, t1, 0x12345678, csrrw t1, mscratch, t0)
    TEST_CASE(4, t1, 0x55, csrrs t1, mscratch, zero)
    li t0, 0xaa
    TEST_CASE(5, t1, 0x55, csrrs t1, mscratch, t0)
    TEST_CASE(6, t1, 0xff, csrrc t1, mscratch, t0)
    TEST_CASE(7, t1, 0x55, csrrwi t1, mscratch, 3)
    TEST_CASE(8, t1, 3, csrrsi t1, mscratch, 4)
    TEST_CASE(9, t1, 7, csrrci t1, mscratch, 2)
    TEST_CASE(10, t1, 5, csrrsi t1, mscratch, 0)
    TEST_CASE(11, t1, 5, csrrci t1, mscratch, 0)
    li t0, 0x89abcdef
    csrrw zero, mscratch, t0
    TEST_CASE(12, t1, 0x89abcdef, csrr t1, mscratch)
    csrw mscratch, s0

    TEST_PASSFAIL
RVTEST_CODE_END
.data
RVTEST_DATA_BEGIN
.balign 4
cpu_data: .word 0x12345678, 0, 0, 0
RVTEST_DATA_END
