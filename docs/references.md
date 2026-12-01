# Tài liệu tham khảo

Danh mục ưu tiên các tài liệu trong workspace có liên hệ trực tiếp với kiến trúc và đánh giá E203 TMR. Liên kết DOI/publisher dẫn tới bản công bố; tên file cho biết bản lưu cục bộ (một số tài liệu trong workspace có bản trùng).

1. **Hummingbirdv2 E203 Core and SoC documentation.** Mô tả core E203 nguyên thủy, pipeline hai giai đoạn chính và module hierarchy. [Tài liệu core](https://github.com/riscv-mcu/e203_hbirdv2/blob/master/doc/source/core/core.rst). Dùng để xác định phần nền E203 được giữ lại.

2. **X. Iturbe et al. “The Arm Triple Core Lock-Step (TCLS) Processor.” ACM Transactions on Computer Systems, 2019.** [DOI](https://doi.org/10.1145/3323917). File lưu: `The_Arm_Triple_Core_Lock-Step_TCLS_Processor.pdf`. Tiền lệ trực tiếp cho ba core lockstep, vote, phát hiện core sai và recovery.

3. **D. A. Santos et al. “Reliability Analysis of a Fault-Tolerant RISC-V System-on-Chip.” Microelectronics Reliability, 2021, 114346.** [DOI](https://doi.org/10.1016/j.microrel.2021.114346). File lưu: `2021_MICREL____HAL_Version____Reliability_Analysis_of_Fault_Tolerant_RISC_V_SoC.pdf`. Đối chiếu fault injection ở processor và SoC.

4. **D. A. Santos et al. “Enhancing Fault Awareness and Reliability of a Fault-Tolerant RISC-V System-on-Chip.” Electronics, 2023, 12(12), 2557.** [DOI](https://doi.org/10.3390/electronics12122557). Bản mở: [publisher](https://www.mdpi.com/2079-9292/12/12/2557). Bổ sung góc nhìn về observability, phân loại lỗi và thử nghiệm chiếu xạ.

5. **A. E. Wilson and M. Wirthlin. “Neutron Radiation Testing of Fault Tolerant RISC-V Soft Processors on Xilinx SRAM-based FPGAs.” IEEE Space Computing Conference, 2019.** [DOI](https://doi.org/10.1109/SpaceComp.2019.00008). Bản mở: [SHREC PDF](https://www.nsf-shrec.org/sites/default/files/2024-03/Neutron_Radiation_Testing_of_Fault_Tolerant_RISC-V_Soft_Processor_on_Xilinx_SRAM-based_FPGAs.pdf). Nguồn benchmark TMR Taiga và overhead thực nghiệm.

6. **A. E. Wilson et al. “Neutron Radiation Testing of a TMR VexRiscv Soft Processor on SRAM-Based FPGAs.” IEEE Transactions on Nuclear Science, 2021.** [DOI](https://doi.org/10.1109/TNS.2021.3068835). Bản mở: [SHREC](https://www.nsf-shrec.org/publications/neutron-radiation-testing-tmr-vexriscv-soft-processor-sram-based-fpgas). Phân tích reliability, tài nguyên và các lỗi sau chiếu xạ.

7. **G. Cora et al. “Selective hardening of RISC-V soft-processors for space applications.” Microelectronics Reliability, 2025, 167, 115667.** [DOI](https://doi.org/10.1016/j.microrel.2025.115667). File lưu: `Selective hardening of RISCV soft-processors for space applications.pdf`. So sánh hardening chọn lọc với full TMR trên NEORV32.

8. **E. Marañon Aguilar et al. “Impact of Partial TMR on RISC-V Processor Reliability.” IEEE Design & Test, 43(2), 36–45, 2026.** [DOI](https://doi.org/10.1109/MDAT.2025.3608640). File lưu: `Impact_of_Partial_TMR_on_RISC-V_Processor_Reliability.pdf`. Công trình mới trong workspace về mức độ/độ hạt TMR; cần đọc bảng kết quả trực tiếp trước khi trích số.

9. **J. Mach, L. Kohútka, and P. Čičák. “In-Pipeline Processor Protection against Soft Errors.” Journal of Low Power Electronics and Applications, 2023, 13(2), 33.** [DOI](https://doi.org/10.3390/jlpea13020033). Phương án bảo vệ khác để so sánh cách phục hồi và overhead.

10. **J. Gómez-Cornejo et al. “Data Content Scrubbing Approach for SRAM Based FPGA Designs.” IEEE ISIE, 2022, pp. 649–654.** [DOI](https://doi.org/10.1109/ISIE51582.2022.9831467). File lưu: `Data content scrubbing approach for SRAM based.pdf`. Phân biệt scrub nội dung RAM với scrub cấu hình FPGA.

11. **T. Wang, R. Thunig, and H. Schirmeier. “Towards a Fault-Injection Benchmarking Suite.” arXiv:2403.20319, 2024.** [arXiv](https://arxiv.org/abs/2403.20319). Gợi ý tiêu chí workload để campaign FI có thể so sánh và bao phủ hành vi lỗi đa dạng.

12. **Y. Hu and C. Wang. “FTI-TMR: A Fault Tolerance and Isolation Algorithm for Interconnected Multicore Systems.” Eng, 2026, 7(8), 389.** [DOI](https://doi.org/10.3390/eng7080389). File lưu: `FTI-TMR A Fault Tolerance and Isolation.pdf`. Liên quan đến cách xử lý lỗi vĩnh viễn ở cấp hệ thống đa node; không cùng mô hình với RTL TMR một SoC.

## Đối chiếu với tài liệu thiết kế nội bộ

13. **E203 TMR Design Specification.** `RISCV/e203_tmr/e203_tmr/doc/e203_tmr_spec.md`. Nguồn nội bộ cho kiến trúc, fault model, thanh ghi, recovery sequence và các kết quả mô phỏng đã ghi nhận. Các số liệu trong paper draft cần được tái chạy và trích log/flow tương ứng.

14. **J. Gómez-Cornejo et al. “A Hybrid Approach to FPGA Configuration Scrubbing.”** File lưu: `A_Hybrid_Approach_to_FPGA_Configuration_Scrubbing.pdf`. Liên quan tới scrub cấu hình, khác miền với scrub dữ liệu ITCM của E203. **[PLACEHOLDER: Xác minh metadata/DOI từ trang đầu PDF trước khi đưa vào bibliography paper.]**

15. **NASA Small Spacecraft Technology State of the Art Report: SmallSat Avionics, 2024.** [Report PDF](https://www.nasa.gov/wp-content/uploads/2025/02/8-soa-small-spacecraft-avionics-2024.pdf). Tổng quan về kiến trúc COTS/hybrid, lợi ích và rủi ro radiation-mitigation cho avionics vệ tinh nhỏ.

16. **NASA Engineering and Safety Center. “Mitigating Risks of Single-Event Effects in Space Applications,” Technical Bulletin 19-01-1.** [NASA NTRS](https://ntrs.nasa.gov/citations/20210024100). Nêu SEE risks của EEE parts và sự cần thiết phải xét đến môi trường/nhiệm vụ và biện pháp giảm thiểu.

17. **B. J. LaMeres, G. A. Crum, and A. Martinez. “Radiation Tolerant, FPGA-Based SmallSat Computer System.” NASA, 2015.** [NASA NTRS](https://ntrs.nasa.gov/citations/20150021840). Ví dụ nền tảng SmallSat dùng COTS FPGA cùng partial reconfiguration để cải thiện khả năng cập nhật và fault mitigation.

18. **Microchip FPGA Developer Help. “Why Use an FPGA?”** [Technical overview](https://developerhelp.microchip.com/xwiki/bin/view/products/fpga/hello-fpga/why-use/). Nguồn hãng về FPGA reprogrammability, tránh NRE ASIC ban đầu và lợi ích của vòng lặp phát triển nhanh; dùng làm nguồn hỗ trợ lựa chọn nền tảng, không dùng làm bằng chứng định lượng độc lập.

19. **M. Barbirotta et al. “Evaluation of Dynamic Triple Modular Redundancy in an Interleaved-Multi-Threading RISC-V Core.” Journal of Low Power Electronics and Applications, 2023, 13(1), 2.** [DOI](https://doi.org/10.3390/jlpea13010002), [bản PDF tại University of Twente](https://ris.utwente.nl/ws/portalfiles/portal/292613090/jlpea_13_00002.pdf). File lưu: `jlpea-13-00002.pdf` (khác bài Mach et al. ở mục 9). Table 1/2 và §7 cung cấp số chu kỳ workload, tài nguyên và thời gian recovery để đối chiếu G5.

20. **D. Zuccalà, M. R. Heidari Iman, J.-M. Daveau, P. Roche, and K. Morin-Allory. “A Novel Formal Fault Injection Methodology for Control-Flow Dominated Digital Blocks.” IEEE Transactions on Computer-Aided Design of Integrated Circuits and Systems, accepted author version, 2026.** [DOI](https://doi.org/10.1109/TCAD.2026.3710633). File lưu: `A_Novel_Formal_Fault_Injection_Methodology_for_Control-Flow_Dominated_Digital_Blocks (1).pdf`. Table II so sánh simulation/formal trên SPI và DMA; phương pháp giới hạn trạng thái/phase và tìm phản ví dụ không phải phép ước lượng xác suất thất bại Monte Carlo. Pilot E203 dùng bounded symbolic injection và RTL replay, chưa triển khai FSM extraction hoặc dichotomy của bài báo.

21. **X. Iturbe, B. Venu, E. Ozer, and S. Das. “A Triple Core Lock-Step (TCLS) ARM Cortex-R5 Processor for Safety-Critical and Ultra-Reliable Applications.” IEEE/IFIP DSN Workshops, 2016.** [DOI](https://doi.org/10.1109/DSN-W.2016.57). File lưu: `iturbe2016.pdf`. §IV, trang PDF 3: immediate hoặc software-initiated resynchronization để tránh ngắt critical real-time task, cùng fail-safe khi lỗi không thể sửa. Đây là bản sớm của dòng nghiên cứu TCLS ở mục 2, không phải một kiến trúc độc lập. Bản 2019, §4, trang 7:14–7:15 và §4.2, trang 7:20, mô tả chi tiết on-demand recovery, fail-safe và divergence bổ sung trong khi lưu trạng thái.

22. **E. C. Yaman. “RISC-V Based Triple Modular Redundant CPU Design for Space Applications.” Master's thesis, Sabancı University, December 2022.** File lưu: `trippleCPU.pdf`. §5.3, trang in 32–33 (PDF 46–47): đề xuất TMR controller báo lỗi, reset/disable core và cho phần mềm chờ critical task hoàn tất trước reset. Trang in 39–40 (PDF 53–54) mô tả controller là conceptual; không dùng luận văn này làm bằng chứng đã đo priority PLIC, claim-triggered hardware restoration hoặc fail-safe GPIO.

23. **P. Munk. “A Software Fault-Tolerance Mechanism for Mixed-Critical Real-Time Applications on Consumer-Grade Many-Core Processors.” Doctoral dissertation, Technische Universität Berlin, 2016.** File lưu: `manycoreTMR.pdf`. Chương 5, trang in 81–83 (PDF 93–95): Code Duplication Service sửa task replica dùng thời gian còn lại và có thể bị mọi core-local real-time task preempt; priority của ví dụ task set được gán theo deadline và criticality. Đây là scheduling/repair trên many-core, không phải cơ chế PLIC–shadow recovery hoặc bằng chứng fail-safe pad của E203.

24. **F. Ratti. “HeterogeneousRTOS: A CPU-FPGA Fault-Tolerant Real-Time Operating System.” Master's thesis, academic year 2021–2022.** File lưu: `2023_05_Ratti_Tesi_01.pdf`. §6.1–6.3, trang in 57–59 (PDF 77–79): fault recovery bằng re-execution và mixed-criticality EDF-VD; khi recovery vượt ngân sách hiện tại, bỏ job có criticality thấp để dành thời gian. Đối chiếu ở mức scheduler, không phải claim-triggered shadow restoration hay giữ GPIO safe xuyên reset.

25. **M. Rogenmoser, Y. Tortorella, D. Rossi, F. Conti, and L. Benini. “Hybrid Modular Redundancy: Exploring Modular Redundancy Approaches in RISC-V Multi-Core Computing Clusters for Reliable Processing in Space.” arXiv:2303.08706v2, 14 November 2023.** [Bản v2](https://arxiv.org/abs/2303.08706v2). File lưu: `2303.08706v2.pdf`. §3.5.1 mô tả mission-critical entry/exit; §3.6.1–3.6.2 mô tả software/hardware resynchronization; §4.5 phân tích tiếp tục TCLS sau lỗi đầu. Trong paper, nguồn này là reference [21]. Không diễn giải wrapper mission-critical thành giới hạn chỉ chạy đúng một task.


## Phương pháp Monte Carlo và Pareto

[26] B. S. Prabakaran, M. Dave, F. Kriebel, S. Rehman, and M. Shafique, “Architectural-Space Exploration of Heterogeneous Reliability and Checkpointing Modes for Out-of-Order Superscalar Processors,” *IEEE Access*, vol. 7, pp. 145324–145339, 2019, doi: [10.1109/ACCESS.2019.2945622](https://doi.org/10.1109/ACCESS.2019.2945622).

[27] M. Cukier, D. Powell, and J. Arlat, “Coverage Estimation Methods for Stratified Fault Injection,” *IEEE Transactions on Computers*, vol. 48, no. 7, pp. 707–723, Jul. 1999. [Online]. Available: [Author publication record](https://terpconnect.umd.edu/~mcukier/pubs0416.html).

[28] C. J. Clopper and E. S. Pearson, “The Use of Confidence or Fiducial Limits Illustrated in the Case of the Binomial,” *Biometrika*, vol. 26, no. 4, pp. 404–413, 1934, doi: [10.1093/biomet/26.4.404](https://doi.org/10.1093/biomet/26.4.404).

## Temporal redundancy trong pipeline

**R. Tedeschi et al. “Temporal Lockstep: Low-Cost Resilient Design for Microcontroller-Class RISC-V Processors.” IEEE Access, vol. 14, pp. 44575–44590, 2026.** [DOI](https://doi.org/10.1109/ACCESS.2026.3676682). File lưu: `Temporal_Lockstep_Low-Cost_Resilient_Design_for_Microcontroller-Class_RISC-V_Processors.pdf`. Ibex chạy mỗi lệnh hai lần, thêm TMR chọn lọc cho controller/PC/RF/CSR; mẫu chip TSMC 65 nm, diện tích lõi ×1,86, CoreMark ×1,9 chu kỳ, tiêm SEU/SET trên netlist (coverage 99,4%). Trong paper, nguồn này là reference [16]. Không so trực tiếp diện tích/timing với bản FPGA vì khác công nghệ và phạm vi đo.

**J. Mach and L. Kohútka. “Lockstep Replacement: Fault-Tolerant Design.” IEEE Access, vol. 13, pp. 94302–94318, 2025.** [DOI](https://doi.org/10.1109/ACCESS.2025.3573684). File lưu: `Lockstep_Replacement_Fault-Tolerant_Design.pdf`. Lõi Hardisc: pipeline đầu nhân đôi, pipeline cuối nhân ba, register file nhân đôi có ECC và scrub, CSR TMR làm mới định kỳ, bảo vệ bus/bộ nhớ; tổng hợp 28 nm: hơn DCLS 8,3% diện tích và 11% công suất; tiêm SEU/SET ở RTL. Trong paper, nguồn này là reference [17]; là bản mở rộng của [15].

## Lockstep cấu hình lại bằng lệnh

**H. Zhang, Y. Cui, Q. Yang, J. Wang, and X. Zhang. “Instruction-Driven Dynamically Reconfigurable Lockstep Architecture for Runtime Reliability.” IEEE TVLSI, vol. 34, no. 11, pp. 3540–3553, 2026.** [DOI](https://doi.org/10.1109/TVLSI.2026.3718950). File lưu: `Instruction-Driven_Dynamically_Reconfigurable_Lockstep_Architecture_for_Runtime_Reliability.pdf`. Ba lõi CV32E40P, sáu chế độ, lệnh RISC-V tùy biến, rollback phần mềm từ bộ nhớ riêng; §III-C nêu rủi ro hỏng bộ nhớ và kích actuator hai lần khi chạy lại; Table VII: rollback 88,23–97,10% (TCTLS, AES, 1 bit). Tổng hợp 28 nm. Trong paper, nguồn này là reference [26].
