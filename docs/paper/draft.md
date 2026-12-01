# A Heterogeneous PolarFire SoC With Linux Processing and a PLIC-Coordinated RISC-V TMR Safety Domain

**Author(s):** [Author names to be supplied]

**Affiliation(s):** [Institution, city, country to be supplied]

**Corresponding author:** [Name and email to be supplied]

## ABSTRACT

This article presents a heterogeneous RISC-V system-on-chip (SoC) on a PolarFire SoC field-programmable gate array (FPGA) that combines a Linux-capable hard-processor domain with a fabric-resident triple modular redundancy (TMR) safety domain. The TMR domain executes bare-metal critical control on three lockstep replicas with protected shadow storage and triplicated tightly coupled memories. Recovery drains in-flight instructions, resets the pipelines and restores the program counter, register file and 16 control and status registers from the shadow state; pipeline state itself is neither saved nor repaired. Recovery is a platform-level interrupt controller (PLIC) source, so firmware chooses at run time, per interrupt source, which tasks are critical and may precede restoration, with watchdog fallback and obsolete-request cleanup. Because the PLIC arbitrates recovery, it is also triplicated, and its stored state is rewritten from the majority on every clock. A paired experiment with one stored register upset quantifies this trade-off: deferral removes the 42-cycle restoration stall from a 1,885-cycle critical job and from the actuator-command spacing, but lengthens the reduced-redundancy window from 45–93 to 722–1,922 cycles. A retained supervisor overrides deferral when the trusted replica pair loses agreement, isolates outputs and holds them safe through reset and qualified boot. Verification includes 127 single-core and 236 integrated TMR cases, 32 matched workload runs and a 96-trial Monte Carlo pilot. After place-and-route, the standalone TMR SoC with the triplicated PLIC uses 53,161 4-input lookup tables and meets timing at 12.5 MHz. Full-platform timing closure, Linux boot, application deadlines and radiation qualification remain unverified.

**INDEX TERMS—** Critical control, fail-safe systems, fault injection, field-programmable gate arrays, heterogeneous systems, interrupt controllers, Linux, PolarFire SoC, recovery, RISC-V, system-on-chip, triple modular redundancy.

## I. INTRODUCTION

Small satellites, including CubeSats in low Earth orbit (LEO), often use commercial off-the-shelf (COTS) processors, memories and programmable logic to meet constraints on cost, development time and onboard capability [1]. Radiation can produce single-event effects (SEEs), total ionizing dose and displacement damage [2]; single-event upsets (SEUs) may corrupt processor state, memory contents or FPGA configuration. For low-volume missions whose requirements and payload interfaces are still changing, a field-programmable gate array (FPGA) offers a shorter architecture-to-hardware loop than a custom radiation-hardened ASIC [3, 4]. A COTS FPGA is not radiation-hardened by default, and FPGA results do not establish the area, timing or reliability of an ASIC implementation.

We target a flash-based PolarFire SoC, whose nonvolatile configuration cells are specified by the manufacturer as SEU immune [5, 6], on the Discovery Kit device MPFS095T-1FCSG325E [7]. This addresses a configuration fault source that can otherwise alter several replicas on an SRAM-configured FPGA. User state, user memories and shared logic remain susceptible and need architectural protection.

Triple modular redundancy (TMR) masks a fault confined to one replica, as in the ARM Triple Core Lock-Step (TCLS) design [8], at a substantial cost in logic, memory and frequency [9, 10]. Masking does not repair the replica: until it is resynchronized, a second fault can defeat the vote. Immediate repair, however, suspends control service at an arbitrary instant. This work separates what is protected from when a detected fault is repaired. The control processor stays in full TMR, and recovery is a platform-level interrupt controller (PLIC) source, so firmware selects, per application interrupt source and at run time, which services precede restoration. If the two remaining replicas stop agreeing, containment and reset override that selection.

The target is a heterogeneous system-on-chip (SoC). The hard RISC-V processor subsystem runs a Linux-capable platform for payload data handling and system management, while a fabric RV32IMC microcontroller (MCU) in persistent TMR serves critical control, monitoring and actuators. The contributions are:

1. A TMR control architecture with explicit state-observation and restoration channels, protected shadow storage and triplicated tightly coupled memories (TCMs).
2. A coordinated recovery and safety organization: priority/claim arbitration in a triplicated PLIC, state capture through pipeline drain, watchdog fallback and request cleanup govern correctable recovery, while a retained supervisor isolates outputs and resets the control domain when the trusted replica pair loses agreement. A paired experiment measures what deferral buys and costs.
3. An RTL/firmware integration of this safety domain with the Linux-capable hard-processor domain, open peripherals, program loading and bounded application messaging.

Section II states the fault model. Section III reviews existing protection. Section IV describes the proposed protection, Section V its physical properties and Section VI the fault tolerance assessment. Section VII concludes.

## II. FAULT MODEL AND PROTECTION BOUNDARY

The design assumption is a single transient upset affecting one protected replica at a time. Single-core and integrated TMR configurations are exercised by register-transfer-level (RTL) fault injection (FI) in stored state and qualified output nets. A retained-suspect mechanism adds containment for tested subsequent observable disagreement. The design cannot guarantee correct majority data under arbitrary two-replica faults, and it does not detect corruption in state that is never used or compared.

The replicated sphere contains the three CPU replicas, shadow state, the TCM paths and the PLIC. The interconnect, peripherals, voters (including those of the PLIC), clock and reset, interrupt request inputs and the hard processor subsystem are single-copy. Shared-control faults, common-mode faults and permanent faults require separate protection and validation. PolarFire configuration immunity is a device property taken from manufacturer data [6], not a result of this study; user SRAM, fabric registers and logic transients remain in the fault model. The Discovery Kit is not a radiation-qualified implementation, and no radiation or device characterization was performed.

## III. STATE-OF-THE-ART PROTECTION

### A. PROTECTION APPROACHES

Wilson et al. [9, 10] evaluated TMR RISC-V soft processors with fault injection and neutron irradiation and showed that reliability improvement must be reported with resource and frequency costs and with failures from unprotected components. Selective hardening and partial TMR reduce that cost [11, 12], but what stays outside the replication boundary remains exposed, and shared components remain sources of failure [13, 14]. This motivates declaring the protected boundary explicitly.

Other techniques protect a single core inside its pipeline [15]. Temporal Lockstep [16] executes each instruction of an Ibex core twice, with selective TMR for control logic and architectural storage. That work targets ASIC implementation: a 65-nm CMOS prototype reports a 1.86× core area and recovery within three cycles for faults during single-cycle instructions, at 1.9× CoreMark execution time. Its protection is built into the processor hardware, and software appears only as an optional periodic register scrubbing routine. The present work instead targets an FPGA for design flexibility, since the replication boundary, memory organization and recovery logic can be revised, reimplemented and re-evaluated on the same device, and it treats recovery as a hardware-software function. Program memory is a further difference. Temporal Lockstep fetches each instruction once and supplies the same word to both executions, so an error already present in that word is repeated identically and the temporal comparison cannot detect it; the publication describes no separate protection of program memory [16]. Here, three instruction TCM copies are majority-voted on each fetch.

Mach and Kohútka [17] extend [15] with a duplicated front pipeline for detection and a triplicated back pipeline for tolerance, adding duplicated ECC-protected register files with scrubbing, TMR control and status registers (CSRs) with configurable refresh and protection of the bus and memory interface. Execution faults restart the instruction without software. Synthesis in 28 nm reports 8.3% more area and 11% more power than a dual-core lockstep, which provides detection only. The approach modifies the core microarchitecture, and the publication does not address how recovery is ordered against application interrupts.

Memory content scrubbing and FPGA configuration scrubbing address different fault sources [18]. Formal analysis with control-state restrictions can show whether a fault can violate a property [19], which differs from an empirical failure probability. Fault-injection benchmark research cautions that general-purpose workloads alone may not exercise orthogonal fault behaviors [20]; targeted tests are therefore used together with workloads.

### B. LOCKSTEP RECOVERY AND THE REMAINING GAP

Hybrid Modular Redundancy (HMR) [21] is the closest RISC-V reference. It groups the cores of a computing cluster into dual-core or triple-core lockstep on demand, offers software resynchronization and a hardware rapid-recovery extension with continuous backup of program counter (PC), register file (RF) and CSR state, and reports 363 cycles for software recovery in triple mode and 24 cycles for rapid recovery. It assumes that memories outside the cores are protected by dedicated techniques. HMR offers more flexibility than the present design, and no recovery-speed advantage is claimed here. At the scheduling level, software repair can be made preemptable by real-time tasks [22], and re-execution demand can be managed by mixed-criticality scheduling [23].

For recovery arbitration, TCLS [8, 24], Yaman [25] and HMR [21] all consider deferring resynchronization, at different levels of detail. TCLS gives the most complete description: software selects immediate or on-demand recovery through control registers, starts a deferred resynchronization, and the design escalates to a fail-safe state on uncorrectable errors [8, 24]. Yaman proposes, as a concept, software that waits for critical tasks before resetting the cores [25]. HMR states that delayed resynchronization can be enabled and that a second mismatch ends the delay, without detailing how the option is configured or when the delay otherwise ends [21]. These descriptions leave the recovery instant to software or to a mode setting. They do not specify or evaluate an arbitration that orders the recovery request against individual application interrupt sources under run-time priorities, with a hardware bound on the waiting time.

A recent design makes redundancy selectable by custom instructions: a three-core RISC-V cluster switches among six modes, from independent execution to triple-core lockstep, within 3–10 cycles and recovers by software rollback from checkpoints held in private memory [26]. Synthesis in 28 nm reports 3.18× the area and 2.64× the power of one core. This offers more flexibility than a fixed TMR processor, but its recovery has three limitations for a control application. First, rollback re-executes code after the checkpoint while stores issued before detection remain in effect; the authors identify possible memory corruption and duplicate actuator triggering and leave their avoidance to a programming contract. Second, detection does not ensure recovery: for single-bit faults in triple-core mode with one benchmark, the reported rollback success is 88.23–97.10%, depending on checkpoint density. Third, a detected mismatch raises an interrupt that starts rollback, and the publication describes no option to order recovery after pending critical services; its recovery bound of 115 cycles also excludes detection latency, reported up to 13,317 cycles in a loosely coupled mode [26]. These observations motivate two properties pursued here. Restoration returns the replicas to the voted state at the point where execution is paused, so that completed stores and actuator commands are not re-executed, except that a forced drain timeout can cut an unfinished transaction. The start of restoration is ordered by interrupt priority, so that firmware decides which services precede it.

Deferred recovery, shadow-state backup and fail-safe operation therefore each have precedents. The claim of this work is their implemented coordination for an interrupt-driven RISC-V control MCU: configurable service ordering, restoration that preserves work completed while recovery waits, and peripheral-safe escalation that software cannot postpone.

## IV. PROPOSED PROTECTION

### A. ARCHITECTURE OVERVIEW

The proposed architecture is a heterogeneous RISC-V SoC on one flash-based FPGA that serves two kinds of workload. Payload data processing and system management need an operating system, memory capacity and network access, whereas critical control needs bare-metal timing and fault tolerance. The motivation is to give each its own processor and memory, to apply TMR only where control depends on it, and to connect the two through a narrow, explicit interface. As shown in Fig. 1, the architecture consists of (a) a high-performance domain, (b) a TMR safety domain and (c) a fabric bridge between them.

![Block diagram of the heterogeneous SoC with both domains and a legend](../img/paper-access/heterogeneous-soc.svg)

*FIGURE 1. Overview of the proposed heterogeneous PolarFire SoC: (a) high-performance domain in the hard microprocessor subsystem, (b) TMR safety domain in the FPGA fabric and (c) bridge between them, which exists only in the MSS-integrated build. Colors give the redundancy of each block. Interrupt request wiring is omitted, and off-chip application I/O requires board-specific mapping.*

The high-performance domain (Fig. 1(a)) is the hard microprocessor subsystem (MSS) of the device, with its U54 application cores, E51 monitor core, cache hierarchy, DDR controller and peripherals. It runs Linux with the vendor DDR, storage and network integration, and hosts the application, collector and mailbox client software. It is outside the TMR boundary and is assumed trusted.

The TMR safety domain (Fig. 1(b)) executes bare-metal RV32IMC code on three lockstep replicas of one logical hart, each with its own instruction and data tightly coupled memory. Voters compare their bus, commit, CSR and memory outputs. Voted updates maintain a triplicated shadow state, from which a recovery controller restores the replicas when the triplicated PLIC grants the request. A retained safety supervisor can override this order, stop new bus commands and force the outputs to safe values. The system bus, DMA, timers and peripherals receive voted values and are single-copy.

The bridge (Fig. 1(c)) connects the fabric interface controller of the MSS to the safety domain through a clock-domain-crossing router. It provides a bounded application mailbox, and a laboratory block that loads programs, injects faults and records events. Recovery and fail-safe decisions are made inside the safety domain and do not depend on Linux scheduling, and an operational reset of that domain leaves the MSS and the laboratory record intact.

The following subsections describe the control core and its state boundary (IV-B), replication and memory protection (IV-C), PLIC-coordinated recovery (IV-D), the restore sequence (IV-E), fail-safe escalation (IV-F) and system integration (IV-G).

### B. CONTROL CORE AND STATE BOUNDARY

The execution datapath is derived from Hummingbird E203 [27], whose attribution is retained: an RV32IMC machine-mode core with Zicsr/Zifencei, 32 registers, an instruction fetch unit followed by a combined decode/execute/write-back stage, an iterative multiply/divide unit, a two-entry outstanding-instruction tracking FIFO (OITF) and 64 KiB each of instruction TCM (ITCM) and data TCM (DTCM) per replica. Floating-point, atomic, cache and memory-management units are absent.

The core exposes three typed ports for recovery commands, voted CSR data and observation of register write-backs, CSR updates, implicit trap/return effects and quiet/resume information. A 16-address CSR inventory defines what is restored; constant identification CSRs need no restore writes. The 32-slot RF restoration runs in parallel with CSR restoration.

### C. REPLICATION, VOTING AND MEMORY PROTECTION

Three CPU instances execute one logical hart with common clock, reset and interrupt inputs and voted responses (Fig. 2). Qualified comparison prevents inactive data fields from creating spurious mismatches. Voted architectural updates maintain triplicated shadow banks [28]. ITCM and DTCM controllers and RAMs are triplicated, and memory voting masks one divergent response and records the disagreement. A background ITCM scrubber detects copy disagreement, with firmware-assisted rewriting or trusted-image reload. DTCM carries error-correcting code (ECC) and reports errors on access; it has no background scrubber. Neither mechanism repairs FPGA configuration memory [18, 28].

![Implemented TMR-oriented CPU TMR system](../img/paper-access/cpu-tmr.svg)

*FIGURE 2. Three control-core replicas with state/recovery channels, shadow storage, TCM protection, recovery through the triplicated PLIC and retained fail-safe supervision. Shared blocks remain outside the replicated execution boundary.*

### D. SOFTWARE-CONFIGURABLE PLIC RECOVERY

Core recovery is PLIC source 15 and TCM error reporting is source 14. In deferred mode, a mismatch raises the recovery request while the healthy majority continues to execute. Sources with a priority above recovery are claimed first; claiming source 15 starts restoration in hardware, and the request is deasserted when the claim is observed. A critical handler with interrupts disabled completes before the claim. A watchdog bounds the waiting time, and obsolete requests are retracted so that one fault does not cause a second recovery. Immediate mode starts recovery without waiting. Firmware can change priorities, enables, thresholds and mode per operating mode without changing the RTL. The selection is per interrupt source and does not guarantee that every critical job finishes before restoration, because interrupt masking, arrival times, watchdog expiry and fatal escalation still apply. The PLIC does not schedule software tasks.

Because this arbitration decides when recovery starts, an upset in a pending, enable or priority bit could delay, drop or duplicate a recovery. The PLIC is therefore triplicated. The three copies receive identical bus and interrupt inputs. Every persistent bit (gateway in-flight flags, pending bits, priorities, enables and threshold) is read from the bitwise majority of the copies and rewritten on every clock, so a flipped bit is repaired at the next edge, including configuration bits that software rarely rewrites. Bus handshakes, read data, the external interrupt and the claim pulses are majority-voted. The register map and fault-free cycle behavior are unchanged, and a disagreement is masked without being reported. The voters, bus, request inputs and their synchronizers remain single.

### E. DRAIN, FREEZE AND RESTORE

Fig. 3 shows the recovery sequence. Detection does not freeze the saved state: while recovery waits and during pipeline drain, voted RF, CSR and trap updates continue to reach the shadow banks. Otherwise, a critical handler that had computed a value, stored it or written an actuator command would be rolled back, losing the result or repeating an accepted command. When recovery starts, the core is asked to quiesce. Once the fetch unit is quiet, the OITF is empty and no exception sequence is active, the sequencer records the voted resume PC, freezes the shadows, resets the three pipelines, writes the saved state into all replicas and resumes.

![Recovery controller and shadow sequencer](../img/paper-access/recovery-flow.svg)

*FIGURE 3. Recovery controller. PLIC claim or watchdog expiry starts drain, freeze, pipeline reset, RF/CSR restoration and PC resume.*

The recovery boundary is architectural state. Fetch, branch-prediction, OITF, multiply/divide and load/store control state are emptied by the drain and cleared by reset, not repaired. A fault confined to such state that never reaches a voted output or commit update is neither detected nor cleaned. Memory and peripheral writes already accepted are not rolled back. A drain timeout of 255 can force the freeze and records a flag; in that case an incomplete instruction or bus transaction is cut by the reset, a path not covered by a dedicated test. The GPIO peripheral is not reset during core-only restoration, so it holds the last voted actuator command; whether the 40–45-cycle interval, plus any deferral, is acceptable to an actuator requires application analysis.

### F. FAIL-SAFE ESCALATION AND BOOT RELEASE

A retained supervisor records the first suspect replica and then monitors the other two directly. Loss of their agreement, even toward a common wrong value, or disagreement of all pairs, bypasses PLIC arbitration (Fig. 4). GPIO values and output enables are forced to configured safe settings and new CPU commands are blocked; after two isolation cycles, the operational domain is reset for 16 cycles. Memories and the supervisor are retained. GPIO stays safe until firmware acknowledges a healthy boot; a 65,536-cycle boot timeout or renewed disagreement locks the domain in reset. The interrupted job is abandoned and a fresh job starts from boot, so firmware must initialize the state it depends on. Previously accepted transactions cannot be undone. Supervisor storage is triplicated with majority feedback; its next-state logic, voters, clock and reset are not.

![Fail-safe state machine integrated with TMR-oriented CPU](../img/paper-access/safety-flow.svg)

*FIGURE 4. Retained supervisor. ISOLATE clamps outputs before operational reset; BOOT keeps GPIO safe until a qualified acknowledgment.*

### G. SYSTEM INTEGRATION

The control SoC integrates three UARTs, SPI and QSPI boot, two I2C controllers, four timers with 16 PWM channels, two GPIO banks and a DMA controller; serial, timer, GPIO and bus IP are reused from E203 [27] under their licenses. These shared peripherals are driven after voting and are not triplicated.

Through the MSS fabric interface [29], Linux loads and verifies programs, controls stored-state fault injection and collects an event trace in logic that survives operational reset. A separate mailbox carries bounded request/reply messages while the MCU runs: two four-slot queues exchange frames with epoch, sequence, up to 16 payload bytes and CRC-32. Core-only restoration retains the queues; operational reset flushes them and increments the epoch, so both sides resynchronize and the client does not replay a command automatically. The MSS is assumed trusted. Board use still requires a matching boot and Linux image, timing constraints and electrical I/O validation.

## V. PHYSICAL PROPERTIES

The design is implemented with Libero SoC 2026.1 and Synplify for MPFS095T-1FCSG325E. Table I reports synthesis results at two boundaries, including the current block RTL with the triplicated PLIC. The rows come from different source snapshots and boundaries, so their differences do not measure the cost of Linux integration or instrumentation. Netlist audits confirm three core instances, three memory groups, six TCM controllers and three 138-bit supervisor banks, and in the current row three PLIC copies of 170 flip-flops each. In the last two rows each memory group occupies 84 LSRAMs, 20 of them for DTCM ECC.

**TABLE I. SYNTHESIS RESULTS BEFORE PLACE-AND-ROUTE.**

| Build | Scope | LUT | SLE | RAM1K20 | RAM64x12 | Tool result |
|---|---|---:|---:|---:|---:|---|
| F-6 | MSS reference platform + TMR SoC + lab | 69,293 | 26,668 | 215 | 153 | Synthesis PASS |
| F-7 | TMR SoC + extended FI lab block | 62,668 | 20,099 | 192 | 100 | Synthesis PASS |
| F-7 + ECC | F-7 boundary with DTCM ECC, single PLIC | 65,737 | 22,981 | 252 | 106 | Synthesis PASS |
| Current | Same boundary, triplicated PLIC | 66,707 | 23,308 | 252 | 106 | Synthesis PASS |

Table II compares single-core and TMR builds of the standalone bring-up SoC after place-and-route, with the same RTL, constraints, tools and firmware; the single-core build has one CPU, one TCM set and no recovery controller. This matched pair and its power estimate were obtained with a single-copy PLIC. The last column reports the TMR build repeated with the triplicated PLIC, for which only the three PLIC source files changed. Neither includes the MSS or FI laboratory. Both meet multi-corner setup and hold timing at 12.5 MHz. Power is a Libero SmartPower estimate (typical, 25 °C) from the activity of a zero-delay post-layout simulation running the same control loop for 400 µs.

**TABLE II. SINGLE-CORE AND TMR BUILDS: POST-LAYOUT RESOURCES AND ESTIMATED POWER.**

| Metric | Single core | TMR | TMR / single | TMR, triplicated PLIC |
|---|---:|---:|---:|---:|
| 4LUT | 21,736 | 52,097 | 2.40 | 53,161 |
| DFF | 12,231 | 26,656 | 2.18 | 26,996 |
| uSRAM | 12 | 12 | 1.00 | 12 |
| LSRAM | 84 | 252 | 3.00 | 252 |
| Total power, estimated (mW) | 98.51 | 130.31 | 1.32 | not measured |
| Static power, estimated (mW) | 83.18 | 84.97 | 1.02 | not measured |
| Dynamic power, estimated (mW) | 15.33 | 45.34 | 2.96 | not measured |
| Memory power, estimated (mW) | 13.15 | 39.45 | 3.00 | not measured |

Triplicating the PLIC adds 1,064 4LUTs (2.0%) and 340 flip-flops (1.3%) to the TMR build. That build still meets multi-corner timing at 12.5 MHz, with a worst core-clock slack of 17.545 ns for setup and 0.072 ns for hold, against 17.208 ns and 0.053 ns before the change [record](../data/plic-tmr/validation.json).

In the matched pair, TMR adds an estimated 31.80 mW. Memory accounts for 26.30 mW of the 30.01-mW dynamic increase, and static power dominates the total at this clock rate. These [power data](../data/power/smartpower.json) cover one workload and operating point, exclude delay-induced glitches, fault activity and board components, and are not measurements ([procedure](../power-estimation.md)). The vendor RAM model emitted address warnings, confirmed to precede the workload only in the single-core run.

Six fixed-input kernels and their recovery cases were run in single and TMR modes in RTL simulation, 32 matched runs in total over two internal profiles, using a timer independent of restored counters. Table III shows that TMR does not change fault-free cycle counts. The 20 TMR runs of the two profiles were repeated with the triplicated PLIC and gave identical counts. A second internal profile with atomic instructions and 21 CSR slots gives identical counts [data](../data/rtl-k31/summary-validation.json).

**TABLE III. MEASURED WORKLOAD CYCLES.**

| Workload / policy | Single core | TMR |
|---|---:|---:|
| CRC, fault-free | 36,932 | 36,932 |
| FIR, fault-free | 12,626 | 12,626 |
| Matrix, fault-free | 13,206 | 13,206 |
| Sort, fault-free | 10,576 | 10,576 |
| Copy, fault-free | 6,333 | 6,333 |
| Periodic, five frames, fault-free | 48,274 | 48,274 |
| CRC, immediate or watchdog recovery | — | 36,984 |
| CRC, claim-triggered recovery | — | 37,038 |
| Periodic, claim-triggered recovery | — | 48,284 |

Restoration takes 40 cycles for immediate and watchdog recovery and 45 for claim-triggered recovery. In the periodic fault case, one frame of five misses its synthetic deadline (8,364 against 8,350 cycles) although its output is correct. No operating-frequency, board-timing or board-power measurement was made, and complete-system place-and-route remains unverified.

## VI. FAULT TOLERANCE ASSESSMENT

### A. METHODOLOGY AND FUNCTIONAL REGRESSION

RTL simulation covers a single-core baseline and the complete TMR SoC top with three cores, triplicated TCM, PLIC, recovery, supervisor, bus and pads. A case passes only on a host signature comparison. Table IV summarizes the regression on the current RTL. Seven architectural tests exceed the memory capacity and one has an assembler incompatibility; this is not a compliance certification. An independent monitor confirms 16 CSR restore strobes at each core in all 63 completed restoration sequences.

**TABLE IV. REGRESSION RESULTS.**

| Group | Single core | TMR | Checked behavior |
|---|---:|---:|---|
| Base ISA | 39 PASS | 39 PASS | Instruction execution |
| Directed CPU | 20 PASS | 20 PASS | M/C, CSR/trap, counters, dependencies |
| Architectural signatures | 68 PASS | 68 PASS | Comparison with pinned references |
| Fault-injection compatibility | — | 70 PASS | Masking, priority, watchdog, TCM |
| SPI | — | 6 PASS | Boot and image reload |
| Safety | — | 13 PASS | Isolation, reset, acknowledgment, lockout |
| Stored-state/control follow-up | — | 20 PASS | Control oracle, phase faults, supervisor upsets, reboot |
| Total | 127/127 | 236/236 | |

The first rerun passed only 214 of 236 TMR cases. The 22 failures came from the test infrastructure: an inherited stimulus pulse drove an interrupt line that is now shared, and interrupt firmware saved registers it had never written, propagating unknown values through DTCM ECC. Removing the pulse and initializing registers at start-up resolved all of them without an RTL change [record](../data/rtl-k31/summary-validation.json). Register initialization is therefore a firmware requirement.

The triplicated PLIC was also tested on its own. Over 100,000 random bus and interrupt cycles its outputs match those of a single-copy PLIC. One bit was then flipped in one copy per trial, 378 trials covering 126 flip-flop bits in each of three copies. No flip reached a voted output; stored bits agreed again after one clock, and four upsets in pipeline flops needed two. The same 126 flips applied to a single-copy PLIC changed an output in 94 cases. The flip-flops of the bus response stage were not injected, and the PLIC was not injected inside the complete SoC [record](../data/plic-tmr/validation.json).

### B. CRITICAL SERVICE AND ESCALATION

A proportional-integral (PI) control workload computes 32 actuator commands from synthetic temperature samples; an independent model checks commands, outputs and three memory signatures. Table V groups outcomes after confirmed one-bit mutations of stored state. Response is measured in clock edges against a synthetic 2,400-edge deadline.

**TABLE V. STORED-STATE AND CONTROL OUTCOMES.**

| Scenario | Observed behavior | Reset | Response (edges) |
|---|---|---:|---:|
| Clean run | Correct commands and signature | No | 1,885 |
| Single RF or CSR upset | Critical service completes, then one recovery | No | 1,885 |
| Selected two-replica upsets | Safe escalation; fresh post-boot job correct | Yes | 1,884 |
| Upsets during recovery phases | Masked by restoration or a further recovery | No | 1,885 |
| Two unused CSR corruptions | Corruption stays latent; outputs correct | No | 1,885 |
| Supervisor state or timer upset | Safe hold and reset; fresh job correct | Yes | 1,884 |
| Cleared ITCM, flash reload | Program reloaded; control correct | Yes | 1,884 |
| Corrupted flash payload | Locked; no job completes | Locked | — |

Fig. 5 shows a deferred recovery in which the critical service completes before restoration. In the two-replica case, the interrupted job is aborted and safe GPIO precedes the reset pulse. Some second upsets are overwritten or handled by another ordinary recovery, so the containment claim is limited to the tested observable conditions [records](../data/tmro-v1/results.json).

![Critical service and deferred restoration on TMR-oriented CPU](../img/paper-access/f2-control-rf-single.svg)

*FIGURE 5. Measured single-upset sequence in RTL simulation: critical service completes before claim-triggered restoration.*

### C. BENEFIT AND COST OF DEFERRAL

The control firmware was built with deferred and immediate policies, and one bit of the persistent setpoint register in core 0 was flipped at four offsets. All ten runs, including two fault-free controls, produce correct signatures without reset. Table VI reports response, maximum spacing between actuator commands, and exposure from upset to recovery completion.

**TABLE VI. DEFERRED VERSUS IMMEDIATE RECOVERY FOR ONE STORED UPSET.**

| Policy | Upset offset (edges) | Response (edges) | Max command spacing (edges) | Exposure (edges) |
|---|---:|---:|---:|---:|
| Fault-free | — | 1,885 | 58 | — |
| Deferred (claim) | 0 / 300 / 600 / 1,200 | 1,885 | 58 | 1,922 / 1,622 / 1,322 / 722 |
| Immediate | 0 | 1,927 | 58 | 45 |
| Immediate | 300 / 600 / 1,200 | 1,927 | 100 | 93 / 83 / 63 |

Deferral removes a 42-edge stall from the critical job and keeps command spacing unchanged, but lengthens operation with reduced redundancy by one to two orders of magnitude. It is preferable only when the deadline or spacing limit falls inside the narrow interval that the stall would violate and the application accepts the longer exposure; a risk estimate would require a measured upset rate. Claim-triggered recovery is not free when nothing competes with it. In three periodic-workload trials with an 82-edge slack, the first controller added 151 edges, including a redundant second handler invocation. Deasserting the request at claim reduced this to 97 edges, and a four-register handler to 73 edges, which meets the deadline by 9–10 edges; immediate recovery adds 42. Handler length must therefore be part of the timing budget [measurements](../data/defer-latency/claim-fix.csv).

### D. MONTE CARLO POLICY PILOT

A paired, stratified Monte Carlo pilot compares immediate, claim-triggered and 10,000-cycle watchdog recovery, adapting the multiobjective view of [30] and stratified FI methodology [31]. CRC and periodic workloads each contribute an RF stratum (x10, x14, x15) and a CSR stratum (mscratch, mtvec) with weight 0.25. Eight faults per stratum are drawn with replacement (seed 20261122) and each is replayed under the three policies. With stratum weights w and adverse counts k out of n draws, the estimate for policy m is

<div class="math">
\[
\widehat p_{\mathrm{adv}}(m)=\sum_{h=1}^{S} w_h\,k_h(m)/n_h.
\]
</div>

Adverse outcomes include latent register corruption despite a correct signature. Intervals combine per-stratum Clopper–Pearson bounds [32] into a conservative 95% interval per endpoint and policy. Target disagreement counts cycles, within a 12,000-cycle horizon, in which the three copies of the injected target differ. A policy is nondominated if no other is at least as good in all four objectives of Table VII and better in one. The [protocol](../monte-carlo-pareto-testing.md) records eligibility and reproduction.

<!-- MC_PAPER_RESULTS_START -->
All 96 policy trials have confirmed mutations, and all satisfy the functional oracle, yet 48 are classified as latent-state errors: correct output does not establish repaired state. There are 32 sampled faults per policy, not 96 independent faults.

**TABLE VII. PAIRED MONTE CARLO RECOVERY-POLICY PILOT.**

| Policy | Adverse [95% CI] | Periodic miss [95% CI] | Completion/golden | Target disagreement (cycles) | Sample Pareto |
|---|---|---|---|---|---|
| immediate | 50.00% [26.51, 73.49] | 0.00% [0.00, 42.18] | 1.000253 | 8433.19 | Yes |
| claim | 50.00% [26.51, 73.49] | 18.75% [3.30, 60.66] | 1.000573 | 8443.25 | No |
| watchdog | 50.00% [26.51, 73.49] | 0.00% [0.00, 42.18] | 1.000253 | 10132.44 | No |

Each policy yields 16 latent-state, 10 detected-and-recovered and 6 masked-or-overwritten trials; claim-triggered recovery has three periodic deadline misses and the others none (Fig. 6). Immediate recovery is the only nondominated policy in this mixture. This does not show that immediate recovery suits every application, because these kernels have no competing critical interrupt; Section VI-C measures that case. The sample is small, and zero observed misses does not establish a zero probability.
<!-- MC_PAPER_RESULTS_END -->

![Monte Carlo policy outcomes and Pareto projection](../img/monte-carlo-pareto.svg)

*FIGURE 6. Paired RTL Monte Carlo comparison with conservative 95% intervals. The right panel projects two of the four objectives; filled circles denote sample nondominance.*

### E. INTEGRATION CHECKS

<!-- IPC_PAPER_RESULTS_START -->
The mailbox passes 6 RTL runs, with 63 module checks and 362 integration checks including 23 replies verified from firmware running on all three cores. A stored RF mutation is recovered without an epoch change, and an operational reset invalidates an unconsumed reply. Seven software unit tests pass. The standalone mailbox block synthesizes to 2,684 LUTs and 2,881 SLEs. Physical Linux execution on the MSS is unverified [data](../data/linux-tmr-ipc/validation.json).
<!-- IPC_PAPER_RESULTS_END -->

The Linux-controlled injection platform passes 11 selected RTL cases and 13 software checks for RF faults [data](../data/mss-lab/linux-campaign-validation.json), and 12 laboratory cases and 21 software checks after extension to CSR and quiesced TCM injection [data](../data/extended-fi/validation.json). Selected Questa checks pass 55 CPU/SoC/benchmark trials and two supervisor testbenches; the full regression has not been rerun on Questa. Fault injection into the hard processor is supported only by host tools tested against mock endpoints.

### F. LIMITATIONS

The unused-CSR case and the 48 latent-state trials show that output agreement does not imply state integrity. Retained-suspect supervision requires correct initial attribution. Shared next-state logic, voters (including those of the PLIC), clock, reset, bus, interrupt inputs and pad control are single points of vulnerability and were not covered by the Monte Carlo campaign. The campaigns of Tables V–VII and the integration checks of Section VI-E were run before the PLIC was triplicated and have not been repeated; the change leaves fault-free PLIC behavior identical. The workloads are synthetic, without a physical plant, flight requirements or worst-case execution-time analysis. The evidence is neither a formal proof, an exhaustive sweep nor radiation qualification, and the demonstrated priority orders do not establish schedulability of an arbitrary task set.

## VII. CONCLUSION

We presented a heterogeneous PolarFire SoC with a Linux-capable hard-processor domain and a fabric TMR safety domain. Its recovery organization combines protected shadow and triplicated memory state, restoration coordinated by a triplicated PLIC that preserves work completed while recovery waits, and retained peripheral-safe supervision that overrides software priority. Firmware selects which interrupt-driven services precede restoration, and a paired experiment shows both the benefit, a 42-edge stall removed from a critical job, and the cost, a much longer reduced-redundancy window.

The design passes 127 single-core and 236 TMR regression cases. TMR leaves fault-free cycle counts unchanged and costs 2.40× 4LUTs, 3.00× LSRAMs and an estimated 130.31 mW against 98.51 mW in a matched standalone pair with a single-copy PLIC. Triplicating the PLIC adds a further 2.0% of 4LUTs to the TMR build, which still meets timing at 12.5 MHz. Latent state, shared logic, board timing closure, Linux boot, application schedulability and radiation validation remain open before deployment.

## ACKNOWLEDGMENT

OpenAI Codex [33] assisted with manuscript drafting and restructuring, preparation of diagram and analysis scripts, and RTL/testbench coding during development. Anthropic Claude was used to condense and restructure the manuscript text and to write and test the PLIC triplication RTL, its testbench and build checks. The reported experiments are tied to the source, image, log and implementation-report provenance supplied with this work.

## REFERENCES

[1] NASA, “Small spacecraft technology state of the art: Avionics,” 2024. [Online]. Available: [NASA report chapter](https://www.nasa.gov/wp-content/uploads/2025/02/8-soa-small-spacecraft-avionics-2024.pdf).

[2] NASA Engineering and Safety Center, “Mitigating risks of single-event effects in space applications,” Tech. Bull. 19-01-1. [Online]. Available: [NASA NTRS 20210024100](https://ntrs.nasa.gov/citations/20210024100).

[3] Microchip Technology, “Why use an FPGA?” *FPGA Developer Help*. [Online]. Available: [Microchip technical overview](https://developerhelp.microchip.com/xwiki/bin/view/products/fpga/hello-fpga/why-use/).

[4] B. J. LaMeres, G. A. Crum, and A. Martinez, “Radiation tolerant, FPGA-based SmallSat computer system,” NASA, 2015. [Online]. Available: [NASA NTRS 20150021840](https://ntrs.nasa.gov/citations/20150021840).

[5] Microchip Technology, “PolarFire SoC Product Overview,” DS60001656K, 2025. [Online]. Available: [Microchip product overview](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ProductBrief/PolarFire-SoC-Product-Overview-60001656.pdf).

[6] Microchip Technology, “Single event effects immunity of FPGA configuration cell,” *AN5549*, sec. 1.2. [Online]. Available: [Microchip configuration-cell reliability](https://onlinedocs.microchip.com/oxy/GUID-A4316BA3-FB6F-4E56-BB63-1CF8AC7EA371-en-US-1/GUID-C34B2DD5-6AB6-49B4-9202-C2DD3219CBDC.html).

[7] Microchip Technology, “Discovery kit contents,” *PolarFire SoC FPGA Discovery Kit User Guide*, sec. 1. [Online]. Available: [Microchip Discovery Kit device](https://onlinedocs.microchip.com/oxy/GUID-DED68D42-4F99-40F3-A46A-FD5607E13490-en-US-9/GUID-D82019D8-3DC9-4CCC-86E7-9A0DB59B9649.html).

[8] X. Iturbe, B. Venu, E. Ozer, J. L. Poupat, G. Gimenez, and H. U. Zurek, “The Arm Triple Core Lock-Step (TCLS) Processor,” *ACM Transactions on Computer Systems*, vol. 36, no. 3, Art. no. 7, pp. 1–30, 2019, doi: [10.1145/3323917](https://doi.org/10.1145/3323917).

[9] A. E. Wilson, and M. Wirthlin, “Neutron Radiation Testing of Fault Tolerant RISC-V Soft Processor on Xilinx SRAM-based FPGAs,” in *Proc. IEEE Space Comput. Conf. (SCC)*, 2019, pp. 25–32, doi: [10.1109/SpaceComp.2019.00008](https://doi.org/10.1109/SpaceComp.2019.00008).

[10] A. E. Wilson, S. Larsen, C. Wilson, C. Thurlow, and M. Wirthlin, “Neutron Radiation Testing of a TMR VexRiscv Soft Processor on SRAM-Based FPGAs,” *IEEE Transactions on Nuclear Science*, vol. 68, no. 5, pp. 1054–1060, 2021, doi: [10.1109/TNS.2021.3068835](https://doi.org/10.1109/TNS.2021.3068835).

[11] G. Cora, C. De Sio, S. Azimi, and L. Sterpone, “Selective hardening of RISCV soft-processors for space applications,” *Microelectronics Reliability*, vol. 167, Art. no. 115667, 2025, doi: [10.1016/j.microrel.2025.115667](https://doi.org/10.1016/j.microrel.2025.115667).

[12] E. Marañon *et al.*, “Impact of Partial TMR on RISC-V Processor Reliability,” *IEEE Design & Test*, vol. 43, no. 2, pp. 36–45, 2026, doi: [10.1109/MDAT.2025.3608640](https://doi.org/10.1109/MDAT.2025.3608640).

[13] D. A. Santos, L. M. Luza, L. Dilillo, C. A. Zeferino, and D. R. Melo, “Reliability analysis of a fault-tolerant RISC-V system-on-chip,” *Microelectronics Reliability*, vol. 125, Art. no. 114346, 2021, doi: [10.1016/j.microrel.2021.114346](https://doi.org/10.1016/j.microrel.2021.114346).

[14] D. A. Santos, A. M. P. Mattos, D. R. Melo, and L. Dilillo, “Enhancing Fault Awareness and Reliability of a Fault-Tolerant RISC-V System-on-Chip,” *Electronics*, vol. 12, no. 12, Art. no. 2557, 2023, doi: [10.3390/electronics12122557](https://doi.org/10.3390/electronics12122557).

[15] J. Mach, L. Kohútka, and P. Čičák, “In-Pipeline Processor Protection against Soft Errors,” *Journal of Low Power Electronics and Applications*, vol. 13, no. 2, Art. no. 33, 2023, doi: [10.3390/jlpea13020033](https://doi.org/10.3390/jlpea13020033).

[16] R. Tedeschi, A. Nadalini, Y. Tortorella, F. Grillotti, F. De Ambroggi, E. Guidetti, L. Benini, and D. Rossi, “Temporal Lockstep: Low-Cost Resilient Design for Microcontroller-Class RISC-V Processors,” *IEEE Access*, vol. 14, pp. 44575–44590, 2026, doi: [10.1109/ACCESS.2026.3676682](https://doi.org/10.1109/ACCESS.2026.3676682).

[17] J. Mach and L. Kohútka, “Lockstep Replacement: Fault-Tolerant Design,” *IEEE Access*, vol. 13, pp. 94302–94318, 2025, doi: [10.1109/ACCESS.2025.3573684](https://doi.org/10.1109/ACCESS.2025.3573684).

[18] J. Gomez-Cornejo, I. Villalta, I. Aranzabal, I. Lopez, and A. Zuloaga, “Data content scrubbing approach for SRAM based FPGA designs,” in *Proc. IEEE Int. Symp. Ind. Electron. (ISIE)*, 2022, pp. 649–654, doi: [10.1109/ISIE51582.2022.9831467](https://doi.org/10.1109/ISIE51582.2022.9831467).

[19] D. Zuccalà, M. R. H. Iman, J. M. Daveau, P. Roche, and K. Morin-Allory, “A Novel Formal Fault Injection Methodology for Control-Flow Dominated Digital Blocks,” *IEEE Transactions on Computer-Aided Design of Integrated Circuits and Systems*, early access, 2026, doi: [10.1109/TCAD.2026.3710633](https://doi.org/10.1109/TCAD.2026.3710633).

[20] T. Wang, R. Thunig, and H. Schirmeier, “Towards a fault-injection benchmarking suite,” *arXiv:2403.20319*, 2024. [Online]. Available: [arXiv](https://arxiv.org/abs/2403.20319).

[21] M. Rogenmoser, Y. Tortorella, D. Rossi, F. Conti, and L. Benini, “Hybrid Modular Redundancy: Exploring Modular Redundancy Approaches in RISC-V Multi-Core Computing Clusters for Reliable Processing in Space,” *arXiv:2303.08706v2*, Nov. 2023. [Online]. Available: [arXiv version 2](https://arxiv.org/abs/2303.08706v2).

[22] P. Munk, “A software fault-tolerance mechanism for mixed-critical real-time applications on consumer-grade many-core processors,” Ph.D. dissertation, Fac. Elect. Eng. Comput. Sci., Technische Univ. Berlin, Berlin, Germany, 2016.

[23] F. Ratti, “HeterogeneousRTOS: A CPU-FPGA fault-tolerant real-time operating system,” M.S. thesis, Politecnico di Milano, Milan, Italy, academic year 2021–2022.

[24] X. Iturbe, B. Venu, E. Ozer, and S. Das, “A Triple Core Lock-Step (TCLS) ARM Cortex-R5 Processor for Safety-Critical and Ultra-Reliable Applications,” in *Proc. IEEE/IFIP Int. Conf. Dependable Syst. Netw. Workshops (DSN-W)*, 2016, pp. 246–249, doi: [10.1109/DSN-W.2016.57](https://doi.org/10.1109/DSN-W.2016.57).

[25] E. C. Yaman, “RISC-V based triple modular redundant CPU design for space applications,” M.S. thesis, Graduate School Eng. Natural Sci., Sabancı Univ., Istanbul, Türkiye, Dec. 2022.

[26] H. Zhang, Y. Cui, Q. Yang, J. Wang, and X. Zhang, “Instruction-Driven Dynamically Reconfigurable Lockstep Architecture for Runtime Reliability,” *IEEE Transactions on Very Large Scale Integration (VLSI) Systems*, vol. 34, no. 11, pp. 3540–3553, 2026, doi: [10.1109/TVLSI.2026.3718950](https://doi.org/10.1109/TVLSI.2026.3718950).

[27] Nuclei System Technology, “Hummingbirdv2 E203 core documentation.” [Online]. Available: [E203 core documentation](https://github.com/riscv-mcu/e203_hbirdv2/blob/master/doc/source/core/core.rst).

[28] TMR-oriented CPU project, “E203 TMR design specification,” unpublished project documentation, Nov. 2026. Supplementary material: `doc/e203_tmr_spec.md`.

[29] Microchip Technology, “PolarFire SoC MSS Technical Reference Manual,” DS60001702S, 2026, secs. 3.1.6.3.3, 3.1.13, and 3.3. [Online]. Available: [Microchip MSS TRM](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf).

[30] B. S. Prabakaran, M. Dave, F. Kriebel, S. Rehman, and M. Shafique, “Architectural-Space Exploration of Heterogeneous Reliability and Checkpointing Modes for Out-of-Order Superscalar Processors,” *IEEE Access*, vol. 7, pp. 145324–145339, 2019, doi: [10.1109/ACCESS.2019.2945622](https://doi.org/10.1109/ACCESS.2019.2945622).

[31] M. Cukier, D. Powell, and J. Arlat, “Coverage Estimation Methods for Stratified Fault Injection,” *IEEE Transactions on Computers*, vol. 48, no. 7, pp. 707–723, Jul. 1999. [Online]. Available: [Author publication record](https://terpconnect.umd.edu/~mcukier/pubs0416.html).

[32] C. J. Clopper and E. S. Pearson, “The Use of Confidence or Fiducial Limits Illustrated in the Case of the Binomial,” *Biometrika*, vol. 26, no. 4, pp. 404–413, 1934, doi: [10.1093/biomet/26.4.404](https://doi.org/10.1093/biomet/26.4.404).

[33] OpenAI, “Codex,” software assistant used during manuscript and implementation development, 2026. [Online]. Available: [OpenAI Codex](https://openai.com/codex/).

## AUTHOR BIOGRAPHIES

[Author names and short biographies to be supplied by the authors.]
