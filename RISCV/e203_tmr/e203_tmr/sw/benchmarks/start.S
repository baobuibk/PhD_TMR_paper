// HMR/TMR G5: identical minimal boot for single-core and TMR.
.section .text.init,"ax"
.global _start
_start:
    csrw mie, zero
    csrci mstatus, 8
    // HMR/TMR MC: deterministic startup before C saves callee-saved GPRs
    // to ECC-protected stack memory; no unknown-value codewords.
    li x1, 0
    li x2, 0
    li x3, 0
    li x4, 0
    li x5, 0
    li x6, 0
    li x7, 0
    li x8, 0
    li x9, 0
    li x10, 0
    li x11, 0
    li x12, 0
    li x13, 0
    li x14, 0
    li x15, 0
    li x16, 0
    li x17, 0
    li x18, 0
    li x19, 0
    li x20, 0
    li x21, 0
    li x22, 0
    li x23, 0
    li x24, 0
    li x25, 0
    li x26, 0
    li x27, 0
    li x28, 0
    li x29, 0
    li x30, 0
    li x31, 0
    csrw mscratch, zero
    la sp, _stack_top
    la t0, trap_entry
    csrw mtvec, t0
    li t0, 3
    csrw 0xbfe, t0
    csrw 0xbff, zero
    call main
    li gp, 1
    beqz a0, write_tohost
    li gp, 3
.global write_tohost
write_tohost:
    j write_tohost
.balign 4
trap_entry:
#ifdef TRAP_MINIMAL
    // Experiment: recovery-claim handler that preserves only the registers it uses.
    addi sp, sp, -16
    sw t0, 0(sp)
    sw t1, 4(sp)
    sw t2, 8(sp)
    sw t3, 12(sp)
#else
    addi sp, sp, -128
    sw ra, 0(sp)
    sw t0, 4(sp)
    sw t1, 8(sp)
    sw t2, 12(sp)
    sw a0, 16(sp)
    sw a1, 20(sp)
    sw a2, 24(sp)
    sw a3, 28(sp)
    sw a4, 32(sp)
    sw a5, 36(sp)
    sw a6, 40(sp)
    sw a7, 44(sp)
    sw t3, 48(sp)
    sw t4, 52(sp)
    sw t5, 56(sp)
    sw t6, 60(sp)
#endif
    csrr t0, mcause
    li t1, 0x8000000b
    bne t0, t1, bad_trap
    li t0, 0x0c200004
    lw t1, 0(t0)
#if defined(TRAP_CLEAR_PEND)
    // Experiment: drop the level request (HMR_STATUS.IRQ_PEND W1C) before PLIC complete.
    li t2, 0x10012008
    li t3, 0x200
    sw t3, 0(t2)
#elif defined(TRAP_HOLD_COMPLETE)
    // Experiment: complete only after recovery has finished (RECOVER_EN/IRQ_PEND low).
    li t2, 0x10012008
1:  lw t3, 0(t2)
    andi t3, t3, 0x300
    bnez t3, 1b
#endif
    sw t1, 0(t0)
#ifdef TRAP_MINIMAL
    lw t0, 0(sp)
    lw t1, 4(sp)
    lw t2, 8(sp)
    lw t3, 12(sp)
    addi sp, sp, 16
#else
    lw ra, 0(sp)
    lw t0, 4(sp)
    lw t1, 8(sp)
    lw t2, 12(sp)
    lw a0, 16(sp)
    lw a1, 20(sp)
    lw a2, 24(sp)
    lw a3, 28(sp)
    lw a4, 32(sp)
    lw a5, 36(sp)
    lw a6, 40(sp)
    lw a7, 44(sp)
    lw t3, 48(sp)
    lw t4, 52(sp)
    lw t5, 56(sp)
    lw t6, 60(sp)
    addi sp, sp, 128
#endif
    mret
bad_trap:
    li gp, 7
    j write_tohost
.section .text,"ax"
.global bench_begin, bench_end, frame_begin, frame_end
bench_begin: nop
    ret
bench_end: nop
    ret
frame_begin: nop
    ret
frame_end: nop
    ret
