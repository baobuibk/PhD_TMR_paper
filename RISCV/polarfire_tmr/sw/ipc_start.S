/* HMR/TMR F-8: deterministic entry, retained TCM is explicitly initialized. */
.section .text.init
.globl _start
_start:
 .option push
 .option norelax
 .irp n,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
 li x\n,0
 .endr
 li sp,0x9000fff0
 la t0,trap
 csrw mtvec,t0
 csrw mie,zero
 csrci mstatus,8
 /* Retained boot counter and visible laboratory markers. */
 li t0,0x90000000
 lw s8,0(t0)
 addi s8,s8,1
 sw s8,0(t0)
 li s9,0x1234
 li s10,0
 li s5,0x55aa
 li s6,0
 call main
trap:
 j trap
 .option pop
