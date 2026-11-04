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

9. **J. Mach, L. Kohútka, and P. Čičák. “In-Pipeline Processor Protection against Soft Errors.” Journal of Low Power Electronics and Applications, 2023, 13(2), 33.** [DOI](https://doi.org/10.3390/jlpea13020033). File lưu: `jlpea-13-00002.pdf`. Phương án bảo vệ khác để so sánh cách phục hồi và overhead.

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
