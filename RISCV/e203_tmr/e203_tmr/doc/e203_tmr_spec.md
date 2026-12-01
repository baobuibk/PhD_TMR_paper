# E203 TMR Fault-Tolerant Processor: Design Specification

> **F-3/V1 update, 9 November 2026:** the default profile is now the E203-derived TMR-oriented RV32IMC control CPU. Section F-3 defines the typed state/recovery boundary and 16-slot CSR schedule. Earlier RV32IMAC statements refer to the selectable legacy profile. See archive `docs/tmro-v1-testing.md` for the separate V1 campaign.


> **F-2 update, 2026-11-08:** the integrated RTL now includes retained fail-safe supervision and operational reset. The historical statements in Sections 1–8 about no second-fault reset describe the pre-F-2 baseline. Section 9/F-2 and the [integrated safety test record](../../../../docs/fail-safe-testing.md) define the extension, reset scope, pin policy, and separate validation campaign. Older resource and fault-campaign results are not measurements of F-2.

| Item | Value |
|---|---|
| Document | `00_spec/e203_tmr_spec.md` |
| Version | 0.21 (draft for review) |
| Date | 2026-10-01 |
| Author | Tran Ba Thanh (owner), drafted by Claude from the RTL |
| Status | **DRAFT. To be reviewed and edited by the author.** |
| RTL baseline | `01_rtl/src/redundancy_cell/` + `01_rtl/src/core/` |

**How to read this document.** Section 1–7 describe the design **as it is implemented today** (state of 2026-10-04). Each statement carries an evidence tag:
- **[E: file:line]**: backed by a project file.
- **[A]**: assumption; reason given.
- **[U]**: unverified; the author must confirm.

Section 8 lists known gaps. Section 9 is a placeholder for **new features** the author will specify.

> **RTL baseline.** The reference implementation for this specification is `01_rtl/src/redundancy_cell/` (confirmed by the author, 2026-10-01). Short file names in evidence tags (e.g. `triple_unit.sv`, `voter/bitwise_TMR_voter.sv`) refer to this folder. Core-side changes are in `01_rtl/src/core/`.
>
> **Folder history.** This baseline was developed as `redundancy_cell_tmr_shadow/`. On 2026-10-01 the author renamed it to `redundancy_cell/`, replacing the earlier variant of that name. The sim and synthesis scripts read `redundancy_cell/` [E: 04_synth/scripts/create_project.tcl:24], [E: 03_sim/scripts/xsim/run_xsim.sh:37], so they now use this baseline.

---

## 1. Purpose and scope

### 1.1 Goal
Build a fault-tolerant processor from the Hummingbird v2 E203 RISC-V core (RV32IMAC). The CPU runs three copies of the core in lockstep, majority-votes their outputs, and restores the architectural state of all three cores from a protected shadow copy after a mismatch is detected. The SoC must run on the Genesys2 board and be verified from C code down to SystemVerilog simulation [E: CLAUDE.md:23].

### 1.2 Targets

| ID | Target | Value | Source |
|---|---|---|---|
| T-1 | Clock frequency (Fmax) | 50 MHz (author decision 2026-10-05; was 150 MHz, which the two-stage E203 cannot reach on this FPGA with or without TMR, §7.3) | [E: CLAUDE.md:25], [E: DECISIONS.md, entry 2026-10-05] |
| T-2 | FPGA board | Genesys2 (Kintex-7) | [E: CLAUDE.md:23] |
| T-3 | Synthesis part and constraint | `xc7k325tffg900-2` (Genesys2, Kintex-7), 50 MHz clock constraint (`04_synth/scripts/ooc_50mhz.xdc`, 20 ns), `FPGA_SOURCE` defined. Results of 2026-10-05 (§7.3): T-1 met after synthesis (worst slack +0.378 ns) and after out-of-context place and route (worst setup slack +0.179 ns, worst hold slack +0.097 ns). Full-SoC implementation and board run not done [U] | [E: 04_synth/scripts/synth_ooc.tcl], [E: 04_synth/scripts/impl_ooc.tcl], [E: 04_synth/reports/synth_ooc_20261005_timing.rpt:139], [E: 04_synth/reports/impl_ooc_20261005_timing.rpt:139] |
| T-4 | Recovery latency | 20 - 30 cycles; see §5.4 for the measured-by-design value | [U] |

### 1.3 Out of scope (current version)
- Faults in the bus fabric, the boot ROM, the flash and the peripherals. These are single copies, outside the TMR sphere (§3.2). The PLIC is triplicated since 2026-11-29 (F-9) and is no longer out of scope. The ITCM and DTCM are triplicated since 2026-10-08 (§4.10) and are no longer out of scope [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:1175-1281].
- Two errors that are present at the same time. The fault model is a single SEU, one error at a time (author decision, DECISIONS.md, 2026-10-05).
- Faults in the clock/reset controller (`e203_reset_ctrl`, `e203_clk_ctrl`). These are single copies [E: e203_cpu_triple.sv:352,373].
- The NICE co-processor interface. It is disabled (`E203_CFG_HAS_NICE` commented out) and is not used in this design (§3.1).

---

## 2. Terminology

| Term | Meaning |
|---|---|
| TMR | Triple Modular Redundancy: 3 copies + majority voter |
| HMR | Hybrid Modular Redundancy: the name used in RTL for the TMR control block and its APB port |
| Shadow | A protected (itself triplicated) copy of PC, register file and CSRs, used to restore the cores |
| Recovery | The sequence that halts the cores and rewrites their RF/CSR/PC from the shadow |
| `recover_en` | Internal signal that drives recovery (§5) |

---

## 3. Architecture

### 3.1 Hierarchy

```
e203_soc_top
└─ e203_subsys_top
   └─ e203_subsys_main
      ├─ e203_subsys_perips ── HMR APB master (GPIOA's ICB→APB bridge, base 0x1001_2000)
      ├─ e203_subsys_plic   ── PLIC; source ID 15 = HMR interrupt (was gpioA_irq)
      │     hmr_irq ◄── CPU      hmr_claim ──► CPU      hmr_irq_retract ◄── CPU
      │     source ID 14 = memory-error interrupt hmr_mem_irq ◄── CPU (was i2c1_mst_irq)
      └─ e203_cpu_top
         ├─ gen_srams[0..2].u_e203_srams          (3 × ITCM RAM + DTCM RAM)
         └─ e203_cpu_triple                       (TMR CPU, replaces e203_cpu)
            ├─ e203_reset_ctrl / e203_clk_ctrl / e203_irq_sync   (single)
            ├─ gen_cores[0..2].u_e203_core        (3 × E203 core, modified)
            ├─ u_triple_unit                      (TMR control)
            │  ├─ voter_logic                     (13 × bitwise_TMR_voter)
            │  ├─ csr_triple_controller           (HMR registers, recovery FSM, IRQ, watchdog, retry limit)
            │  └─ shadow_register                 (drain / freeze / core reset / restore / PC reload)
            │     ├─ e203_rf_shadow   (e023_rf_shadow.sv)   3-copy RF shadow + restore FSM
            │     └─ e203_csr_shadow                         3-copy CSR shadow + restore FSM
            ├─ gen_tcm[0..2].u_e203_itcm_ctrl / u_e203_dtcm_ctrl   (3 × memory controller)
            ├─ u_tcm_voter                        (majority + compare of the three memory responses)
            └─ u_itcm_scrubber                    (background read of the ITCM)
```
The hierarchy below `e203_cpu_top` changed on 2026-10-08 (three memory copies, §4.10); the Vivado elaboration report cited below is from before that change.
Evidence: [E: 01_rtl/src/core/e203_cpu_top.v:368,599], [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:596,977,1146,1175,1287], [E: 01_rtl/src/subsys/e203_subsys_plic.v:122], [E: 01_rtl/src/subsys/e203_subsys_perips.v:918-941]. The nine blocks under `e203_cpu_triple` are confirmed by the Vivado RTL elaboration [E: 04_synth/reports/rtl_schematic_info_20261003.rpt:8-17].

**NICE is not used in this design** (author decision, 2026-10-03). The NICE co-processor option is disabled: `E203_CFG_HAS_NICE` is commented out [E: 01_rtl/src/core/config.v:97]. So `e203_subsys_nice_core` and `e203_extend_csr` are not instantiated; their code in `e203_cpu_triple.sv` sits inside `ifdef E203_HAS_NICE` / `ifdef E203_HAS_CSR_NICE` [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:463,485]. The TMR logic does not vote or protect any NICE signal, so NICE must stay disabled.

### 3.2 Sphere of replication

| Inside the sphere (triplicated) | Outside the sphere (single copy) |
|---|---|
| The `e203_core` pipeline (IFU, EXU, LSU, BIU), RF and CSRs ×3 | Reset / clock control, IRQ sync |
| The shadow storage (RF ×3, CSR ×3) | The voter, `csr_triple_controller`, the recovery sequencer (K-8, design choice) |
| ITCM controller + ITCM RAM ×3, DTCM controller + DTCM RAM ×3 (since 2026-10-08, §4.10) | The memory voter `tcm_voter` and the scrubber `tcm_scrubber` (same class as K-8) |
| PLIC ×3 with voted stored state (F-9; one copy in the single-core reference) | SoC fabric, peripherals, the PLIC voter, interrupt inputs and synchronisers |

All three cores share the same inputs (clock, reset, IRQs, bus responses) [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:590-816]. Only their outputs are voted. A consequence: a faulty core's bus commands are voted out, so it gets no response of its own. Recovery therefore resets the cores' pipelines (§5.2 step 3).

### 3.3 Data flow summary
1. **Normal mode.** The three cores run in lockstep. `voter_logic` produces the majority of every core output. Only the majority value drives the TCMs, bus and debug.
2. **Shadow update.** Each cycle, `shadow_register` records the voted RF write-back, the voted CSR writes and the voted trap/`mret`/`minstret` updates. This continues until the freeze point of a recovery.
3. **Detection.** A mismatch in any detection group sets `error_o[2:0]`: bit *k* = core *k* disagreed with the majority. Data fields are compared only while their valid/enable bit is 1.
4. **Recovery request.** Depending on `RCV_MODE`, the controller either starts recovery at once, or raises the HMR interrupt on PLIC ID 15 and waits for the CPU to claim it (or for the watchdog).
5. **Recovery.** Drain → freeze → core pipeline reset → RF/CSR restore → PC reload (§5).

---

## 4. Module specifications

### 4.1 `e203_cpu_triple`
- **Function.** Drop-in replacement for `e203_cpu` with three `e203_core` instances plus `triple_unit` [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:596,977].
- **Parameters.** `MASTER` (default 1), passed to reset ctrl and IRQ sync.
- **Ports.** The upstream `e203_cpu` port list, plus:

| Port | Dir | Width | Description |
|---|---|---|---|
| `HMR_apb_paddr/pwrite/pselx/penable/pwdata` | in | 32/1/1/1/32 | HMR APB slave |
| `HMR_apb_prdata` | out | 32 | HMR APB read data |
| `hmr_irq` | out | 1 | F-1: level interrupt to PLIC source ID 15 |
| `hmr_claim` | in | 1 | F-1: 1-cycle pulse when the CPU claims ID 15 from the PLIC |
| `hmr_irq_retract` | out | 1 | K-25: 1-cycle pulse that withdraws a pending ID 15 |
| `hmr_mem_irq` | out | 1 | Memory-error interrupt (level) to PLIC source ID 14 (§4.10) |
| `itcm_ram_cs/we`, `clk_itcm_ram` | out | 3 | **Changed 2026-10-08:** one bit for each of the three ITCM RAM copies (was 1 bit) |
| `itcm_ram_addr/wem/din` | out | 3×13 / 3×8 / 3×64 | Copy *i* uses slice *i* (was 13 / 8 / 64) |
| `itcm_ram_dout` | in | 3×64 | Read data of the three ITCM RAM copies |
| `dtcm_ram_cs/we`, `clk_dtcm_ram` | out | 3 | One bit for each DTCM RAM copy |
| `dtcm_ram_addr/wem/din` | out | 3×14 / 3×4 / 3×32 | Copy *i* uses slice *i* |
| `dtcm_ram_dout` | in | 3×32 | Read data of the three DTCM RAM copies |

[E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:277-300,312-318]
- **Clock/reset of `triple_unit`.** `clk_aon` and `rst_dtcm` [E: e203_cpu_triple.sv:1015-1016]. `clk_aon` is the CPU clock `hfclk`, the same clock as the PLIC, so no synchroniser is needed [E: 01_rtl/src/subsys/e203_subsys_main.v:634,698], [E: 01_rtl/src/core/e203_clk_ctrl.v:151].
- **Core reset.** Each core's `rst_n` = `rst_core & ~hmr_core_rst`: the system reset, plus the recovery pipeline reset (K-24) [E: e203_cpu_triple.sv:798].
- **EXU clock.** `core_exu_active` = voted `exu_active` OR recovery restore, so the RF/CSR clock runs during the restore (K-14) [E: e203_cpu_triple.sv:854].
- **IFU / LSU / BIU clocks.** Each is its voted `*_active` OR `hmr_core_rst`, so all four core clocks run during the core pipeline reset (K-27) [E: e203_cpu_triple.sv:849,855-856]. Hardware clears the flip-flops asynchronously anyway; the running clocks make the RTL simulation do the same (see K-27 in §8.1).
- **Interrupt mask.** `dbg_irq_r`, `ext_irq_r`, `sft_irq_r` and `tmr_irq_r` are forced to 0 at the core inputs while the restore is active (`i_core_sel`), so no trap is taken in the middle of the restore (K-26). The inputs are levels, so a masked interrupt is taken right after the recovery [E: e203_cpu_triple.sv:590,614-618].
- **Synthesis attribute.** The three `e203_core` instances carry `DONT_TOUCH`, as do the three copies of every shadow register in `e203_rf_shadow` and `e203_csr_shadow`. Without it Vivado merges identical copies that have identical inputs (K-28) [E: e203_cpu_triple.sv:595], [E: e023_rf_shadow.sv:117-123].

### 4.2 Core modifications (`01_rtl/src/core/`)

| Port (on `e203_core`) | Dir | Purpose | Evidence |
|---|---|---|---|
| `o_core_wbck_{wdat,rdidx,ena}` | out | RF write-back, voted into the shadow | [E: core/e203_core.v:324-326] |
| `i_core_wbck_{wdat,rdidx,ena}` | in | RF write from the shadow during RESTORE | [E: core/e203_exu.v:260] |
| `i_core_sel` | in | 1 = RESTORE phase: RF/CSR write ports take the shadow data, fetch halted | [E: core/e203_exu.v:260,949], [E: core/e203_core.v:553] |
| `i_csr_*`, `i_wbck_csr_dat` | in | CSR write from the shadow during RESTORE | [E: core/e203_exu.v:949] |
| `o_csr_{ena,idx,wr_en,rd_en}`, `o_wbck_csr_dat` | out | The core's own CSR access, voted into the shadow (K-13) | [E: core/e203_exu.v:960] |
| `o_cmt_*` (badaddr, epc, cause, instret, status, mret + enables) | out | Trap/`mret`/`minstret` updates, voted into the CSR shadow (K-18) | [E: core/e203_exu.v:967] |
| `i_hmr_drain` | in | Recovery in progress: block new dispatch (K-15) | [E: core/e203_ifu_ifetch.v:336-342] |
| `o_hmr_quiet` | out | Core has drained to a precise point | [E: core/e203_core.v:563] |
| `o_hmr_resume_pc` | out | PC of the oldest unexecuted instruction | [E: core/e203_ifu_ifetch.v:347-348] |
| `HMR_pc`, `HMR_pc_ena` | in | PC reload, handled as a pipeline flush | [E: core/e203_ifu_ifetch.v:127] |
| `i_voted_csr_*` | in | **Unused** inside the EXU (K-23); kept for port compatibility | [E: core/e203_exu.v] |

Behaviour:
- **Drain.** While `i_hmr_drain` = 1, the instruction already in the IR may finish (it may be a multi-cycle mul/div). Every later instruction is held in the IR with its valid gated [E: core/e203_ifu_ifetch.v:336-342].
- **Quiet.** `o_hmr_quiet` = (IR holds a blocked instruction with no redirect pending and the fetch issued ahead of it has returned, **or** the core is asleep in WFI) AND no outstanding long-pipeline operation AND no exception/interrupt being taken [E: core/e203_core.v:563], [E: core/e203_ifu_ifetch.v:347-354]. The fetch condition (K-27) keeps a bus fetch from being in flight when the core pipeline reset clears the record of it; it adds drain cycles equal to the fetch latency (none measured for the ITCM, up to 5 for the mask ROM).
- **PC reload.** `HMR_pc_ena` is OR-ed into the IFU's pipeline-flush request with target `HMR_pc`. The IR is flushed and fetch restarts at the resume PC, exactly like a branch-mispredict or trap redirect [E: core/e203_ifu_ifetch.v:127-130].
- **No fetch response while halted (K-30, 2026-10-11).** The fetch unit accepts a response only in a cycle in which it can also issue the next request, because the next PC is decoded from the response in that cycle. While it is halted (`ifu_halt_req`: WFI, or the restore through `i_core_sel`) the response waits on the bus. The halt handshake already counts a waiting response as "no fetch outstanding", so WFI is not changed [E: core/e203_ifu_ifetch.v:544-556].

### 4.3 `voter_logic`
- **Function.** Bit-wise majority vote of the three `e203_output_t` structs (`core_typedef.sv`).
- **Qualification (K-19).** Before voting, each data field is forced to 0 while its valid/enable bit is 0 (RF write-back, CSR access, debug writes, every ICB command channel, trap updates). Valid bits themselves are voted unmodified [E: 01_rtl/src/redundancy_cell/voter_logic.sv:45].
- **Detection groups** (11, each a `bitwise_TMR_voter`, classical MV): misc (112 bits), ifu2itcm (18), lsu2itcm (59), lsu2dtcm (59), ppi/plic/clint/fio (75 each), mem (79), wbck (38), csr (47).
- **Error output.** `error_o[2:0]` = OR of the 11 groups' per-core error vectors, **including csr** (K-5) [E: voter_logic.sv:672].
- **Recovery-only groups** (voted, not part of `error_o`): `hmr` = {quiet, resume PC}; `cmt` = trap/`mret`/`minstret` updates [E: voter_logic.sv:640].
- **Note.** `o_read_csr_dat` is tied to 0 (TODO).

### 4.4 `bitwise_TMR_voter` / `TMR_voter(_detect)`
- **Origin.** PULP / ETH Zurich `redundancy_cells`, Solderpad license [E: 01_rtl/src/redundancy_cell/voter/bitwise_TMR_voter.sv].
- **Voter types.** `VoterType` 0 = classical MV, 1 = KP_MV, 2 = BN_MV.
- **Usage.** Core-output voters use type 0; the RF shadow voter uses type 2 [E: 01_rtl/src/redundancy_cell/e023_rf_shadow.sv:185].

### 4.5 `csr_triple_controller` (HMR registers and recovery controller)
APB slave, `PREADY = 1`, `PSLVERR = 0`. Offsets ≥ 0x40 decode to nothing [E: 01_rtl/src/redundancy_cell/csr_triple_controller.sv:121-128,457].

| Offset | Register | Bits | Access | Reset | Description |
|---|---|---|---|---|---|
| 0x00 | `HMR_ENABLE` | [0] `RCV_EN` | RW | 0 | Recovery enabled |
| | | [1] `RCV_MODE` | RW | **1** | 1 = interrupt-driven (normal flow), 0 = immediate hardware recovery |
| | | [2] `IRQ_EN` | RW | 0 | Drive `hmr_irq` |
| 0x04 | `HMR_ERROR_MASK` | [2:0] | RW | 0 | 1 = ignore errors from core *k*. Also set by hardware when the retry limit masks a core. |
| 0x08 | `HMR_STATUS` | [2:0] | RO | 0 | Live raw error vector |
| | | [6:4] | W1C | 0 | Sticky per-core error bits (raw, unmasked) |
| | | [8] | RO | 0 | Recovery busy |
| | | [9] `IRQ_PEND` | W1C | 0 | An error is waiting for an interrupt-driven recovery; cleared when firmware claims PLIC ID 15 (K-31), when recovery completes without a claim, or by software |
| | | [10] `TIMEOUT` | W1C | 0 | The watchdog started a recovery |
| | | [11] `DRAIN_TMO` | W1C | 0 | The cores did not report quiet in 255 cycles; freeze was forced (resume point may be imprecise) |
| | | [14:12] `PERM` | W1C | 0 | Core *k* was masked by the retry limit (treated as a permanent fault) |
| | | [15] `UNREC` | W1C | 0 | Retry limit reached with more than one core flagged (no trustworthy majority) |
| 0x0C | `HMR_ERR_CNT` | [31:0] | RO | 0 | Masked error events, saturating |
| 0x10 | `HMR_RCV_CNT` | [31:0] | RO | 0 | Completed recoveries, saturating |
| 0x14 | `HMR_IRQ_TIMEOUT` | [31:0] | RW | 10 000 | Watchdog limit in cycles; 0 = off |
| 0x18 | `HMR_TMO_CNT` | [31:0] | RO | 0 | Watchdog-started recoveries, saturating |
| 0x1C | `HMR_MEM_CTRL` | [0] `MEM_IRQ_EN` | RW | 0 | Drive `hmr_mem_irq` (PLIC ID 14) |
| | | [1] `SCRUB_EN` | RW | 0 | ITCM scrubber on |
| | | [31:16] `SCRUB_INTERVAL` | RW | 64 | Idle cycles between two scrubber reads |
| 0x20 | `HMR_MEM_STATUS` | [2:0] `ITCM_ERR` | W1C | 0 | ITCM copy *k* differed from the majority (read data or controller signal) |
| | | [3] `ITCM_MULTI` | W1C | 0 | More than one ITCM copy differed in the same cycle (no trustworthy majority) |
| | | [6:4] `DTCM_ERR` | W1C | 0 | DTCM copy *k* differed from the majority or reported a corrected/uncorrectable SECDED read |
| | | [7] `DTCM_MULTI` | W1C | 0 | More than one DTCM copy reported a memory event in the same cycle (including corrected/uncorrectable ECC reads) |
| | | [8] `TCM_CTRL_ERR` | W1C | 0 | A controller signal (ready, valid, error, hold-up, active) differed: one controller copy is upset |
| | | [9] `SCRUB_HIT` | W1C | 0 | An ITCM data error was found by a scrubber read |
| | | [10] `MEM_IRQ` | RO | 0 | Level of `hmr_mem_irq` |
| | | [11] `TCM_RESYNC` | W1C | 0 | A memory controller copy was out of step and the hardware has reset it to bring it back (K-29, added 2026-10-11). It does not raise the interrupt by itself |
| 0x24 | `HMR_ITCM_ERR_ADDR` | [15:0] | RO | 0 | Byte offset inside the ITCM of the first ITCM error since `ITCM_ERR` was last all 0 |
| 0x28 | `HMR_DTCM_ERR_ADDR` | [15:0] | RO | 0 | Same for the DTCM |
| 0x2C | `HMR_MEM_ERR_CNT` | [31:0] | RO | 0 | Cycles with a memory mismatch; for data errors this is the number of mismatching reads. Saturating |
| 0x30 | `HMR_SCRUB_CNT` | [31:0] | RO | 0 | Completed scrubber passes, saturating |

The registers 0x1C to 0x30 were added on 2026-10-08 (author approval of the register-map change). For the W1C bits, set has priority over clear. Unused bits read 0; offsets 0x34 to 0x3C read 0 [E: csr_triple_controller.sv:180-185,509-580,596-602].

**Memory-error interrupt.** `hmr_mem_irq` = `MEM_IRQ_EN` & (any `ITCM_ERR` bit, any `DTCM_ERR` bit, or `TCM_CTRL_ERR`). It is a level. The handler must clear the flags before it completes the interrupt at the PLIC, and it must clear them **after** the repair, because the repair reads the wrong word once more. A memory error does not start a core recovery: the wrong copy is outvoted and the cores stay in step [E: csr_triple_controller.sv:580].

Recovery controller (4 states) [E: csr_triple_controller.sv:231-260]:
- **IDLE.** If `RCV_EN` and an unmasked error is present and the retry limit is not exhausted: `RCV_MODE`=0 → RECOVER; `RCV_MODE`=1 → WAIT_CLAIM (sets `IRQ_PEND`).
- **WAIT_CLAIM.** `hmr_irq` = `IRQ_EN & IRQ_PEND`. Leaves on the PLIC claim of ID 15 (`hmr_claim`; `IRQ_PEND` and so `hmr_irq` drop at the same edge, K-31), or when the watchdog reaches `HMR_IRQ_TIMEOUT` cycles (sets `TIMEOUT`, counts `HMR_TMO_CNT`). Returns to IDLE if `RCV_EN` is cleared.
- **RECOVER.** `recover_en` = 1 until `recover_done` from `shadow_register`.
- **COOLDOWN.** 2 cycles, then IDLE.

Other functions:
- **Retract (K-25).** When a recovery ends without the CPU having claimed ID 15 (watchdog recovery, software clearing `IRQ_PEND`, or `RCV_EN` cleared while waiting), `hmr_irq_retract` pulses. The PLIC then clears the pending bit and releases the gateway, so no spurious HMR interrupt follows [E: csr_triple_controller.sv:341], [E: 01_rtl/src/perips/sirv_plic_man.v:217,233].
- **Retry limit (K-16).** Parameters `RETRY_LIMIT` = 3, `RETRY_WINDOW` = 64 cycles. If an error triggers a new recovery within the window of the previous one, three times in a row, the fault is treated as permanent. With exactly one core flagged, that core is masked and its `PERM` bit set; the two remaining cores keep the outputs correct. With more than one core flagged, `UNREC` is set and recovery keeps being retried [E: csr_triple_controller.sv:364-367].

### 4.6 `shadow_register` (recovery sequencer)
- **Freeze point (K-15).** `recover_en` starts the DRAIN phase. When the voted cores report quiet, `freeze_q` is set: the shadows stop capturing and `o_pc_shadow` latches the voted resume PC [E: 01_rtl/src/redundancy_cell/shadow_reg.sv:177,235].
- **Drain timeout (K-16).** If quiet does not arrive within 255 cycles, the freeze is forced with the current voted resume PC and `o_drain_tmo` pulses [E: shadow_reg.sv:173-177].
- **Core pipeline reset (K-24).** At the freeze point, `o_core_rst` resets the three cores' pipelines for 3 cycles. Memory, peripherals, PLIC and HMR are not reset [E: shadow_reg.sv:205].
- **Restore.** After the reset, the RF and CSR restore FSMs run once. `i_core_sel` (= `o_restore_active`) switches the cores' write ports to the shadow for the whole RESTORE phase [E: 01_rtl/src/redundancy_cell/triple_unit.sv:149].
- **PC reload and done.** When both FSMs have finished, `o_pc_ena` pulses for one cycle (pipeline flush to the resume PC), then `o_recover_done` pulses one cycle later [E: shadow_reg.sv:246,269].
- **Status.** `single_err` / `double_err` of the shadow voters are not connected at the `triple_unit` level.

### 4.7 `e203_rf_shadow` (file `e023_rf_shadow.sv`)
- **Storage.** 31 × 32-bit registers × 3 copies. x0 is hard-wired to 0.
- **Restore FSM.** `IDLE → WRITE (x0..x31) → DONE`, started by the rising edge of `start`, run once. Each word written is the TMR vote of the three copies [E: 01_rtl/src/redundancy_cell/e023_rf_shadow.sv:185,194].

### 4.8 `e203_csr_shadow`
- **Storage.** A triplicated copy of the E203 CSR file. It follows explicit CSR writes and the voted trap entry / `mret` / `minstret` updates (K-18).
- **Restore FSM.** Streams 21 CSRs, run once: `mstatus`, `mie`, `mtvec`, `mscratch`, `mepc`, `mcause`, `mtval`, `mip`, `misa`, `mvendorid`/`marchid`/`mimpid`/`mhartid`, `mcycle`/`mcycleh`, `minstret`/`minstreth`, and the Nuclei custom CSRs 0xBFF, 0xBFE, 0xBFD, 0xBF0 [E: 01_rtl/src/redundancy_cell/e203_csr_shadow.sv:1046].
- **Not shadowed.** Debug CSRs (`dcsr`, `dpc`, `dscratch`); they live in the debug module.

### 4.9 PLIC changes
- **Source ID 15** is the HMR interrupt (`hmr_irq`), replacing `gpioA_irq` [E: 01_rtl/src/subsys/e203_subsys_plic.v:122].
- **Source ID 14** is the memory-error interrupt (`hmr_mem_irq`), replacing `i2c1_mst_irq` (author decision 2026-10-07: I2C is not used in this project). ID 13 (`i2c0_mst_irq`) is unchanged. ID 14 has no claim pulse to the HMR controller and no retract: the interrupt is a level that the handler clears through `HMR_MEM_STATUS` [E: 01_rtl/src/subsys/e203_subsys_plic.v:77,121].
- **Claim pulse.** `sirv_plic_man` exports its per-source claim pulses; bit 15 is `hmr_claim` [E: 01_rtl/src/perips/sirv_plic_man.v:521].
- **Retract.** A per-source retract input clears the pending bit and releases the gateway, as a claim + complete would [E: sirv_plic_man.v:217,233].
- **Memory interrupt and core-error interrupt.** At equal priority ID 14 is served before ID 15. This order is harmless: a memory error is outvoted and needs no core recovery (§4.10).
- **Triplication (F-9).** `sirv_plic_top` holds three `sirv_plic_man` copies by default.
- **Priority.** 3-bit priorities; on equal priority the lower ID wins [E: sirv_plic_man.v:324]. So on a tie HMR (15) loses to IDs 1–14 and beats ID 16 (`gpioB_irq`). Firmware must give HMR a strictly lower priority than the IO sources (§6).


### 4.10 TMR memories: three ITCM and three DTCM copies (`tcm_voter`, `tcm_scrubber`)
Added 2026-10-08 (author decisions: option "voted command in, voted data out", approval of the port change and of the register-map change). Proposal and design reasons: `00_spec/tmr_tcm_architecture.md`.

**Structure.**
- `e203_cpu_triple` holds three copies of `e203_itcm_ctrl` and `e203_dtcm_ctrl` (`gen_tcm[0..2]`), each with `DONT_TOUCH` [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:1175-1281]. `e203_cpu_top` holds three copies of `e203_srams` (`gen_srams[0..2]`, ITCM RAM + DTCM RAM), each with `DONT_TOUCH` [E: 01_rtl/src/core/e203_cpu_top.v:599-634]. Controller copy *i* drives RAM copy *i*.
- **Command path.** All three copies receive the same command: the voted command of the three cores on the fetch and load/store ports, exactly as the single controller did before [E: e203_cpu_triple.sv:1181-1204]. A wrong store of a faulty core is therefore outvoted and never reaches a memory.
- **Response path.** `tcm_voter` returns the bitwise majority of the three responses (ready, valid, error, hold-up, read data, active) to the cores [E: 01_rtl/src/redundancy_cell/tcm_voter.sv:142-164]. A wrong word in one copy is outvoted; the three cores stay in step and no core recovery is needed.
- The memory clocks `clk_itcm` / `clk_dtcm` and the resets are shared by the three copies (single clock and reset control, §1.3).

**Compare (`tcm_voter`).**

| What | When | Reported as |
|---|---|---|
| Control signals of every port (ready, valid, error, hold-up, active) | Every cycle | `ITCM_ERR[i]` / `DTCM_ERR[i]` and `TCM_CTRL_ERR` |
| Read data of a port | Only in the cycle in which the response of a **read** is handed over (`rsp_valid & rsp_ready`) | `ITCM_ERR[i]` / `DTCM_ERR[i]`, with the address of the last command of that port |

- Write responses and idle RAM outputs are not compared, so stale or unknown RAM output cannot raise an error (same rule as K-19) [E: tcm_voter.sv:210-214,219-246].
- The error report is registered: it reaches the HMR controller one cycle after the mismatch. Without this stage the path into the memory-error counter missed 50 MHz by 0.017 ns [E: tcm_voter.sv:260-288], [E: 04_synth/reports/impl_ooc_cputop_20261008_summary.rpt].
- `tcm_voter` and its small command trackers run on `clk_aon` / `rst_dtcm`, as `triple_unit` does [E: e203_cpu_triple.sv:1287-1290].

**Scrubber (`tcm_scrubber`).**
- It sits on the EXT port of the three ITCM controllers. That port was unused (tied to 0 at the SoC top); the external agent still passes through while the scrubber is idle [E: 01_rtl/src/redundancy_cell/tcm_scrubber.sv:127-138].
- When `SCRUB_EN` = 1 it reads one 32-bit word every `SCRUB_INTERVAL` idle cycles and walks through the whole ITCM (16 384 reads for one pass). `tcm_voter` compares the three answers; a difference sets `ITCM_ERR[i]` and `SCRUB_HIT`. Each finished pass increments `HMR_SCRUB_CNT` [E: tcm_scrubber.sv:92,141].
- It only reads. A fault inside the scrubber cannot change the memories.
- Cost: the EXT port has priority over the fetch inside the ITCM controller, so each scrub read can delay the fetch by one cycle.

**Repair (software).** The hardware masks and reports; the repair is done by the memory-interrupt handler (§6):
- *Rewrite:* load the word and store it again. The load returns the majority; the store reaches all three copies. Works for the ITCM and the DTCM.
- *Reload (ITCM only):* copy the word, or the whole code, from the code image in the SPI flash (SPI load flow, §7.1). This also repairs the case where the majority itself is wrong.

**Resynchronisation of a controller copy (K-29, 2026-10-11).**
- *Problem.* One upset can leave a memory controller copy busy for ever. With a false "response valid", the arbiter of that copy has no outstanding request and never takes the response [E: 01_rtl/src/general/sirv_gnrl_icbs.v:273-274]; the controller stage then never accepts another command [E: 01_rtl/src/general/sirv_gnrl_bufs.v:84]. A false "outstanding" flag in the arbiter blocks the copy in the same way. The copy is outvoted, but it is lost, and its mismatch is flagged in every cycle.
- *Cure.* `tcm_voter` remembers that a control signal of a copy differed. At the first cycle in which the majority of that memory is idle (no command valid, nothing outstanding) it resets the controller for two cycles. During these two cycles no command of that memory may start: the command ready to the cores is forced to 0, and the command valid into the three controllers is forced to 0. After the reset all copies are idle, i.e. in the same state [E: 01_rtl/src/redundancy_cell/tcm_voter.sv:308-406], [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:1183,1197,1218,1233,1243,1264,1279].
- *DTCM:* only the copy that differed is reset. *ITCM:* all three copies are reset together, because an ITCM controller has a hold-up flag that is usually 1; a copy reset alone would differ from the other two until the next fetch and would be reset again. After a common reset the fetch unit simply reads the RAM again.
- The memory clock is kept running during the two cycles, and the reset lasts two cycles, so that the flip-flop model of the simulation cannot keep a value loaded on the reset edge (same care as K-27).
- `HMR_MEM_STATUS[11]` (`TCM_RESYNC`) records that a resynchronisation happened.
- The ITCM part can be removed with the parameter `ITCM_RESYNC_EN` = 0 of `tcm_voter`; it adds one term to the command valid of the ITCM fetch path, which is the timing-critical path (§7.3).
- How long the copy stays out of step: until the next idle cycle of that memory. In the tests this was 2 cycles for the DTCM and 24 cycles for the ITCM (the fetch keeps the ITCM busy). During that time the memory interrupt can be raised again after the handler has cleared the flags.

**Known limitations.**
- `tcm_voter` and `tcm_scrubber` are single copies (same class as K-8).
- The same bit wrong in two copies gives a wrong majority and no flag. This needs two errors at the same time and is outside the fault model (§1.3).
- A write that a stuck controller copy missed before it was resynchronised (see "Resynchronisation" below) leaves a wrong word in that RAM copy. It is flagged and repaired when the word is next read; in the DTCM, which has no scrubber, it can stay unnoticed until then.
- *(Replaced 2026-10-11 by the resynchronisation below.)* A controller copy that is upset is flagged (`TCM_CTRL_ERR`) but not resynchronised by hardware. It was not tested whether it returns to step by itself [U].
- The reported address is the address of the last accepted command of the port. If a controller accepts a second command before the first response is taken, the address belongs to the second command [A].
- The DTCM has no scrubber. A DTCM error is found only when the word is read.
- In RTL simulation the RAM model shows a flipped bit at its output at once if the output still points to that word; a real block RAM keeps its output until the next read [A].

---

## 5. Recovery sequence

### 5.1 Trigger
An unmasked error (`|(error_o & ~HMR_ERROR_MASK)`) with `RCV_EN` = 1:

| Mode | Trigger of the restore |
|---|---|
| Interrupt-driven (`RCV_MODE` = 1, reset default) | `hmr_irq` is raised (if `IRQ_EN`). The restore starts when the CPU's trap handler **claims PLIC ID 15**. If the CPU is in another handler, the PLIC keeps ID 15 pending until that handler returns. |
| Watchdog | In interrupt-driven mode, if ID 15 is not claimed within `HMR_IRQ_TIMEOUT` cycles (default 10 000), the restore starts anyway. |
| Immediate (`RCV_MODE` = 0) | The restore starts one cycle after the error. |

Reset is never used to recover: a system reset resets all three cores together and clears the HMR state (author decision).

### 5.2 Sequence

| Step | Phase | What happens | Evidence |
|---|---|---|---|
| 1 | DRAIN | `recover_en` = 1. The cores stop dispatching new instructions. In-flight work (loads, mul/div, branches) finishes and is still captured by the shadows. In interrupt mode this includes the claim load, so the handler's register holds 15 afterwards. | [E: core/e203_ifu_ifetch.v:336-342] |
| 2 | FREEZE | The voted cores report quiet (or the 255-cycle drain timeout expires). The shadows freeze and the resume PC is latched. | [E: shadow_reg.sv:177,235] |
| 3 | CORE RESET | The three cores' pipelines are reset for 3 cycles. | [E: shadow_reg.sv:205] |
| 4 | RESTORE | The RF FSM writes x0..x31 and the CSR FSM writes 21 CSRs into all three cores, each word majority-voted from the three shadow copies. | [E: e023_rf_shadow.sv:185], [E: e203_csr_shadow.sv:1046] |
| 5 | PC RELOAD | One-cycle pipeline flush of all cores to the resume PC. | [E: shadow_reg.sv:246] |
| 6 | DONE | `o_recover_done` pulses; the controller drops `recover_en`, clears `IRQ_PEND`, counts `HMR_RCV_CNT`, waits 2 cycles, and is ready again. | [E: shadow_reg.sv:269] |

### 5.3 Fault model and coverage
- **Transient fault in one core** (state or output): detected, then all three cores are restored and resume at a precise instruction boundary. Verified for RF, CSR (`mepc`, `mtvec`), PC and bus faults on each core (§7.3).
- **Diverged control flow.** A core that takes a different path and issues its own bus transactions is recovered by the pipeline reset (K-24).
- **Permanent fault in one core.** After 3 recoveries in quick succession the core is masked (`PERM`); execution continues on the two healthy cores.
- **Not covered.** Two cores faulty at the same time; faults in the single-copy logic (§3.2); a second fault in another core during the interrupt-mode waiting window (§5.5).

### 5.4 Measured latency
All figures are simulation results in cycles of the CPU clock (`e203_cpu_triple.clk`, 24 ns in this testbench), from one run of the suite [E: 03_sim/logs/fi_suite_summary-r9_20261003.txt:6-33]. They are not yet in `05_results`.

| Quantity | Value | Evidence |
|---|---|---|
| Detection (injection → first voter error) | 1 cycle (RF, PC, bus), 2 cycles (`mepc`); 1–9 cycles with the interrupt firmware, depending on when the faulty value is next used | [E: fi_suite_summary-r9_20261003.txt:6-31] |
| Recovery, immediate mode (`recover_en` rise → done pulse) | 40 cycles; 41 for bus faults; 39 when the cores were asleep in WFI | [E: fi_suite_summary-r9_20261003.txt:6-18,32] |
| Recovery, interrupt mode | 42 cycles | [E: fi_suite_summary-r9_20261003.txt:23-30] |
| Recovery, watchdog-started | 46 cycles | [E: fi_suite_summary-r9_20261003.txt:31] |
| Recovery with the C firmware (`fi_irq_c.c`) | 44 cycles interrupt mode, 44 watchdog-started, 39 from WFI. The difference from the assembly firmware is only the drain phase (6 instead of 4 cycles; 6 instead of 8 after the watchdog); everything after the freeze is identical | [E: 03_sim/logs/fi_suite_summary-r6_20261004.txt:34-43], [E: 03_sim/logs/waves/irqc-single-rcvlen-k27_1_20261004.vcd], [E: 03_sim/logs/waves/irqc-tmo-rcvlen-k27_1_20261004.vcd] |
| Recovery while executing from the mask ROM (immediate mode) | 45 to 47 cycles (drain 7 to 9: it waits for the 5-cycle ROM fetch) | [E: 03_sim/logs/fi_suite_summary-r6_20261004.txt:45-46], [E: 03_sim/logs/waves/rom-pc-c1-t8-k27_1_20261004.vcd] |
| HMR interrupt → claim of ID 15, no other handler running | 21 cycles | [E: 03_sim/logs/fi-irq-single-irq-single-rf-c1-r3_1_20261003.log] |
| HMR interrupt → claim, raised while an IO handler was running | 556 cycles (the IO handler's remaining run time) | [E: 03_sim/logs/fi-irq-nested-irq-nested-rf-c1-r5_1_20261003.log] |
| Watchdog | recovery started 10 001 cycles after the interrupt was raised | [E: 03_sim/logs/fi-irq-tmo-irq-tmo-rf-c1-r6_1_20261003.log] |

The recovery time is `drain + 38` cycles: after the freeze come 4 cycles for the core pipeline reset, 32 register writes (the 21 CSR writes run in parallel), and 2 cycles for the PC reload and the done pulse. Only the drain varies. It lasts until the three cores report quiet, so it depends on the instructions in flight when the recovery starts: 1 cycle from WFI, 2 in immediate mode, 4 (assembly) or 6 (C) after a claim, 8 (assembly) or 6 (C) after the watchdog, 7 to 9 when the next fetch comes from the mask ROM, in the measured cases [E: 03_sim/logs/waves/imm-rf-c1_1_20261003.vcd], [E: 03_sim/logs/waves/plic-single_1_20261003.vcd], [E: 03_sim/logs/waves/plic-watchdog_1_20261003.vcd], [E: 03_sim/logs/waves/irqc-single-rcvlen-k27_1_20261004.vcd], [E: 03_sim/logs/waves/irqc-tmo-rcvlen-k27_1_20261004.vcd], [E: 03_sim/logs/waves/rom-pc-c1-t8-k27_1_20261004.vcd]. Since K-27 the drain also waits for the fetch issued ahead of the blocked instruction; this left the assembly cases unchanged and added one cycle to the C claim case. The WFI value and the ROM value of 9 are derived from the totals, not read from a waveform [A]. The drain is bounded by the 255-cycle drain timeout (§4.6).

### 5.5 Vulnerability window (interrupt-driven mode)
From detection until the claim of ID 15, the faulty core is only outvoted, not repaired. The window is bounded by the longest higher-priority handler and by the watchdog. A second fault in another core during this window defeats TMR [A].

### 5.6 Known limitations
- **Drain timeout.** If the freeze is forced (`DRAIN_TMO`), the resume point may be imprecise.
- **`mcycle`.** The shadow's `mcycle` counts on the TMR unit's clock, so after a restore the cores' `mcycle` can differ from an uninterrupted run [U].
- **Debug CSRs** are not shadowed or restored.
- **Retry limit** can mask a healthy core if two independent transient faults hit the same core within 64 cycles three times in a row [A].

---

## 6. Software / memory map interface

| Item | Value | Evidence |
|---|---|---|
| HMR registers | base `0x1001_2000` (GPIOA's APB bridge; GPIOA itself is not used) | [E: 01_rtl/src/subsys/e203_subsys_perips.v:373,918-941] |
| PLIC priority of source *n* | `0x0C00_0000 + 4n` (HMR: `0x0C00_003C`) | [E: 01_rtl/src/perips/sirv_plic_man.v:413] |
| PLIC enable, target 0 | `0x0C00_2000` (bit 15 = HMR) | [E: sirv_plic_man.v:429] |
| PLIC threshold / claim-complete | `0x0C20_0000` / `0x0C20_0004` | [E: sirv_plic_man.v:436-437] |

Firmware rules:
1. **Priority.** Give HMR (ID 15) a strictly lower priority than every enabled IO source (e.g. HMR = 1, IO ≥ 2). The hardware tie-break alone does not put HMR below ID 16.
2. **Enable order.** Set the PLIC priorities, threshold and enables, install the trap handler, then write `HMR_ENABLE` = 7 (`RCV_EN | RCV_MODE | IRQ_EN`), then enable `mie.MEIE` and `mstatus.MIE`.
3. **Handler.** Claim from the PLIC. If the ID is 15, the recovery has already run by the time the next instruction executes; the handler may read `HMR_STATUS` to log which core failed, then writes complete and returns with `mret`.
4. **Old firmware.** Writing `HMR_ENABLE` = 1 selects immediate hardware recovery, as before F-1.
5. **Memory interrupt (ID 14, §4.10).** Enable it with `HMR_MEM_CTRL[0]` and with PLIC bit 14. In the handler: (a) claim; (b) read `HMR_MEM_STATUS`; (c) if an `ITCM_ERR` bit is set, read `HMR_ITCM_ERR_ADDR`, round it down to 8 bytes and repair the two 32-bit halves of the word at `0x8000_0000 + offset`, by rewriting them or by reloading them from the code image; (d) if a `DTCM_ERR` bit is set, read `HMR_DTCM_ERR_ADDR`, round it down to 4 bytes and rewrite the word at `0x9000_0000 + offset`; (e) write the value read back to `HMR_MEM_STATUS` to clear the flags, **after** the repair; (f) complete. Reference implementation: `irq_handler` in [02_tb/sw/fi_tests/fi_mem.S](../02_tb/sw/fi_tests/fi_mem.S).
6. **Reload assumes read-only code.** A reload from the code image overwrites what is in the ITCM. Programs that keep variables in the ITCM (as the test programs do) must reload only the code part, or only the failed word.
7. **Initialise every integer register at boot** (x1–x31) before C code or an interrupt handler runs. A handler saves registers that were never written; in lockstep their reset content is not guaranteed to agree between replicas, and with the DTCM ECC such a value is stored and read back. In 4-state simulation the unknown value propagates and hangs the core (observed with the `fi-irqc-*` firmware; fixed in `env/p/rvtest_crt.S`).
8. **PLIC ID 16 is a shared source** since F-5 (`gpioB | gpioA | i2c1 | dma`). Its handler must read the peripheral status and clear every requester, otherwise the level request re-pends.

Reference implementations: `hmr_plic_init` and `irq_handler` in [02_tb/sw/fi_tests/fi_irq.S](../02_tb/sw/fi_tests/fi_irq.S) (assembly), and `hmr_plic_init()`, `trap_entry` and `trap_handler()` in [02_tb/sw/fi_tests/fi_irq_c.c](../02_tb/sw/fi_tests/fi_irq_c.c) (C). Both also have a three-level variant (GPIO priority 3, HMR 2, UART0 1).

```c
#define HMR_BASE         0x10012000u
#define HMR_ENABLE       (*(volatile unsigned *)(HMR_BASE + 0x00))
#define HMR_STATUS       (*(volatile unsigned *)(HMR_BASE + 0x08))
#define PLIC_PRIO(n)     (*(volatile unsigned *)(0x0C000000u + 4u * (n)))
#define PLIC_ENABLE0     (*(volatile unsigned *)0x0C002000u)
#define PLIC_THRESHOLD0  (*(volatile unsigned *)0x0C200000u)
#define PLIC_CLAIM0      (*(volatile unsigned *)0x0C200004u)

void hmr_plic_init(void) {
    PLIC_PRIO(15) = 1;            /* HMR: lowest */
    PLIC_PRIO(16) = 2;            /* each used IO source: higher */
    PLIC_THRESHOLD0 = 0;
    PLIC_ENABLE0 = (1u << 15) | (1u << 16);
    HMR_ENABLE = 7;               /* RCV_EN | RCV_MODE | IRQ_EN */
    /* then: install mtvec, set mie.MEIE and mstatus.MIE */
}
```

---

## 7. Verification and implementation flow

### 7.1 Scripts

| Flow | Script | Notes |
|---|---|---|
| ISA regression (no faults) | `03_sim/scripts/xsim/run_isa_regression.sh` | Every `rv32*-p-*` image; one log per test + summary |
| Fault-injection suite | `03_sim/scripts/xsim/run_fi_suite.sh [--only <regex>]` | Builds the firmware, compiles once, one log per case + summary. 66 cases since 2026-10-11. Memory faults: `+FI_TARGET=itcm|dtcm +FI_CORE=<copy> +FI_ADDR=<hex offset> +FI_BIT=<n>` flips one bit in one RAM copy; `+FI_TARGET=tcmctl +FI_REG=holdup|irsp|drsp|dfifo|ififo` flips a state flip-flop of one memory controller copy; `+FI_MEM2=...` adds a second, memory fault to another fault; `+FI_CMT_TRACE`, `+FI_IFU_TRACE`, `+FI_SCRUB_TRACE` print traces (`tb_fault_inject.svh`); the testbench fills all RAM copies with 0 at the start, as block RAM on the FPGA |
| SPI load case | `03_sim/scripts/xsim/run_spi_load.sh <image> [+plusargs]` | Compiles the testbench with the define `SPI_LOAD` into its own snapshot. The testbench does not write the ITCM; an SPI flash model on QSPI0 (`02_tb/tests/tb_spi_flash.svh`) holds the loader (`02_tb/sw/spi_loader/spi_loader.S`) and the program image; the CPU boots from the flash and the loader copies the image into the ITCM. Without the define the other flows are unchanged |
| Single test | `03_sim/scripts/xsim/run_xsim.sh <test> [+plusargs]` | |
| FI firmware build | `02_tb/sw/fi_tests/build_fi_tests.sh` | `fi_sum.S` (immediate mode), `fi_irq.S` (interrupt mode, WFI), `fi_irq_c.c` (the interrupt-mode flow in C) |
| Vivado OOC synthesis | `04_synth/scripts/synth_ooc.tcl` (one Vivado process, run from PowerShell or cmd) | Part `xc7k325tffg900-2`, 50 MHz constraint (`ooc_50mhz.xdc`), `FPGA_SOURCE` defined (K-20). Synthesis only; writes a summary with the flip-flop count of each core and of the shadow storage. Last run on 2026-10-05 (§7.3) |
| Vivado OOC place and route | `04_synth/scripts/impl_ooc.tcl` (one Vivado process, run from PowerShell or cmd, from a scratch directory such as `04_synth/work/impl_ooc`) | Same part, sources, defines and constraint as the synthesis script, then `opt_design`, `place_design`, `phys_opt_design`, `route_design`. The clock port is declared as driven by a global buffer (`HD.CLK_SRC`). A second argument `explore` selects stronger timing-driven settings (reports tagged `explore`). Optional argument `-tclargs e203_cpu_top` implements the CPU together with the two RAMs and adds the block-RAM paths to the summary (reports tagged `cputop`). Writes summary, utilization, timing and route-status reports and a routed checkpoint. Last run on 2026-10-05, 472 s (§7.3) |
| Vivado project flow | `04_synth/scripts/regen_vivado.sh` (`create_project.tcl`, `run_synth.tcl`) | Same sources and options in project mode. **Not yet run** [U] |
| Redundancy check | `04_synth/scripts/check_tmr_merge.tcl` | Synthesises `e203_rf_shadow` alone and reports whether its three copies are kept (K-28) |
| Timing analysis | `04_synth/scripts/timing_analysis.tcl` | Synthesises the TMR design and the plain single-core `e203_cpu` with the same options; failing endpoints per block and the worst path between each pair of blocks |
| VCS (2026-10-03, updated 2026-10-04) | `03_sim/scripts/vcs/Makefile` (`make check / compile / run / isa / fi / waves`) | Mirrors the xsim flow: same 148 sources, defines, images and the same 39 FI cases (`fi_cases.txt` is identical to the xsim suite list); 7 waveform cases including the three-level priority case. `make check` needs no VCS and verifies that every case has its image and that every plusarg is read by the testbench. The recipes were checked with a stand-in simulator only; **it has not been run with VCS** [U] |
| VCS / iverilog (legacy) | `03_sim/scripts/Makefile`, `bin/run_regression.sh` | Not run after the folder move; stages only `*.v`, so it builds without fault injection [U] |

### 7.2 Testbench
- Directed tests on `02_tb/tests/tb_top.v`; there is no UVM yet (differs from CLAUDE.md §4).
- Fault injection: `02_tb/tests/tb_fault_inject.svh`, controlled by plusargs (`+FI_TARGET=rf|csr|pc|bus|pcout`, `+FI_CORE`, `+FI_REG`, `+FI_BIT`, `+FI_MODE=transient|permanent`, `+FI_TIME`, `+FI_IO_IRQ`, `+FI_UART_IRQ`). `+FI_IO_IRQ` pulses PLIC source 16 (GPIO, `gpioB`); `+FI_UART_IRQ` pulses PLIC source 3 (UART0).
- Pass criterion: `x3 == 1` at the end-of-test PC, plus the fault-injection checks: detection, expected number of recoveries, cores agree at the end, no X on the voter error while the HMR controller is out of reset.
- The pass checks compare the program result and the firmware's own counters; the timing figures come from DUT probes, not from a reference model.

### 7.3 Results

> **Note (2026-10-16).** On the author's request, development run logs (names with `-dev`, `-dev2-` to `-dev4-`), logs that no document referred to, and the full-signal waveform databases of 2026-10-03 were deleted (list: `03_sim/logs/cleanup_deleted_20261016.txt`). Evidence references to those files in this document are kept as history; the files no longer exist. The suite and regression summaries they belong to are kept.
**Current state (2026-10-11, three ITCM and three DTCM copies, K-29 and K-30 fixed): fault-injection suite 66 PASS / 0 FAIL, ISA regression 39 PASS / 0 FAIL, SPI load cases 6 PASS / 0 FAIL** [E: 03_sim/logs/fi_suite_summary-r2_20261011.txt:72], [E: 03_sim/logs/isa_regression_summary-r2_20261011.txt:43], [E: 03_sim/logs/rv32ui-p-add-spiload-r2_1_20261011.log:624], [E: 03_sim/logs/fi-mem-reload-spiload-itcm-c1-r2_1_20261011.log:76], [E: 03_sim/logs/fi-mem-reloadall-spiload-itcm-c2-r2_1_20261011.log:76]. The 66 cases are the 42 cases from before the memory change, 11 memory cases of 2026-10-08, 8 cases of 2026-10-11 (controller upset, memory error together with a core error) and 5 regression cases for K-29. No known failing scenario is left outside the suite. The table and the measurements for the 42 earlier cases describe runs of 2026-10-04; all of them were repeated on the present design and pass. Earlier states: suite 61 / 61 before the K-29 fix [E: 03_sim/logs/fi_suite_summary_20261011.txt:67]; 53 / 53 on 2026-10-08 [E: 03_sim/logs/fi_suite_summary-r4_20261008.txt:59].

**TMR memories (2026-10-08, §4.10).** One bit is flipped in one RAM copy while the firmware `fi_mem.S` runs with the memory interrupt on.

| Case | Fault | Result |
|---|---|---|
| ITCM, executed code word (offset 0x800), copies 0 / 1 / 2 | bit 20 | PASS ×3: flagged on the right copy 3 cycles after the injection, one interrupt, word rewritten, no core recovery |
| ITCM, same word, upper half | bit 45, copy 2 | PASS |
| ITCM, constant read by the program (offset 0x900) | bit 4, copy 1 | PASS |
| DTCM word read by the program (offset 0x100), copies 0 / 1 / 2 | bit 9 | PASS ×3 |
| ITCM word the program never touches (offset 0x3000), scrubber on | bit 13, copy 2 | PASS: found by the scrubber (`SCRUB_HIT`), repaired |
| No fault, memory interrupt on | – | PASS: no flag, no interrupt |
| No fault, scrubber on for one full pass | – | PASS: no flag, `HMR_SCRUB_CNT` = 1 |

- Evidence: [E: 03_sim/logs/fi_suite_summary-r4_20261008.txt:47-57]; for example [E: 03_sim/logs/fi-mem-mem-itcm-code-c1_1_20261008.log:70], [E: 03_sim/logs/fi-mem-mem-dtcm-c1_1_20261008.log:70], [E: 03_sim/logs/fi-mem-scrub-mem-scrub-c2_1_20261008.log:70].
- In every case the program result is correct, `HMR_RCV_CNT` stays 0, the error address register holds the injected offset, and the flags are 0 at the end.
- **New checks in every test of the suite** (also the 42 earlier ones): no error event of `tcm_voter` outside the injected copy, no X on these events, and the three copies of the ITCM and of the DTCM are word-for-word identical at the end of the test. The second check shows that a core fault with a store in progress does not leave one DTCM copy different (cases `bus-dtcmwdata-c0/1/2`).
- **Reload from the SPI flash** (SPI load flow): with `fi-mem-reload` the handler reloads the failed 64-bit word from the code image in the flash; with `fi-mem-reloadall` it reloads the whole code (about 2.8 KB). Both pass [E: 03_sim/logs/fi-mem-reload-spiload-itcm-c1_1_20261008.log:73], [E: 03_sim/logs/fi-mem-reloadall-spiload-itcm-c2_1_20261008.log:73]. The reload of the whole code takes about 3.65 ms of simulated time more than the reload of one word, which is 151 951 CPU clock cycles of 24 ns [E: 03_sim/logs/fi-mem-reloadall-spiload-itcm-c2_1_20261011.log], [E: 03_sim/logs/fi-mem-reload-spiload-itcm-c1_1_20261011.log] (difference of the two "test end at cycle" lines).
- **Scrubber speed (corrected 2026-10-11).** The scrubber reads one word every 5 CPU clock cycles with `SCRUB_INTERVAL` = 2 (3 idle, about 1 waiting for the command, 1 for the response), for the whole pass: 16 416 reads in 82 680 cycles. One pass over the ITCM is therefore about 82 000 cycles [E: 03_sim/logs/fi-mem-scrubclean-dev2-scrubtrace-r2_1_20261011.log:623]. The figure "about 500 000 cycles" in version 0.19 of this document was a unit mistake: it was read from the end-of-test counter of `tb_top.v`, which counts the 4 ns testbench clock, while all other cycle numbers count CPU clock cycles.
- **Two cycle counters in the logs.** The fault-injection report counts CPU clock cycles (`e203_cpu_triple.clk`). The line "The test ending reached at cycle" of `tb_top.v` counts the 4 ns testbench clock. The two are equal until the start code of the test program switches the clock to the PLL with an output divider; after that the CPU clock period is 24 ns [E: 02_tb/sw/riscv-tools/riscv-tests/env/p/riscv_test.h:1755,1788]. The SPI load runs before that switch, so its load time (about 468 000 cycles) is the same in both counters.

**Open items of version 0.19, tested on 2026-10-11.**

| Item | Cases | Result |
|---|---|---|
| Upset of the ITCM hold-up flag in controller copy 0 / 1 / 2 | `mem-ctl-holdup-c0/1/2` | PASS ×3: flagged on that copy (`TCM_CTRL_ERR`), 2 mismatch cycles, the copy is back in step, no core recovery |
| Upset of the ITCM response-valid flag in controller copy 1 | `mem-ctl-irsp-c1` | PASS: same behaviour |
| Upset of the DTCM response-valid flag in controller copy 0 / 1 / 2 | `mem-ctl-drsp-c0/1/2` | **Failed ×3 before the K-29 fix** (the copy never came back in step: 56 393 mismatch cycles until the timeout). **PASS ×3 after the fix**: flagged 1 cycle after the upset, the copy is reset 2 cycles after the upset, 2 mismatch cycles in total |
| Upset of the "outstanding" flag of the DTCM arbiter (copy 1), added with the fix | `mem-ctl-dfifo-c1` | PASS: same behaviour as above |
| Upset of the "outstanding" flag of the ITCM arbiter (copy 1), added with the fix | `mem-ctl-ififo-c1` | Failed before the ITCM part of the fix (copy stuck, and the ITCM copies differed in 2 words at the end because the stuck copy missed the repair writes). PASS after it: the three ITCM controller copies are reset 24 cycles after the upset; the memory interrupt is taken twice |
| Core fault (register file, core 1) and ITCM error (copy 2, and copy 1) injected in the same cycle | `mem-core-rf-c1-itcm-c2`, `mem-core-rf-c1-itcm-c1` | PASS: one core recovery, one memory interrupt, word repaired |
| Core fault (core 0) and DTCM error (copy 2) 3 cycles later, during the drain | `mem-core-rf-c0-dtcm-c2-t1003` | PASS after the K-30 fix (it failed before, see below) |
| PC fault (core 2) and ITCM error (copy 0) 10 cycles later, during the restore | `mem-core-pc-c2-itcm-c0-t1010` | PASS: the wrong word is first read when the cores resume; the error is flagged 3 cycles after the recovery and then served |

- Evidence for the failure before the fix: [E: 03_sim/logs/fi-mem-ctl-dev2-drsp-c2_1_20261011.log], [E: 03_sim/logs/fi-mem-ctl-dev2-drsp-c0_1_20261011.log], [E: 03_sim/logs/fi-mem-ctl-dev2-drsp-c1_1_20261011.log]. Cause and fix: §4.10 "Resynchronisation". Evidence after the fix: [E: 03_sim/logs/fi-mem-ctl-dev3-drsp-c2_1_20261011.log] and the suite [E: 03_sim/logs/fi_suite_summary-r2_20261011.txt:62-66]; four more injection times pass (`fi-mem-ctl-dev3-drsp-c1-t1001`, `-t1003`, `-t1005`, `-t1008`), and the arbiter flag on all three copies of both memories (`fi-mem-ctl-dev3-dfifo-c0/1/2`, `fi-mem-ctl-dev4-ififo-c0/1/2`). ITCM arbiter flag before the ITCM part of the fix: [E: 03_sim/logs/fi-mem-ctl-dev3-ififo-c1_1_20261011.log].
- **K-30, found by these tests.** The firmware `fi-mem-core` with a core fault alone ended in an illegal-instruction trap after the recovery: the resume PC 0x8000_0806 was right, but the next PC was 0x8000_080A instead of 0x8000_0808 [E: 03_sim/logs/fi-mem-core-dev2-rf-c0-ifutrace_1_20261011.log]. Cause and fix: §4.2 and §8.2. After the fix the same run continues at 0x806, 0x808, 0x80C [E: 03_sim/logs/fi-mem-core-dev2-k30fix-rf-c0_1_20261011.log] (this run has no memory fault, so the firmware check "one memory interrupt" fails by design; the PC sequence is the evidence); eight injection times that all resume at this PC pass [E: 03_sim/logs/fi-mem-core-dev2-k30sweep-t1000_1_20261011.log] (and `-t1001` to `-t1007`).
- Still not tested: a fault in `tcm_voter` or `tcm_scrubber`; other state flip-flops of the memory controllers (arbiter, bypass buffer); a randomized choice of address, bit and time [U].

**Fault-injection suite before the memory change: 42 PASS / 0 FAIL** after the fixes K-26 / K-27 / K-28 [E: 03_sim/logs/fi_suite_summary-r6_20261004.txt:48]. The suite had 28 cases until 2026-10-03 [E: 03_sim/logs/fi_suite_summary-r9_20261003.txt:34]; the three-level priority case, the ten C-firmware cases and three regression cases for K-26 and K-27 were added on 2026-10-04. Case-by-case detail: [05_results/tmr_testcase_summary.md](../05_results/tmr_testcase_summary.md).

| Group | Cases | Result |
|---|---|---|
| Immediate mode: RF (x8), CSR (`mepc`), PC, DTCM write-data faults on cores 0/1/2 | 12 | PASS: 1 recovery each, cores agree, result correct |
| Permanent PC-output fault on core 0 | 1 | PASS: 3 recoveries, then core 0 masked and flagged `PERM`; result correct |
| Masked core (fault on a masked core) | 1 | PASS: no recovery |
| Counter / status check | 1 | PASS: `ERR_CNT` = 1, `RCV_CNT` = 1, sticky bit of the faulty core |
| Interrupt mode: RF fault on cores 0/1/2, PC fault, `mtvec` fault | 5 | PASS |
| Interrupt mode: fault while an IO handler runs (nested) | 1 | PASS: ID 15 held pending, claimed after the IO handler returns |
| Interrupt mode: priority (HMR 1, IO 2) and equal priority | 2 | PASS: IO first; on a tie ID 15 first |
| Interrupt mode: three priority levels (GPIO 3, HMR 2, UART0 1), all three pending | 1 | PASS: served in the order GPIO, HMR, UART, although UART0 has the lowest ID |
| Interrupt mode with the C firmware: RF fault on cores 0/1/2, PC fault, nested, priority, equal priority, watchdog, WFI, three levels | 10 | PASS: same outcomes as the assembly firmware |
| Watchdog (interrupts never enabled) | 1 | PASS: recovery after 10 001 cycles, no spurious interrupt afterwards |
| WFI (PC fault while asleep, IO interrupt wakes) | 1 | PASS |
| Immediate mode with interrupts enabled: IO interrupt arrives during the restore (K-26) | 1 | PASS: the interrupt is served once, after the recovery |
| Execution from the mask ROM: PC fault while a ROM fetch is in flight (K-27) | 2 | PASS: one recovery, the program returns from the ROM |
| Fault-free controls (ISA test, ISA test with permanent PC fault and HMR off, FI firmware without fault) | 3 | PASS |

**ISA regression: 39 of 39 PASS** in one run on 2026-10-04 after the fixes K-26 / K-27 / K-28, 0 compile warnings [E: 03_sim/logs/isa_regression_summary-r2_20261004.txt:43]. Only `rv32ui` images exist in `generated/`; `rv32um`/`rv32mi`/`rv32uc` images are not built yet [U].

**Synthesis (2026-10-05, 50 MHz constraint).** Out-of-context synthesis of `e203_cpu_triple` on `xc7k325tffg900-2` with `FPGA_SOURCE`: 0 errors, 0 critical warnings [E: 04_synth/reports/synth_ooc_20261005_summary.rpt]. Synthesis only, no place and route. The area is the same as in the first run of 2026-10-04 with the 150 MHz constraint.

| Block | Flip-flops | LUTs |
|---|---|---|
| Whole design | 10 181 | 17 987 |
| Each of the three cores | 1 813 | 4 312 |
| TMR unit (voter, HMR controller, shadows, sequencer) | 4 608 | 4 613 |
| of which RF shadow (3 × 31 × 32 bits) | 2 985 | 974 |
| of which CSR shadow | 1 377 | 1 028 |

- **Redundancy kept.** The three cores have the same size, so they are three separate copies; the RF shadow has all three copies (K-28). The per-block LUT split inside the TMR unit is approximate, because the hierarchy is flattened and rebuilt.
- **Timing: the 50 MHz target (T-1) is met in the post-synthesis estimate, with a small margin.** Worst setup slack is +0.378 ns against 20.000 ns; 0 of 22 680 endpoints fail; the worst path is 19.4 ns with 57 logic levels [E: 04_synth/reports/synth_ooc_20261005_timing.rpt:139], [E: 04_synth/reports/timing_analysis_20261005-r2.rpt]. The margin is 1.9 % of the period.
- **Place and route (2026-10-05): the 50 MHz target is met after routing.** Out-of-context implementation of `e203_cpu_triple` with the same constraint (`impl_ooc.tcl`): all 25 508 routable nets are fully routed, 0 nets with routing errors [E: 04_synth/reports/impl_ooc_20261005_route.rpt]. Worst setup slack +0.179 ns, worst hold slack +0.097 ns, 0 failing endpoints of 22 680 [E: 04_synth/reports/impl_ooc_20261005_timing.rpt:139]. Slack by stage: after synthesis +0.390 ns; after placement +0.549 ns (hold −0.021 ns, estimate before routing); after routing +0.179 ns (hold +0.097 ns). The worst routed path is 19.547 ns with 49 logic levels, from the instruction register of core 2 to `perm_q[2]` in the HMR controller, so it is again the error-detection path. The period that would just pass is 19.82 ns (50.5 MHz) [E: 04_synth/reports/impl_ooc_20261005_summary.rpt]. Cell counts after implementation: 10 181 flip-flops and 17 920 LUT cells; 1 813 flip-flops and 4 290 LUT cells per core; RF shadow 2 985 flip-flops, CSR shadow 1 377 flip-flops, so the three copies are kept [E: 04_synth/reports/impl_ooc_20261005_summary.rpt]. The Vivado utilization report gives 16 252 LUTs for the design and 3 829 per core [E: 04_synth/reports/impl_ooc_20261005_utilization.rpt:25]; it is lower than the cell count because LUT cells that share one physical LUT are counted once [A]. No errors and no critical warnings in the log.
- **Place and route with three memory copies (2026-10-08).** Top `e203_cpu_top` with 96 block RAMs (48 for the ITCM copies, 48 for the DTCM copies), 10 881 flip-flops, 19 865 LUT cells (18 505 LUTs in the utilization report). `tcm_voter` uses 450 LUTs and 124 flip-flops, the scrubber 66 and 34 [E: 04_synth/reports/impl_ooc_cputop_explore_20261008_utilization.rpt:25,107-108]. Timing, three runs:
  - Default tool settings, error report of `tcm_voter` not registered: worst slack **−0.017 ns**, 8 failing endpoints; worst path into the memory-error counter [E: 04_synth/reports/impl_ooc_cputop_20261008_summary.rpt]. This led to the register stage in `tcm_voter` (§4.10).
  - Default tool settings, registered error report: worst slack **−0.152 ns**, 9 failing endpoints, 49.6 MHz. The worst path is now the ITCM address: from a core instruction register through the voter and the ITCM controller to the address pins of the ITCM block RAMs (19.444 ns, 50 logic levels) [E: 04_synth/reports/impl_ooc_cputop_20261008_summary-r2.rpt].
  - Stronger timing-driven settings (`impl_ooc.tcl -tclargs e203_cpu_top explore`), same RTL: worst setup slack **+0.067 ns**, worst hold slack +0.104 ns, 0 failing endpoints of 27 217, all 28 109 routable nets routed; 50.2 MHz [E: 04_synth/reports/impl_ooc_cputop_explore_20261008_summary.rpt], [E: 04_synth/reports/impl_ooc_cputop_explore_20261008_timing.rpt:139], [E: 04_synth/reports/impl_ooc_cputop_explore_20261008_route.rpt].
  - **After the K-30 fix (2026-10-11)**, stronger settings, same flow: worst setup slack **+0.029 ns**, worst hold slack +0.058 ns, 0 failing endpoints of 27 256, all 28 177 routable nets routed; 50.1 MHz. The worst path is again the ITCM address (19.359 ns, 47 logic levels) [E: 04_synth/reports/impl_ooc_cputop_explore_20261011_summary.rpt], [E: 04_synth/reports/impl_ooc_cputop_explore_20261011_timing.rpt:139], [E: 04_synth/reports/impl_ooc_cputop_explore_20261011_route.rpt]. The design was not run again with the default settings after the fix [U].
  - **After the K-29 fix (2026-10-11)**, stronger settings, same flow: worst setup slack **+0.209 ns**, worst hold slack +0.090 ns, 0 failing endpoints of 27 243, all 28 127 routable nets routed; 50.5 MHz. Worst path: ITCM address, 19.310 ns, 47 logic levels [E: 04_synth/reports/impl_ooc_cputop_explore_20261011_summary-r2.rpt], [E: 04_synth/reports/impl_ooc_cputop_explore_20261011_timing-r2.rpt:139], [E: 04_synth/reports/impl_ooc_cputop_explore_20261011_route-r2.rpt]. The hold-off of the fix sits on the ITCM command valid; in this run it did not cost margin. The three runs with the stronger settings gave +0.067, +0.029 and +0.209 ns for nearly the same logic, so the margin of a single run says little: the spread between runs is larger than the margin [A].
  - **Conclusion.** With three memory copies the 50 MHz target is met only with the stronger tool settings, with 0.067, 0.029 and 0.209 ns of margin in three runs (before the K-30 fix, after it, and after the K-29 fix). The ITCM address path is the limit, as expected: the same address must reach 48 block RAMs instead of 16. The read side has more room (ITCM read data +0.547 ns, DTCM read data +3.266 ns). This is not a robust timing result; see §8.1.
- **SPI load case (2026-10-08).** *(Results of the first runs, before the memory change. The cases were repeated on the design with three memory copies, together with two reload cases: 6 of 6 pass* [E: 03_sim/logs/rv32ui-p-add-spiload-r5_1_20261008.log:623], [E: 03_sim/logs/fi-p-sum-spiload-nofault-r2_1_20261008.log:59], [E: 03_sim/logs/fi-p-sum-spiload-rf-c1-r2_1_20261008.log:76], [E: 03_sim/logs/fi-irq-single-spiload-rf-c1-r2_1_20261008.log:78]*; the testbench now checks all three ITCM copies against the image.)* With the testbench define `SPI_LOAD` the three cores boot from an SPI flash model at 0x2000_0000, a two-stage loader copies the program image into the ITCM and starts it. 4 of 4 cases pass: `rv32ui-p-add`; `fi-p-sum` without a fault; `fi-p-sum` and `fi-irq-single` with a register-file fault on core 1 after the load (one recovery each, 40 and 42 cycles). The ITCM content equals the image in every case (8 208 or 8 224 bytes, 0 mismatches) [E: 03_sim/logs/rv32ui-p-add-spiload-r4_1_20261008.log:614], [E: 03_sim/logs/fi-p-sum-spiload-nofault_1_20261008.log:56], [E: 03_sim/logs/fi-p-sum-spiload-rf-c1_1_20261008.log:73], [E: 03_sim/logs/fi-irq-single-spiload-rf-c1_1_20261008.log:75]. The load takes about 468 000 cycles at SPI clock = core clock / 6. SPI clock dividers 0 and 1 read wrong data with this flash model (one-bit shift); the cause inside the controller was not analysed [U]. After the testbench change the normal flow was repeated: FI suite 42 PASS / 0 FAIL, ISA regression 39 PASS / 0 FAIL [E: 03_sim/logs/fi_suite_summary_20261008.txt:48], [E: 03_sim/logs/isa_regression_summary_20261008.txt:43]. Details: `05_results/tmr_testcase_summary.md` §7.6.
- **Place and route with the RAMs inside (2026-10-05).** Same flow with top `e203_cpu_top` (TMR CPU plus the ITCM and DTCM RAMs, `impl_ooc.tcl -tclargs e203_cpu_top`), so that the paths from and to the block RAMs are timed. All 25 765 routable nets routed, 0 routing errors [E: 04_synth/reports/impl_ooc_cputop_20261005_route.rpt]. Worst setup slack +0.518 ns, worst hold slack +0.068 ns, 0 failing endpoints of 23 722 [E: 04_synth/reports/impl_ooc_cputop_20261005_timing.rpt:139]; 51.3 MHz. The worst path is again from a core instruction register into the HMR controller (19.190 ns, 54 logic levels). Block RAM paths [E: 04_synth/reports/impl_ooc_cputop_20261005_summary.rpt]: ITCM read data into the logic +1.911 ns (17.765 ns); logic to the ITCM address +0.574 ns (18.886 ns); DTCM read data into the logic +6.511 ns; logic to the DTCM +3.589 ns. 32 RAMB36 (16 for each memory), 10 206 flip-flops, 16 405 LUTs in the utilization report [E: 04_synth/reports/impl_ooc_cputop_20261005_utilization.rpt:25]. The block-RAM power-optimisation step of `opt_design` was left out because Vivado 2022.2 crashes in it on this design; it does not change the logic [A]. The two runs differ by 0.34 ns in worst slack (+0.179 and +0.518 ns) for the same CPU logic, so differences of this size are placement variation, not design differences [A].
- **Limits of this result.** The margin is 0.9 % of the period in the CPU-only run and 2.6 % in the run with the RAMs. Both runs are out of context: no I/O, no clock network of the SoC, no peripherals and no bus around the CPU. It is not a timing sign-off of the full SoC [U].
- **Published figures for comparison.** The vendor documentation sets the main clock of the HBirdv2 FPGA prototype to 16 MHz and gives no maximum frequency [C: nuclei_hbirdv2_doc]. A community report runs the E203 soft core at 32 MHz and sees timing violations above about 33 MHz; the board is not named [C: rvmcu_e203_clock_2021]. A port to an Intel FPGA board uses a 16 MHz clock input [C: thinkoco_de10nano_e203]. The last two entries are non-reviewed sources and carry STATUS = {U} in `references/references.bib` until the author confirms them.
- **Baseline.** The plain single-core `e203_cpu` built from the same core RTL (no voter, recovery inputs tied off) has +2.318 ns of slack at 20 ns (worst path 17.3 ns, 1 946 flip-flops, 4 470 LUTs) [E: 04_synth/reports/timing_analysis_20261005-r2.rpt].
- **Where the time goes.** Analysed with the earlier 150 MHz constraint, where the tool optimises hardest [E: 04_synth/reports/timing_analysis_20261005.rpt]: single core 16.4 ns (60.0 MHz), TMR design 18.7 ns (52.7 MHz). The core's own loop (instruction register, decode, ALU adder, commit and flush, next PC, fetch bridge, ITCM controller) is about 16 ns in both designs. Paths that return into a core or reach the ITCM controller are as fast with the voter as without it (16.2 to 16.4 ns). Only the 49 endpoints in the HMR controller are slower (up to 18.7 ns): after the core outputs the error-detection path adds 8 logic levels (compare, OR-reduce over all voted bits, error-counter enable). The shadow registers see at most 13.2 ns.
- **History.** With the original 150 MHz constraint the worst slack was −12.302 ns and 18 267 endpoints failed [E: 04_synth/reports/synth_ooc_20261004_timing.rpt:139]; this led to the change of T-1 (DECISIONS.md, 2026-10-05).
- **Proposed, not implemented.** Registering the voter's error vector before the HMR controller would remove the slowest path group and bring the TMR design to the single-core figure, at the cost of one more cycle before a recovery starts.

Not verified: implementation and timing sign-off of the full SoC [U]; a run on the Genesys2 board [U]; the VCS/iverilog flow [U]; randomized fault campaigns (the suite is directed: one bit, one injection time per case) [U].

---

## 8. Known issues and open questions (for review)

| # | Item | Evidence | Severity |
|---|---|---|---|
| K-1 | Port width mismatches and unconnected ports in the TMR layer. 9 width warnings and 6 unconnected-port warnings come from `redundancy_cell/` when xsim compiles it. Examples: `o_read_csr_dat` is an implicit 1-bit net on a 32-bit port (`e203_cpu_triple.sv:910`); `PADDR` 32→12 bits; `rd_sel` 1→2 bits; `test_mode` not connected on the RF shadow (matters only for a latch-based RF). | [E: 03_sim/logs/rv32ui-p-add_noseed_20261001_baseline.log:315-329] | Medium |
| K-2 | `o_pc_ena` needs both `done` pulses in the same cycle (§5.4). Recovery may never finish, or only after many FSM loops. | [E: shadow_reg.sv:87] | High [U] |
| K-3 | `o_pc_ena` is never cleared after recovery, so `pc_ena` stays 1 in every core afterwards | [E: shadow_reg.sv:84-88], [E: core/e203_ifu_ifetch.v:508] | High [U] |
| K-4 | `s_apb_addr` is an implicit 1-bit net, so registers alias | [E: csr_triple_controller.sv:42] | Medium |
| K-5 | CSR-group mismatch is excluded from `error_o` | [E: voter_logic.sv:527] | Medium [U] |
| K-6 | `HMR_ERROR_MASK` has no effect | [E: triple_unit.sv:106] | Low |
| K-7 | No status register: software cannot read which core failed, or an error/recovery count | §4.5 | Medium |
| K-8 | Voter, controller and restore FSMs are single points of failure | §3.2 | Design choice [A] |
| K-9 | Synthesis part is Artix-7 `xc7a200t`, not Genesys2 (Kintex-7 `xc7k325t`) | [E: 04_synth/scripts/create_project.tcl:14] | Medium |
| K-10 | `shadow_register` drives `wr_csr_nxt`, `dcsr_r`, `dpc_r` and `dscratch_r` (32-bit ports of `e203_csr_shadow`) from undeclared implicit 1-bit nets, so the debug CSRs in the shadow get 1-bit/X values | [E: shadow_reg.sv:140-146], [E: 03_sim/logs/rv32ui-p-add_noseed_20261001_baseline.log:320-323] | Medium |
| K-11 | Address widths do not match on the RF restore path: `o_rf_waddr` is 12 bits but drives the 5-bit `i_top_wbck_rdidx`, and the 5-bit `rf_waddr` drives a 12-bit port. Harmless for x0..x31 but should be cleaned up. | [E: triple_unit.sv:50], [E: 03_sim/logs/rv32ui-p-add_noseed_20261001_baseline.log:316,319] | Low |
| K-12 | The TB fault is a permanent PC force on core 0 only. There are no randomized SEU campaigns and no coverage of the RF/CSR/bus groups. | [E: 02_tb/tests/tb_top.v:101-103] | High for the thesis results |

> **Note.** Line references in K-1..K-12 above point to the pre-fix RTL, archived in `_archive/2026-10-01_2221_pre_tmr_fixes/`. §3–§7 were rewritten on 2026-10-03 and describe the current design.

### 8.1 Fix status after the 2026-10-01 fix round
Source: [E: 05_results/review_tmr_fixes_20261001.md].

| # | Status | Evidence / remark |
|---|---|---|
| K-1, K-10, K-11 | Fixed, verified at compile level | 0 warnings [E: 03_sim/logs/rv32ui-p-addi_noseed_20261001_implB.log] |
| K-2 | Fixed and verified (handshake completes) | done 35 cycles after `recover_en`↑ [E: 03_sim/logs/fi_suite_summary_20261001.txt:6]. Recovery itself did not succeed (K-13..K-15). |
| K-3 | Fixed, indirectly verified | `o_pc_ena` is a 1-cycle pulse; see review §2 |
| K-4 | Fixed and verified | Monitor-2 probe log; see review §2 |
| K-5 | Fixed, not verified; **harmful until K-13 is fixed** (`error_o` is X from cycle 1) | review §2 |
| K-6 | Fixed and verified (one case: core 2 masked) | fi-p-mask2 PASS [E: 03_sim/logs/fi_suite_summary_20261001.txt] |
| K-7 | Fixed, not verified (counters never read back non-X) | review §2 |
| K-8 | Not fixed (design choice) | — |
| K-9 | Fixed, not verified (synthesis not run on xc7k325t) [U] | [E: 04_synth/scripts/create_project.tcl:14] |
| K-12 | Partially fixed: directed FI suite exists; 3 PASS / 14 FAIL | [E: 03_sim/logs/fi_suite_summary_20261001.txt:23] |
| K-13 | **Fixed and verified (2026-10-02)**: CSR group no longer X; restore leaves the cores agreeing in all fault cases | [E: 03_sim/logs/rv32ui-p-add-k13k14_noseed_20261002.log:585], [E: 03_sim/logs/fi_suite_summary_20261002.txt:6-20] |
| K-14 | **Fixed and verified (2026-10-02)**: 36 RF/CSR clock edges per core during the 36-cycle recovery (was 5) | [E: 03_sim/logs/fi-p-sum-rf-c1_1_20261002.log:63] |
| F4 (K-16 symptom) | The mepc fault no longer livelocks: 1 recovery, as expected (was 857) | [E: 03_sim/logs/fi_suite_summary_20261002.txt:9-11] |
| FI suite after K-13/K-14 | Still 3 PASS / 14 FAIL, but every transient case now ends with exactly 1 recovery, cores agree, err_x=0; the only remaining failure is a wrong program result (x3=13/15), consistent with K-15 [A] | [E: 03_sim/logs/fi_suite_summary_20261002.txt:6-23] |
| K-15 | **Fixed and verified (2026-10-02)**: two-phase recovery (DRAIN, then RESTORE at the voted quiet point); resume PC = oldest unexecuted instruction; reload done as a pipeline flush. All RF/CSR/PC/bus fault cases on cores 0/1/2 now give a correct program result | [E: 03_sim/logs/fi_suite_summary-r3_20261002.txt:6-18] || K-18 | **Fixed and verified (2026-10-02)**: voted commit-stage trap/mret/instret updates feed the CSR shadow; the mepc fault cases pass | [E: 03_sim/logs/fi_suite_summary-r3_20261002.txt:9-11] || K-7 | **Now verified**: firmware reads HMR_ERR_CNT=1, HMR_RCV_CNT=1 after one recovery | [E: 03_sim/logs/fi-p-sum-rf-c1-r2_1_20261002.log:625] || FI suite after K-15/K-18 | **16 PASS / 1 FAIL**. Recovery latency 37 cycles (start → done pulse), detection 1–2 cycles. Only failure: cnt-rf-c1. Recovery succeeds there too, but HMR_STATUS sticky bits read X (K-19), and the firmware branches on X and times out | [E: 03_sim/logs/fi_suite_summary-r3_20261002.txt:6-23], [E: 03_sim/logs/fi-p-cnt-cnt-rf-c1-r2_1_20261002.log:57] |
| K-18 | **Fixed and verified (2026-10-02)**: voted commit-stage trap/mret/instret updates feed the CSR shadow; the mepc fault cases pass | [E: 03_sim/logs/fi_suite_summary-r3_20261002.txt:9-11] |
| K-7 | **Now verified**: firmware reads HMR_ERR_CNT=1, HMR_RCV_CNT=1 after one recovery | [E: 03_sim/logs/fi-p-sum-rf-c1-r2_1_20261002.log:625] |
| FI suite after K-15/K-18 | 16 PASS / 1 FAIL. Only failure: cnt-rf-c1, where HMR_STATUS sticky bits read X (K-19) | [E: 03_sim/logs/fi_suite_summary-r3_20261002.txt:6-23], [E: 03_sim/logs/fi-p-cnt-cnt-rf-c1-r2_1_20261002.log:57] |
| K-19 | **Fixed and verified (2026-10-02)**: voter compares data only while its valid/enable is 1; HMR_STATUS no longer reads X; the counter-check case passes | [E: 03_sim/logs/fi-p-cnt-cnt-rf-c1-r3_1_20261002.log:625] |
| K-24 (new, fixed 2026-10-03) | A core that diverged and issued its own bus transaction stalled after recovery (its load was voted off the bus, so it never got a response). Fixed with a 3-cycle core pipeline reset at the freeze point (author decision); memory, peripherals, PLIC and HMR are not reset | [E: 03_sim/logs/fi-irq-nested-rf-c1-trace_1_20261003.log], [E: 03_sim/logs/fi_suite_summary-r4_20261003.txt:23] |
| K-25 (new, open) | After a watchdog recovery the PLIC still holds ID 15 pending; once MIE is enabled the CPU takes one spurious HMR interrupt. No second recovery (controller idle), but the handler must tolerate it | [E: 03_sim/logs/fi-irq-tmo-irq-tmo-rf-c1_1_20261003.log] |
| F-1 | **Implemented and verified (2026-10-03)**: interrupt-driven recovery via PLIC ID 15; single, nested, priority, equal-priority and watchdog cases pass | [E: 03_sim/logs/fi_suite_summary-r4_20261003.txt:23-31] |
| FI suite after K-19, F-1, K-24 | **26 PASS / 0 FAIL**. Detection 1–9 cycles after injection. Recovery (recover_en rise → done pulse): 40 cycles immediate mode, 41 for bus faults, 42 interrupt mode, 46 watchdog case. IRQ → claim 21–22 cycles when no other handler is running | [E: 03_sim/logs/fi_suite_summary-r4_20261003.txt:6-32], [E: 03_sim/logs/fi-irq-single-irq-single-rf-c1_1_20261003.log] |
| K-25 | **Fixed and verified (2026-10-03)**: the controller retracts a pending PLIC ID 15 (3 cycles after IRQ_PEND clears) when a recovery ends without a claim; no spurious interrupt after a watchdog recovery | [E: 03_sim/logs/fi_suite_summary-r9_20261003.txt:31] |
| K-16 | **Fixed and verified (2026-10-03)**: retry limit (3 recoveries within 64 cycles → core masked, `PERM` flag) and 255-cycle drain timeout (`DRAIN_TMO` flag). Permanent-fault case passes. The drain timeout itself was not triggered by any test [U] | [E: 03_sim/logs/fi_suite_summary-r9_20261003.txt:18] |
| WFI | **Fixed and verified (2026-10-03)**: a core asleep in WFI reports quiet; a PC fault during sleep is recovered in 39 cycles | [E: 03_sim/logs/fi_suite_summary-r9_20261003.txt:32] |
| K-17 | **Fixed (2026-10-03)**: permanent net forces are re-applied every cycle, so they are really stuck (also `+LEGACY_PC_FORCE`) | [E: 03_sim/logs/fi-p-sum-perm-pcout-c0-r4_1_20261003.log] |
| K-20 | **Fixed, not verified**: synthesis defines `FPGA_SOURCE` (clock gates pass-through, FF register file); synthesis not run [U] | [E: 04_synth/scripts/create_project.tcl] |
| K-21 | **Fixed (2026-10-03)**: a test fails if `error_o` is X while the controller is out of reset and the three cores are not identical; a fault-free control run of the FI firmware is in the suite. Remaining simulation-only effect: identical X in all three cores still makes `error_o` X, so the sticky bits can read X in simulation until firmware clears them | [E: 03_sim/logs/fi_suite_summary-r9_20261003.txt:33], [E: 03_sim/logs/fi-irq-wfi-wfi-pc-c1-r4_1_20261003.log] |
| K-22 | **Fixed (2026-10-03)**: `03_sim/scripts/xsim/run_isa_regression.sh`; 39 of 39 ISA tests pass | [E: 03_sim/logs/isa_regression_summary_20261003.txt], [E: 03_sim/logs/isa_regression_summary-r2_20261003.txt] |
| K-23 | **Documented**: `i_voted_csr_*` are unused inputs (see §4.2); ports kept for compatibility | §4.2 |
| RCV_MODE reset value | **Confirmed by the author (2026-10-03)**: interrupt-driven mode (1) is the reset default | — |
| K-26 | **Fixed and verified (2026-10-04)**: the interrupt and debug-interrupt inputs of the cores are masked while the restore is active. IO interrupt 996 to 1044 cycles after arming (fault at 1000): 13 of 13 pass; before the fix 1004, 1012 and 1020 failed (interrupt lost, `mstatus.MIE` left 0) | [E: 03_sim/logs/fi-irq-immirq-k26fix-io1012_1_20261004.log], [E: 03_sim/logs/waves/immirq-io1012_1_20261004.vcd] |
| K-27 | **Fixed and verified (2026-10-04)**: the drain waits for the fetch issued ahead of the blocked instruction, and the core clocks run during the pipeline reset. PC fault 3 to 20 cycles after arming while the program visits the mask ROM: 18 of 18 pass; before the fix 5 to 10 hung. The hang itself came from the flip-flop simulation model (`qout_r <= #1 dnxt` kept a value loaded on the reset edge when the clock was gated off); hardware clears those flip-flops. Only the mask ROM (5-cycle fetch) is exercised; a slow memory such as the QSPI flash is not [U] | [E: 03_sim/logs/fi-rom-k27fix-t8_1_20261004.log], [E: 03_sim/logs/fi-rom-rom-pc-c1-t8_1_20261004.log], [E: 01_rtl/src/general/sirv_gnrl_dffs.v:59] |
| K-28 | **Fixed and verified by synthesis (2026-10-04)**: `DONT_TOUCH` on the three cores and on every shadow copy. RF shadow alone: 2 985 flip-flops (was 1 004). Full design: 1 813 flip-flops in each core | [E: 04_synth/reports/tmr_merge_check_20261004.rpt], [E: 04_synth/reports/tmr_merge_check_20261004-r2.rpt], [E: 04_synth/reports/synth_ooc_20261004_summary.rpt] |
| K-9 / K-20 | **Synthesis run (2026-10-04)** on `xc7k325tffg900-2` with `FPGA_SOURCE`: 10 181 flip-flops, 17 987 LUTs, 0 critical warnings. **The 150 MHz target was not met**: worst path 18.7 ns, about 53 MHz, post-synthesis estimate (§7.3) | [E: 04_synth/reports/synth_ooc_20261004_summary.rpt], [E: 04_synth/reports/synth_ooc_20261004_timing.rpt:139] |
| T-1 changed (2026-10-05) | **Author decision: 50 MHz** instead of 150 MHz. Synthesis with the 20 ns constraint: worst slack +0.378 ns, 0 failing endpoints; single-core baseline +2.318 ns. Post-synthesis estimates | [E: DECISIONS.md, entry 2026-10-05], [E: 04_synth/reports/synth_ooc_20261005_summary.rpt], [E: 04_synth/reports/timing_analysis_20261005-r2.rpt] |
| Place and route (2026-10-05) | Out-of-context place and route of `e203_cpu_triple` at 50 MHz: all nets routed, worst setup slack +0.179 ns, worst hold slack +0.097 ns, 0 failing endpoints, 50.5 MHz | [E: 04_synth/reports/impl_ooc_20261005_summary.rpt], [E: 04_synth/reports/impl_ooc_20261005_timing.rpt:139], [E: 04_synth/reports/impl_ooc_20261005_route.rpt] |
| TMR memories (2026-10-08) | **Implemented and verified in simulation**: three ITCM and three DTCM copies with voted command and voted response (`tcm_voter`), ITCM scrubber, registers 0x1C to 0x30, memory interrupt on PLIC ID 14 (§4.5, §4.9, §4.10). FI suite 53 / 53, ISA 39 / 39, SPI load 6 / 6 | [E: 03_sim/logs/fi_suite_summary-r4_20261008.txt:59], [E: 03_sim/logs/isa_regression_summary-r2_20261008.txt:43] |
| Timing with three memory copies (2026-10-08) | **50 MHz is met only with stronger place-and-route settings, by 0.067 ns.** With default settings the design fails by 0.152 ns on the ITCM address path (§7.3). Possible measures, none implemented: register the core error vector (does not help this path); a smaller ITCM; a lower target frequency; a private fetch address for each ITCM copy (changes the architecture, see `tmr_tcm_architecture.md` §3.3) | [E: 04_synth/reports/impl_ooc_cputop_20261008_summary-r2.rpt], [E: 04_synth/reports/impl_ooc_cputop_explore_20261008_summary.rpt] |
| K-30 (2026-10-11) | **Fixed and verified**: wrong PC after a recovery when the resume PC is the last half-word of an ITCM word (§8.2). A fetch response is no longer accepted while the fetch unit is halted. Before the fix: illegal-instruction trap after the recovery; after it: correct PC sequence, 8 injection times at the failing resume PC and a PC-fault sweep that resumes at every instruction of the test loop (0x800 to 0x810) pass | [E: 03_sim/logs/fi-mem-core-dev2-rf-c0-ifutrace_1_20261011.log], [E: 03_sim/logs/fi-mem-core-dev2-k30fix-rf-c0_1_20261011.log], [E: 03_sim/logs/fi-mem-core-dev2-pcsweep-t1003_1_20261011.log], [E: 03_sim/logs/fi_suite_summary_20261011.txt:64] |
| K-31 (2026-11-24) | **Fixed; regression recorded in docs/data/rtl-k31**: after a claim the level request `IRQ_PEND` stayed high until recovery completed, so the PLIC gateway re-pended ID 15 when the handler wrote complete and a second recovery-less handler ran after `mret`. `IRQ_PEND` now drops at the claim. Changes the STATUS[9] read-back during recovery (0 instead of 1) | [E: csr_triple_controller.sv, docs/defer-latency-testing.md] |
| K-29 (2026-10-11) | **Fixed and verified (2026-10-11)**: a memory controller copy that stays out of step is reset by `tcm_voter` at the next idle cycle of that memory, with the commands of that memory held off for two cycles (§4.10). Before the fix: DTCM response-valid upset failed on all three copies, ITCM arbiter upset failed. After it: 5 suite cases pass, plus the arbiter flag on all copies of both memories and four more injection times | [E: 03_sim/logs/fi-mem-ctl-dev2-drsp-c2_1_20261011.log], [E: 03_sim/logs/fi-mem-ctl-dev3-drsp-c2_1_20261011.log], [E: 03_sim/logs/fi_suite_summary-r2_20261011.txt:62-66] |
| Open items of v0.19, tested 2026-10-11 | Controller-copy upset: ITCM hold-up and response-valid cases pass; the DTCM case failed and led to K-29 (fixed, row above). Memory error together with a core error, also during the drain and the restore: 4 cases pass. Scrubber pass time: 82 000 cycles, the earlier figure was a unit mistake (§7.3) | [E: 03_sim/logs/fi_suite_summary_20261011.txt:58-65] |
| Still open | K-8 (single-copy voter/controller, design choice; now also `tcm_voter` and `tcm_scrubber`); timing: see the row above, full SoC not implemented; the error-vector register that would add margin on the HMR path is proposed, not implemented; TMR memories: faults in `tcm_voter` / `tcm_scrubber` not tested; of the controller flip-flops only the hold-up flag, the response-valid flags and the arbiter flags were tested; a write missed by a stuck controller copy before its resync is repaired only when the word is read; VCS flow not run; no randomized fault campaign; no UVM; drain timeout path untested; a fault during a slow bus fetch (flash) untested (the SPI load case of 2026-10-08 boots from the flash model without a fault). Review items of 2026-10-04 not addressed: a core masked as permanent still takes part in the vote; no scrubbing of latent errors and the shadow error flags are unconnected; the core pipeline reset is gated from a decoded counter; undriven bridge outputs of `triple_unit` share nets with the DTCM response; the HMR registers reuse the GPIOA address; `IRQ_PEND` cleared by software leaves the controller waiting for the watchdog; `HMR_ERR_CNT` counts rising edges; a permanent fault that returns later than 64 cycles is never masked | [E: CHANGELOG.md, entry "Design review: three confirmed problems"] |
| FI suite, 2026-10-03 | **28 PASS / 0 FAIL**; ISA regression 39 / 39 | [E: 03_sim/logs/fi_suite_summary-r9_20261003.txt:34] |
| FI suite, 2026-10-04 before the review fixes | **39 PASS / 0 FAIL** (28 earlier cases, one three-level priority case, ten C-firmware cases); ISA regression 39 / 39 in one run | [E: 03_sim/logs/fi_suite_summary-r4_20261004.txt:45], [E: 03_sim/logs/isa_regression_summary_20261004.txt:43] |
| FI suite, 2026-10-04 after K-26 / K-27 / K-28 (current) | **42 PASS / 0 FAIL**; ISA regression 39 / 39 in one run | [E: 03_sim/logs/fi_suite_summary-r6_20261004.txt:48], [E: 03_sim/logs/isa_regression_summary-r2_20261004.txt:43] |

### 8.2 New issues found in the fix round

| # | Item | Severity | Fix / approval |
|---|---|---|---|
| K-13 | Core outputs `o_csr_ena/idx/wr_en/rd_en/o_wbck_csr_dat` are declared but never driven, so the CSR voter group is X and the CSR shadow is empty | Critical | 5 assigns after core/e203_exu.v:943; no port change |
| K-14 | EXU clock is gated off during recovery, so the restore writes do not land | Critical | `core_exu_active \| (\|i_core_sel)` at e203_cpu_triple.sv:387; only after K-13; no port change |
| K-15 | Resume PC is the fetch PC; the pipeline is not drained or flushed, so execution resumes mid-instruction and re-executes retired instructions | Critical | Commit-stage resume PC + ifetch redirect; **needs author approval** (new core output) |
| K-16 | No retry limit and no RECOVER watchdog (permanent or unrepaired faults loop forever) | High | **Needs author approval** (new register field/parameter) |
| K-17 | TB "permanent" `force` behaves as a 1-cycle glitch in xsim (incl. `+LEGACY_PC_FORCE`) | Medium | TB-only fix |
| K-18 | CSR shadow ignores trap/mret updates (`cmt_*` inputs tied to 0) | High | **Needs author approval** (new core outputs) |
| K-19 | Voter compares don't-care data while valid/ena = 0; sticky bits take the raw error | Medium | Author decision on detection rules |
| K-20 | `FPGA_SOURCE` undefined in sim/synth, so latch-based clock gates would go into the Kintex-7 netlist | Medium | Author decision on FPGA build style |
| K-21 | TB does not fail on X on `error_o`; no fault-free control for the `fi-p-*` firmware | Low–Medium | TB fix |
| K-22 | Monitor-2 ISA regression ran outside `03_sim/scripts` (not reproducible as-is) | Low (policy) | Add a regression script |
| K-23 | `i_voted_csr_*` inputs are unused in the EXU; §4.2 is wrong | Low | Spec/RTL cleanup |
| K-26 (review 2026-10-04) | An interrupt that arrives while the restore is running is taken in the middle of it (`mstatus` and `mie` are restored first). `mstatus.MIE` is left 0 and the interrupt is never served | High | Mask the interrupt inputs of the cores while the restore is active; top level only, no port change |
| K-27 (review 2026-10-04) | Recovery hung all three cores when a bus fetch through the BIU was in flight at the core pipeline reset (K-24). Two parts: (a) the drain did not wait for the fetch issued ahead of the blocked instruction; (b) in RTL simulation a flip-flop that loads on the reset edge kept its value through the reset when its clock was gated off | High for code outside the ITCM | (a) quiet waits for the fetch response, inside the IFU; (b) core clocks forced on during the pipeline reset; no port change |
| K-28 (review 2026-10-04) | Vivado merges identical copies that have identical inputs: the triplicated shadow storage collapsed to one copy, and the three cores are built the same way | High for the FPGA build | `DONT_TOUCH` on the three core instances and on every shadow copy |
| K-29 (found and fixed 2026-10-11) | An upset of the response-valid flag in one **DTCM controller copy** leaves that copy out of step for ever. The copy is outvoted, so the results stay correct, but the mismatch is reported in every cycle: with the memory interrupt on, the handler cannot clear the flag and the program makes no progress. The copy also stops taking part, so the DTCM is no longer protected against a second error. The same upset in an ITCM controller copy, and an upset of the ITCM hold-up flag, heal within 2 cycles | High for the memory protection | **Fixed 2026-10-11** (author request): the controller copy is reset at the next idle cycle of that memory, with the commands held off for two cycles (§4.10). The same fix covers a false "outstanding" flag of the arbiter, for the DTCM and the ITCM. New status bit `HMR_MEM_STATUS[11]` |
| K-30 (found 2026-10-11, fixed) | **Wrong PC after a recovery.** During the restore the fetch unit is halted (`i_core_sel`), but it still accepted the response for the resume PC. The next request followed one cycle later, when the halt ended, and its PC increment was decoded from a response bus that no longer showed that instruction. Seen when the resume PC is the last half-word of a 64-bit ITCM word and holds a 16-bit instruction: the PC advanced by 4 instead of 2 and the cores took an illegal-instruction trap. Latent since K-15; no earlier test resumed at such a PC | Critical | **Fixed 2026-10-11**: a fetch response is not accepted while the fetch unit is halted, so response and next request are always in the same cycle (`e203_ifu_ifetch.v`). No port change |

---

## 9. New features (to be specified by the author)

> Copy the template below once per feature. Give each feature an ID (F-1, F-2, …). Section 1–8 should be updated when a feature is accepted.

### F-x: _<feature name>_
- **Motivation / problem solved:** _(link to a K-item if applicable)_
- **Requirement(s):**
  - REQ-F-x.1: _The design shall …_
- **Affected modules / ports:** _(§3.3 of CLAUDE.md: port or protocol changes need approval)_
- **Registers / software interface:**
- **Timing / area budget:** _(vs. T-1 Fmax = 50 MHz)_
- **Verification:** _test name(s), fault injection scenario, pass criterion, coverage point_
- **Status:** Proposed / Accepted / Implemented / Verified

---

### F-1: HMR error interrupt through the PLIC (interrupt-driven recovery)

**Status:** Implemented and verified 2026-10-03 (see §8.1). Author decisions in F-1.9; K-24 core pipeline reset added during verification.

#### F-1.1 Motivation
Today recovery starts in hardware one cycle after an error, whatever the CPU is doing [E: 01_rtl/src/redundancy_cell/csr_triple_controller.sv]. F-1 makes recovery a normal machine-external interrupt. A recovery therefore never interrupts an IO interrupt handler. While recovery waits, the faulty core stays outvoted by the other two (TMR masking) [A: standard TMR property, valid while only one core is faulty].

#### F-1.2 Behaviour (author's statement)
1. HMR has an interrupt output connected to the PLIC. Its priority is **lower than the IO interrupts**.
2. When HMR detects an error, it asserts the interrupt. If no other interrupt is active, the PLIC forwards it to the CPU, and the CPU enters the recovery stage.
3. If the CPU is already in another interrupt handler, the PLIC keeps the HMR interrupt **pending** until that handler completes. Then the CPU takes the HMR interrupt and enters the recovery stage.
4. **Recovery starts automatically when the CPU claims ID 15 from the PLIC.** No software write is needed to start it.
5. **Reset is not part of the recovery flow.** Reset only resets all three cores together. Normal recovery is the interrupt-driven flow below.

#### F-1.3 Requirements
| ID | The design shall … | Notes |
|---|---|---|
| REQ-F1.1 | provide a level-sensitive interrupt output `o_hmr_irq`. It is asserted while `IRQ_EN=1` and an unmasked error event is latched (`STATUS.IRQ_PEND=1`). | Level, not pulse: the PLIC gateway holds pending until claim [E: 01_rtl/src/perips/sirv_plic_man.v:217-225] |
| REQ-F1.2 | connect `o_hmr_irq` to **PLIC source ID 15**, replacing `gpioA_irq`. The GPIOA APB path is already disabled and reused for HMR. `PLIC_IRQ_NUM` stays 17. | ID 15 = `plic_irq_i_14` [E: 01_rtl/src/subsys/e203_subsys_plic.v:112]; HMR APB on GPIOA's bridge [E: 01_rtl/src/subsys/e203_subsys_perips.v:918] |
| REQ-F1.3 | keep HMR lower priority than the IO interrupts through a **firmware rule**: HMR priority = 1, every enabled IO source ≥ 2. A firmware routine (REQ-F1.9) applies the rule. The PLIC tie-break (lower ID wins on equal priority [E: 01_rtl/src/perips/sirv_plic_man.v:316]) is only a secondary guard. | **Caveat:** with ID 15, the tie-break puts HMR below IDs 1–14 but **above ID 16 (`gpioB_irq`)** on equal priority. The firmware rule is therefore mandatory, not optional. |
| REQ-F1.4 | start recovery in hardware when the CPU claims ID 15. The trigger is the PLIC claim pulse `icb_claim_irq[15]` [E: 01_rtl/src/perips/sirv_plic_man.v:513], exported as `o_hmr_claim`. | It must be gated as in REQ-F1.5 |
| REQ-F1.5 | not freeze the shadow and start the restore until the claim load has **written back** its result (ID 15) to the destination register. Otherwise the restore would put back a stale value and the handler would read a wrong claim ID. | The claim pulse fires at the read command handshake [E: sirv_plic_man.v:513]; the response is registered (`PLIC_ICB_RSP_FLOP=1`) [E: 01_rtl/src/perips/sirv_plic_top.v:93]. Proposed gating: wait for the next voted write-back plus an empty OITF [A] [U]. |
| REQ-F1.6 | keep the HMR interrupt pending (not lost) while the CPU runs another trap handler, and deliver it after that handler returns. | E203 clears `mstatus.MIE` on trap entry and `mret` restores it; no nesting by default [A: RISC-V privileged spec]. Together with the gateway/pending behaviour (REQ-F1.1). |
| REQ-F1.7 | clear `STATUS.IRQ_PEND` automatically when ID 15 is claimed (K-31) and, if no claim happened, on `o_recover_done`, so `o_hmr_irq` is low before the handler writes PLIC complete. | Clearing only on `o_recover_done` was not enough: the handler's complete write commits before the core freeze, about 45 cycles before done, so the gateway re-pended ID 15 and a second handler ran after `mret` (measured +55 cycles). W1C is still allowed for software. |
| REQ-F1.8 | provide a watchdog. If ID 15 is not claimed within `HMR_IRQ_TIMEOUT` cycles of `IRQ_PEND`, start an immediate hardware recovery, set `STATUS.TIMEOUT` and count it. Default `HMR_IRQ_TIMEOUT` = **10 000 cycles** (≈ 66.7 µs at 150 MHz). | The default is a reasonable choice [A]: much longer than a short IO handler, and still bounds the vulnerability window. It is configurable; 0 disables it. Links to K-16. |
| REQ-F1.9 | include a firmware routine, `hmr_plic_init()`, that sets the PLIC priorities (HMR = 1; each used IO source ≥ 2), the threshold to 0, enables ID 15 and the IO sources, sets `HMR_ENABLE` (`RCV_EN=1`, `IRQ_EN=1`) and `HMR_IRQ_TIMEOUT`, and enables `mie.MEIE` and `mstatus.MIE`. It also needs a trap handler that claims, handles ID 15 (recovery runs automatically) and completes. | The author asked for a program that configures the PLIC priority |
| REQ-F1.10 | keep reset separate from recovery. A system reset resets all three cores together and clears HMR state. It is not used by the recovery flow. | Author decision |

#### F-1.4 Register map changes (HMR APB, base `0x1001_2000`)
| Offset | Register | Bits | Access | Reset | Change |
|---|---|---|---|---|---|
| 0x00 | `HMR_ENABLE` | [0] `RCV_EN` | RW | 0 | unchanged meaning (recovery enabled) |
| | | [1] `RCV_MODE` | RW | **1** | **new**: 1 = interrupt-driven (normal flow), 0 = immediate hardware recovery (test/compat mode; also the path the watchdog uses) |
| | | [2] `IRQ_EN` | RW | 0 | **new**: drive `o_hmr_irq` |
| 0x08 | `HMR_STATUS` | [9] `IRQ_PEND` | R/W1C | 0 | **new**: set on an unmasked error event; cleared by `o_recover_done` or W1C |
| | | [10] `TIMEOUT` | R/W1C | 0 | **new**: set when the watchdog fired |
| 0x14 | `HMR_IRQ_TIMEOUT` | [31:0] | RW | 10 000 | **new**: watchdog limit in clock cycles; 0 = disabled |
| 0x18 | `HMR_TMO_CNT` | [31:0] | RO | 0 | **new**: number of watchdog-started recoveries, saturating |

Existing fields are unchanged: 0x04 mask; 0x08 [2:0] live, [6:4] sticky, [8] busy; 0x0C `ERR_CNT`; 0x10 `RCV_CNT`. No `HMR_CMD` register is needed, because recovery is claim-triggered.

Reset default is `RCV_MODE=1` (interrupt-driven), confirmed by the author on 2026-10-03. Recovery still stays off until firmware sets `RCV_EN=1`.

PLIC programming for ID 15 [E: 01_rtl/src/perips/sirv_plic_man.v:408-427 for the address layout]:
- **Priority:** `0x0C00_0000 + 4×15 = 0x0C00_003C`.
- **Enable:** bit 15 of the target-0 enable word.
- **Threshold:** `0x0C20_0000`.
- **Claim/complete:** `0x0C20_0004`.

#### F-1.5 Sequence
**Case A: no other interrupt active**
1. A core disagrees → voter `error_o` ≠ 0 → `STATUS.IRQ_PEND=1` → `o_hmr_irq=1`.
2. The PLIC latches ID 15 as pending and raises `meip` to the CPU.
3. The CPU traps (MIE←0) to `mtvec`. The handler reads the claim register → the PLIC returns 15 and pulses `icb_claim_irq[15]`.
4. Once the claim value has written back (REQ-F1.5), `recover_en=1`. The cores halt, the RF/CSR/PC restore runs (≈35-cycle handshake [E: 03_sim/logs/fi_suite_summary_20261001.txt:6]), then `o_recover_done`. `IRQ_PEND` clears automatically (REQ-F1.7).
5. The cores resume after the claim load. The handler may read `HMR_STATUS` (which core) and log it, then writes complete (15) to the PLIC and runs `mret`.

**Case B: CPU already inside an IO interrupt handler (e.g. UART)**
1. The HMR error occurs while the UART handler runs (MIE=0). ID 15 becomes pending, but the CPU does not take it. The TMR voter keeps outputs correct meanwhile.
2. The UART handler completes its claim and runs `mret` → MIE=1.
3. The PLIC now presents ID 15 → the CPU traps again → Case A steps 3–5.

**Case C: HMR and IO interrupts pending in the same cycle**
- The IO source is delivered first, because its priority is higher (REQ-F1.3).
- On equal priority, IDs 1–14 still win; ID 16 would lose to HMR (see the REQ-F1.3 caveat).
- HMR follows as in Case B.

**Case D: interrupts never serviced (e.g. MIE stays 0)**
- After `HMR_IRQ_TIMEOUT` cycles the watchdog starts an immediate hardware recovery (REQ-F1.8).

**Vulnerability window.** The window lasts from detection until the claim: the longest higher-priority handler, bounded by the watchdog. A second fault in another core during this window defeats TMR [A]. This window must be measured and reported.

#### F-1.6 Affected modules / ports (CLAUDE.md §3.3: the author requested this feature; the exact port list is to be confirmed at implementation)
| Module | Change |
|---|---|
| `csr_triple_controller.sv` | `RCV_MODE`, `IRQ_EN`, `IRQ_PEND`, `TIMEOUT`, watchdog, `HMR_TMO_CNT`; new input `hmr_claim`; new output `o_hmr_irq` |
| `triple_unit.sv`, `e203_cpu_triple.sv` | pass `o_hmr_irq` out and `hmr_claim` in. **Two new SoC-facing ports on `e203_cpu_triple`** |
| `core/e203_cpu_top.v`, `subsys/e203_subsys_main.v` | route `hmr_irq` from the CPU to the PLIC, and `hmr_claim` from the PLIC to the CPU |
| `subsys/e203_subsys_plic.v` | `plic_irq_i_14 = hmr_irq` (replaces `gpioA_irq`); export `hmr_claim` |
| `perips/sirv_plic_top.v`, `perips/sirv_plic_man.v` | export `icb_claim_irq[15]` (new output port) |
| Firmware (`02_tb/sw/`) | `hmr_plic_init()`, trap handler, ID-15 handler (REQ-F1.9) |

Clock-domain note: the HMR controller runs on `clk_aon` [E: 01_rtl/src/redundancy_cell/e203_cpu_triple.sv:1015]. The PLIC clock must be checked; if it differs, `o_hmr_irq` and `hmr_claim` need synchronisers [U].

#### F-1.7 Dependencies (must be fixed first)
- **K-13, K-14:** without them the restore does not work at all (§8.2).
- **K-15, resume PC:** with claim-triggered recovery, the resume point is the instruction after the claim load. This is a well-defined point, which should simplify K-15 [A], but it still needs the commit-stage PC and an IFU redirect. REQ-F1.5 is part of the same problem.
- **K-18, critical for F-1:** recovery now happens inside a trap handler. The CSR shadow must capture the hardware trap updates (`mepc`, `mcause`, `mstatus.MPIE/MIE`), or the restore will corrupt them and `mret` will return to the wrong place. Today those inputs are tied to 0 [E: 01_rtl/src/redundancy_cell/shadow_reg.sv:251-259].
- **K-16:** REQ-F1.8 is the watchdog K-16 asks for.

#### F-1.8 Verification plan
| Test | Scenario | Pass criterion |
|---|---|---|
| `fi-irq-single` | Transient RF fault on core k, no other IRQ | ID 15 claimed, recovery starts on claim, cores agree, program result correct |
| `fi-irq-nested` | Fault injected while a UART/GPIOB IRQ handler runs | ID 15 claimed only **after** the IO handler's `mret`; result correct |
| `fi-irq-simul` | IO (ID ≤ 14) and HMR pending in the same cycle | IO serviced first |
| `fi-irq-prio` | HMR = 1, GPIOB (ID 16) = 2 | GPIOB first (checks the firmware rule beats the tie-break caveat) |
| `fi-irq-claimwb` | Check the register holding the claim result after recovery | contains 15 (REQ-F1.5) |
| `fi-irq-mask` | Fault on a masked core | no `o_hmr_irq` |
| `fi-irq-timeout` | `MIE=0` throughout | watchdog recovery after `HMR_IRQ_TIMEOUT`; `STATUS.TIMEOUT=1`, `HMR_TMO_CNT=1` |
| `fi-auto-compat` | `RCV_MODE=0` | identical to today's immediate recovery |
| Metrics (logs only) | per test | detection→IRQ, IRQ→claim, claim→`recover_done`; vulnerability window |

#### F-1.9 Author decisions (2026-10-02)
1. **Source ID:** ID 15, replacing `gpioA_irq`. The GPIOA APB path is disabled and reused for HMR.
2. **Recovery trigger:** automatic on the CPU's claim of ID 15.
3. **Priority:** firmware rule plus the ID tie-break. A firmware program configures the PLIC priorities (REQ-F1.9).
4. **Watchdog:** yes, default 10 000 cycles [A].
5. **Reset:** used only to reset all three cores together, never in the recovery flow. The reset default is `RCV_MODE=1` (interrupt-driven), confirmed 2026-10-03.

#### Candidate features (suggested from the gaps in §8, for the author to accept or reject)
- C-1: Fix the recovery handshake (K-2, K-3). *Done in the 2026-10-01 fix round (§8.1).*
- C-2: HMR status register with faulty-core ID, sticky bits and counters (K-7). *Done, not verified (§8.1).*
- C-3: Make `HMR_ERROR_MASK` gate the per-core errors (K-6); include the CSR group in detection (K-5). *Done (§8.1).*
- C-4: Retarget synthesis to Genesys2 and add a board top with UART/LED status for the demo (K-9, T-2). *Part changed; board top not done.*
- C-5: Randomized SEU fault-injection campaign over N trials, with logs feeding the results tables (K-12). *Directed suite exists; randomized campaign not done.*
- C-6: Move the TB to UVM (CLAUDE.md §4).

---

### F-2: Retained fail-safe supervision and operational reset

**Status:** implemented in the full SoC, 2026-11-08; 13/13 integrated safety scenarios and 111/111 ISA/FI/SPI compatibility cases pass in XSim. Simulation evidence is published separately in the linked test record. Authorized scope: integrate fail-safe into the complete existing design and provide testbench/waveforms.

| ID | Implemented requirement |
|---|---|
| REQ-F2.1 | Export qualified pairwise disagreements for cores 0/1, 0/2, 1/2 from `voter_logic`; retain the first consistent suspect under the single-initial-fault assumption. |
| REQ-F2.2 | Escalate independently of PLIC if the remaining pair disagrees, or all pairs disagree before a suspect is established. Single-replica recovery remains on the F-1 path. |
| REQ-F2.3 | Override final GPIO A/B value and OE using board parameters; gate eight CPU ICB command paths and their ready feedback during isolation/reset/lockout. |
| REQ-F2.4 | Isolate for two `hfclk` edges, then assert operational reset for 16 edges. Reset CPU, TCM controller/shadow/HMR, bus, PLIC, CLINT, peripherals and debug; retain AON, supervisor and RAM contents. This is a bounded abort/reset policy, not bus drain. |
| REQ-F2.5 | Hold GPIO safe during reboot. Release only on keyed firmware ACK after eight healthy samples. Renewed boot disagreement or a 65,536-edge boot timeout enters LOCKED with reset held. |
| REQ-F2.6 | Retain fatal cause/count across operational reset. Cold external reset clears diagnostics and preserves legacy RUN/boot behavior. Intentional restore and an eight-edge settle interval delimit pair comparison. |

**Modules and interfaces.** New `rtl/redundancy_cell/safety_supervisor.sv` is instantiated in `e203_subsys_main`, with a reset catcher independent of `safety_reset_req`. `voter_logic`, `triple_unit`, `e203_cpu_triple`, and `e203_cpu_top` export pair differences, comparison-valid and recovery-done. `safety_isolate` gates CPU command valid and core-side ready. `e203_subsys_top` propagates the reset request to the debug module; the main reset catcher distributes it to the operational domain. The four `SAFE_GPIO{A,B}_{VALUE,OE}` parameters propagate from `e203_soc_top` to the final pad override.

**Memory map.** HMR APB base remains `0x10012000`. Offset `0x34` reads `{20'b0,cause[2:0],suspect[2:0],state[2:0],reset_req,isolate,safe_active}`; a write of `0x53414645` requests boot acknowledgement. Offset `0x38` reads the saturating retained fatal counter. Offset `0x3C` reads signature `0x53414645`. The register decode is in `e203_subsys_main`; existing offsets and F-1 retry/UNREC behavior are unchanged.

**Pad/reset policy.** Demonstration defaults actively drive all GPIO low; real boards must select appropriate safe levels/OE per pin. QSPI0 is held CS high, SCK low, DQ OE low during isolation/reset/lockout, and released in BOOT. PWM/UART/I2C routed through GPIO are subject to the GPIO override. PMU/power and JTAG are not actuator outputs in this policy. The AON CDC, splitter and response queue are flushed; a crossing-clock reset catcher synchronizes release while PMU/RTC functional state is retained. Clock-generation reset can change internal clock frequency; durations count sampled `hfclk` edges, not a fixed wall-clock interval. Reset does not erase RAM or undo external effects already accepted.

**Validation and limits.** `sw/fi_tests/safety_control.S` runs on all three real cores; `tb/tb_safety.svh` drives the real PLIC GPIO source and forces only per-core `inspect_pc` outputs. The `safety` group in `sim/cases.txt` covers clean operation, individual faults in each core, repeated same-core corruption, each pair of faulty cores, a false majority, missing/wrong boot ACK and boot disagreement. `scripts/sim/run_safety.py` runs XSim and publishes measured CSV-derived waveforms and source/image hashes. These are directed output-fault tests using retained ITCM boot, not complete SEU coverage, authenticated boot, or radiation qualification. Supervisor/clock faults, common-mode/latent faults and restore/settle exclusions remain limitations; post-F-2 synthesis/route cost is not yet measured.


**F-2 follow-up validation (8 November 2026).** Production RTL unchanged. CPU/arch rerun: 97/97 PASS. Twenty full-SoC cases: 18 PASS (17 behavioral checks and one latent-CSR observation), two DUT FAIL. New stored RF/CSR SEUs exercise an interrupt-driven 32-sample PI task with independent GPIO/RAM oracle, phase-conditioned recovery injections, and actual flash reload after clearing all ITCM copies. Crucially, a supervisor state bit flip ISOLATE(1)→RUN(0) re-enables GPIO before boot ACK (REQ-F2.3/.5 containment limitation under supervisor faults); reset-timer bit 8 upset 2→258 leaves RESET stuck beyond the tested bound (REQ-F2.4 progress limitation). GPIO stays safe in the latter case. These are confirmed full-SoC vulnerabilities of the unprotected single-copy supervisor, not fixes. A separate 17-trial targeted supervisor unit campaign finds contract violations in 15 trials; these are not a failure probability. See archive documentation `docs/f2-followup-testing.md` and `docs/data/f2-followup/results.json` for exact scope, source hashes and measured waveforms. Supervisor hardening remains open in this pre-fix snapshot; the F-2H revision below addresses stored SEUs.


### F-2H — Supervisor stored-state hardening

`rtl/redundancy_cell/safety_supervisor.sv` now uses `safety_tmr_reg` (defined in the same listed source) for all supervisor storage: state, suspect, cause, fatal count, reset/boot timer, settle counter, healthy counter and a new safe-hold latch. There are 138 logical bits, stored in three 138-bit banks. Bitwise majority feeds the common next-state logic; all replicas receive the voted next state each edge, repairing a single replica SEU. KEEP/DONT_TOUCH attributes preserve storage replicas. Existing state codes, HMR offsets and reset domains are retained.

Fatal sets the protected safe latch; only BOOT with keyed ACK, domain_ready, compare_valid, pair_diff==0 and at least eight healthy samples clears it. `safe_active = safe_q || state_q != RUN`. External/AON reset preserves the legacy cold-boot behavior. Invalid state encodings isolate/reset immediately and transition to LOCKED. Counters compare >= their thresholds and the BOOT timer saturates. Counter TMR is required to preserve reset width; >= alone is insufficient.

This corrects the two measured stored-SEU mechanisms under a single affected replica per triplet. It does not protect the shared next-state logic, majority gates, clocks/reset or common-mode physical faults. Three copies corrupted consistently remain outside the claim. Standalone `tb_supervisor_sweep.sv` checks 453 one-bit deposits across all replicas plus ACK validity/readiness guards; `tb_supervisor_fault.sv` retains the original 17 targeted checks. Post-fix validation: 97/97 CPU/arch, 20/20 follow-up SoC, 111/111 ISA/FI/SPI and 13/13 original safety PASS; clean supervisor control and all 17 targeted SEUs have zero violations, 453/453 stored-bit sweep trials and two ACK guards PASS. Standalone synthesis preserves 414 FF (three 138-bit banks), with 398 LUT; this is not full-SoC routed overhead. Full regression results and source hashes are recorded separately in archive `docs/supervisor-hardening.md`; original pre-fix failures remain in `docs/data/f2-followup/`.

## F-9: triplicated PLIC (29 November 2026)

The PLIC arbitrates the core-recovery request, so it is inside the sphere of
replication (author request).

| Requirement | Implemented contract |
|---|---|
| REQ-F9.1 | Three `sirv_plic_man` copies with identical inputs, inside `sirv_plic_top`. Synthesis attributes keep the copies separate. |
| REQ-F9.2 | Every persistent bit (gateway in-flight, pending, priority, enable, threshold: 115 bits in use) is read from the bitwise majority of the three copies and rewritten every clock. A single flipped stored bit is repaired at the next clock, including configuration registers that software does not rewrite. |
| REQ-F9.3 | Bus ready, response valid, read data, external interrupt and claim pulses are majority-voted. |
| REQ-F9.4 | Pipeline flops (output ID, input sample and response stage) are not fed back from the vote; an upset there can need two clocks to leave a copy. |
| REQ-F9.5 | No software-visible change: same register map, same timing, no new status bit. A disagreement is masked and not reported. |
| REQ-F9.6 | Triplicated by default. The single-core reference (`TRIPLE_CASE`) and the macro `E203_PLIC_SINGLE` give one copy. |

Outside the protection: the voter itself, clock and reset, the ICB bus, the
interrupt request inputs and their synchronisers, and faults in two copies at
the same time. Evidence: `tb/unit/tb_plic_tmr.sv` (fault-free equivalence with
the single-copy PLIC over 100,000 random cycles; 378 single-bit injections with
no visible output difference; single-copy control visible in 94 of 126).

## 10. Revision history

| Version | Date | Author | Change |
|---|---|---|---|
| 0.1 | 2026-10-01 | Claude (draft) | Initial reverse-engineered spec from RTL, for author review |
| 0.2 | 2026-10-01 | Claude (draft) | Baseline fixed to `redundancy_cell/` per author; K-1 and §7 updated |
| 0.3 | 2026-10-01 | Claude (draft) | Folder renamed to `redundancy_cell/` by author; baseline xsim PASS added; K-1 replaced by compile warnings; K-10/K-11 now backed by the log |
| 0.4 | 2026-10-01 | Claude (draft) | §8.1 fix status after the agent fix round; §8.2 new issues K-13..K-23 from Monitor 2 and the reviewer. §4–§6 not yet rewritten. |
| 0.5 | 2026-10-02 | Claude (draft) | §9: new feature F-1 (HMR error interrupt via PLIC, interrupt-driven recovery) from the author's request; earlier suggestions renamed C-1..C-6 with status |
| 0.6 | 2026-10-02 | Claude (draft) | F-1 accepted with author decisions: PLIC ID 15 (replaces gpioA_irq), claim-triggered recovery with write-back gating, firmware priority rule + PLIC init program, 10 000-cycle watchdog, reset separate from recovery (RCV_MODE reset = 1); HMR_CMD dropped |
| 0.7 | 2026-10-02 | Claude (draft) | §8.1: K-13 and K-14 fixed and verified; FI suite re-run |
| 0.8 | 2026-10-02 | Claude (draft) | §8.1: K-15, K-18 fixed and verified; K-7 verified; FI suite 16 PASS / 1 FAIL. §4–§6 still describe the old recovery sequence |
| 0.9 | 2026-10-03 | Claude (draft) | §8.1: K-19 fixed; new K-24 (fixed, core pipeline reset) and K-25 (open); F-1 implemented and verified; FI suite 26/26 PASS |
| 0.10 | 2026-10-03 | Claude (draft) | §3–§7 rewritten for the current design (two-phase recovery, core pipeline reset, PLIC interrupt, watchdog, retry limit, measured latencies, results). §8.1: K-16, K-17, K-20, K-21, K-22, K-23, K-25 and WFI; RCV_MODE reset value confirmed |
| 0.11 | 2026-10-03 | Claude (draft) | §7.1: new VCS Makefile flow (not yet run with VCS); PLIC flow document and key waveforms are in 05_results/plic_irq_recovery_flow.md |
| 0.12 | 2026-10-03 | Claude (draft) | §3.1/§3.2/§1.3: NICE is not used (author decision); `e203_subsys_nice_core` and `e203_extend_csr` removed from the hierarchy, which now matches the 9 blocks of the Vivado RTL elaboration |
| 0.13 | 2026-10-04 | Claude (draft) | §5.4, §6, §7: PLIC flow as a C program (`fi_irq_c.c`); testbench option `+FI_UART_IRQ`; three-level priority case (GPIO > HMR > UART) in assembly and C; FI suite 39/39 PASS, ISA regression 39/39 in one run. §5.4: recovery time stated as drain + 38 cycles, with the measured drain lengths (this replaces "the drain adds 2–6 cycles"). §7.1: VCS flow updated to the 39 cases, new `make check`. No RTL change |
| 0.14 | 2026-10-04 | Claude (draft) | Review fixes K-26 (interrupts masked during the restore), K-27 (drain waits for the fetch in flight; core clocks on during the pipeline reset), K-28 (`DONT_TOUCH` on the cores and shadow copies): §4.1, §4.2, §5.4, §7, §8.1, §8.2. First synthesis results in §7.3: redundancy kept, 150 MHz not met (§1.2 T-3). FI suite 42/42 PASS, ISA regression 39/39. Open review items listed in §8.1 |
| 0.15 | 2026-10-05 | Claude (draft) | Target T-1 changed from 150 MHz to 50 MHz (author decision). §1.2, §7.1, §7.3 (synthesis re-run with the 20 ns constraint: +0.378 ns of slack; single-core baseline; where the time goes), §8.1. No RTL change |
| 0.16 | 2026-10-05 | Claude (draft) | Out-of-context place and route at 50 MHz (`impl_ooc.tcl`): all nets routed, +0.179 ns setup, +0.097 ns hold. §1.2 (T-3), §7.1, §7.3 (place-and-route result, limits, published E203 frequencies with citations), §8.1. No RTL change |
| 0.17 | 2026-10-05 | Claude (draft) | Place and route repeated with the RAMs inside (`e203_cpu_top`): +0.518 ns setup, +0.068 ns hold; block-RAM path slacks. §7.1, §7.3. No RTL change |
| 0.18 | 2026-10-08 | Claude (draft) | SPI load case: testbench define `SPI_LOAD`, SPI flash model, loader, `run_spi_load.sh`; 4 cases pass; FI suite 42 / 42 and ISA regression 39 / 39 repeated. §7.1, §7.3, §8.1. No RTL change |
| 0.19 | 2026-10-08 | Claude (draft) | TMR memories: three ITCM and three DTCM copies, `tcm_voter`, `tcm_scrubber`, HMR registers 0x1C to 0x30, memory interrupt on PLIC ID 14 (author approval of the port and register-map changes). §1.3, §3.1, §3.2, §4.1, §4.5, §4.9, new §4.10, §6, §7.1, §7.3, §8.1. FI suite 53 / 53, ISA 39 / 39, SPI load 6 / 6. Place and route: 50 MHz met only with stronger tool settings (+0.067 ns) |
| 0.20 | 2026-10-11 | Claude (draft) | Open items of v0.19 tested. New issue K-29 (DTCM controller copy stays out of step after an upset, open). New issue K-30 (wrong PC after a recovery at the last half-word of an ITCM word) found and fixed in `e203_ifu_ifetch.v`. Scrubber pass time corrected (82 000 cycles; the figure in v0.19 was a unit mistake). Suite 61 / 61, ISA 39 / 39, SPI load 6 / 6. Place and route with the fix: +0.029 ns with the stronger settings. §4.2, §7.3, §8.1, §8.2 |
| 0.21 | 2026-10-11 | Claude (draft) | K-29 fixed (author request): resynchronisation of a memory controller copy in `tcm_voter` (one DTCM copy, or the three ITCM copies together), new status bit `HMR_MEM_STATUS[11]` `TCM_RESYNC`. §4.5, §4.10, §7.3, §8.1, §8.2. Suite 66 / 66, ISA 39 / 39, SPI load 6 / 6. Place and route with the fix: +0.209 ns with the stronger settings |
| 0.22 | 2026-11-29 | Claude (draft) | F-9: triplicated PLIC with voted stored state (author request). §1.3, §3.2, §4.9, F-9. No register-map change |

### F-3 — TMR-oriented control CPU V1 (9 November 2026)

**Implemented scope.** The default core is now `tmro_ctrl_core`, an E203-derived RV32IMC_Zicsr_Zifencei control core. It retains the two-stage execution organization, 32 GPRs, M/C extensions, two-entry OITF, one outstanding LSU access, development debug and the existing TCM sizes. Define `TMRO_LEGACY_E203` to select the prior A-enabled interface/profile and 21-slot CSR schedule. Earlier RV32IMAC descriptions in this document refer to that reference configuration.

| Requirement | Implementation / verification |
|---|---|
| REQ-F3.1 Consistent ISA profile | Disable A in `config.v`; inherited decoder and both core/shadow `misa` follow that macro. `cpu-tmro-profile` checks 44 illegal LR/SC/AMO encodings, EPC and absence of RF/memory side effects. |
| REQ-F3.2 Explicit recovery boundary | `tmro_core_pkg.sv` defines `recovery_cmd_t`, `csr_channel_t`, `observation_t`; `tmro_ctrl_core.sv` uses typed ports. RF, CSR and trap channels remain separate. |
| REQ-F3.3 Preserve execution behavior | Legacy and V1 top interfaces share `e203_core_body.vh`; inherited execution modules remain independently instantiated per replica. Preserve Apache/E203 attribution. |
| REQ-F3.4 Remove redundant CSR writes | `restore_address()` inventories 16 mutable/stateful restoration slots, excluding five constant profile/identity writes. Shadow data selection uses address. RF still restores 32 slots in parallel. |
| REQ-F3.5 Verify integrated restoration | `tb_tmro_contract.svh` checks an independent fixed address set and 16 core CSR strobes on completed restoration. Strobes are sampled enables, not new ready/valid ACKs. |
| REQ-F3.6 Preserve critical service and fail-safe | Rerun full-SoC PLIC/recovery, PI/GPIO oracle, second observable fault, reset/ACK, SPI reload and supervisor upset scenarios on V1. Do not substitute historical F-2H counts for new runs. |
| REQ-F3.7 Controlled comparison | Compare single/TMR profiles using the same IMC binaries. Synthesize/route `e203_cpu_top` under identical part, 20 ns clock and directives; report OOC scope separately from full SoC. |

V1 does not implement blocking execution, OITF=1, Zmmul-only, debug removal, reduced TCM, a new CSR generator, or configuration-memory scrubbing. No measured power/irradiation benefit is claimed. The archive report `docs/tmro-v1-testing.md` and its evidence manifest record final campaign results and any corrected test expectations separately from the historical campaigns.

**F-3 validation:** V1 single 127/127, V1 integrated TMR 232/232 and legacy controls 12/12 after correcting the ISA-dependent `misa` test oracle (initial two FAIL logs retained). Sixty-three completed CSR restore sequences satisfy the independent 16-address/per-core-strobe monitor. Nineteen PI signatures and actual GPIO sequences match the independent oracle; the twentieth follow-up checks rejected flash/LOCKED. One passing follow-up is explicitly a latent-CSR observation. Thirty-two matched benchmark runs pass functionally; selected periodic recovery misses one synthetic deadline in each profile. RTL/TB/filelists remain frozen; publication tooling/test-oracle updates are recorded separately. See the V1 evidence manifest for implementation results and hashes.

## F-4: Optional MSS Linux laboratory instrumentation

`TMRO_BOARD_FI` enables a laboratory-only GPR storage mutation interface on each replica, propagated through the existing CPU/subsystem/SoC hierarchy. It is disabled in the baseline build. An enabled RF hook applies XOR to the normal next register value, including held state; x0 is excluded and mutation is reset-qualified. ACK captures pre/post values. The FPGA profile uses the flip-flop RF implementation; this instrumentation does not support a latch-based RF configuration.

The PolarFire platform supplies an APB CDC bridge, two-slot injector, retained event FIFO, logical GPIO stimulus, critical-job interrupt stimulus, and a broadcast ITCM/DTCM loader with majority readback. Lab quiesce/resume/entry requests use the existing recovery boundary. Operational fail-safe resets the DUT without resetting the lab/MSS acquisition domain; global fabric reset still clears the lab. These facilities emulate RF SEUs and are not part of the mission recovery mechanism.

Requirements: preserve macro-disabled behavior; reject x0; confirm actual stored-bit mutation; retain capture across DUT reset; expose timeout/overflow; verify integrated critical-task behavior and distinguish acquisition validity from application correctness. Standalone tests and deployment instructions are in `RISCV/polarfire_tmr/sim/lab-cases.txt` and `RISCV/polarfire_tmr/linux/README.md`; archive documentation is `docs/mss-fault-injection.md`. Full MSS/reference integration and board Linux/network validation remain pending vendor IP availability and board bring-up. Baseline implementation figures do not describe the instrumented build.


## F-5: Open-peripheral control SoC (15 November 2026)

The shared peripheral subsystem retains E203 UART0–2, SPI1–2/QSPI0, I2C0–1,
and the four advanced timers (16 PWM channels). GPIO-A previously had its APB
port tied off because `0x10012000` was repurposed for HMR. It now decodes at
`0x11000000–0x11000FFF`; other sysper addresses retain the external path.
Legacy HMR/supervisor addresses and IDs 14/15 are preserved. DMA at
`0x10043000` is new project-authored Apache-2.0 RTL, not stock E203 IP.
`tmro_soc_bus` uses the stock ICB decoder/arbiters to share PPI and external
DTCM access. DMA is single-channel, aligned 32-bit, one outstanding request,
with fixed/incrementing endpoints, status/IRQ and fail-safe abort/drain.
GPIO-A/B, I2C1 and DMA share PLIC16; ISR software must inspect all source status.
CPU, TCM and supervisor redundancy do not imply TMR protection of these shared
peripherals or the DMA. DMA/pad containment does not undo an accepted write.
The PolarFire fabric wrapper exposes 20 GPIO pins per bank; board PDCs must
match. See archive `docs/tmr-open-soc.md` for register ABI, test commands,
provenance and validation limits. Historical full-MSS evidence predates F-5.

F-5 validation: 11 selected Questa cases PASS, including three peripheral
firmware variants, DMA guards/abort, retained-lab smoke, PI single/double fault,
three compatibility cases and QSPI flash boot/readback. Libero/Synplify fabric
SoC synthesis/native compile PASS for MPFS095T-1FCSG325E: 44,831 mapped LUTs,
18,088 SLEs, 192 RAM1K20, 20 RAM64x12 (before P&R interface logic).
Mapped audit confirms UART3/SPI2/I2C2/PWM16/GPIO2/DMA1 and preserved TMR storage.
Evidence: archive `docs/data/open-soc/validation.json`. No F-5 physical
implementation, timing signoff, programming or board operation is claimed.


## F-6: Linux-controlled TMR experiment platform

The MSS U54 runs Linux and controls the instrumented F-5 SoC through FIC3,
APB CDC and the retained lab. The DUT continues to run RV32 bare-metal firmware.
Keep MSS, acquisition FIFO and loader control outside operational DUT reset.
HOLD/QUIET precedes broadcast ITCM writes and complete majority readback;
ENTRY/LAUNCH starts execution. A newly seeded boot counter qualifies READY
so repeated launches cannot accept retained RF markers. ITCM/entry survive operational reboot.
A 65,536-cycle loader watchdog quarantines missing request/response completion;
late replies cannot complete a new transaction and launch is blocked until lab reset.
This timeout does not repair an unclocked FIC3 APB access.
Additive ABI 1.0 capabilities at 0xCC identify zero-fault baseline and watchdog
support. Injector count=0 takes the same configured trigger but issues no RF
mutation. Linux campaign runs baseline/single/double PI trials and independently
checks application signature, recovery, safe-before-reset and a separate reboot job.
Acquisition validity and DUT correctness remain separate results.

The APB UART combinational TX payload now has a default value while TX valid
is low, removing eight unintended transparent latches found during board timing
coverage review. FIFO sampling when valid is unchanged. Source snapshots for
historical F-5 evidence retain their original UART implementation.
See archive docs/mss-fault-injection.md and its F-6 evidence manifest; historical
F-4/F-5 results do not establish Linux boot or physical board operation.


## F-7: CSR and per-replica TCM laboratory state injection

Extend TMRO_BOARD_FI with domain/address/error signals. Domain 0 retains RF;
domain 1 mutates implemented CSR storage after normal CSR/trap/restoration
updates, with reset priority and a whitelist of 16 addresses/implemented bits.
Pending bits/counters may be overwritten by their next normal update.
The validated FPGA_SOURCE profile bypasses clock gates and shares the HF
clock source for core/AON/RAM; gated ASIC and ECC-TCM profiles are outside
this implementation's validation.

Domains 2/3 interpose quiesced physical RAM RMW for ITCM/DTCM, selecting one
replica and a 32-bit lane. Pause new requests/scrub work, drain accepted
transactions, and lower QUIET while RAM busy. Busy holds pause independently
of an FI-controller abort/domain change. Already accepted writes cannot be
undone by ABORT. Mask=0 is a raw replica read probe. Normal loader still
broadcasts writes and reads majority. Address alignment, range, hold/quiet
and hook errors must be checked; direct raw readback confirms mutation.

APB adds domain 0xD0 and per-slot object addresses 0xD4/0xD8; capabilities
0xCC=0xF. ACK flags9:8 identify domain and bit10 hook error; target encoding
is domain-specific. Non-ACK events leave these flag bits clear.
The F-7 collector requires all capabilities before MMIO writes, validates
CSR masks and supports retained-image launch separately from image reload.
Hard MSS tests use external debugger or documented L2 ECC mechanisms, never
fabric RTL hooks. Server protocol mocks are not hard-MSS hardware evidence.
See archive docs/extended-fault-injection.md and data/extended-fi/validation.json.


### DTCM SECDED extension (2026-11-16)

HMR/TMR: `e203_dtcm_ram` enables `ECC_ENABLE=1` in the existing generic RAM
path, independently of the unimplemented stock `E203_HAS_ECC` profile. Each
8-bit byte has an extended Hamming (13,8) codeword: four Hamming check bits and
one overall parity bit. A 32-bit word therefore stores 20 additional check bits.
Four independently encoded byte lanes preserve byte/halfword write enables
without a read-modify-write sequence or an added protocol cycle. ITCM is unchanged.

Corrected data enters the DTCM controllers before TMR voting. Each controller
qualifies uncorrectable status with its held read-response valid/type, including
response backpressure. Stores never inherit an old read error. In TMR mode,
corrected/uncorrectable read handshakes also set the existing per-replica `DTCM_ERR` sticky
flags, update the error address/count and can assert the existing memory IRQ.
These flags aggregate ECC correction and voting/controller errors; they are not
separate CE/UE counters. Multiple corrected replicas can set `DTCM_MULTI` without
meaning that their corrected data is wrong. A single-core configuration corrects
reads and returns an uncorrectable read error without the TMR APB event block.

ECC corrects read output, not stored contents. Firmware repairs a word by loading
its corrected/voted payload at a word-aligned error address (`addr & ~3`) and
storing it normally to all replicas, then clearing W1C flags/completing IRQ; selected
write lanes regenerate their check bits. There is no new autonomous DTCM scrubber.
Initialize all four bytes of each word through normal writes before any read,
including a byte/halfword load, because ECC checks the whole returned word; data
and check RAM are not cleared by operational reset. The simulation zero preload
initializes both arrays and is not a hardware initialization mechanism.

The quiesced board FI port uses `ecc_raw` while its DTCM transaction is busy:
physical data is read without correction and data mutations preserve check bits.
The port currently targets data bits, not ECC check bits; parity/codeword fault
coverage is supplied by directed simulation. Guarantees are one-bit correction
and two-bit detection per 13-bit byte codeword, not arbitrary multi-bit or
common-mode/address/controller faults. An uncorrectable response participates
in existing TMR response voting; a majority error reaches the existing bus/trap
path and does not by itself create a new retained fail-safe trigger.

## F-8: bounded MSS Linux–TMR application messaging

The PolarFire MSS integration now provides a separate application endpoint:
Linux FIC3 APB at `0x40011000`, CPU voted PPI/APB at `0x10012800`.
`tmro_ipc.sv` implements two single-producer/single-consumer queues (4 slots
per direction), private staging and atomic PUSH. Each 36-byte frame contains
epoch, sequence, opcode, length <=16, four payload words and CRC-32/IEEE.
The shared mailbox storage/control is outside the replicated CPU sphere.

| Requirement | Implemented contract |
|---|---|
| REQ-F8.1 | Publish a whole frame at PUSH; never expose partial staging. |
| REQ-F8.2 | Reject full/empty/stale-epoch operations without overwriting queued data; ACK_SEQ qualifies POP. |
| REQ-F8.3 | Preserve queues during correctable core-only restore; increment epoch, flush queues and require two-sided SYNC after operational reset. |
| REQ-F8.4 | CRC and sequence validation precede application execution; duplicate sequence cannot repeat the service operation in the same live epoch. |
| REQ-F8.5 | Report timeout/reset without automatically replaying an uncertain command; no exactly-once guarantee across full restart. |
| REQ-F8.6 | Route CPU RX notification to shared PLIC source 16; Linux polls its separate UIO endpoint. |

The reference RV32 service implements ECHO/SUM/STATUS. Linux RV64 client,
matching-clock UIO driver/DT nodes and deployment bundle are in
`RISCV/polarfire_tmr/`. Module, real three-core firmware, reset/recovery and
independent software CRC checks use separate F-8 evidence; earlier regression
counts and F-6/F-7 synthesis snapshots are unchanged. Physical kit execution,
full-system timing, untrusted-MSS isolation and RPMsg/DDR streaming remain
outside the validated scope. See archive `docs/linux-tmr-ipc.md`.
