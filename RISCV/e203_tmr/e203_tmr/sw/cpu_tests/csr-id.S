// E203 directed CPU regression. Self-checking; gp identifies a failing check.
#include "riscv_test.h"
#include "test_macros.h"
RVTEST_RV32U
RVTEST_CODE_BEGIN
    csrw mie, zero
    csrci mstatus, 8
#ifdef __riscv_atomic
    TEST_CASE(2, t1, 0x40001105, csrr t1, misa)
#else
    TEST_CASE(2, t1, 0x40001104, csrr t1, misa)
#endif
    TEST_CASE(3, t1, 0x536, csrr t1, mvendorid)
    TEST_CASE(4, t1, 0xe203, csrr t1, marchid)
    TEST_CASE(5, t1, 1, csrr t1, mimpid)
    TEST_CASE(6, t1, 0, csrr t1, mhartid)

    TEST_PASSFAIL
RVTEST_CODE_END
.data
RVTEST_DATA_BEGIN
.balign 4
cpu_data: .word 0x12345678, 0, 0, 0
RVTEST_DATA_END
