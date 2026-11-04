# Repository Guidelines

## Project Structure & Module Organization

This workspace is a research archive; the active hardware project is `RISCV/e203_tmr/e203_tmr/`. Its Verilog/SystemVerilog design is in `rtl/` (organized by core, subsystem, peripherals, and redundancy logic); simulation testbench and fault-injection helpers are in `tb/`; regression cases are listed in `sim/cases.txt`; firmware and prebuilt simulation images are in `sw/`; file lists are in `filelist/`; Vivado and simulation Tcl scripts are in `scripts/`; design documentation is in `doc/`. `build/` contains generated outputs and is ignored. Run project commands from the nested project root, not the archive root.

## Build, Test, and Development Commands

The simulation flow requires Vivado and `XILINX_VIVADO` to point to its installation. From `RISCV/e203_tmr/e203_tmr/`:

- `vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl -tclargs -group all` runs the ISA, fault-injection, and SPI regression groups.
- Replace `all` with `isa`, `fi`, or `spi` to run one group; add `-only "rf-c1"` (or a tag glob) to select cases.
- `vivado -mode batch -source scripts/vivado/create_project.tcl` creates/opens the synthesis project flow.
- In Git Bash, `sw/fi_tests/build_fi_tests.sh` or `sw/spi_loader/build_spi_loader.sh` builds firmware images; these require a RISC-V GCC toolchain.

Regression summaries and logs are written under `build/sim/`.

## Coding Style & Naming Conventions

Follow nearby Verilog/SystemVerilog style and preserve existing module/file naming. Use descriptive lower-case names with underscores for new files and test tags. Keep changes to the stock E203 RTL clearly marked with HMR/TMR comments. Consult `doc/e203_tmr_spec.md` for design requirements and referenced `K-nn`/`F-n` issue or feature IDs. Add every new RTL source to the appropriate `filelist/` file; these lists drive both simulation and Vivado.

## Testing Guidelines

Add regression entries to `sim/cases.txt` using `group|tag|image|plusargs`, and provide the referenced image in `sw/images/`. A case passes when its log contains `TEST_PASS` and no `TEST_FAIL`; inspect `[FI-RESULT]` details for fault-injection runs. Run the relevant group after RTL or testbench changes.

## Commits and Pull Requests

The available checkout has no Git history at the workspace root, so project-specific commit conventions cannot be confirmed. Use short imperative commit subjects (for example, `Fix TCM scrubber retry`) and keep changes focused. Pull requests should describe the design impact, list validation commands and results, link relevant spec issue IDs, and include waveforms or screenshots when they clarify hardware behavior.

## Configuration and Generated Files

Set `XILINX_VIVADO` before simulation. Build scripts may accept `RISCV_PREFIX` to select the cross-compiler prefix. Keep generated simulation, Vivado, and firmware build outputs in their designated `build/` locations; do not commit transient logs or waveforms.
