// Compare every output word against the pinned upstream reference signature.
// s0/s1/s2/s3 expose mismatch index, actual, expected and word count in waves.
.section .text.arch_check,"ax",@progbits
.balign 4
.global arch_check_signature, arch_unexpected_trap, write_tohost
arch_check_signature:
    csrw mie, zero
    csrci mstatus, 8
    la t0, arch_unexpected_trap
    csrw mtvec, t0
    la t0, begin_signature
    la t1, end_signature
    la t2, expected_signature
    la t3, expected_signature_end
    sub s3, t1, t0
    sub t4, t3, t2
    li gp, 5
    bne s3, t4, write_tohost
    srli s3, s3, 2
    li s0, 0
1:
    beq t0, t1, 2f
    lw s1, 0(t0)
    lw s2, 0(t2)
    bne s1, s2, 3f
    addi s0, s0, 1
    addi t0, t0, 4
    addi t2, t2, 4
    j 1b
2:
    li gp, 1
    j write_tohost
3:
    addi gp, s0, 1
    slli gp, gp, 1
    ori gp, gp, 1
    j write_tohost
.balign 4
arch_unexpected_trap:
    csrr s0, mcause
    csrr s1, mepc
    csrr s2, mtval
    li gp, 0x7fffffff
write_tohost:
    j write_tohost
