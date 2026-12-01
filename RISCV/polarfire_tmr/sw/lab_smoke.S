.section .text.init
.globl _start
_start:
 .irp n,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
 li x\n,0
 .endr
 li s5,0x55aa
 li s8,1
 li s9,0x1234
 li s10,1
loop:
 addi s6,s5,0
 addi t0,t0,1
 j loop
