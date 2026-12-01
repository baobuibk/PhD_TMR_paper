// HMR/TMR: regression for architectural CSR / compressed decode fixes.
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
    // Zero register/immediate masks must read a read-only CSR without trapping.
    li gp, 2
    li t2, 0x536
    csrrs t1, mvendorid, zero
    bne t1, t2, fail
    csrrc t1, mvendorid, zero
    bne t1, t2, fail
    csrrsi t1, mvendorid, 0
    bne t1, t2, fail
    csrrci t1, mvendorid, 0
    bne t1, t2, fail
    // A nonzero register index still attempts a write when its VALUE is zero.
    li a0, 0
    li gp, 3
    li s4, 2
    la s5, fault_3
    la s6, resume_3
fault_3:
    csrrw zero, mvendorid, zero
    j fail
resume_3:
    li gp, 4
    li s4, 2
    la s5, fault_4
    la s6, resume_4
fault_4:
    csrrs zero, mvendorid, a0
    j fail
resume_4:
    li gp, 5
    li s4, 2
    la s5, fault_5
    la s6, resume_5
fault_5:
    csrrc zero, marchid, a0
    j fail
resume_5:
    li gp, 6
    li s4, 2
    la s5, fault_6
    la s6, resume_6
fault_6:
    csrrwi zero, mimpid, 0
    j fail
resume_6:
    li gp, 7
    li s4, 2
    la s5, fault_7
    la s6, resume_7
fault_7:
    csrrsi zero, mhartid, 1
    j fail
resume_7:
    li gp, 8
    li s4, 2
    la s5, fault_8
    la s6, resume_8
fault_8:
    csrrci zero, mvendorid, 1
    j fail
resume_8:
    li gp, 9
    li s4, 2
    la s5, fault_9
    la s6, resume_9
fault_9:
    csrrw zero, 0x7ff, zero
    j fail
resume_9:
    li gp, 10
    li s4, 2
    la s5, fault_10
    la s6, resume_10
fault_10:
    csrrs zero, 0x7ff, zero
    j fail
resume_10:
    li gp, 11
    li s4, 2
    la s5, fault_11
    la s6, resume_11
fault_11:
    csrr t1, 0x7b0
    j fail
resume_11:
    li gp, 12
    li s4, 2
    la s5, fault_12
    la s6, resume_12
fault_12:
    csrrw zero, 0x7b1, zero
    j fail
resume_12:
    li gp, 13
    li s4, 2
    la s5, fault_13
    la s6, resume_13
fault_13:
    csrr t1, 0x7b2
    j fail
resume_13:
    li t0, 11
    bne s8, t0, fail
    j success
.balign 4
cpu_trap_handler:
    csrr t0, mcause
    bne t0, s4, fail
    csrr t0, mepc
    bne t0, s5, fail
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
