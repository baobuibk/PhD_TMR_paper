// E203 target adapter for pinned riscv-arch-test 2.0 (not ACT4 certification).
#ifndef E203_ARCH_MODEL_TEST_H
#define E203_ARCH_MODEL_TEST_H
// Interrupts remain disabled; the testbench's GPIO stimulus is not armed.
#define RVMODEL_BOOT \
    csrw mie, zero; \
    csrci mstatus, 8; \
    la t0, arch_unexpected_trap; \
    csrw mtvec, t0;
#define RVMODEL_HALT j arch_check_signature;
#define RVMODEL_DATA_BEGIN \
    .pushsection .signature,"aw",@progbits; \
    .balign 16; .global begin_signature; begin_signature:
#define RVMODEL_DATA_END \
    .balign 16; .global end_signature; end_signature:; .popsection;
// IO assertions are optional diagnostics. The complete upstream reference
// signature is the oracle; no values are learned from the DUT.
#define RVMODEL_IO_INIT
#define RVMODEL_IO_WRITE_STR(_R, _S)
#define RVMODEL_IO_ASSERT_GPR_EQ(_S, _R, _I)
#define RVMODEL_IO_ASSERT_SFPR_EQ(_S, _R, _I)
#define RVMODEL_IO_ASSERT_DFPR_EQ(_S, _R, _I)
#define RVMODEL_SET_MSW_INT
#define RVMODEL_CLEAR_MSW_INT
#define RVMODEL_CLEAR_MTIMER_INT
#define RVMODEL_CLEAR_MEXT_INT
#endif
