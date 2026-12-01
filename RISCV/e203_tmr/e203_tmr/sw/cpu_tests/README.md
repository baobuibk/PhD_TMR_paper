# E203 directed CPU tests

These locally authored tests supplement the pinned upstream M/A/C instruction
tests. They use the existing E203 startup and PASS/FAIL protocol; `gp` records the
failing check number. They disable interrupts before the measured test body.

| Source | Coverage |
|---|---|
| `csr-rw.S` | Register/immediate CSR read, write, set, clear, zero-mask and rd=x0 behavior |
| `csr-id.S` | Configured RV32IMAC MISA and E203 identity CSRs |
| `csr-readonly.S` | Writing a read-only CSR must raise illegal instruction |
| `csr-unimplemented.S` | Reading the unimplemented CSR 0x7ff must raise illegal instruction |
| `traps.S` | Illegal instruction, M-mode ecall, ebreak; mcause/mepc/MIE and mret resume |
| `misaligned.S` | Unaligned DTCM word load/store traps, mcause/mepc/mtval |
| `counters.S` | E203 counterstop (0xbff), low/high read-write, progress and overflow carry |
| `csr-access.S` | Read-only zero-mask reads, illegal write intent with zero data, unknown and debug-only CSR traps |
| `compressed-hints.S` | C.LI/C.MV/C.ADD x0 HINTs, C.JR/C.JALR/C.EBREAK and neighboring reserved encodings |
| `pipeline.S` | DTCM store-load/load-use, dependent accumulation, taken branches and byte/halfword writes |

The read-only/unimplemented CSR checks are requirements tests, not exceptions
silently accepted by the suite. If the RTL does not enforce illegal CSR access,
these cases must remain FAIL and be reported as design gaps until the RTL is fixed. Do not change the
expected trap into a successful read/write merely to obtain a green regression.

Use `python3 sw/isa_tests/build_isa_tests.py --group cpu` and run group `cpu`
with `-images build/isa/images`. These tests do not claim exhaustive privileged,
bus-stall, interrupt or microarchitectural coverage.
