# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A fault-tolerant SoC built from the Hummingbird v2 **E203** RISC-V core (RV32IMAC): three cores run in lockstep, their outputs are majority-voted, and after a mismatch the architectural state (PC, RF, CSRs) of all three cores is restored from a protected (itself triplicated) shadow copy. ITCM and DTCM are also triplicated with a memory voter and an ITCM scrubber. Target: Genesys2 (Kintex-7, `xc7k325tffg900-2`) at 50 MHz. Fault model: a single SEU at a time.

The authoritative design document is `doc/e203_tmr_spec.md` (register maps, recovery sequence, known issues `K-nn`, features `F-n`, firmware rules). RTL comments reference those `K-nn` / `F-n` IDs — look them up in the spec before changing the related logic.

**Path mismatch:** the spec and the `sw/*/build_*.sh` headers refer to an older layout (`01_rtl/src/` → `rtl/`, `02_tb/tests/` → `tb/`, `02_tb/sw/` → `sw/`, `03_sim/` → `scripts/sim` + `sim/`, `04_synth/` → `scripts/vivado` + `constraints/`). Scripts named in the spec (`run_fi_suite.sh`, `run_xsim.sh`, `synth_ooc.tcl`, VCS Makefile, …) are not in this tree; use the Tcl flow below.

## Commands

All flows use Vivado (xvlog/xelab/xsim, needs `XILINX_VIVADO` set). Run from the repo root.

```sh
# Full regression (isa + fi + spi groups), summary in build/sim/summary_<ts>.txt, logs in build/sim/logs/
vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl -tclargs -group all

# One group, or selected cases by tag glob (tags are column 2 of sim/cases.txt)
vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl -tclargs -group fi
vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl -tclargs -only rf-c1 "csr-*"

# Options: -seed <n>   -dump none|probes|all (writes build/sim/waves/*.wdb)   -gui <tag> (opens xsim with scripts/vivado/wave_debug.tcl)

# Vivado project (synthesis top default e203_cpu_top, OOC, FPGA_SOURCE, 50 MHz) in build/vivado/
vivado -mode batch -source scripts/vivado/create_project.tcl [-tclargs <synth_top>]
# In the project Tcl console: tmr_cases ?pattern?, tmr_case <tag> ?seed?, tmr_dump all|probes|vcd, tmr_run_mode all|<time>, tmr_run
```

Pass criterion: log contains `TEST_PASS` and no `TEST_FAIL`; FI cases also print an `[FI-RESULT] ... reason=` line. Baseline: 39 isa / 66 fi / 6 spi, all PASS.

Firmware (Git Bash; needs a `riscv64-unknown-elf-` GCC, override with `RISCV_PREFIX=`): `sw/fi_tests/build_fi_tests.sh`, `sw/spi_loader/build_spi_loader.sh`. Both write into `sw/images/` (`<name>.riscv.verilog`, `.dump`, and `<name>.tohost` = the end-of-test PC passed as `+TOHOST_PC`). Prebuilt images are already in `sw/images/`.

## Build inputs

- `filelist/rtl.f`, `filelist/rtl_headers.f`, `filelist/tb.f` are the single source of truth for both sim and Vivado scripts. **Add new RTL files there** (with `+incdir+` lines as needed). `.sv` files are compiled with `-sv`; `.v` separately.
- Sim always defines `DISABLE_SV_ASSERTION`; the `spi` group additionally defines `SPI_LOAD` (separate snapshot: CPU boots from an SPI flash model and a loader copies the image into ITCM). Synthesis defines `FPGA_SOURCE`.
- `sim/cases.txt`: one case per line, `group|tag|image|plusargs`. The runner adds `+TESTCASE`, `+SEED`, `+TOHOST_PC`, and `+SPI_LOADER` for spi. Add a test by adding a line here (and an image in `sw/images/`).
- `build/` is generated and git-ignored.

## Architecture

```
e203_soc_top → e203_subsys_top → e203_subsys_main
  ├─ e203_subsys_perips   HMR APB slave at 0x1001_2000 (reuses GPIOA's APB bridge)
  ├─ e203_subsys_plic     source 15 = hmr_irq (core error), source 14 = hmr_mem_irq (TCM error)
  └─ e203_cpu_top         3 × e203_srams (ITCM/DTCM RAM copies)
     └─ e203_cpu_triple   (rtl/redundancy_cell/, drop-in replacement for e203_cpu)
        ├─ single reset/clock ctrl, IRQ sync
        ├─ gen_cores[0..2] e203_core (modified, DONT_TOUCH)
        ├─ triple_unit: voter_logic (bitwise_TMR_voter groups) + csr_triple_controller
        │               (HMR regs, recovery FSM, IRQ/watchdog/retry limit) + shadow_reg
        │               (drain→freeze→core reset→RF/CSR restore→PC reload; e023_rf_shadow.sv, e203_csr_shadow.sv)
        ├─ gen_tcm[0..2] ITCM/DTCM controllers, tcm_voter, tcm_scrubber
```

Key points that span files:
- All three cores get identical inputs; only outputs are voted. A faulty core's bus requests are voted out, so recovery must reset core pipelines rather than just rewrite state.
- Core-side hooks added to the stock E203 (`rtl/core/`, mainly `e203_core.v`, `e203_exu.v`, `e203_ifu_ifetch.v`): `o_core_wbck_*` / `o_csr_*` / `o_cmt_*` outputs feed the shadow; `i_core_sel` switches RF/CSR write ports to shadow data during restore; `i_hmr_drain` / `o_hmr_quiet` / `o_hmr_resume_pc` / `HMR_pc(_ena)` implement drain and PC reload (as a pipeline flush). Changes to the stock core in `rtl/core`, `rtl/subsys`, `rtl/perips` are marked with HMR/TMR/K-nn comments.
- Recovery mode is set by `HMR_ENABLE` (`RCV_EN|RCV_MODE|IRQ_EN`): `RCV_MODE=1` raises PLIC ID 15 and recovers when firmware claims it (or the watchdog fires); `RCV_MODE=0` recovers immediately in hardware. Full register map and firmware ordering rules: spec §4.5 and §6; reference firmware `sw/fi_tests/fi_irq.S`, `fi_irq_c.c`, `fi_mem.S`.
- Vivado merges identical copies: every triplicated core/shadow register needs `DONT_TOUCH` (K-28). NICE (`E203_CFG_HAS_NICE`) must stay disabled — its signals are not voted.

## Testbench / fault injection

`tb/tb_top.v` (directed tests, end of test = commit at `TOHOST_PC`, pass = `x3 == 1`) includes `tb/tb_fault_inject.svh` and `tb/tb_spi_flash.svh`. Faults are controlled by plusargs: `+FI_TARGET=rf|csr|pc|bus|pcout|itcm|dtcm|tcmctl`, `+FI_CORE`, `+FI_REG`, `+FI_BIT`, `+FI_ADDR`, `+FI_MODE=transient|permanent`, `+FI_TIME`, `+FI_MEM2*` (second fault), `+FI_IO_IRQ` / `+FI_UART_IRQ` (stimulus IRQs), `+TB_TIMEOUT_NS`, and trace switches `+FI_CMT_TRACE`, `+FI_IFU_TRACE`, `+FI_SCRUB_TRACE`. The probe wires used for waves (`tb_top.pw_*`, read by `scripts/vivado/wave_debug.tcl` and `run_sim.tcl -dump probes`) are declared in `tb_fault_inject.svh`; add new ones there.
