// F-2 follow-up: integer PI control, 32 sensor samples, actual GPIO commands.
// x21/s5 is the persistent setpoint; x23/s7 is the main heartbeat.
// Independent host oracle checks every command, CSR echo, weighted checksum.
// Synthetic temperature units are 0.1 C; this is not a flight control model.
  .option norvc
  .section .text.init
  .globl _start
_start:
  .irp r,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    addi x\r, zero, 0
  .endr
  li sp, 0x9000ff00
  csrci mstatus, 8
  li t0, 0x90000000
  lw s8, 0(t0)
  addi s8, s8, 1
  sw s8, 0(t0)
  sw zero, 0x200(t0)
  sw zero, 0x204(t0)
  la t1, critical_handler
  csrw mtvec, t1
  li t1, 0x55aa33cc
  csrw mscratch, t1
  li s5, 220
  li t0, 0x10012000
#ifdef RCV_IMMEDIATE
  // Defer-benefit control: RCV_EN only (RCV_MODE=0) restores in hardware at once.
  li t1, 1
#else
  li t1, 7
#endif
  sw t1, 0(t0)
  li t1, 30000
  sw t1, 0x14(t0)
  li t0, 0x0c000000
  li t1, 1
  sw t1, 60(t0)
  li t1, 3
  sw t1, 64(t0)
  li t0, 0x0c002000
  li t1, 0x18000
  sw t1, 0(t0)
  li t0, 0x0c200000
  sw zero, 0(t0)
  li t0, 0x10040000
  li t1, 255
  sw t1, 4(t0)
  li t1, 1
  sw t1, 8(t0)
  // Qualified reboot ACK follows a RAM/CSR check, never just a delay.
  li t0, 0x90000010
  li t1, 0xa55a5aa5
  sw t1, 0(t0)
  lw t2, 0(t0)
  bne t1, t2, boot_failed
  csrr t1, mscratch
  li t2, 0x55aa33cc
  bne t1, t2, boot_failed
  li t0, 0x10012034
  li t1, 0x53414645
  sw t1, 0(t0)
  li s9, 0x1234
  li t0, 0x800
  csrs mie, t0
  csrsi mstatus, 8
main_loop:
  addi s7, s7, 1
  j main_loop
boot_failed:
  j boot_failed

  .balign 4
critical_handler:
  li t0, 0x0c200004
  lw t1, 0(t0)
  li t2, 16
  bne t1, t2, complete_irq
  li s10, 1
  li s0, 0
  li s1, 0
  li s2, 0
  li s3, 0
control_sample:
  addi t2, s3, 180
  sub t2, s5, t2
  add s2, s2, t2
  li t3, 128
  ble s2, t3, 1f
  mv s2, t3
1:li t3, -128
  bge s2, t3, 2f
  mv s2, t3
2:slli t3, t2, 1
  add t3, t3, t2
  add s4, t3, s2
  bgez s4, 3f
  li s4, 0
3:li t3, 255
  ble s4, t3, 4f
  mv s4, t3
4:li t3, 0x10040000
  sw s4, 8(t3)
  slli t3, s0, 2
  li t4, 0x90000100
  add t4, t4, t3
  sw s4, 0(t4)
#ifdef CONTROL_LATENT
  li s6, 0x55aa33cc
#else
  csrr s6, mscratch
#endif
  li t4, 0x90000300
  add t4, t4, t3
  sw s6, 0(t4)
  addi t3, s0, 1
  mul t4, t3, s4
  add s1, s1, t4
  addi s3, s3, 7
  li t3, 50
  blt s3, t3, 5f
  addi s3, s3, -50
5:addi s0, s0, 1
  li t3, 32
  blt s0, t3, control_sample
  li t3, 0x90000200
  sw s1, 0(t3)
  li t4, 1
  sw t4, 4(t3)
  li s11, 1
  li s10, 0
complete_irq:
  li t0, 0x0c200004
  sw t1, 0(t0)
  mret
