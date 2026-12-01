// E203 directed CPU regression. Self-checking; gp identifies a failing check.
#include "riscv_test.h"
#include "test_macros.h"
RVTEST_RV32U
RVTEST_CODE_BEGIN
    csrw mie, zero
    csrci mstatus, 8
    csrr s0, mtvec
    la t0, cpu_trap_handler
    csrw mtvec, t0
    li s8, 0
    li gp, 2
    li s4, 2
    la s5, fault_illegal
    la s6, after_illegal
fault_illegal:
    .word 0xffffffff
    j fail
after_illegal:
    li gp, 3
    li s4, 11
    la s5, fault_ecall
    la s6, after_ecall
fault_ecall:
    ecall
    j fail
after_ecall:
    li gp, 4
    li s4, 3
    la s5, fault_ebreak
    la s6, after_ebreak
fault_ebreak:
    ebreak
    j fail
after_ebreak:
    li t0, 3
    bne s8, t0, fail
    j success
.balign 4
cpu_trap_handler:
    csrr t0, mcause
    bne t0, s4, fail
    csrr t0, mepc
    bne t0, s5, fail
    csrr s9, mtval
    csrr t0, mstatus
    andi t0, t0, 8
    bnez t0, fail
    addi s8, s8, 1
    csrw mepc, s6
    mret
success:
    csrw mtvec, s0
    RVTEST_PASS
fail:
    csrw mtvec, s0
    RVTEST_FAIL
RVTEST_CODE_END
.data
RVTEST_DATA_BEGIN
.word 0
RVTEST_DATA_END
