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
    li gp, 2
    li a0, 0x12345678
    li a1, -1
    // Literal 16-bit encodings make the HINT coverage independent of assembler aliases.
    .2byte 0x4001  // c.li x0,0
    .2byte 0x507d  // c.li x0,-1
    .2byte 0x802a  // c.mv x0,a0
    .2byte 0x902e  // c.add x0,a1
    bnez zero, fail
    li t0, 0x12345678
    bne a0, t0, fail
    li t0, -1
    bne a1, t0, fail
    // Neighboring valid control-flow encodings must retain their behavior.
    la t0, jr_target
    c.jr t0
    j fail
jr_target:
    la t0, jalr_target
    c.jalr t0
jalr_return:
    j jalr_done
jalr_target:
    la t0, jalr_return
    bne ra, t0, fail
    c.jr ra
jalr_done:
    li gp, 3
    li s4, 2
    la s5, fault_3
    la s6, resume_3
fault_3:
    .2byte 0x8002
    j fail
resume_3:
    li gp, 4
    li s4, 2
    la s5, fault_4
    la s6, resume_4
fault_4:
    .2byte 0x4002
    j fail
resume_4:
    li gp, 5
    li s4, 2
    la s5, fault_5
    la s6, resume_5
fault_5:
    .2byte 0x0000
    j fail
resume_5:
    li gp, 6
    li s4, 3
    la s5, fault_6
    la s6, resume_6
fault_6:
    .2byte 0x9002
    j fail
resume_6:
    li t0, 4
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
