# Architectural test provenance and scope

Sources, reference signatures, `arch_test.h` and `encoding.h` are copied unchanged
from https://github.com/riscv/riscv-arch-test, tag **2.0**, commit
`ff9358edda915263426801f485b5be24f788862c`. `source-manifest.json` records hashes,
test mappings, integration status and exclusion reasons. Licenses are preserved
in `COPYING.BSD`, `COPYING.CC` and the source headers.

This is an integration of the legacy signature-based test suite, **not ACT4
certification**. Version 2.0 includes immutable reference outputs that can be
compared without deriving expected values from the DUT. No reference is generated
from an E203 simulation or adjusted to make it pass.

Imported: 38 I, 8 M, 27 C, 1 Zifencei, 2 machine exception tests (76 total).
Enabled: 30 I, 8 M, 27 C, 1 Zifencei, 2 machine exception tests (68 total).
The six I branch tests and `jal-01` exceed the current 64 KiB ITCM when linked
unchanged with the target checker/reference. `jalr-01` contains `la x0,5b`,
rejected by the GCC 13 assembler. These 8 tests are retained as source with explicit
exclusions and commented case entries; they are not counted as passing.
Branch/jump directed tests from riscv-tests remain in the original ISA group.

The E203 model adapter, linker script and self-checking completion code are in
`../arch_tests/`. The signature region uses 16-byte alignment at both ends, matching
the upstream target convention, including padding words. Machine interrupts are
disabled for this deterministic suite. The upstream machine trap routine is
enabled only for ecall/ebreak. Non-C suites are compiled without automatic
instruction compression, preserving the four-byte instructions expected by
the upstream trap routine and self-modifying-code test. Unexpected traps outside that routine fail the test.

Build with `python3 sw/isa_tests/build_isa_tests.py --group arch`. The builder
verifies input hashes, boot address, signature length and ITCM capacity. It emits
`.signature` address bounds and `.reference` alongside each image and `.tohost`.
At completion, the testbench dumps all three ITCM signature copies. The runner
uses `scripts/sim/check_signature.py` to compare every word against the upstream
reference; X/Z, missing/truncated output and any copy mismatch are failures.
