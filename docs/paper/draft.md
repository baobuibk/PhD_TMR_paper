# A Recoverable TMR E203 RISC-V SoC on a COTS FPGA for Small-Satellite Avionics

> **Draft status:** opening sections and evaluation scaffold. Bracketed `[PLACEHOLDER: ...]` fields require measured results or author decisions. No placeholder is a reported result.

## Abstract

**[PLACEHOLDER: Replace after the evaluation is complete. State the problem, E203-based architecture, fault model and evaluation method, then report measured reliability and implementation overhead with denominators and confidence intervals.]**

**Keywords:** RISC-V; E203; COTS FPGA; small satellites; low Earth orbit; radiation effects; triple modular redundancy; lockstep; fault recovery; fault injection.

## 1. Introduction

Small satellites, including CubeSats operating in low Earth orbit (LEO), often use commercial off-the-shelf (COTS) processors, memories, and programmable logic to meet constraints on cost, development time, and onboard capability. NASA's small-spacecraft avionics survey describes both COTS-only and hybrid architectures that combine COTS computing with radiation-hardened support components and mitigation schemes [15]. The appeal of COTS parts does not remove the need to address radiation: the particle environment depends on orbit, mission duration, shielding, and system operation, and can produce single-event effects (SEEs), total ionizing dose (TID), and displacement damage [16]. SEUs may corrupt processor state, memory contents, or FPGA configuration; some SEE mechanisms can instead cause destructive or persistent failures. Radiation tolerance therefore has to be treated as a system design and assurance problem, not inferred from using a particular processor or FPGA.

For low-volume missions and research spacecraft, a custom radiation-hardened ASIC can be difficult to justify when requirements and payload interfaces are still changing. ASIC development brings substantial up-front design, verification, and fabrication effort; an FPGA can be reprogrammed between iterations and supports a shorter architecture-to-hardware loop [18]. COTS FPGAs have consequently been studied as small-spacecraft computing platforms, including approaches that combine reconfiguration with fault mitigation [17]. This flexibility has trade-offs: a COTS FPGA is not radiation-hardened by default, SRAM-based configuration and user memories remain susceptible to radiation effects, and FPGA results do not establish the area, timing, or reliability of a hardened ASIC implementation. This paper therefore focuses on architectural fault tolerance implemented and evaluated on an FPGA, rather than radiation-aware standard-cell selection, custom ASIC layout, or process-level hardening. The low-volume and rapid-iteration rationale is a platform choice for this study, not a claim that FPGA always dominates ASIC in cost or suitability.

The target use case is a COTS-based small-satellite avionics computer in LEO, where radiation effects must be characterized and mitigated against mission requirements. The present work studies selected transient logic and memory faults using RTL fault injection; it does not claim radiation qualification, complete radiation-hardness assurance, or tolerance to every SEE/TID/DDD mechanism. This scope distinction is important because a successful functional fault-injection campaign is not a substitute for configuration-memory testing, component characterization, or radiation-beam validation.

Open-source RISC-V processors offer a practical basis for application-specific embedded systems, including systems that require fault detection and recovery. Their configurable RTL also makes it possible to study and modify the fault-tolerance boundary. However, protecting a processor core alone does not establish system-level resilience: memories, interconnects, interrupt handling, and recovery control can remain exposed to faults [1–4].

Triple modular redundancy (TMR) executes three copies and uses majority voting to mask a single divergent result. Prior work has evaluated TMR RISC-V soft processors using fault injection and neutron irradiation, and has quantified the associated reliability gains and costs in FPGA resources and operating frequency [5, 6]. Other work has examined fault-tolerant RISC-V SoCs and selective hardening, showing the need to measure failures at both processor and system levels and to state which components are inside the protection boundary [3, 4, 7, 8]. Triple-core lockstep and recovery have also been studied in the ARM TCLS design [2]. Thus, TMR and lockstep alone are not the contribution claimed in this paper.

This work studies an E203-based design that combines three lockstep cores with voted outputs, shadow copies of architectural state, and a controlled recovery sequence. The system drains in-flight work to a quiet point, freezes the shadow state, resets the three core pipelines, restores register and control state, and redirects execution to a saved resume PC. The design also triplicates the ITCM/DTCM controllers and memories, votes memory responses, reports mismatches, and provides a background ITCM content scrubber. Recovery policy and memory-error reporting are exposed to firmware through an APB register block and PLIC interrupt sources [13].

The goal of the evaluation is to determine how these mechanisms affect functional correctness under specified faults and what implementation cost they incur on the selected COTS FPGA. We distinguish RTL-level functional fault injection from FPGA configuration-memory injection and radiation testing. The former can establish behavior for the injected RTL state and control faults; it does not by itself estimate radiation cross-section or mission lifetime.

This paper makes the following contributions, subject to the measurements in Section 5:

1. **[CLAIM TO VALIDATE]** An E203-based lockstep design with shadow-based restoration of RF, CSR, and PC state at a controlled recovery point.
2. **[CLAIM TO VALIDATE]** An integrated TCM protection path using triplicated ITCM/DTCM controllers and memories, majority-voted responses, controller resynchronization, and ITCM content scrubbing.
3. **[CLAIM TO VALIDATE]** A reproducible evaluation that separates fault coverage, recovery latency, application downtime, and FPGA implementation overhead across protection ablations and fault classes.

The remainder of the paper describes prior work, the architecture and fault model, the experimental methodology, and the results. **[PLACEHOLDER: Update this roadmap to match the final paper structure.]**

## 2. Related Work

### 2.1 RISC-V TMR and lockstep processors

Wilson et al. evaluated TMR versions of RISC-V soft processors with fault injection and neutron irradiation. Their Taiga and VexRiscv studies demonstrate that reliability improvement must be reported together with resource and frequency costs; the VexRiscv analysis also discusses failures associated with multi-bit upsets and unprotected system components [5, 6]. These results motivate an evaluation of both protection coverage and the components outside the E203 TMR boundary.

The ARM Triple Core Lock-Step processor uses three cores to identify a divergent processor and restore operation [2]. It is a relevant architectural precedent. The present work instead examines an open E203 RTL implementation with an explicit shadow-state path and extends memory protection to TCM controllers and RAM copies. **[PLACEHOLDER: Add a detailed, evidence-based comparison of state capture, recovery protocol, protected interfaces, fault model, and implementation platform.]**

### 2.2 Fault-tolerant RISC-V SoCs and selective hardening

Santos et al. study fault-tolerant RISC-V processor and SoC behavior under fault-injection campaigns, including the effect of components outside the processor protection boundary [3, 4]. Cora et al. compare selective hardening with a fully triplicated NEORV32 design [7], while recent partial-TMR work evaluates different granularity choices for RISC-V FPGA implementations [8]. These studies make component-level ablation and system-level outcome classification important parts of our evaluation.

The E203 design is intended to contribute an integrated implementation and measurement of architectural-state restoration and TCM protection. It does not claim that full TMR is more area-efficient than selective hardening. **[PLACEHOLDER: Insert a comparison table with processor, protection granularity, recovery, memory coverage, fault-injection method, physical validation, and reported overhead.]**

### 2.3 Memory scrubbing and alternative protection approaches

Scrubbing the contents of on-chip memory and scrubbing an FPGA's configuration memory address different fault sources [10]. The E203 ITCM scrubber reads instruction-memory words and uses the TCM voter to identify copy disagreement; it is not a configuration-memory scrubber. DTCM errors are observed on accesses, so the two TCMs have different latent-error detection behavior [9].

Other processor protection techniques can use in-pipeline redundancy and register-file scrubbing rather than triplicating full cores [9]. Fault-injection benchmark research also cautions that general-purpose workloads alone may not exercise orthogonal fault behaviors [11]. We therefore include both general performance workloads and targeted tests for arithmetic, control flow, memory, interrupts, multi-cycle instructions, and recovery states.

## 3. E203 TMR Architecture

### 3.1 Base processor and protection boundary

The base processor is the Hummingbird E203 RV32IMAC core, with its original fetch/decode-execute organization [1]. In the TMR version, three modified E203 cores receive common clock, reset, interrupts, and voted responses. Their outputs are compared and majority-voted before driving protected interfaces. Valid/enable qualification is used for data fields so inactive values do not create spurious mismatches [13].

The protected sphere includes the three core pipelines, architectural register files and CSRs, triplicated shadow storage, and three copies of the ITCM/DTCM controllers and memories. The voter, recovery controller and sequencer, TCM voter and scrubber, clock/reset logic, PLIC, SoC fabric, and peripherals remain single copies [13]. **[PLACEHOLDER: Insert final block diagram and label all shared inputs, voted outputs, and single-copy blocks.]**

### 3.2 Shadow state and recovery sequence

During normal execution, voted RF write-back, CSR updates, and trap-related state changes update the shadow registers. On an enabled mismatch, recovery may start immediately or wait for an interrupt claim, subject to a watchdog timeout. The recovery controller requests a drain so in-flight operations can complete and no new instruction is dispatched. Once the cores report a quiet point, shadow state is frozen; the core pipelines are reset; RF and CSR state are restored; and the IFU is flushed to the saved resume PC [13].

**[PLACEHOLDER: Report measured detection-to-recovery latency, recovery duration, downtime, drain distribution, timeout frequency, and post-recovery architectural-state checks for each mode.]**

### 3.3 TCM protection and software repair

Each voted memory command is delivered to three corresponding TCM controller/RAM copies. The TCM voter returns the majority response and records mismatching data or control signals. A controller copy that becomes out of step can be reset when the memory reaches a safe idle point. The ITCM scrubber periodically reads words through the external port; firmware handles repair, typically by rewriting the word from the majority value or reloading code from a trusted image. DTCM has no background scrubber in the current design [13].

**[PLACEHOLDER: Add measured detection coverage by ITCM/DTCM fault type, scrub interval, repair success, fetch stall cost, and cases where a majority or controller fault is not recoverable.]**

### 3.4 Fault model and limitations

The primary target is a single transient fault in one protected core or one TCM copy. Multiple simultaneous faults, common-mode faults on shared inputs, faults in single-copy voters/control/fabric, and faults in peripherals are outside this fault model unless explicitly included in a separate campaign. Interrupt-driven recovery also has a vulnerability window between mismatch detection and recovery start [13].

**[PLACEHOLDER: Finalize a fault-model table: transient/permanent, bit count, injection site, injection time, duration, and whether the fault is RTL-functional or FPGA-configuration-level.]**

## 4. Evaluation Methodology

### 4.1 Configurations and platform

Compare the unprotected E203 baseline (B0), core TMR without restoration if supported (B1), TMR with shadow-state recovery (B2), B2 with triplicated TCMs (B3), and B3 with the ITCM scrubber (B4). Use the same E203 configuration, firmware image, FPGA part, Vivado version, constraints, and implementation options.

| Configuration | Protection enabled | Area (LUT/FF/BRAM) | Fmax | Power | Normal workload time |
|---|---|---:|---:|---:|---:|
| B0 | Baseline E203 | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] |
| B1 | Core TMR and voter | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] |
| B2 | B1 + shadow and recovery | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] |
| B3 | B2 + triplicated TCM and voter | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] |
| B4 | B3 + ITCM scrubber | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] | [PLACEHOLDER] |

### 4.2 Workloads and fault injection

Use ISA tests for functional coverage; targeted ALU, branch, load/store, interrupt, WFI, and multi-cycle instruction workloads for fault sensitivity; and CoreMark or Dhrystone for conventional performance. Inject faults into RF, PC, CSR, pipeline/control, bus, ITCM/DTCM data and controllers. Sweep injection time, core/copy, bit position, transient versus persistent duration, and immediate/interrupt/watchdog recovery mode. Report the number of attempted and valid injections for every stratum.

Classify each outcome as masked and correct, detected and recovered, detected but unrecovered, crash/timeout, or silent data corruption. Define success using architectural state and externally visible side effects, not only a testbench pass token.

### 4.3 Results and discussion scaffold

#### Implementation cost and fault-free performance

**[PLACEHOLDER: Report LUT/FF/BRAM overhead, Fmax/slack, power methodology, benchmark cycles/throughput, and scrubber-induced stalls. Compare variants under identical conditions.]**

#### Fault detection and recovery

**[PLACEHOLDER: Report injections and outcomes by target, workload, fault type, and recovery mode; include confidence intervals and detection/recovery latency distributions.]**

#### Memory protection

**[PLACEHOLDER: Compare accessed versus scrub-discovered ITCM errors, DTCM read-triggered errors, controller resynchronization, repair success, and residual SDC.]**

#### Interpretation and threats to validity

**[PLACEHOLDER: Explain which blocks account for the observed coverage and overhead; discuss single points of failure, common-mode faults, unsupported multiple faults, differences between RTL FI and CRAM/BRAM FI, and whether physical irradiation is available.]**

## 5. Conclusion

**[PLACEHOLDER: Summarize only results supported by the final campaigns. State the protection boundary and fault model, give measured overhead and coverage, and identify the next validation step.]**

## References

See the numbered bibliography in [References](../references.md).
