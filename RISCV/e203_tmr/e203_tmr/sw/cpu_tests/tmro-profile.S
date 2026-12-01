// TMR-oriented V1 profile: reject all eleven RV32A operations, all aq/rl modes.
// Raw encodings deliberately exercise the decoder even with -march=rv32imc.
#include "riscv_test.h"
RVTEST_RV32U
RVTEST_CODE_BEGIN
  .option norvc
  csrw mie, zero
  csrci mstatus, 8
  csrr s5, mtvec
  la t0, profile_trap
  csrw mtvec, t0
  csrw mscratch, zero
  csrr t0, misa
  li t1, 0x1105
  and t0, t0, t1
  li t1, 0x1104
  bne t0, t1, profile_fail
  li s0, 0x90000400
  li s1, 0x12345678
  sw s1, 0(s0)
  li a0, 0x76543210
  la s2, atomic_begin
  j atomic_begin
.balign 4
atomic_begin:
  .word 0x1004252f // lr.w aqrl=0, rd=a0, base=s0
  .word 0x1204252f // lr.w aqrl=1, rd=a0, base=s0
  .word 0x1404252f // lr.w aqrl=2, rd=a0, base=s0
  .word 0x1604252f // lr.w aqrl=3, rd=a0, base=s0
  .word 0x1894252f // sc.w aqrl=0, rd=a0, base=s0
  .word 0x1a94252f // sc.w aqrl=1, rd=a0, base=s0
  .word 0x1c94252f // sc.w aqrl=2, rd=a0, base=s0
  .word 0x1e94252f // sc.w aqrl=3, rd=a0, base=s0
  .word 0x0894252f // amoswap.w aqrl=0, rd=a0, base=s0
  .word 0x0a94252f // amoswap.w aqrl=1, rd=a0, base=s0
  .word 0x0c94252f // amoswap.w aqrl=2, rd=a0, base=s0
  .word 0x0e94252f // amoswap.w aqrl=3, rd=a0, base=s0
  .word 0x0094252f // amoadd.w aqrl=0, rd=a0, base=s0
  .word 0x0294252f // amoadd.w aqrl=1, rd=a0, base=s0
  .word 0x0494252f // amoadd.w aqrl=2, rd=a0, base=s0
  .word 0x0694252f // amoadd.w aqrl=3, rd=a0, base=s0
  .word 0x2094252f // amoxor.w aqrl=0, rd=a0, base=s0
  .word 0x2294252f // amoxor.w aqrl=1, rd=a0, base=s0
  .word 0x2494252f // amoxor.w aqrl=2, rd=a0, base=s0
  .word 0x2694252f // amoxor.w aqrl=3, rd=a0, base=s0
  .word 0x6094252f // amoand.w aqrl=0, rd=a0, base=s0
  .word 0x6294252f // amoand.w aqrl=1, rd=a0, base=s0
  .word 0x6494252f // amoand.w aqrl=2, rd=a0, base=s0
  .word 0x6694252f // amoand.w aqrl=3, rd=a0, base=s0
  .word 0x4094252f // amoor.w aqrl=0, rd=a0, base=s0
  .word 0x4294252f // amoor.w aqrl=1, rd=a0, base=s0
  .word 0x4494252f // amoor.w aqrl=2, rd=a0, base=s0
  .word 0x4694252f // amoor.w aqrl=3, rd=a0, base=s0
  .word 0x8094252f // amomin.w aqrl=0, rd=a0, base=s0
  .word 0x8294252f // amomin.w aqrl=1, rd=a0, base=s0
  .word 0x8494252f // amomin.w aqrl=2, rd=a0, base=s0
  .word 0x8694252f // amomin.w aqrl=3, rd=a0, base=s0
  .word 0xa094252f // amomax.w aqrl=0, rd=a0, base=s0
  .word 0xa294252f // amomax.w aqrl=1, rd=a0, base=s0
  .word 0xa494252f // amomax.w aqrl=2, rd=a0, base=s0
  .word 0xa694252f // amomax.w aqrl=3, rd=a0, base=s0
  .word 0xc094252f // amominu.w aqrl=0, rd=a0, base=s0
  .word 0xc294252f // amominu.w aqrl=1, rd=a0, base=s0
  .word 0xc494252f // amominu.w aqrl=2, rd=a0, base=s0
  .word 0xc694252f // amominu.w aqrl=3, rd=a0, base=s0
  .word 0xe094252f // amomaxu.w aqrl=0, rd=a0, base=s0
  .word 0xe294252f // amomaxu.w aqrl=1, rd=a0, base=s0
  .word 0xe494252f // amomaxu.w aqrl=2, rd=a0, base=s0
  .word 0xe694252f // amomaxu.w aqrl=3, rd=a0, base=s0
atomic_end:
  csrr t0, mscratch
  li t1, 44
  bne t0, t1, profile_fail
  li t1, 0x76543210
  bne a0, t1, profile_fail
  lw t0, 0(s0)
  bne t0, s1, profile_fail
  csrw mtvec, s5
  RVTEST_PASS
profile_trap:
  csrr t0, mcause
  li t1, 2
  bne t0, t1, profile_fail
  csrr t0, mepc
  bne t0, s2, profile_fail
  addi s2, s2, 4
  csrw mepc, s2
  csrr t0, mscratch
  addi t0, t0, 1
  csrw mscratch, t0
  mret
profile_fail:
  csrw mtvec, s5
  RVTEST_FAIL
RVTEST_CODE_END
RVTEST_DATA_BEGIN
RVTEST_DATA_END
