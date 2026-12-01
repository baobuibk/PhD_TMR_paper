# ISA source provenance

The 39 `isa/rv32ui/*.S` wrappers and their 39 `isa/rv64ui/*.S` implementations,
plus 8 RV32M, 10 RV32A and 1 RV32C wrappers and their shared implementations,
are copied unchanged from https://github.com/riscv-software-src/riscv-tests at
commit `3df703cd52d5f0d8224e3c50bf03c6cb70efff98`.
`isa-source-manifest.json` records the SHA-256 of each imported file.
`LICENSE.upstream` preserves the upstream license; the existing `LICENSE` is retained.

The RV32 wrappers select RV32 mode and include the shared RV64-named files.
These are the sources for **new rebuilds**, not a verified reconstruction of the
unknown revision/toolchain behind the legacy images in `sw/images/`.

The E203-specific environment (`env/p/riscv_test.h`, `env/p/link.ld`) and scalar
macros (`isa/macros/scalar/test_macros.h`) remain the existing local versions.
The build uses RV32IMAC plus Zicsr/Zifencei and aliases the legacy CSR spelling
`mbadaddr` to CSR address `0x343` for modern assemblers. The alias is a build flag;
it does not alter the imported sources or the shared environment.
GNU build-id generation is disabled so that a toolchain-generated note cannot
precede the reset code. The builder requires `_start` to be `0x80000000`.

Run `python3 sw/isa_tests/build_isa_tests.py` from the project root with
`RISCV_PREFIX` set to your RISC-V bare-metal toolchain prefix. Generated ELFs,
logs, images and a toolchain/environment provenance manifest go into `build/isa/`.
Use `-images build/isa/images` with `scripts/sim/run_sim.tcl` to simulate them.
The default build group is `isa`; use `--group cpu` for M/A/C and the local
directed tests, or `--group all` to also build the integrated architectural tests.
