
# See LICENSE for license details.

#*****************************************************************************
# add.S
#-----------------------------------------------------------------------------
#
# Test add instruction.
#

#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV64U
RVTEST_CODE_BEGIN

# Stack pointer is never initialized anywhere upstream of this point (not in
# RVTEST_CODE_BEGIN, not in the reset vector -- checked both). Hand-written
# .S riscv-tests essentially never use the stack, so this was never exposed
# before, but a compiled C function's prologue almost always allocates a
# stack frame immediately. Without this, `main`'s prologue (e.g.
# `addi sp,sp,-32; sw s0,28(sp)`) stores through garbage/uninitialized sp,
# which X-propagates and hangs the pipeline (`pc_vld` goes to X and PC never
# advances past the store) -- confirmed via simulation this session (traced
# PC/pc_vld directly: execution reached main() at 0x80002000 fine, then got
# permanently stuck at 0x80002002, the `sw s0,28(sp)` instruction).
# DTCM (0x9000_0000, 64KB per core/config.v's
# E203_CFG_DTCM_ADDR_BASE/E203_CFG_DTCM_ADDR_WIDTH) is a separate memory
# region from where the program itself is loaded (ITCM, 0x8000_0000), so
# placing the stack near the top of DTCM can't collide with program code or
# data. 16-byte aligned per the RISC-V calling convention.
# HMR/TMR: give every integer register a defined value before C code runs. A C
# interrupt handler saves registers that were never written; in lockstep such
# values are not guaranteed to agree between replicas, and in 4-state simulation
# their X propagates through the DTCM ECC and hangs the core. gp is already 0.
li x1, 0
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
li   sp, 0x9000fff0

call main
# TEST_PASSFAIL (bne x0,TESTNUM,pass; fail: RVTEST_FAIL; pass: RVTEST_PASS)
# assumes TESTNUM (gp) is already nonzero-and-meaningful by the time it runs --
# true for hand-written .S tests (each TEST_CASE sets gp before any possible
# failure branch), but main() here is compiled from plain C, which knows
# nothing about this convention and never touches gp. gp stays 0 from the
# reset vector's `li gp,0`, so TEST_PASSFAIL always fell into fail:, and
# RVTEST_FAIL's own `beqz TESTNUM,1b` self-loops forever on TESTNUM==0 --
# write_tohost is never reached and the simulation times out. Confirmed via
# actual disassembly + simulation this session (c_code-p-c_code hung at
# tb_top.v's 40M-cycle timeout).
#
# Fix: translate main()'s C return value (a0: 0=success, nonzero=failure)
# into TESTNUM ourselves, choosing FAIL/PASS explicitly -- not a blind
# `mv gp,a0` into TEST_PASSFAIL, which would be backwards: TEST_PASSFAIL's
# `bne x0,TESTNUM,pass` treats ANY nonzero TESTNUM as PASS, so a blindly
# copied nonzero (C failure) would route to PASS, and a0==0 (C success)
# would leave TESTNUM==0 and still hang in RVTEST_FAIL's self-loop.
#
# A named label (not a numeric local label like `1:`) for the skip-to-pass
# target: RVTEST_FAIL's own body contains its own internal numeric local
# label (its self-loop is `1: beqz TESTNUM,1b`), and GNU as resolves a
# forward numeric reference (`1f`) to the NEAREST matching `1:` textually
# after it -- which, with RVTEST_FAIL expanded in between, is RVTEST_FAIL's
# own internal label, not this one. `beqz gp, 1f` landed squarely inside
# RVTEST_FAIL's self-loop check instead of skipping past it, reproducing
# the exact same hang for a *passing* main() -- confirmed via disassembly
# (`beqz gp,1f` resolved to RVTEST_FAIL's `beqz TESTNUM,1b` address) before
# switching to this named label, which cannot collide.
mv   gp, a0
beqz gp, crt_main_pass
RVTEST_FAIL     # gp=a0 (nonzero) here, so RVTEST_FAIL's own beqz won't hang
crt_main_pass:
RVTEST_PASS

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

RVTEST_DATA_END
