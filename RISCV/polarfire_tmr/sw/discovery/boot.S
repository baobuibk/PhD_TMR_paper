// SPDX-License-Identifier: Apache-2.0
.option norvc
.section .text.init
.globl _start
_start:
 .irp r,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
 addi x\r,zero,0
 .endr
 la t0,fail
 csrw mtvec,t0
 csrci mstatus,8
 li sp,0x9000ff00
 li s0,0x11000000
 li t0,0x30000
 sw t0,28(s0)
 li s0,0x10013000
 li t0,0x83
 sw t0,12(s0)
 li t0,108
 sw t0,0(s0)
 sw zero,4(s0)
 li t0,3
 sw t0,12(s0)
 li t0,6
 sw t0,8(s0)
 li s0,0x10040000
 li t0,127
 sw t0,0(s0)
 li t0,1
 sw t0,8(s0)
 li t0,0x55aa33cc
 csrw mscratch,t0
 csrr t1,mscratch
 bne t0,t1,fail
 li s0,0x90000100
 li t0,0x12340000
 li t1,16
1: sw t0,0(s0)
 sw zero,256(s0)
 lw t2,0(s0)
 bne t2,t0,fail
 addi s0,s0,4
 addi t0,t0,1
 addi t1,t1,-1
 bnez t1,1b
 li t0,0x10012034
 li t1,0x53414645
 sw t1,0(t0)
 li s0,0x10043000
 lw t0,0(s0)
 li t1,0x54444d31
 bne t0,t1,fail
 li t0,0x90000100
 sw t0,12(s0)
 li t0,0x90000200
 sw t0,16(s0)
 li t0,16
 sw t0,20(s0)
 fence iorw,iorw
 li t0,15
 sw t0,4(s0)
 li t2,200000
2: lw t0,8(s0)
 andi t1,t0,1
 beqz t1,3f
 addi t2,t2,-1
 bnez t2,2b
 j fail
3: li t1,2
 bne t0,t1,fail
 lw t0,28(s0)
 li t1,16
 bne t0,t1,fail
 fence iorw,iorw
 li s0,0x90000200
 li t0,0x12340000
 li t1,16
4: lw t2,0(s0)
 bne t2,t0,fail
 addi s0,s0,4
 addi t0,t0,1
 addi t1,t1,-1
 bnez t1,4b
 li s0,0x0c000040
 li t0,1
 sw t0,0(s0)
 li s0,0x0c002000
 li t0,0x10000
 sw t0,0(s0)
 li s0,0x0c200000
 sw zero,0(s0)
 li t2,10000
5: lw t0,4(s0)
 li t1,16
 beq t0,t1,6f
 addi t2,t2,-1
 bnez t2,5b
 j fail
6: li t0,0x10043008
 li t1,2
 sw t1,0(t0)
 li t0,16
 sw t0,4(s0)
 li s0,0x10040000
 li t0,3
 sw t0,8(s0)
 la s2,pass_text
 jal ra,print_string
heartbeat:
 csrr s3,mcycle
7: csrr t0,mcycle
 sub t0,t0,s3
 li t1,6250000
 bltu t0,t1,7b
 lw t0,8(s0)
 xori t0,t0,4
 sw t0,8(s0)
 j heartbeat
.balign 4
fail:
 li s0,0x10040000
 li t0,127
 sw t0,0(s0)
 li t0,64
 sw t0,8(s0)
 la s2,fail_text
 jal ra,print_string
8: j 8b
print_string:
 li t4,0x10013000
9: lbu a0,0(s2)
 beqz a0,11f
10: lw t2,20(t4)
 andi t2,t2,32
 beqz t2,10b
 sw a0,0(t4)
 addi s2,s2,1
 j 9b
11: ret
.section .rodata
pass_text: .asciz "TMR-DISCO PASS\r\n"
fail_text: .asciz "TMR-DISCO FAIL\r\n"
