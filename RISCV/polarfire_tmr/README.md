# PolarFire TMR control processor

This is the Microchip platform directory for the complete TMR-oriented CPU SoC.
It shares canonical RTL, testbenches, firmware and test inventories with
`../e203_tmr/e203_tmr/`; it does not fork the CPU implementation or replace the
existing Vivado evidence. Libero/Synplify builds, Questa simulations and firmware
outputs are isolated under this directory's ignored `build/`.

Target: MPFS-DISCO-KIT, MPFS095T-1FCSG325E. The fabric-only top uses the soft
processor without MSS; the Linux laboratory extension below integrates the hard
MSS with the instrumented TMR DUT. A reviewed board-revision PDC is required
before physical implementation or programming.

## Environment

Python 3 and Libero SoC 2026.1 including Synplify Pro and Questa Microchip Edition
are required. No Vivado executable is invoked by the scripts in this folder.
A GNU bare-metal RISC-V toolchain is needed only to rebuild firmware.

```bash
cd RISCV/polarfire_tmr
export LIBERO_HOME=/home/buildmachine/Microchip/Libero_SoC_2026.1/Libero_SoC
```

`LIBERO_HOME` has the above server default. Scripts preserve configured license
variables, otherwise use `1702@localhost`, including `SALT_LICENSE_SERVER` for
Questa. `common.py` preloads the newer Synplify C++ runtime only for tool
subprocesses on this installation, avoiding the Designer/GCC runtime conflict on
Debian 12. The vendor still reports Debian as unsupported. GUI/display and USB
programming have not been established by successful batch synthesis alone.

## Firmware

```bash
python scripts/build_images.py --prefix riscv64-unknown-elf- --work build/images
```

A prefix with an absolute path is accepted. Produces isolated RV32IMC firmware,
separate legacy RV32A controls, SPI loader, safety and PI firmware, and benchmark
images/reference signatures. The build script reuses the canonical software
builders and does not alter their checked-in fixtures.

## Regression on Questa

The serial suite driver covers the complete 232-case TMR, 127-case single-core,
12 legacy controls and supervisor campaigns with `--suite regression`.
`--suite benchmarks` runs all 32 matched trials; `--suite all` additionally runs
the stored-state and control-fault plans, which can contain expected counterexamples.
Stored-state cases use the original outcome classifier; latent corruption remains
a finding and produces a failing aggregate even if the workload signature passes.

```bash
python scripts/run_suite.py --suite qualification --images build/images --work build/qualification-suite
python scripts/run_suite.py --suite regression --images build/images --work build/regression-suite
python scripts/run_suite.py --suite benchmarks --images build/images --work build/benchmark-suite
```

```bash
python scripts/run_questa.py --check --work build/check \
  --images build/images/firmware/images
python scripts/run_questa.py --work build/tmr \
  --images build/images/firmware/images --timeout 900
python scripts/run_questa.py --core single --groups isa cpu arch \
  --images build/images/firmware/images --work build/single --timeout 900
python scripts/run_questa.py --profile e203 --groups cpu --only 'rv32ua-p-*' \
  --images build/images/firmware/legacy-atomic/images --work build/legacy-atomic
python scripts/run_supervisor.py --work build/supervisor
```

`--groups`, comma-separated `--only` globs, `--cases`, `--images`, `--profile`,
`--core`, `--seed`, `--timeout`, `--dump none|probes|all` select the run.
`--check` checks the complete selected inventory and required images without
opening a simulator. Fresh output folders are required. Use serial runs with
the single-seat license; simultaneous runs otherwise queue at checkout.

The runner uses standard SV source compilation with explicit net port semantics,
not Xilinx simulator macros. `TB_FAULT_INJECT` is explicitly enabled where
appropriate. The specific Questa diagnostic 7061 is suppressed for intentional
hierarchical mutations of `always_ff` state by the existing injection benches;
other tool errors and the DUT's functional/fault checks remain active. This is
not a relaxation of synthesizable DUT behavior.

Each case requires tool success, `TEST_PASS`, no `TEST_FAIL`, and the independent
host signature comparison when metadata exists. Follow-up tests also check the
32 PI commands, all triplicated signature/CSR echo words, checksum and deadline
against a separate host calculation. Tool timeout is a failed/incomplete run,
not a DUT correctness result. Expected counterexamples remain failures with
retained evidence; the runner does not relabel them passing regressions.

`results.json`, source/image hash manifest, normalized `simulation.log`, raw
transcript, actual CSV traces, signature and optional VCD/WLF are written per
run/case. `--fpga-model` additionally exercises the generic FPGA RAM and ungated
clock branches (`FPGA_SOURCE`); normal behavioral tests retain the original
simulation model. Neither is a post-route simulation.

## Benchmarks and stored-state faults

```bash
python scripts/generate_cases.py --benchmarks build/images/benchmarks --out build/plans
python scripts/run_questa.py --cases build/plans/matched-tmr.txt \
  --images build/images/benchmarks/images --work build/bench-tmr --timeout 900
python scripts/run_questa.py --core single --cases build/plans/matched-single.txt \
  --images build/images/benchmarks/images --work build/bench-single --timeout 900
python scripts/run_questa.py --profile e203 --cases build/plans/matched-tmr.txt \
  --images build/images/benchmarks/images --work build/bench-legacy-tmr --timeout 900
python scripts/run_questa.py --profile e203 --core single --cases build/plans/matched-single.txt \
  --images build/images/benchmarks/images --work build/bench-legacy-single --timeout 900
python scripts/run_questa.py --cases build/plans/stored-state.txt \
  --images build/images/benchmarks/images --work build/state --timeout 900
python scripts/run_questa.py --cases build/plans/control-fi.txt \
  --images build/images/benchmarks/images --work build/control-fi --timeout 900
```

The original full benchmark inventory is also accepted through `--cases`.
Formal bounded verification remains the existing Yosys/SMT/Icarus flow in
`../e203_tmr/e203_tmr/scripts/formal/`; it has no dependency on Xilinx FPGA
primitives or Vivado and should not be replaced with Libero synthesis as proof.

## Libero build

```bash
python scripts/build_libero.py --top soc --work build/soc
python scripts/build_libero.py --top cpu --work build/cpu
python scripts/build_libero.py --top supervisor --work build/supervisor-synthesis
```

`--profile e203` and `--core single` permit the same controlled baseline variants.
`--stage create` only creates the project; default is synthesis. The SoC wrapper
includes PLIC, retained fail-safe supervisor, GPIO pad clamp, SPI boot, TCM
controllers and memories, not just the CPU datapath. Eight low bits of GPIOA/B
and four QSPI bidirectional pads use inferred Microchip I/O buffers. Upper GPIO
inputs are tied low. CPU debug JTAG ports are user-fabric signals, separate from
the FPGA programming JTAG chain.

The build stages the canonical RTL and adds Synplify preservation attributes at
existing DONT_TOUCH sites. A guarded package preamble avoids Libero dropping a
package-only node during synthesis ordering. Exact input hashes and declared
transformations are recorded. No Xilinx `FPGA_BOARD` path is enabled; that old
path contains IOBUF instances. Generic RAM inference is used for PolarFire LSRAM.
After synthesis, `check_netlist.py` verifies three separate core instances,
three 64-LSRAM groups, six TCM controllers and three 138-bit supervisor banks
for the TMR SoC. A failed structural check fails the build. Attributes are not
proof of physical isolation or resistance to common-mode faults.

```bash
python scripts/build_libero.py --top soc --stage route \
  --pdc /absolute/path/to/reviewed-discovery-kit.pdc --work build/route
python scripts/build_libero.py --top soc --stage bitstream \
  --pdc /absolute/path/to/reviewed-discovery-kit.pdc --work build/bitstream
```

The flow rejects physical stages without a supplied PDC. Clock targets are in
`constraints/fabric_50mhz.sdc`; they are assumptions, not board timing results.
The board PDC must establish package pins, bank voltages, clock-capable pins and
SPI ownership. Booting from the kit's existing QSPI storage requires checking
MSS/fabric access and the actual flash wiring; the external SPI model does not
prove that the on-board flash is directly accessible by this fabric master.
No programmer is invoked automatically. Power, actual board operation and
radiation tolerance require separate measurements.

## Initial qualification results

See `docs/polarfire-port.md` in the archive and its machine-readable port results.
The full SoC maps successfully, but its initial synthesis timing report has
negative slack (−13.509 ns) under the provisional clock constraints. This is not
a timing-closed 50 MHz board implementation; clock/CDC constraint analysis and
physical implementation remain necessary.

## MSS Linux laboratory extension

The hard U54 MSS can control a fabric RF fault injector over FIC3 APB, load and verify ITCM firmware, record retained event FIFO data to the Linux filesystem, and export campaigns to a PC via SSH/SCP over Ethernet. This requires **PolarFire SoC**, its DDR/Linux reference platform and the new instrumentation build (`TMRO_BOARD_FI`). The original fabric-only top does not boot Linux.

See [Linux build/deployment and host tools](linux/README.md) and `docs/mss-fault-injection.md` at the archive root. New RTL is enumerated in `filelist/lab.f`, standalone tests in `sim/lab-cases.txt`. `scripts/build_libero.py --top lab --work build/NEW` synthesizes the lab+DUT component alone; `scripts/prepare_mss.py` prepares its integration with the pinned vendor MSS reference. On 14 November 2026, the complete pinned reference plus lab generated and synthesized with real vendor IP using MegaVault 2026.1 and a private i386 generator runtime. Netlist audit passed for hard MSS, three soft CPU replicas, three SRAM groups, six TCM controllers and three supervisor banks. See `docs/polarfire-install-simulation.md` section 8 and `docs/data/mss-lab/mss-system-synthesis.json` at the archive root for commands and evidence. No place-and-route, timing signoff or board Linux/SCP validation is claimed.

## Open peripheral SoC (F-5)

The fabric SoC reuses E203 UART, SPI, I2C and advanced-timer/PWM RTL. GPIO-A is
accessible at `0x11000000`, retaining the HMR ABI at `0x10012000`. Both GPIO pad
banks now expose bits 0–19 for IOF serial/PWM functions. External PDCs must match
this expanded interface. The project-authored Apache-2.0 ICB DMA at `0x10043000`
shares the existing E203 buses and reports through shared PLIC ID 16; it is not
an E203-supplied DMA IP. GPIO-A/B, I2C1 and DMA share ID 16 and require software
status demultiplexing. Peripherals and DMA remain single-copy shared logic.

Firmware/API: `../e203_tmr/e203_tmr/sw/soc/`. Run `scripts/build_soc_smoke.py`,
then `scripts/run_lab_tests.py --top tb_soc_open --image PATH/program.hex
--work build/NEW` and `--top tb_soc_dma`. See `sim/soc-cases.txt` and
`docs/tmr-open-soc.md` at the archive root for addresses, pinmux, abort semantics,
limits and separate validation evidence. Earlier full-MSS synthesis evidence
predates this RTL revision.

F-5 validation (15 November 2026): 11 simulation cases PASS, Libero/Synplify
fabric-SoC synthesis and native compile PASS. Mapped counts: 44,831 LUTs,
18,088 SLEs, 192 RAM1K20 and 20 RAM64x12, before P&R interface logic.
Netlist audit retains all requested peripheral instances and TMR storage.
Evidence: `docs/data/open-soc/validation.json` at the archive root.
No F-5 place-and-route, timing signoff, bitstream or board result is claimed.

To export an implemented Discovery project for FlashPro Express, use
`scripts/export_discovery_job.py --project PATH.prjx --work build/NEW`.
It requires successful routing and timing, exports a fabric `.job`, and does not
program hardware. `--prepare-only` emits reviewable Tcl/manifest. The F-5
synthesis-only project is deliberately rejected; board pinout, clock/reset and
boot firmware integration remain prerequisites. See the export section of
`docs/tmr-open-soc.md` at the archive root.

## Discovery Kit standalone bring-up

`boards/discovery/README.md` describes the Bank-0 UART/LED board profile, clock
and reset circuitry, immutable ROM firmware and programming workflow. Prepare
with `scripts/build_discovery.py --work build/NEW --prefix TOOLCHAIN_PREFIX`,
then run `--stage simulate` and `--stage implement` on that same work directory.
This is a separate `discovery_tmr_top` profile using `filelist/discovery.f`,
not a replacement for the generic F-5 top or the MSS Linux reference.
See archive `docs/discovery-kit-bringup.md` for host UART and FlashPro details.

### Linux-controlled TMR campaigns (F-6)

The MSS U54 runs Linux; the fabric TMR SoC runs loaded RV32 bare-metal firmware.
The FIC3 laboratory supports HOLD/QUIET, broadcast ITCM/DTCM loading with majority
readback, ENTRY/LAUNCH, 0/1/2 RF faults and retained timestamped capture across
DUT reset. A loader watchdog quarantines incomplete transactions.
`linux/pi-plan.example.json` runs baseline/recovery/fail-safe trials with the
independent scenario/PI verifier. Build an RV64 deployment archive using
`scripts/build_linux_bundle.py`; see `linux/README.md` and archive
`docs/mss-fault-injection.md` for build, deploy and evidence limits.
Full-MSS synthesis and RTL checks do not establish board Linux boot.

### F-7 state injection

CSR storage mutation and quiesced per-replica ITCM/DTCM RMW/probes extend the
FIC3 lab. Capabilities are 0xF; domain/address registers are 0xD0/0xD4/0xD8.
See archive `docs/extended-fault-injection.md`. Hard U54 experiments use the
separate host OpenOCD tool or BSP L2 ECC debugfs tool; no hard-MSS board result
is claimed by the server tests. F-6 netlist/resource reports remain historical.

### Paired Monte Carlo and policy Pareto pilot

`python scripts/mc_pareto.py --help` provides clean calibration, seeded stratified manifest generation, execution with the PolarFire RTL model and audited analysis. CRC/periodic RF/CSR draws are paired across immediate, claim and watchdog recovery. Acquisition validity is separate from DUT correctness: latent state remains an adverse outcome. Source snapshots and trial counts are separate from the earlier directed campaigns.

See [protocol, commands and results](../../docs/monte-carlo-pareto-testing.md). `scripts/report_mc_pareto.py` exports per-trial evidence and the four-objective empirical Pareto plot; use the documentation venv for matplotlib. Statistical/acquisition tests: `python -m unittest discover -s tests -p test_mc_pareto.py -v` from this directory.

### F-8 application messaging

`tmro_ipc` adds two bounded queues on a separate FIC3 page (`0x40011000`), with a voted CPU endpoint at `0x10012800`. Requests/replies carry epoch, sequence and CRC-32. Normal core restoration retains queues; operational reset invalidates the session and flushes them. RV32 reference firmware, static RV64 Linux client and two UIO nodes are supplied. See [protocol and checks](../../docs/linux-tmr-ipc.md). This is implemented RTL/software, with board execution and full-system timing still unverified.
