# Archived development manuscript and evidence

This is the manuscript before restructuring around TMR-oriented CPU V1. It preserves the earlier architectural narrative, experiment numbering, counterexamples and source-epoch distinctions. Its historical section/figure/table references belong to this archived version. The current article is the [V1 paper](draft.md); the archive is not an additional experimental campaign.

## Previous manuscript

> **Draft status (9 November 2026):** V1 is an implemented E203-derived RV32IMC control CPU; Sections 3.8, 4.7 and 5.8 describe its architecture, fresh regression and CPU OOC implementation. Earlier F-1/F-2/F-2H campaigns retain separate source snapshots and denominators, including supervisor counterexamples and their stored-state fix. Full-SoC FPGA implementation, power, irradiation and statistical Monte Carlo evaluation remain unmeasured.

## Abstract

We implement an E203-derived TMR-oriented RISC-V control CPU for small-satellite control and monitoring. The central contribution couples PLIC priority arbitration and interrupt claim to hardware shadow-state restoration, allowing firmware to prioritize critical interrupt-driven activities while a healthy majority continues execution. Watchdog fallback and request retraction support the policy; a retained supervisor overrides it with peripheral-safe isolation and operational reset when the previously trusted replica pair loses agreement. The RV32IMC V1 specialization adds typed state/recovery channels and reduces CSR restoration from 21 to 16 slots. New verification validates 127 single-core cases, 232 integrated TMR cases and 12 legacy controls after correcting an obsolete ISA-dependent test expectation. An independent PI oracle checks actual GPIO commands and triplicated memory during stored-state faults and reboot; 63 completed restoration sequences satisfy the CSR-interface monitor. Thirty-two matched benchmark runs pass functionally and retain the reference cycle counts. Controlled CPU out-of-context implementation reduces routed TMR LUTs by 4.34% and flip-flops by 1.13%, with unchanged BRAM and both profiles meeting the 50 MHz constraint. Overall restoration latency is unchanged in the selected paired trials. Latent CSR corruption remains observable without detection, and a periodic fault case misses one synthetic deadline despite correct output. These results delimit the implemented recovery and containment claims; full-SoC implementation, power and physical radiation tolerance remain unmeasured.

**Keywords:** RISC-V; E203; COTS FPGA; small satellites; triple modular redundancy; PLIC; configurable recovery; critical control; fault injection.

## 1. Introduction

Small satellites, including CubeSats operating in low Earth orbit (LEO), often use commercial off-the-shelf (COTS) processors, memories, and programmable logic to meet constraints on cost, development time, and onboard capability. NASA's small-spacecraft avionics survey describes both COTS-only and hybrid architectures that combine COTS computing with radiation-hardened support components and mitigation schemes [15]. The appeal of COTS parts does not remove the need to address radiation: the particle environment depends on orbit, mission duration, shielding, and system operation, and can produce single-event effects (SEEs), total ionizing dose (TID), and displacement damage [16]. SEUs may corrupt processor state, memory contents, or FPGA configuration; some SEE mechanisms can instead cause destructive or persistent failures. Radiation tolerance therefore has to be treated as a system design and assurance problem, not inferred from using a particular processor or FPGA.

For low-volume missions and research spacecraft, a custom radiation-hardened ASIC can be difficult to justify when requirements and payload interfaces are still changing. ASIC development brings substantial up-front design, verification, and fabrication effort; an FPGA can be reprogrammed between iterations and supports a shorter architecture-to-hardware loop [18]. COTS FPGAs have consequently been studied as small-spacecraft computing platforms, including approaches that combine reconfiguration with fault mitigation [17]. This flexibility has trade-offs: a COTS FPGA is not radiation-hardened by default, SRAM-based configuration and user memories remain susceptible to radiation effects, and FPGA results do not establish the area, timing, or reliability of a hardened ASIC implementation. This paper therefore focuses on architectural fault tolerance evaluated at RTL for an intended FPGA implementation, rather than radiation-aware standard-cell selection, custom ASIC layout, or process-level hardening. The low-volume and rapid-iteration rationale is a platform choice for this study, not a claim that FPGA always dominates ASIC in cost or suitability.

The target use case is the control and monitoring processor of a COTS-based small-satellite avionics system in LEO. In the intended system architecture, image processing and other computationally intensive payload tasks are assigned to separate high-performance processors. The fault-tolerant CPU therefore prioritizes reliable control execution and meeting application deadlines within constrained hardware and energy budgets, rather than maximizing computational throughput. This division of responsibilities motivates a compact processor baseline whose replication cost can be managed when adding TMR; it is a design objective, not evidence that the present RTL already meets mission-specific timing or power requirements.

Radiation effects must still be characterized and mitigated against mission requirements. The present work studies selected transient logic and memory faults using RTL fault injection; it does not claim radiation qualification, complete radiation-hardness assurance, or tolerance to every SEE/TID/DDD mechanism. This scope distinction is important because a successful functional fault-injection campaign is not a substitute for configuration-memory testing, component characterization, or radiation-beam validation.

Open-source RISC-V processors offer a practical basis for application-specific embedded systems, including systems that require fault detection and recovery. Their configurable RTL also makes it possible to study and modify the fault-tolerance boundary. However, protecting a processor core alone does not establish system-level resilience: memories, interconnects, interrupt handling, and recovery control can remain exposed to faults [1–4].

Triple modular redundancy (TMR) executes three copies and uses majority voting to mask a single divergent result. Prior work has evaluated TMR RISC-V soft processors using fault injection and neutron irradiation, and has quantified the associated reliability gains and costs in FPGA resources and operating frequency [5, 6]. Other work has examined fault-tolerant RISC-V SoCs and selective hardening, showing the need to measure failures at both processor and system levels and to state which components are inside the protection boundary [3, 4, 7, 8]. Triple-core lockstep and recovery have also been studied in the ARM TCLS design [2]. Thus, TMR and lockstep alone are not the contribution claimed in this paper.

For a control processor, detecting a correctable fault need not require immediately suspending every critical activity. Even when majority voting preserves correct outputs, an immediate recovery sequence can delay a control update or time-sensitive I/O service. Where the fault remains contained and the other two replicas agree, allowing critical work to complete before restoration can preserve service continuity. The relative urgency of control service and recovery depends on the application and operating mode, motivating software-configurable recovery policies. Deferral also prolongs operation with reduced redundancy, so it requires an escalation path when the remaining replica pair loses agreement; task priority must not override this fail-safe decision.

Prior work already establishes important parts of this policy. The ARM TCLS architecture supports immediate or software-driven on-demand resynchronization to avoid interrupting critical real-time tasks, and enters fail-safe operation for uncorrectable errors; its detailed description also addresses additional CPU divergence during state saving [2, 21]. In RISC-V, Yaman proposes a conceptual TMR controller through which software can wait for critical tasks to finish before resetting the CPUs, but does not establish the PLIC claim-to-restoration coupling evaluated here [22]. At the scheduling level, Munk makes software repair preemptable by real-time tasks, while Ratti uses mixed-criticality scheduling to discard lower-criticality jobs when fault re-execution consumes additional time [23, 24]. These theses address service continuity through software repair or scheduling; they do not describe the specific combination of PLIC arbitration, claim-triggered shadow restoration and retained peripheral-safe boot release implemented in this work. Thus, software-deferred recovery and fail-safe operation are architectural precedents on which this design builds.

We implement an E203-based fault-tolerant CPU architecture that makes recovery a priority-programmable PLIC interrupt source. Firmware configures its priority relative to critical control and I/O interrupts, while the hardware claim pulse starts shadow-state restoration. Immediate recovery, a programmable watchdog fallback and recovery-request retraction support cases where deferral is inappropriate, a claim is delayed, or recovery completes without interrupt service. A retained supervisor independently overrides this policy when the previously trusted replica pair loses agreement, isolates peripheral outputs, resets the operational domain and holds GPIO safe until a qualified firmware boot acknowledgement. Directed assembly and C tests validate configured claim ordering, deferred recovery and watchdog behavior; an interrupt-driven PI workload checks control outputs during stored-state faults and fail-safe reboot. The evaluated priority configurations are programmed before service, rather than constituting a campaign of arbitrary priority changes during an executing handler. The contribution is this implemented and tested coupling of interrupt arbitration, restoration, request cleanup and fail-safe escalation; programmable interrupt priority alone is an existing PLIC capability, and the experiments do not establish mission-specific schedulability.

Our architecture combines three lockstep cores with voted outputs, shadow copies of architectural state, and a controlled recovery sequence. The system drains in-flight work to a quiet point, freezes the shadow state, resets the three core pipelines, restores register and control state, and redirects execution to a saved resume PC. We also triplicate the ITCM/DTCM controllers and memories, vote memory responses, report mismatches, and provide a background ITCM content scrubber. Firmware configures recovery policy and memory-error reporting through an APB register block and PLIC interrupt sources [13].

The evaluation tests whether the proposed architecture preserves application results, obeys configured interrupt-service priorities, and restores execution under specified faults. Extensive functional regressions, directed interrupt/recovery tests, workload timing measurements, stored-state injection, and bounded control-fault analysis provide complementary evidence. The V1 evaluation adds a controlled CPU out-of-context FPGA implementation comparison; full-SoC implementation and power remain subsequent measurement targets. RTL fault injection establishes behavior for the injected state and control faults; configuration-memory injection and radiation testing are separate validation steps.

This paper makes three contributions:

1. A PLIC-coordinated recovery architecture that lets firmware configure the priority of recovery relative to critical interrupt-driven activities, with claim-triggered restoration, watchdog fallback, and recovery-request retraction; a retained supervisor adds fail-safe escalation when the previously trusted pair loses agreement.
2. An implemented E203-derived TMR-oriented control CPU, with an RV32IMC profile, typed architectural-state/recovery channels and a reduced CSR restoration inventory, integrated with voted execution, protected shadow state and triplicated TCM paths. The replicated-state/shared-control boundary is explicit.
3. Extensive, reproducible RTL verification of functional execution, interrupt-service ordering, recovery behavior, and workload timing, complemented by integrated fail-safe/boot scenarios and by stored-state and bounded control-fault experiments that identify residual vulnerabilities.

Section 2 positions the work; Section 3 describes the architecture. Sections 4 and 5 present methods and measured results. Section 6 compares published evidence and discusses limitations; Section 7 concludes.

## 2. Related Work

### 2.1 RISC-V TMR and lockstep processors

Wilson et al. evaluated TMR versions of RISC-V soft processors with fault injection and neutron irradiation. Their Taiga and VexRiscv studies demonstrate that reliability improvement must be reported together with resource and frequency costs; the VexRiscv analysis also discusses failures associated with multi-bit upsets and unprotected system components [5, 6]. These results motivate an evaluation of both protection coverage and the components outside the E203 TMR boundary.

The ARM Triple Core Lock-Step processor identifies a divergent CPU and supports both immediate and software-driven on-demand resynchronization, allowing critical real-time work to continue before recovery. It also provides fail-safe escalation for uncorrectable errors [2, 21]. Yaman proposes software fault awareness and deferring CPU reset until critical tasks finish through a conceptual RISC-V TMR controller [22]. These are direct precedents for recovery deferral. Our implementation instead specifies the coupling between PLIC priority arbitration, interrupt claim and hardware shadow restoration, with watchdog fallback, request retraction and retained peripheral-safe reboot. Section 6 compares the published recovery scopes and measured durations.

### 2.2 Fault-tolerant RISC-V SoCs and selective hardening

Santos et al. study fault-tolerant RISC-V processor and SoC behavior under fault-injection campaigns, including the effect of components outside the processor protection boundary [3, 4]. Cora et al. compare selective hardening with a fully triplicated NEORV32 design [7], while recent partial-TMR work evaluates different granularity choices for RISC-V FPGA implementations [8]. These studies make component-level ablation and system-level outcome classification important parts of our evaluation.

Our contribution combines PLIC-coordinated recovery policy with architectural-state restoration and TCM protection in an implemented E203-based CPU. Section 6 distinguishes our RTL cycle measurements from published implementation and reliability evidence; an area-efficiency comparison with selective hardening requires equivalent implementation measurements.

### 2.3 Memory scrubbing and alternative protection approaches

Scrubbing the contents of on-chip memory and scrubbing an FPGA's configuration memory address different fault sources [10]. The E203 ITCM scrubber reads instruction-memory words and uses the TCM voter to identify copy disagreement; it is not a configuration-memory scrubber. DTCM errors are observed on accesses, so the two TCMs have different latent-error detection behavior [13].

Other processor protection techniques can use in-pipeline redundancy and register-file scrubbing rather than triplicating full cores [9]. Fault-injection benchmark research also cautions that general-purpose workloads alone may not exercise orthogonal fault behaviors [11]. We therefore include both general performance workloads and targeted tests for arithmetic, control flow, memory, interrupts, multi-cycle instructions, and recovery states.

### 2.4 Formal analysis of control faults

Zuccalà et al. [20] use control-state and operating-phase restrictions to make formal fault analysis tractable for SPI and DMA blocks. Their method identifies whether a fault can violate a property under the selected assumptions; this existential result differs from an empirical failure probability. We apply bounded symbolic injection and RTL counterexample replay to E203 recovery control, shadow sequencing, and scrubbing. This pilot does not implement their FSM extraction, phase partitioning, or dichotomic initial-state search.

## 3. E203 TMR Architecture

### 3.1 Base processor and protection boundary

The reference processor is the Hummingbird E203 RV32IMAC core [1]; the implemented V1 specialization uses RV32IMC as detailed in Section 3.8. E203 is selected as a compact baseline for the control and monitoring role defined in Section 1. Its main pipeline has two stages: instruction fetch, followed by a stage combining decode, execution, and write-back. The variable-length organization accommodates additional processing through the load/store unit and NICE extension interface. Multi-cycle multiplication and division instead hold the execution stage busy; variable instruction latency does not imply that every long operation allows subsequent instructions to proceed. These are inherited features of E203, while this work develops and evaluates the surrounding fault-tolerance mechanisms.

The shallow main pipeline limits the number of pipeline-register boundaries and the need for forwarding across multiple stages. Selecting this baseline aims to contain the hardware and energy cost of triplicating processor logic while retaining sufficient performance for control workloads. The motivation follows from the shallow, compact organization rather than variable latency alone. Section 5.8 measures V1 resource changes within a CPU out-of-context boundary; energy savings remain unmeasured. Application-derived deadlines are needed to determine whether performance is sufficient for a particular mission.

In the TMR version, three modified E203 cores receive common clock, reset, interrupts, and voted responses. Their outputs are compared and majority-voted before driving protected interfaces. Valid/enable qualification is used for data fields so inactive values do not create spurious mismatches [13].

The protected sphere includes the three core pipelines, architectural register files and CSRs, triplicated shadow storage, and three copies of the ITCM/DTCM controllers and memories. The voter, recovery controller and sequencer, TCM voter and scrubber, clock/reset logic, PLIC, SoC fabric, and peripherals remain single copies [13]. The safety supervisor initially used single-copy storage; F-2H protects that storage as described in Section 3.7. The [architecture diagram](../block-diagram.md) documents the integration; shared control remains a separate fault-analysis target.

![Current TMR execution, shadow storage, memory protection, and PLIC recovery control](../img/recovery-architecture.svg)

*Figure 1. Baseline F-1 architecture before the safety extension. Green blocks contain replicated processor or storage paths; blue blocks denote shared control. Core-error recovery uses PLIC ID 15, while TCM errors use ID 14. Figure 3 adds the retained fail-safe supervisor and operational-reset path. [Full-size SVG](../img/recovery-architecture.svg).*

### 3.2 Shadow state and recovery sequence

During normal execution, voted RF write-back, CSR updates, and trap-related state changes update the shadow registers. On an enabled mismatch, recovery may start immediately or wait for an interrupt claim, subject to a watchdog timeout. The recovery controller requests a drain so in-flight operations can complete and no new instruction is dispatched. Once the cores report a quiet point, shadow state is frozen; the core pipelines are reset; RF and CSR state are restored; and the IFU is flushed to the saved resume PC [13].

![Current recovery controller states and shadow restoration phases](../img/recovery-flow.svg)

*Figure 2. Baseline HMR recovery control and sequencer phases, retained for single-replica recovery. IDLE selects immediate or deferred recovery; WAIT_CLAIM advances on claim ID 15 or watchdog expiration. RECOVER executes drain, freeze, pipeline reset, state restoration, and PC reload before COOLDOWN returns to IDLE. The separate supervisor in Figure 4 can override this path. [Full-size SVG](../img/recovery-flow.svg).*

The sequencer continues capturing voted state during drain. It freezes on a quiet indication or the drain-timeout threshold of 255, with forced freeze recorded in `DRAIN_TMO`. The controller's watchdog has a reset timeout value of 10,000 cycles; programming zero disables it. Clearing the recovery enable while waiting aborts the wait. A delayed PLIC retract follows watchdog-started recovery completion; software clearing of the pending flag and recovery-disable aborts also generate retraction. These control paths do not perform a full-SoC reboot.

Section 5 reports detection, activation wait, and recovery separately. A short restoration interval does not imply prompt detection of an unused corrupted register.

### 3.3 PLIC-coordinated configurable recovery

The architecture exposes core-error recovery as PLIC source ID 15 and TCM error reporting as source ID 14. Firmware uses the PLIC priority, enable, and threshold registers to configure the relative service order of recovery and application interrupts. For example, a critical GPIO activity can be assigned priority 3, recovery priority 2, and a less urgent UART activity priority 1. When all three sources are pending and eligible, their claim order is GPIO, recovery, then UART. This configures the service order of interrupt-driven activities; the PLIC does not itself schedule arbitrary software tasks or automatically enable nested interrupt preemption.

The hardware extension connects the claim pulse for source 15 to the recovery controller. In interrupt-driven mode, a voted core mismatch raises the recovery interrupt, while the healthy majority continues to drive the protected interfaces. Recovery starts when firmware claims source 15. If a handler is already executing with machine interrupts disabled, it completes before the pending recovery interrupt is serviced. A watchdog initiates recovery if the claim does not arrive within the configured implementation timeout. If recovery finishes without a claim, a retract pulse clears the obsolete PLIC pending request and releases its gateway. The PLIC remains active across core-pipeline reset, preserving the surrounding interrupt-service context [13].

The design therefore lets firmware select which interrupt-driven activities take precedence over recovery, or select immediate recovery through the HMR mode register. Deferring restoration trades shorter disruption of critical service for a longer interval in which the faulty replica is masked but remains unrepaired. Watchdog fallback can interrupt useful work, so priority configuration alone does not guarantee task deadlines. Section 4.2 identifies the directed priority tests, and Section 5 reports the separate workload timing evidence.

### 3.4 TCM protection and software repair

Each voted memory command is delivered to three corresponding TCM controller/RAM copies. The TCM voter returns the majority response and records mismatching data or control signals. A controller copy that becomes out of step can be reset when the memory reaches a safe idle point. The ITCM scrubber periodically reads words through the external port; firmware handles repair, typically by rewriting the word from the majority value or reloading code from a trusted image. DTCM has no background scrubber in the current design [13].

The present G5 experiments measure scrubber timing overhead and examine scrubber control properties. They do not establish exhaustive ITCM/DTCM data-fault coverage or repair success across all addresses and intervals.

### 3.5 Fault model and limitations

The primary target is a single transient fault in one protected core or one TCM copy. Multiple simultaneous faults, common-mode faults on shared inputs, faults in single-copy voters/control/fabric, and faults in peripherals are outside this fault model unless explicitly included in a separate campaign. Interrupt-driven recovery also has a vulnerability window between mismatch detection and recovery start [13].

The baseline WAIT_CLAIM state has no dedicated second-fault transition. If another replica becomes faulty before restoration, majority voting and subsequent shadow updates may be incorrect. The per-core mismatch vector identifies disagreement with the voted majority, not guaranteed faulty-core identity under two-replica faults. The baseline `UNREC` flag depends on retry exhaustion and is not an immediate double-fault detector. Section 3.6 adds a separate supervisor for observed loss of agreement during this interval; it does not turn majority voting into a guarantee against arbitrary double faults.

Section 4 defines the distinct injection mechanisms. Permanent faults, FPGA configuration upsets, and physical radiation effects are not represented by the reported G5 injections.

### 3.6 Integrated fail-safe supervision and operational reset

The F-2 extension adds a retained hardware supervisor to the complete SoC. Pairwise differences are derived from the same qualified execution, bus, commit, and recovery-status signals used by the voter. Under the single-initial-fault assumption, a consistent outlier is retained as the suspect replica. The supervisor subsequently compares the other two replicas directly. Their disagreement triggers fail-safe even if the two faulty replicas now produce the same wrong value and form a false majority. All-pairs disagreement before a suspect is established also triggers escalation. Latent and common-mode faults can remain invisible to these checks.

![Integrated SoC architecture with retained safety supervision and pad override](../img/f2-hardened/architecture.svg)

*Figure 3. Implemented integration with F-2H supervisor storage (Section 3.7). The operational-reset domain includes CPU, TCM controllers, shadow/HMR, bus, PLIC, CLINT, peripherals, and debug. AON, the safety supervisor, and RAM contents are retained. Safe GPIO values and enables are board parameters. [Full-size SVG](../img/f2-hardened/architecture.svg).*

![Implemented fail-safe/reset/boot state machine](../img/f2-hardened/flow.svg)

*Figure 4. Safety-supervisor states. Detected loss of trusted-pair agreement enters ISOLATE for two internal-clock cycles, then asserts operational reset for 16 cycles. BOOT releases execution while GPIO remains safe; a qualified firmware acknowledgement returns to RUN. Boot disagreement or a 65,536-cycle timeout holds reset in LOCKED. [Full-size SVG](../img/f2-hardened/flow.svg).*

Escalation bypasses PLIC arbitration. At the sampled detection edge, the supervisor forces GPIO A/B to configured safe values and blocks new CPU commands on eight ICB paths, gating both outgoing valid and returning ready. Reset follows after the fixed isolation interval; the design does not wait for every outstanding transaction to drain. Previously accepted transactions can have effects that reset cannot undo. QSPI0 is held inactive during isolation/reset/lockout and released for boot traffic. GPIO overrides remain active throughout BOOT, including after firmware programs the underlying peripheral registers.

The supervisor uses the ungated internal `hfclk` and an external/AON-derived reset independent of its own operational-reset request. The AON command/response CDC, splitter, and response queue are flushed with a reset released synchronously in the crossing clock domain, while functional PMU/RTC state is retained. The clock-generation registers belong to the operational domain, so clock frequency may change during reset; all supervisor durations count actual internal-clock edges. The initial F-2 supervisor is single-copy. Section 3.7 adds protected storage; shared next-state logic, voters and clock/reset remain outside that stored-SEU protection boundary.

Firmware reads status at HMR offset `0x34`, retained fatal count at `0x38`, and interface signature at `0x3C`. Writing `0x53414645` to `0x34` requests release only in BOOT after eight healthy sampled cycles. An external/AON-originated reset preserves the original RUN/boot behavior. After a fatal event, boot timeout or renewed disagreement holds reset until an external/AON-originated reset. The present boot test checks scratch RAM and `mtvec`; it does not establish comprehensive self-test or authenticated boot. Intentional shadow restoration and an eight-cycle settle interval delimit the comparison epoch. The [integration and waveform record](../fail-safe-testing.md) specifies pin policy, registers, RTL sources, and reproduction commands.


### 3.7 Supervisor stored-state hardening (F-2H)

The follow-up counterexamples in Section 5.6 motivate hardening the safety controller itself. The revised supervisor retains the interface and state encodings but triplicates all 138 logical stored bits: state, suspect, cause, fatal count, timing/health/settle counters and a new safe-hold latch. Each triplet is majority-voted; the common next-state logic reads the voted state and writes all three replicas at the next edge. KEEP/DONT_TOUCH attributes preserve the replica registers. This masks one affected replica per triplet and repairs its stored state after one clock edge. It does not triplicate the shared next-state logic or harden the voter, clock/reset or final pad mux against arbitrary logic faults.

Fatal sets the protected safe latch, and operational reset does not clear it. The GPIO safe override is asserted whenever either the voted latch is set or the voted FSM is outside RUN. Only a BOOT transition with keyed ACK, current domain readiness, valid equal comparisons and eight healthy samples clears the latch. Invalid state encodings request isolation/reset and enter LOCKED. Counter transitions use >= thresholds and the BOOT counter saturates; counter storage protection is essential because threshold comparison alone cannot prevent an upset from shortening reset. The PLIC recovery policy remains the architectural contribution; F-2H addresses the measured vulnerabilities of its supporting safety mechanism.

### 3.8 TMR-oriented control CPU V1

V1 specializes the E203-derived core for the control role described in Section 1. The implemented profile is RV32IMC with Zicsr/Zifencei, machine mode and 32 integer registers. The A extension is disabled consistently in decode and `misa`; firmware is rebuilt with `-march=rv32imc_zicsr_zifencei -mabi=ilp32`. The implementation retains the inherited two-stage IFU/EXU organization, iterative multiplication/division, two-entry OITF, one outstanding LSU access, 64 KiB ITCM/DTCM configuration and development debug support. NICE was already disabled in the reference design; its absence is not a new V1 saving. Removing divide, reducing OITF depth, making execution blocking or removing debug remains future work.

The new `tmro_ctrl_core` module exposes `recovery_i`, `voted_csr_i` and `observation_o`, whose packed types are defined in `tmro_core_pkg`. Recovery commands carry quiesce, RF/CSR restoration and PC resume; observations carry RF/CSR updates, implicit trap effects, quiet/resume information and restoration enable strobes. These are separate architectural update channels, not a newly imposed in-order retirement stream. The strobes are sampled enables, not an additional ready/valid acknowledgement protocol. Existing clock, drain and completion rules remain necessary. A single-core baseline holds recovery inputs inactive; the TMR wrapper connects three independent core instances to the existing voting, shadow, PLIC and F-2H mechanisms.

A shared CSR address inventory reduces the restore schedule from 21 to 16 slots by omitting writes to constant `misa` and identification CSRs. Three shadow banks select data by CSR address. This removes redundant writes, rather than five stored CSR registers: those identification values were already constants. RF restoration still spans 32 slots in parallel with CSR restoration, so no five-cycle reduction in total recovery latency is assumed. An independent testbench checks the address set, absence of duplicates and 16 restoration strobes at each core on completed CSR restoration.

The legacy flat core interface and the V1 typed interface include the same inherited execution body, preserving E203 attribution and avoiding divergent datapath copies. `TMRO_LEGACY_E203` selects the A-enabled reference and 21-slot schedule for controlled comparisons. V1 is an E203-derived specialization and TMR integration, not a clean-sheet instruction pipeline. Figure 5 summarizes the implemented baseline and replicated organization.

![TMR-oriented CPU V1 baseline](../img/control-core/baseline-v1.svg)

![TMR-oriented CPU V1 integrated organization](../img/control-core/tmr-v1.svg)

*Figure 5. Implemented V1 single-core datapath and three-replica integration. Typed state/recovery channels are the purple boundary; shared controls remain within the limitations stated in Sections 3.5–3.7.*

## 4. Evaluation Methodology

### 4.1 Platform, binaries, and measurement boundary

The simulation campaigns use Vivado/XSim 2026.1 and RISC-V GCC 13.4.0. G5 firmware is compiled with `-O2 -march=rv32imac_zicsr_zifencei -mabi=ilp32`, without libc, using a minimal boot sequence. Code and signatures reside in ITCM; stack and working buffers use DTCM. Single-core and TMR comparisons use the same ELF/image and the repository's corrected E203 RTL, rather than an unmodified upstream baseline. Boot disables core/TCM clock gating in both configurations.

The ungated CPU clock has a 4 ns period, equivalent to a 250 MHz simulation stimulus. This is **not measured post-route Fmax**. The benchmark timer is independent of rollback-prone architectural counters. Start/end markers are recognized at instruction commit (`valid && ready`); boot and input initialization are outside the region of interest. Shared marker/call overhead remains inside it.

For each recovery policy, completion overhead is `C_fault − C_clean,same-policy`; its percentage is `100 × (C_fault − C_clean,same-policy) / C_clean,same-policy`. Detection latency is injection-to-detection; activation wait is detection-to-`recover_en`; recovery duration is `recover_en`-to-`recover_done`. Injection-to-done also includes intervals during which the processor may continue useful execution. None of these observed ranges is a proven worst-case execution-time bound.

### 4.2 Functional tests and independent oracles

**Table 1. Recorded functional regression, 4 November 2026.**

| Suite | Unique cases | Scope | Result |
|---|---:|---|---|
| ISA | 39 | RV32UI from riscv-tests | 39 PASS |
| CPU | 29 | 8 RV32M, 10 RV32A, 1 RV32C; 10 local CSR/trap/counter/pipeline tests | 29 PASS |
| Architectural | 68 | 30 I, 8 M, 27 C, 1 Zifencei, 2 machine-exception tests | 68 PASS |
| Legacy fault injection | 66 | Existing directed recovery cases | 66 PASS |
| SPI | 6 | Boot/recovery integration | 6 PASS |
| Total | 208 | Distinct case tags in the consolidated regression | 208 PASS |

The local tests include CSR access permissions, illegal encodings, trap return, misaligned accesses, counter progression/overflow, and pipeline data dependencies. Architectural tests use pinned riscv-arch-test 2.0 sources and upstream signature references. Of 76 imported architectural tests, eight remain disabled: seven exceed the adapter's 64 KiB ITCM capacity and one has an assembler incompatibility. These are not counted as passes. This integration is not comprehensive RISC-V compliance certification.

The 208-case result consolidates the 136-case ISA/CPU/architectural run and the FI/SPI regression, replacing all ten C-firmware FI results with their post-fix rerun. Earlier failures remain in their original reports. It is not a single simultaneous run of every later experiment. The [CPU test record](../cpu-arch-testing.md) identifies the source pins, fixes, component runs, and `build/cpu-fix-verification.json` manifest.

The interrupt/recovery tests directly exercise the central architectural contribution. Assembly (`irq-*`) and C (`irqc-*`) firmware record claimed source IDs and check them against the configured order; the fault-injection monitor checks detection and recovery. The following directed cases are included in the 66 FI passes in Table 1, rather than added to that total.

| Directed test, assembly and C variants | Configuration or stimulus | Checked behavior and recorded result |
|---|---|---|
| `irq-prio-rf-c1`, `irqc-prio-rf-c1` | GPIO priority 2; recovery priority 1; both pending before service | Claim order 16, 15; both PASS |
| `irq-prioeq-rf-c1`, `irqc-prioeq-rf-c1` | GPIO and recovery both priority 1 | Lower source ID wins: claim order 15, 16; both PASS |
| `irq-prio3-rf-c1`, `irqc-prio3-rf-c1` | GPIO priority 3; recovery priority 2; UART priority 1 | Claim order 16, 15, 3 despite UART having the lowest ID; both PASS |
| `irq-nested-rf-c1`, `irqc-nested-rf-c1` | Core fault while the GPIO handler is already running | GPIO service precedes the recovery claim; both PASS |
| `irq-tmo-rf-c1`, `irqc-tmo-rf-c1` | Machine interrupts remain disabled | Watchdog initiates recovery without a claim; both PASS |

These tests demonstrate configured interrupt-service ordering and recovery activation in the recorded scenarios. The priority variants program different configurations before service; they do not constitute a campaign of arbitrary priority changes during a running handler. The periodic workload separately measures response times and deadline misses, since correct claim order does not establish application schedulability.

**Table 2. G5 workloads and output references.**

| Workload | Measured work | Oracle |
|---|---|---|
| CRC | CRC32 IEEE, 128 bytes, four repetitions | Python `zlib.crc32` |
| FIR | 64 outputs, eight taps | Independent scalar sums |
| Matrix | 8 × 8 matrix multiplication | Independent Python loops |
| Sort | Insertion sort, 64 elements | Python `sorted()` |
| Copy | 128 words, eight repetitions | All 128 output words |
| Periodic | Five CRC jobs, 10,000-cycle period | CRC references and per-job timing |
| CoreMark | Upstream source, 2,000-byte data, one iteration | Upstream CRC checks |

The CoreMark source is pinned at `1f483d5b8316753a742cbf5590caf5bd0a4e4777`. Its one-iteration run is a functional/cycle comparison, **not a reportable CoreMark/MHz score**, because it does not meet the minimum ten-second reporting requirement in the [EEMBC rules](https://github.com/eembc/coremark#run-rules). Dhrystone is not part of these measurements.

Host-side checking compares signatures against references independent of the three-core vote. Agreement among replicas alone is insufficient. The stored-state campaign additionally checks `mscratch=0` and `mtvec=trap_entry` on all three cores; these checks do not constitute a full architectural-state or instruction-set-simulator oracle.

### 4.3 Separate fault campaigns

**Table 3. Injection models and experimental units.**

| Campaign | Injection and sampling | Unit and scope |
|---|---|---|
| G5 PC-output | Force bit 3 of one core's `inspect_pc` for one cycle; three cores × three offsets × three recovery policies | 162 directed fault trials on six kernels; stimulates voting without necessarily corrupting stored state |
| G5 stored state | Deposit a single-bit upset into RF, CSR, stored fetch PC, or instruction register; immediate recovery | 342 qualified directed trials across seven workloads; readback confirms each injection |
| Control formal | Symbolic one-bit upset at one selected active edge after the register hold mux; symbolic bit and cycle within configured window | 20 fault queries plus five fault-free controls; each query searches many possible faults |
| Control SoC | PC-output trigger followed by a control-register upset during recovery | Three two-event scenarios plus clean and trigger-only controls |

PC-output offsets are 64/128/256 cycles after the initial marker, or 64/4000/8000 for periodic jobs. Each of the six kernels has five fault-free configurations and 27 fault trials; CoreMark contributes only single/TMR controls, giving 194 cases. Fault cases wait for recovery completion before their final marker; this software waiting cost is included in completion overhead.

Stored-state trials use six targets per workload: two GPRs (bit 3), `mscratch`/`mtvec` (bit 4), fetch PC (bit 3), and instruction register (bit 5). They cover three cores and three offsets, except CoreMark, which uses offset 128 only. Instruction-register injection waits for a valid instruction, up to 2,000 cycles; the actual injection time is recorded. The firmware does not force a final recovery wait in this campaign. Its timing results must therefore remain separate from the PC-output experiment. Seed 1 is a runner setting, not evidence of random sampling.

There were 376 stored-state attempts: 349 initial cases and 27 supplementary RF cases. Twenty-seven original RF-a0 attempts encountered unknown state; replacement RF-a4 cases were selected by known-state eligibility, not by outcome. All raw attempts remain available. The qualified set has seven controls and 342 confirmed faults.

### 4.4 Timing and formal properties

Periodic jobs use a testbench-updated timer mailbox and a stress deadline of 8,350 cycles, selected from the single-core pilot before fault testing. Response time is release-to-completion; jitter is release-to-start. A response strictly greater than the deadline is a miss. This timer is a simulation model, and the deadline is not a validated satellite application requirement. The original G5 campaign checks the final output; the stored-state extension checks every job's output.

Formal analysis uses Yosys 0.23, Z3 4.8.12, and Icarus Verilog 11 for RTL replay. Controller and shadow queries are bounded to 64 steps from reset; scrubber queries to 32. Injection windows are steps 7–20, 4–40, and 4–24, respectively. Controller assumptions restrict configuration, error requests, interrupt claim, and recovery service. Shadow assumptions provide an early quiet point and fixed resume PC, with datapath update inputs tied to zero. Scrubber assumptions provide bounded memory response and single-outstanding traffic. Properties check control ordering, reset length, restore addresses/completion, and scrubber response/address consistency.

Fault-free covers check completion; fault covers check that injection is reachable, without excluding hangs. Counterexamples are replayed on RTL with the same stimulus and fault and compared against property-monitor bits step by step. These are bounded, assumption-dependent checks, not an unbounded proof of the complete CPU or shadow datapath. Full assumptions and reproduction commands are in the [control/formal protocol](../control-formal-testing.md).

### 4.5 Integrated fail-safe campaign (F-2)

The safety campaign instantiates the complete `e203_soc_top` RTL in XSim, including all three E203 cores, triplicated TCM paths, PLIC, recovery logic, bus, peripheral pad muxes, AON crossing, and the retained supervisor. RISC-V firmware configures recovery priority 1 and GPIO priority 3, drives GPIO B bit 0 high, and executes a critical interrupt handler after claiming PLIC ID 16. The testbench injects the first core-output fault inside that handler, verifies that ordinary recovery remains pending, and then injects a second output fault after eight additional internal-clock falling edges. It does not force the supervisor inputs, isolation outputs, or reset request.

Thirteen directed scenarios cover clean execution; a single fault in each replica; further corruption in the same replica; all three pairs of faulty replicas; two replicas presenting the same wrong PC-output value; missing and incorrect boot acknowledgements; disagreement during boot; and reset with an AON read outstanding. Faults force `inspect_pc` output nets and are released during reset. They therefore test observed output disagreement and containment, rather than arbitrary stored-state SEUs. These scenarios are separate from the pre-F-2 campaigns and denominators above.

Independent testbench monitors check final GPIO values/enables, QSPI inactivity during isolation, blocked CPU commands, operational reset domains, the 16-edge reset pulse, retained fatal count, and the DTCM boot counter. The restarted firmware must increment the boot counter and pass scratch-RAM/`mtvec` checks before writing the release key. The no-ACK and wrong-key cases instead wait for boot timeout; a new boot fault must hold reset in LOCKED. CSV samples are captured after each internal `hfclk` rising edge and used to generate the published waveforms; raw VCD/WDB files remain in the generated build directory. Clock switching during reset is retained in timestamps, with durations reported as internal-clock edge counts. The [safety campaign record](../fail-safe-testing.md) gives case names, source/image hashes, and reproduction commands.


### 4.6 Follow-up: stored-state faults during critical control

A separate F-2 follow-up uses the unchanged production RTL and a new interrupt-driven integer PI workload. GPIO interrupt priority is 3 and recovery interrupt priority is 1; a 30,000-cycle watchdog bounds deferred recovery. The handler processes 32 synthetic temperature samples, computes saturated commands, writes GPIOB through APB, and records per-sample commands, CSR echoes and a weighted checksum in triplicated DTCM. An independent Python oracle checks all commands, actual pad values, all three memory signatures and the checksum (91,088). This models control computation and actuator commands; no physical plant or flight workload is included. A clean pilot completes in 1,885 sampled hfclk edges. A synthetic 2,400-edge deadline was chosen after this pilot and before the fault matrix; it is not a mission requirement or a WCET bound.

The testbench deposits a one-bit XOR into stored RF or CSR flops and confirms the before/after value, instead of forcing a comparator output. The first RF upset changes the core-0 setpoint during the critical handler. A second core-1 upset follows suspect detection with selected additional delays. Eight further triggers target recovery phases using a heartbeat RF bit. A latent-CSR variant deliberately does not read the upset CSR. Flash experiments clear all ITCM copies after fatal and require actual SPI reload; a separate image with its first four payload bytes replaced by `FFFFFFFF` tests unbootable-image lockout. Existing loader fixture hashes are retained.

Two additional full-SoC cases target supervisor state and reset timer flops. A separate unit experiment uses the same supervisor RTL with BOOT timeout reduced to 40 edges (65,536 in the SoC), one clean control and 17 targeted bit flips across state, suspect, timers, health/settle counters and diagnostics. Properties check safe hold until qualified ACK, isolation in illegal states, minimum reset duration, bounded progress and selected diagnostic integrity. Repeated property observations count as one trial with a violation, rather than independent failures. The complete case mapping and injection records are in the [follow-up manifest](../data/f2-followup/results.json).

### 4.7 V1 regression and controlled implementation comparison

V1 uses fresh, isolated simulator snapshots and rebuilt IMC firmware. The single-core suite covers ISA, directed CPU behavior and upstream architectural signatures; the TMR suite additionally covers fault injection, SPI boot/reload, fail-safe supervision and the critical PI workload. Ten positive RV32A cases are excluded from V1 and retained as legacy-profile controls. One new self-checking program tests 44 raw LR/SC/AMO encodings, covering eleven operations and four acquire/release combinations. It requires illegal-instruction traps with the expected EPC, no destination-register or memory effect and an A-clear `misa`. These are 44 checks within one program, not 44 independent statistical trials.

The full-SoC follow-up repeats the independent 32-command PI/GPIO/three-copy-memory oracle of Section 4.6. An observed latent CSR fault remains an observation outcome rather than proof of repair. Reset aborts the interrupted job; correctness and timing after reboot concern a fresh job. Earlier F-2H unit sweeps retain their original source snapshot and are not counted as newly rerun V1 experiments.

A matched performance experiment uses identical IMC binaries for both profiles, comparing six fixed-input kernels in single-core and TMR configurations and selected immediate, interrupt-triggered and watchdog recovery cases. Periodic-frame signatures and deadline outcomes are evaluated separately from functional completion. No CoreMark score or mission WCET is inferred from these kernels.

The reference is the A-enabled, 21-slot legacy profile of the same source revision, including common execution-body and CSR-inventory refactors; it is not an unmodified upstream E203 netlist. The resource experiment synthesizes and routes `e203_cpu_top` for both profiles and both single/TMR configurations, with the same Kintex-7 part (`xc7k325tffg900-2`), 20 ns constraint, hierarchy-preservation policy and implementation directives. This CPU out-of-context boundary includes CPU TMR and TCM integration, but excludes SoC PLIC, the retained safety supervisor and board peripherals. Synthesis reports verify three distinct core storage replicas. Setup/hold results and implementation cost are reported without extrapolating to full-SoC signoff, measured energy or configuration-bit reliability. Source, image and log hashes identify each run; corrected test expectations retain the original failure and an explicit rerun.

## 5. Experimental Results

### 5.1 Fault-free performance and scrubber overhead

**Table 4. Cycles under identical binaries and simulation clocks.**

| Workload | Single core | TMR | TMR + scrub, interval 64 | Scrub overhead over TMR |
|---|---:|---:|---:|---:|
| CRC | 36,932 | 36,932 | 37,491 | 1.514% |
| FIR | 12,626 | 12,626 | 12,678 | 0.412% |
| Matrix | 13,206 | 13,206 | 13,265 | 0.447% |
| Sort | 10,576 | 10,576 | 10,684 | 1.021% |
| Copy | 6,333 | 6,333 | 6,408 | 1.184% |
| Periodic | 48,274 | 48,274 | 48,427 | 0.317% |
| CoreMark, one iteration | 556,298 | 556,298 | Not measured | — |

The seven paired baselines show zero additional TMR cycles in this configuration. This does not imply zero LUT/FF/BRAM, power, or post-route execution-time overhead. Scrubbing adds 0.317–1.514% to the six measured workload regions.

![Fault-free cycles normalized to single-core execution](../img/g5/clean-cycles.svg)

*Figure 6. Same-image RTL cycle comparison; CoreMark is a functional one-iteration run.*

### 5.2 Recovery latency, completion cost, and deadlines

All 194 G5 cases pass functional checks, including 162 PC-output fault trials. Recovery policies produce different activation waits even when restoration duration is similar.

**Table 5. Observed latency ranges in CPU cycles, 54 faults per policy.**

| Policy | Injection → detection | Detection → start | Start → done | Injection → done |
|---|---:|---:|---:|---:|
| Immediate | 1 | 1 | 40–53 | 42–55 |
| IRQ | 1 | 34–35 | 45 | 80–81 |
| Watchdog | 1 | 10,001 | 40–54 | 10,042–10,056 |

**Table 6. Additional completion cycles: median [minimum–maximum], nine trials per cell.**

| Workload | Immediate | IRQ | Watchdog |
|---|---:|---:|---:|
| CRC | 52 [52–52] | 160 [160–160] | 52 [52–52] |
| FIR | 52 [52–52] | 163 [163–168] | 52 [52–52] |
| Matrix | 52 [52–52] | 170 [160–175] | 52 [52–52] |
| Sort | 52 [52–52] | 160 [160–161] | 52 [52–52] |
| Copy | 52 [52–53] | 160 [160–160] | 3,852 [3,788–3,980] |
| Periodic | 12 [12–12] | 12 [9–12] | 12 [12–12] |

The copy kernel can finish before watchdog-triggered recovery; its final wait enlarges completion overhead. Longer kernels overlap useful execution with watchdog waiting. Periodic slack can hide a delayed job in the total five-job duration.

**Table 7. Periodic response and deadline results in the PC-output campaign.**

| Configuration | Jobs | Maximum response, cycles | Deadline misses |
|---|---:|---:|---:|
| Single / TMR / IRQ-clean / watchdog-clean | 5 each | 8,268 each | 0/5 each |
| TMR + scrub | 5 | 8,424 | 5/5 |
| Immediate fault | 45 | 8,310 | 0/45 |
| IRQ fault | 45 | 8,419 | 9/45 |
| Watchdog fault | 45 | 8,300 | 0/45 |

Maximum release-to-start jitter is 21 cycles for each configuration. Functional PASS and deadline success are distinct: the scrub and IRQ cases retain correct outputs despite deadline misses.

![Periodic response times against the fixed stress deadline](../img/g5/periodic-response.svg)

*Figure 7. All 160 recorded jobs from 32 periodic cases; misses are retained.*

### 5.3 Stored-state faults expose residual corruption

**Table 8. Qualified stored-state outcomes; denominator is 342 fault trials.**

| Outcome | Trials | Interpretation |
|---|---:|---|
| Detected and recovered | 186 | Recovery observed; output and selected final-state checks pass |
| Masked or overwritten | 42 | No recovery observed; checked outputs and final state correct |
| Latent state error | 114 | Correct output, but a checked CSR remains corrupted |
| Total confirmed injections | 342 | All within the benchmark region |

All 349 qualified cases, including seven controls, pass workload-output checks. Nevertheless, the campaign reports failure because 57 `mscratch` and 57 `mtvec` trials retain corrupted CSR state without observed recovery. An unused faulty CSR can evade output-based detection and affect later execution; these cases must not be labelled successful state restoration or observed output SDC.

For the 186 detected/recovered trials, detection latency ranges from 1 to 47,956 cycles (median 1), whereas recovery lasts 40–53 cycles (median 40.5). The result demonstrates why the one-cycle detection of a forced PC-output mismatch cannot be generalized to stored state.

The qualified periodic subset has 55 cases and 275 jobs: all job outputs pass, all 3,300 word comparisons pass, and no deadline misses occur. This immediate-only stored-state result does not contradict the IRQ/scrub misses in Table 7; the fault targets, policies, and final-wait conditions differ. [Qualified results](../data/g5-state/qualified-results.json) and [summary](../data/g5-state/qualified-summary.json) preserve these distinctions.

### 5.4 Control-fault counterexamples and SoC integration

Twenty-five formal queries complete with no solver error/timeout; all 25 reach their cover goals. Five fault-free controls and two immediate-mode fault queries satisfy their properties within the bound. The remaining 18 fault queries yield counterexamples, all reproduced on RTL. Thus, **18/20 fault queries have an existential counterexample**, not an estimated 90% fault-failure probability.

Findings include premature recovery deassertion, early or missed activation, incorrect reset length, incomplete or duplicated restore sequences, lost scrubber responses, and wrong scrub addresses. These concern single-copy control blocks outside the primary protected-core fault boundary.

**Table 9. CRC SoC scenarios with independent control monitors.**

| Scenario | Workload signature | Control/result |
|---|---|---|
| Clean | PASS | PASS |
| PC-output trigger only | PASS | PASS |
| Trigger + controller state upset | PASS | FAIL: premature recovery drop |
| Trigger + reset-counter upset | PASS | FAIL: two reset edges instead of three |
| Trigger + PC-reload-issued upset | Not completed | FAIL: recovery incomplete; simulation timeout |

The three negative scenarios deliberately apply two fault events. They corroborate classes of control vulnerability in the integrated SoC; they are not single-SEU CPU trials or exact replays of all block-level counterexamples. A successful replay/checker means that the finding was reproduced, not that the DUT passed. Raw queries, cover/replay records, and SoC results are available in the [formal result archive](../data/control-formal/results.json).

### 5.5 Integrated fail-safe behavior and measured waveforms

All **13 integrated safety scenarios pass** on the F-2 RTL snapshot with AON interface flushing. These are separate directed scenarios, not additions to the pre-F-2 fault-population denominators. Each single-replica case completes one ordinary recovery without operational reset. Each directed two-replica case asserts fail-safe during the critical handler, completes one 16-edge operational-reset pulse, and restarts firmware with a qualified acknowledgement. Missing/wrong acknowledgement and boot disagreement hold reset in LOCKED. The outstanding-AON case also completes the subsequent firmware boot and AON read.

**Table 10. Integrated F-2 safety scenarios, 8 November 2026.**

| Scenario family | Cases | Checked outcome | Result |
|---|---:|---|---|
| Clean execution | 1 | Active GPIO, no escalation | 1 PASS |
| Each single replica and repeated same-replica corruption | 4 | Deferred ordinary recovery, no operational reset | 4 PASS |
| Each faulty pair and same-wrong-value majority | 4 | Safe outputs, isolation, reset, qualified reboot | 4 PASS |
| Missing/wrong boot ACK and boot disagreement | 3 | GPIO held safe; reset held in LOCKED | 3 PASS |
| Outstanding AON read at escalation | 1 | Interface reset and successful subsequent boot/read | 1 PASS |
| Total | 13 | Separate directed scenarios | 13 PASS |

The F-2 results are reported separately from Tables 1–9. In the directed double-output-fault scenario, the first mismatch leaves recovery pending while the real GPIO handler continues. When the second replica output diverges, the retained supervisor forces the GPIO command low and blocks CPU commands while the critical-handler marker is still active. Operational reset follows the two-edge isolation interval and is asserted for 16 internal-clock edges. The supervisor retains its fatal count while CPU, bus, PLIC, peripheral, debug, and AON bus-interface state are reset.

![Measured second-fault containment and operational reset](../img/safety/double-fault.svg)

*Figure 8. Full-SoC trace of two sequential core-output faults during critical service. `fi0/fi1` mark injection requests; `pair` and `suspect` are three-bit vectors. GPIO is clamped and `cmd` is blocked when safety state 1 is entered, before state 2 asserts operational reset. Clock-switching timestamps are retained in the [sampled trace](../data/safety/safety-double-c0-c1.csv.gz).*

![Measured boot acknowledgement and output release](../img/safety/boot-release.svg)

*Figure 9. End of the real firmware reboot. During BOOT, software can configure the GPIO register but the final pad remains safe. The qualified write of the release key produces `ack`, returns the supervisor to RUN, and exposes the GPIO command. The [campaign log](../data/safety/safety-double-c0-c1.log) also checks the incremented DTCM boot counter.*

![Measured single-fault recovery after critical service](../img/safety/single-recovery.svg)

*Figure 10. Single-output-fault control case. Critical service completes before PLIC claim-triggered recovery; the fail-safe supervisor does not assert operational reset. This preserves the F-1 service-deferral behavior within the tested fault model.*

![Measured boot timeout holds reset and safe outputs](../img/safety/boot-timeout.svg)

*Figure 11. Without firmware acknowledgement, the boot timeout enters LOCKED and holds reset and safe outputs. The wrong-key case exercises the same release rejection, while a boot disagreement takes the fault-triggered lockout path.*

![Measured detection when two faulty replicas form a false majority](../img/safety/false-majority.svg)

*Figure 12. Two injected core outputs agree on the same wrong value. The pair vector changes from `011` to `110`, but the retained suspect remains core 0 (`001`) until reset. Disagreement between the previously trusted cores 1/2 still triggers fail-safe, even though a majority-relative outlier detector would now point to core 2.*

In the core-0/core-1 scenario, fail-safe is sampled at internal-clock edge 16,329, the reset request is asserted at 16,331 and released at 16,347, and the qualified reboot ACK returns the supervisor to RUN at 32,632. The existing `sirv_ResetCatchAndSync_2` has a 20-bit release shift register: operational `main_rst_n` therefore remains asserted until edge 16,367, with further synchronization inside the core. The AON interface uses the same release mechanism in its crossing-clock domain. These are scenario-specific event indices; the interval from the first injection includes the chosen testbench delay. The results do not constitute a universal worst-case detection or reboot-time bound.

The [machine-readable results](../data/safety/results.json) identify the individual scenarios, assertion counts, event cycles, source hashes, and firmware-image hashes. These traces demonstrate sampled RTL behavior for the specified injections. They do not establish analog pin behavior, post-route timing, complete stored-state double-fault coverage, or radiation qualification. Retained ITCM boot and the small firmware checks also do not establish authenticated recovery from corrupted boot memory.

A separate post-F-2 compatibility regression passes **111/111 cases: 39 ISA, 66 legacy FI, and six SPI boot/recovery tests**, including full instruction-image reload from flash after an ITCM error. ISA images are the rebuilt tests, and FI/SPI firmware is rebuilt with GCC 13.4.0. The [compatibility manifest](../data/safety/compatibility.json) records every tag, log hash, image hash, and the RTL source snapshot. These results verify compatibility under the tested scenarios; the 29 CPU and 68 architectural-signature cases from Table 1 were not rerun in that initial campaign. The subsequent rerun in Section 5.6 passes all 97 on the same production RTL.


### 5.6 Follow-up results and supervisor counterexamples

The post-F-2 CPU/architectural rerun passes **97/97 cases** (29 CPU and 68 architectural tests, including independent architectural signature checks). Previously excluded architectural cases remain excluded. The new SoC campaign completes **20 cases: 18 PASS, two DUT FAIL**, with no incomplete runs. Of the 18 PASS cases, 17 check intended behavior and one confirms a latent fault observation. These denominators are separate from the initial 13 safety scenarios and the 111-case compatibility regression.

**Table 11. Follow-up full-SoC results on unchanged F-2 RTL.**

| Scenario | Cases | Result and interpretation |
|---|---:|---|
| Clean / single RF / single CSR critical task | 3 | PASS; complete 32-command oracle, 1,885-edge response |
| Double stored RF/CSR SEUs | 4 | PASS; fail-safe reset and a fresh task with valid oracle |
| Two unused CSR upsets | 1 | Observation PASS; correct task output, two corrupt CSRs remain undetected |
| Second fault at recovery phase triggers | 8 | PASS; five MASKED and three RECOVERED outcomes |
| Fatal then flash reload / unbootable payload | 2 | PASS; fresh task after actual reload / safe LOCKED |
| Supervisor state upset | 1 | **DUT FAIL:** GPIO re-enabled before ACK |
| Supervisor reset-timer upset | 1 | **DUT FAIL:** RESET fails to progress within tested bound |

![Critical control oracle and measured GPIO](../img/f2-followup/control-oracle.svg)

*Figure 13. Independent PI oracle and accepted GPIO commands during a single RF SEU. The checked complete task contains 32 commands, matching all three DTCM signatures and checksum 91,088. The deadline is synthetic.*

The double-SEU tests confirm mutations of stored flops and subsequent fail-safe behavior. RF case labels gap1/8/32 denote additional waits after suspect detection, not exact inter-upset distances. Recovery-phase tests are conditional triggers rather than an exhaustive phase/bit sweep: freeze and core-reset trigger at the same sampled edge, 2,057. Restore can overwrite the second RF upset, while PC-reload, done and settle cases initiate another ordinary recovery. Thus a second physical upset does not necessarily require reset if it is masked or subsequently recoverable. The latent-CSR case confirms that two corrupt `mscratch` values can persist without observable mismatch when the workload does not use them; its PASS does not establish detection or recovery.

![Stored RF double fault](../img/f2-followup/stored-rf-double.svg)

*Figure 14. Measured full-SoC trace of two stored RF upsets leading to safe output isolation and operational reset.*

The flash-reboot test clears all three ITCM copies after fatal, retains the DTCM boot count and reloads instructions from the flash model without testbench ITCM refill. The fresh control task completes in 1,884 edges with the independent oracle. Fatal occurs at edge 60,064; the new IRQ is released at 120,055 and the task completes at 121,939. A separate unbootable payload reaches LOCKED without ACK. This does not establish authenticated boot or handling of arbitrary executable corruption.

![Flash reboot](../img/f2-followup/flash-reboot.svg)

*Figure 15. Actual instruction reload from flash and qualified boot release after fatal. The booted task is checked independently from the interrupted job.*

The supervisor tests expose two genuine full-SoC failures. In ISOLATE, a single state bit changes encoding 1 to RUN encoding 0. The combinational safe override deasserts and GPIO changes from 0 back to 160 before a boot ACK. During RESET, a timer upset changes 2 to 258; RESET remains asserted after a further 40 observed edges. The latter preserves safe GPIO but violates reset progress. Neither pre-fix test is relabelled as an expected PASS; no production RTL hardening was applied during that campaign. Section 5.7 reports a separate run after the repair.

![Supervisor state counterexample](../img/f2-followup/supervisor-release-violation.svg)

*Figure 16. Full-SoC supervisor counterexample. A mutation snapshot captures state 1→0 and unsafe GPIO reactivation between clock edges. The rightmost values are the last observed snapshot, with no extrapolation after simulation termination.*

The separate supervisor experiment passes its no-fault control, while **15 of 17 targeted fault trials** violate at least one monitored property. Two BOOT-state upsets retain containment through conservative reset restart. The other violations include safe hold, timing/progress and diagnostic integrity; 15/17 is neither a count of unsafe GPIO events nor a statistical failure probability. A health-counter upset combined with early ACK also permits premature release in the unit environment; this particular witness has not been demonstrated with the current SoC firmware. The two full-SoC failures establish the immediate hardening priority: the single-copy supervisor is itself a vulnerability outside the triplicated core boundary. Detailed logs, CSV waveforms and limitations are provided in the [follow-up report](../f2-followup-testing.md).


### 5.7 Post-hardening verification

The F-2H rerun passes **97/97 CPU/architectural cases and 20/20 full-SoC follow-up cases**, including both previously failing supervisor scenarios. The original failures in Section 5.6 remain historical evidence. Nineteen SoC cases check required behavior, while one confirms persistent latent CSR corruption; that observation PASS does not establish core-state detection or repair. All complete control jobs satisfy the independent 32-command GPIO/three-copy-memory oracle and the synthetic deadline. Both supervisor-fault cases complete the fresh post-reset task in 1,884 hfclk edges.

**Table 12. Supervisor counterexamples before and after stored-state hardening.**

| Injection/check | Initial supervisor | F-2H |
|---|---|---|
| State bit: ISOLATE 1→0 in one stored replica | GPIO returns to 160 before ACK | Voted state stays ISOLATE; GPIO stays 0; fresh task correct |
| Reset-timer bit: 2→258 in one stored replica | RESET persists beyond the tested bound | Exactly 16 reset-request edges; fresh task correct |
| Original 17 supervisor SEUs | 15 trials with property violations | 17 trials with zero violations; clean control also passes |
| Selected-phase bit sweep | Not run | 453/453 pass; immediate output masking and one-edge repair |

![Protected state upset](../img/f2-hardened/supervisor-state-seu.svg)

*Figure 17. Post-fix full-SoC state SEU. The raw replica changes from ISOLATE encoding 1 to RUN encoding 0, while the voted state and protected safe latch preserve GPIO isolation before the next repair edge.*

![Protected reset timer](../img/f2-hardened/supervisor-timer-seu.svg)

*Figure 18. Post-fix full-SoC timer SEU. The raw counter upset is masked; the reset request retains its 16-edge duration and BOOT keeps GPIO safe.*

A separate compatibility rerun also passes **124/124 cases: 39 ISA, 66 legacy FI, six SPI and the original 13 safety scenarios** on the same frozen production RTL. The [compatibility manifest](../data/f2-hardened/compatibility.json) records every result and source/image/log hash. These counts remain separate from the 20-case follow-up and unit injections.

The original 17 targeted supervisor unit faults and no-fault control pass with the revised RTL. A further 453 confirmed one-bit deposits cover every stored bit in every replica (414 trials), plus other valid FSM phases and the inactive safe latch (39 trials). Each trial starts from reset. Checks compare all voted state and outputs to a fault-free instance immediately after mutation, before a clock repair, then require replica convergence after the next clock edge. Two independent ACK guards reject release when comparison validity or domain readiness is absent. This is a selected-phase exhaustive stored-bit sweep, not every bit at every execution phase. Shared combinational and common-mode faults remain outside this experiment.

Out-of-context synthesis of the supervisor on `xc7k325tffg900-2` preserves all three 138-bit banks, yielding 414 FF and 398 LUT. These are standalone block counts; no full-SoC post-route area, timing or power improvement is inferred. Measured corrected waveforms, the [post-fix manifest](../data/f2-hardened/results.json), and source hashes are recorded in the [hardening report](../supervisor-hardening.md).

### 5.8 Implemented TMR-oriented CPU V1

New frozen-source regression validates **127/127 V1 single-core cases and 232/232 integrated V1 TMR cases**. The latter contains 39 ISA, 20 CPU, 68 architectural-signature, 66 FI, six SPI, 13 safety and 20 follow-up cases. Twelve legacy controls also pass: ten positive A-extension programs and two PI cases using the same IMC binaries as V1. The ten A programs are excluded from V1 and replaced by one program checking 44 illegal encodings. These profile-specific denominators are not the historical 97-case F-2H suite.

The initial V1 run reports one `cpu-csr-id` FAIL in each single/TMR configuration because its oracle still requires the IMAC `misa` value `0x40001105`. V1 correctly returns `0x40001104`. A profile-aware expected value fixes that test; both isolated reruns pass, with unchanged RTL, testbench and hardware filelists. The original failures remain in the [validation manifest](../data/tmro-v1/validation.json). No unrelated DUT failure is removed from the result.

All **63 completed CSR restoration sequences** satisfy the independent 16-address and per-core-strobe monitor. Nineteen follow-up cases have complete independently checked PI/GPIO/three-copy-memory signatures and responses of 1,884–1,885 hfclk edges against the 2,400-edge synthetic deadline. The remaining bad-flash case verifies LOCKED. One of the nineteen is still a latent-CSR observation, not detection or repair. Both supervisor state/timer upset scenarios pass; the earlier 453-trial standalone supervisor sweep remains a separate historical campaign.

**Table 13. Controlled V1 CPU out-of-context implementation, Vivado 2026.1.**

| Profile | Mode | Synthesis LUT | Routed LUT | Routed FF | BRAM36 | DSP | Setup WNS (ns) | Hold WHS (ns) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| e203 | single | 4,066 | 4,172 | 1,967 | 32 | 0 | +1.162 | +0.149 |
| e203 | tmr | 19,533 | 19,974 | 10,881 | 96 | 0 | +0.426 | +0.071 |
| tmro | single | 3,791 | 3,808 | 1,928 | 32 | 0 | +1.084 | +0.111 |
| tmro | tmr | 18,692 | 19,108 | 10,758 | 96 | 0 | +0.316 | +0.083 |

In this paired implementation, V1 reduces single-core routed LUTs from 4,172 to 3,808 (8.72%) and FFs from 1,967 to 1,928 (1.98%). TMR routed LUTs decrease from 19,974 to 19,108 (4.34%) and FFs from 10,881 to 10,758 (1.13%). BRAM and DSP counts remain unchanged. All four implementations route completely without routing errors and meet the specified 20 ns OOC setup/hold constraints with zero TNS. V1 setup margins are slightly lower; no Fmax improvement is claimed. Synthesis preserves three distinct core replicas with 1,812 FF per reference core and 1,771 FF per V1 core. Logical preservation is not a physical-separation guarantee against multi-bit upsets.

The table measures the complete V1 change, not isolated contributions from A removal, CSR scheduling and interface packaging. Each variant has one implementation run; seed variation and a feature-by-feature ablation remain unmeasured. The typed interface clarifies integration but does not itself imply less hardware. This CPU OOC boundary excludes PLIC, the retained supervisor and SoC peripherals; it does not establish full-SoC timing, energy or radiation reliability. The [V1 implementation manifest](../data/tmro-v1/results.json) includes the routed reports and source/image/log hashes.

A final-source rebuild reproduces 159 of 160 V1 byte images exactly; the remaining image is the corrected `misa` oracle. The SPI loader and ten A-control byte images also match. Four additional smoke runs verify the final default profile and case filtering. Only test-oracle, build/default-selection and documentation tooling change after the frozen campaign; RTL, testbench and hardware filelists remain unchanged. These reruns are not added to the main case denominator.

The matched six-kernel comparison passes **32/32 functional runs**: 24 fault-free runs across two profiles and single/TMR configurations, plus eight selected recovery runs. Independent architectural signatures match. For all four fault-free configurations, measured cycles are identical: CRC 36,932; FIR 12,626; matrix 13,206; sort 10,576; copy 6,333; and five-frame periodic 48,274. These are same-binary comparisons, not a cross-architecture benchmark ranking.

CRC completion takes 36,984 cycles under immediate recovery, 37,092 under the selected interrupt policy and 36,984 under watchdog recovery, identically for E203 and V1. Restoration takes 40, 45 and 40 cycles, respectively. The periodic interrupt-recovery case takes 48,286 cycles with 45-cycle restoration in both profiles. Reducing CSR restoration by five slots does not shorten these overall restoration intervals because RF restoration remains the longer parallel path.

The periodic fault case has **one missed deadline among five frames in each profile**: the first response is 8,418 cycles against an 8,350-cycle synthetic deadline, while its result is correct. The four later frames meet the deadline. Functional PASS therefore does not establish deadline compliance; V1 preserves this observed timing limitation. The [V1 benchmark manifest](../data/tmro-v1/benchmarks.json) records every run, output check, frame outcome and image/log hash.

![V1 independent PI oracle and actual GPIO commands](../img/tmro-v1/pi-outputs.svg)

![V1 single stored RF fault and deferred restoration](../img/tmro-v1/f2-control-rf-single.svg)

*Figure 19. New V1 full-SoC measurements: all 32 PI actuator commands match the independent host oracle under a stored RF SEU. The selected trace window shows critical service, claim and restoration; the task response is 1,885 hfclk edges against the 2,400-edge synthetic deadline.*

![V1 second stored RF fault and safe escalation](../img/tmro-v1/f2-rf-double-gap8.svg)

![V1 isolation/reset detail](../img/tmro-v1/f2-rf-double-gap8-zoom.svg)

*Figure 20. New V1 trace of two stored RF upsets. The second mutation occurs at edge 186; fatal becomes observable at edge 236. Safe escalation aborts that job and initiates operational reset. The fresh post-boot job completes in 1,884 hfclk edges. The zoom shows isolation preceding reset. `critical` is a software RF marker that can remain high during reset, not an execution-valid signal. The trace is a measured window, not a guarantee that every second physical upset is immediately detectable.*

## 6. Comparison with Published Work and Discussion

### 6.1 Recovery and implementation comparisons

**Table 14. Published measurements and the limits of comparison.**

| Work | Published evidence | Relation to this evaluation |
|---|---|---|
| Iturbe et al., ARM TCLS [2], §4.2, p. 7:20 | Full resynchronization 2,351 cycles: save 1,171 + restore 1,180; selective resynchronization <400 cycles | Cortex-R5 software save/restore differs from E203 shadow/reset restoration; our 40–54-cycle interval is not an equivalent-work speedup |
| Barbirotta et al., dfT03 [19], §7 | Mean recovery four cycles, reintroducing the affected instruction into the pipeline | Instruction-level replay in an interleaved multithreaded core differs from restoring RF/CSR/PC after resetting E203 pipelines |
| Barbirotta et al. [19], Table 1 | CRC32: T03 18,563, fT03 20,037, dfT03 15,042 cycles; FIR: 64,653 / 72,566 / 49,140 cycles | Within-paper baselines support relative overhead analysis; different kernels and architectures preclude ranking by absolute cycles |
| Santos et al. [3], Table IV | TMR + Hamming: LUT ratio 1.70×, FF ratio 1.19×, Fmax 49.99 MHz | Implementation resource/timing evidence; our CPU OOC measurements use a different protection/memory boundary, so the ratios are not directly comparable |
| Wilson et al. [5, 6] | FPGA fault-injection and neutron-irradiation studies of TMR RISC-V soft processors | Physical validation extends beyond our RTL-functional evidence; no radiation cross-section comparison is supported |
| Cora et al. [7]; Marañon Aguilar et al. [8] | Selective/partial TMR studies | Motivate protection-granularity ablations; the current single/TMR comparison does not isolate every E203 protection component |
| This work | Same-image cycle baselines, directed recovery timing, independent output/state checks, and control counterexample replay | Adds paired V1 CPU OOC cost and timing; full-SoC cost/power and physical resilience remain unmeasured |

Recalculated from [19, Table 1], fT03 adds 7.94% CRC32 and 12.24% FIR cycles relative to T03, while dfT03 reduces them by 18.97% and 23.99%. These are within-study ratios, not measurements of E203. dfT03 uses DMR in fault-free operation and transitions to TMR; T03's comparison configuration has one active thread and two in WFI. Our zero additional TMR cycles likewise applies only to our same-image RTL configuration. Neither observation establishes a cross-architecture efficiency ranking.

### 6.2 Directed simulation versus formal and statistical injection

Zuccalà et al. [20, Table II] report 26 vulnerable SPI flip-flops in five minutes of formal analysis versus 19 in 58 hours of simulation, and 51 vulnerable DMA flip-flops in one hour versus 38 in 150 hours. Their reported speedups are 696× and 150× for those experiments. Golden simulation, state extraction, and cone-of-influence preparation are separate costs; those ratios are not end-to-end speedups for this E203 flow. Their phase-constrained SPI/DMA studies and commercial formal engine differ from our bounded Yosys/Z3 control pilot.

The common lesson is that symbolic search can reveal control violations missed by selected simulation trajectories. Our 18 counterexamples quantify failing queries, not vulnerable flip-flop counts comparable to their table. Conversely, our workload trials measure output and timing consequences under concrete programs, which a control-only property set does not provide. Neither directed sweeps nor adversarial formal witnesses estimate a population failure rate.

A [Monte Carlo protocol](../monte-carlo-fault-injection.md) has been documented but not executed. It proposes explicit workload/target/bit/time sampling, reproducible seeds, validity rules, and stratified estimates with uncertainty. No Monte Carlo confidence interval is attached to the present deterministic counts. Exhaustive bit/time coverage, multiple-bit upsets, permanent faults, and long-term accumulated faults remain outside these campaigns.

### 6.3 Threats to validity and remaining measurements

The workloads are small and input-fixed; independent signatures cover selected outputs and selected CSRs, not every instruction or memory side effect. Unknown RF state exclusions and valid-instruction gating constrain the injection population. Formal assumptions restrict traffic and recovery phases; a bounded pass is conditional on both the environment and the property set. Correct CRC output can coexist with a control violation, as Table 9 demonstrates.

Section 5.8 reports CPU OOC post-route resources and constraint satisfaction; it does not measure full-SoC implementation, a frequency sweep, power, configuration-memory injection or irradiation. Further component ablations should separate core TMR, shadow recovery, TCM triplication and scrubbing where supported, using the same device, constraints, binaries and memory conditions. A reportable CoreMark run, hardware timer, application-derived deadlines, and systematic memory-fault/repair campaigns are also required before deployment or efficiency claims.

The quantitative comparisons above concern selected relevant studies, not an exhaustive systematic review. The current evidence supports reproducible RTL behavior and specific vulnerability findings; it does not establish mission reliability, radiation qualification, or superiority over published processors.

### 6.4 Artifact provenance and reproducibility

**Table 15. Recorded runs and published supporting data.**

| Evidence | Recorded run or manifest | Reproduction/data |
|---|---|---|
| Functional regression | `build/cpu-fix-verification.json`, 4 November 2026 | [CPU/architectural test flow](../cpu-arch-testing.md) |
| PC-output G5 | `build/g5/runs/20261104_204527` | [Flow](../g5-benchmark.md), [results](../data/g5/results.json), [summary](../data/g5/summary.json), [source snapshot](../data/g5/source-snapshot.json) |
| Stored-state G5 | `20261104_212719` and `20261104_214413` under `build/g5-state/runs/` | [Flow](../g5-state-faults.md), [qualified trials](../data/g5-state/qualified-trials.csv), [analysis provenance](../data/g5-state/analysis-provenance.json) |
| Control formal | `build/formal/runs/20261105_112923_final/` | [Flow](../control-formal-testing.md), [query CSV](../data/control-formal/queries.csv), [analysis provenance](../data/control-formal/analysis-provenance.json) |
| Control SoC | `build/formal/soc-replay/` | [SoC provenance](../data/control-formal/soc-provenance.json) |
| F-2 integrated safety | `build/safety-verified-20261108/` | [Protocol and waveforms](../fail-safe-testing.md), [13-case results](../data/safety/results.json) |
| F-2 follow-up | `build/f2-followup-run/`, `build/f2-supervisor-fi/` | [20 SoC cases and unit trials](../data/f2-followup/results.json), [97-case rerun](../data/f2-followup/cpu-arch.json), [protocol](../f2-followup-testing.md) |
| F-2H stored-state hardening | `build/f2-hardened-run/` | [20 SoC + unit/sweep manifest](../data/f2-hardened/results.json), [97-case CPU/arch rerun](../data/f2-hardened/cpu-arch.json), [124-case compatibility](../data/f2-hardened/compatibility.json), [protocol](../supervisor-hardening.md) |
| TMR-oriented CPU V1 | `build/tmro-v1/` | [127 single / 232 TMR / 12 legacy](../data/tmro-v1/validation.json), [32 matched benchmarks](../data/tmro-v1/benchmarks.json), [implementation and provenance](../data/tmro-v1/results.json), [protocol and waveforms](../tmro-v1-testing.md) |
| F-2 compatibility | `build/safety-regression-final/` | [ISA/FI/SPI manifest](../data/safety/compatibility.json) |

Commands run from `RISCV/e203_tmr/e203_tmr/`. Source/image hashes and exact case manifests identify the recorded configurations; the original G5 source snapshot was captured after the run and is labelled accordingly. Raw logs and WDBs remain in generated build directories; CSV/JSON evidence and plots are published with the documentation. These records span successive source snapshots and must not be pooled into one latest-revision pass total. Updating this manuscript does not rerun the underlying experiments.

## 7. Conclusion

V1 realizes the TMR-oriented control CPU as an E203-derived RV32IMC implementation with explicit state/recovery channels and a 16-slot CSR schedule. Fresh verification validates 127 single-core and 232 integrated TMR cases after correcting an obsolete ISA oracle, with 12 passing legacy controls and 32 matched functional benchmark runs. Routed CPU-TMR LUTs decrease 4.34% and FFs 1.13%, while BRAM and the tested cycle counts remain unchanged. Both profiles meet the 50 MHz OOC constraint. Shorter CSR scheduling does not shorten overall restoration in the selected comparisons. The periodic deadline miss and latent CSR observation remain limitations; no measured energy or radiation improvement is inferred.

We have proposed and implemented a fault-tolerant RISC-V CPU architecture for small-satellite control and monitoring. Its central contribution is the integration of configurable PLIC service priorities with claim-triggered TMR restoration, watchdog fallback, and recovery-request retraction. This gives firmware control over the relative urgency of recovery and critical interrupt-driven activities. Voted execution, shadow-state restoration, and triplicated TCM paths provide the supporting fault-tolerance mechanisms.

The integrated fail-safe extension passes 13 directed full-SoC scenarios, including all pairs of injected faulty outputs, a false majority, boot-ACK rejection, and an outstanding AON transaction. It retains diagnostic state, holds GPIO safe across operational reset, and requires qualified firmware acknowledgement to release outputs. A separate 111-case ISA/FI/SPI regression also passes on the extended RTL. A further 97-case CPU/architectural rerun passes. The 20-case follow-up adds a checked control workload, stored-state faults, recovery-phase injections and actual flash reboot, but exposes two supervisor failures: a state upset releases GPIO before ACK and a timer upset stalls RESET. One passing observation also confirms undetected latent CSR corruption. The subsequent F-2H revision triplicates supervisor storage and adds a protected safe-hold latch. Its rerun passes 97 CPU/architectural cases, all 20 SoC follow-up cases, the original 17 supervisor SEUs and a 453-trial stored-bit sweep. Both previously failing scenarios now preserve safe outputs and reset progress. The 111-case ISA/FI/SPI compatibility suite and original 13 safety scenarios also pass again on F-2H. The protection claim remains limited to the stated stored-SEU model; latent core CSR corruption and shared combinational/clock/reset vulnerabilities remain open.

The separate pre-extension RTL verification provides evidence that the baseline design operates as intended in the tested scenarios: 208 functional cases pass, directed assembly and C tests confirm configured claim ordering and recovery behavior, and seven same-image workloads retain their fault-free cycle counts under TMR. The 162 PC-output fault trials further demonstrate recovery with observed restoration durations of 40–54 cycles. Additional experiments expose latent CSR corruption, shared-control vulnerabilities, and deadline misses under selected policies. These findings define the current validation boundary and motivate targeted hardening, application-derived timing checks, and full-SoC FPGA implementation and radiation testing.

## References

Numbered citations refer to the project [bibliography](../references.md); each entry provides its primary publication or DOI. Experimental claims additionally link to the recorded artifacts above.
