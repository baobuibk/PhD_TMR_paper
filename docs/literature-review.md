# Tổng quan thiết kế, literature và hướng phát triển

## Định vị ngắn

E203 TMR lấy core Hummingbird E203 làm nền, giữ ISA và cấu trúc pipeline cốt lõi, rồi bổ sung ba core chạy lockstep, voter, shadow trạng thái và điều khiển phục hồi. Phần mở rộng đáng chú ý ở cấp SoC là nhân ba controller/RAM ITCM-DTCM, bỏ phiếu phản hồi TCM, báo lỗi bộ nhớ và scrub nền ITCM. Vì vậy, đóng góp nên được định vị là **một hiện thực và đánh giá tích hợp trên E203**, không phải phát minh TMR hay lockstep. Mô tả kỹ thuật chi tiết ở `RISCV/e203_tmr/e203_tmr/doc/e203_tmr_spec.md`.

## So sánh với các thiết kế đã công bố

| Công trình | Cách tiếp cận và kết quả liên quan | Khác biệt / câu hỏi cho E203 TMR |
|---|---|---|
| ARM Triple Core Lock-Step (TCLS), Iturbe et al. [2] | Ba CPU lockstep, so sánh kết quả và đồng bộ lại sau lỗi; đây là tiền lệ trực tiếp cho TMR kết hợp phục hồi trạng thái. | Không thể lấy “ba core và recovery” làm novelty. Nêu rõ khác biệt ở hiện thực RTL mở, cơ chế shadow RF/CSR/PC và bảo vệ TCM. |
| Taiga và VexRiscv TMR trên FPGA, Wilson et al. [5, 6] | Đánh giá bằng fault injection và neutron irradiation. Taiga báo cáo giảm cross-section neutron 33×, giảm Fmax 27% và khoảng 5.6× tài nguyên; VexRiscv báo cáo cải thiện mean fluence to failure 10× với khoảng 4× tài nguyên. Các phân tích cũng tìm thấy lỗi MBU, I/O không bảo vệ và RAM ngoài vùng giám sát. | Cung cấp mốc so sánh trade-off và nhấn mạnh ranh giới vùng bảo vệ. Kết quả vật lý của họ không thể so trực tiếp với RTL FI E203 nếu board, FPGA, workload và fault model khác nhau. |
| Fault-tolerant RISC-V SoC, Santos et al. [3, 4] | Đánh giá độ tin cậy ở cấp processor lẫn SoC. Bài 2021 báo cáo xử lý 100% transient đơn được tiêm và hơn 65% transient đa điểm ngẫu nhiên; công trình sau nhấn mạnh quan sát và phân loại lỗi trong các chiến dịch thực nghiệm. | Đối chiếu gần nhất về RISC-V chịu lỗi. E203 cần chỉ rõ fault model, lỗi ngoài processor, cách đếm thành công/thất bại và đóng góp riêng của TCM/recovery. |
| Hardening chọn lọc NEORV32, Cora et al. [7] và Partial TMR RISC-V [8] | So sánh hardening theo module hoặc theo mức độ TMR để cân bằng reliability và tài nguyên. | Cần ablation: core-only, core+state recovery, thêm TCM, thêm scrubber. Chỉ so baseline và full design sẽ khó quy kết lợi ích cho từng khối. |
| Bảo vệ lỗi trong pipeline, Mach et al. [9] | Đề xuất cơ chế RTL khác TMR; báo cáo area/power tăng để đổi lấy bảo vệ và phục hồi nhanh. | Dùng làm điểm đối chiếu kiến trúc, không so số liệu tuyệt đối giữa hai core/FPGA khác nhau. |
| Scrubbing dữ liệu FPGA [10] | Scrubbing nội dung BRAM là một lớp bảo vệ khác với scrubbing cấu hình FPGA. | Scrubber ITCM của E203 xử lý dữ liệu ITCM; không được mô tả như configuration scrubber và không thay thế scrub CRAM. |
| Fault-injection benchmarking [11] | Chỉ ra benchmark chọn từ workload chung có thể thiếu tính trực giao cho nghiên cứu FI/FT. | Xây workload theo loại lỗi và hành vi cần kích hoạt, rồi bổ sung CoreMark/Dhrystone cho hiệu năng thông thường. |
| FTI-TMR cho multicore kết nối [12] | Công trình 2026 nghiên cứu phân bổ tác vụ, chẩn đoán và cô lập lỗi vĩnh viễn giữa các node/core kết nối. | Liên quan ở fault isolation cấp hệ thống, nhưng không cùng abstraction với một RTL SoC đơn E203; dùng làm bối cảnh, không lấy số workload làm baseline trực tiếp. |

Tham khảo đầy đủ và liên kết tới các bài trong thư mục xem [Tài liệu tham khảo](references.md).

## Điểm mạnh của thiết kế

- **Phục hồi trạng thái kiến trúc có trình tự:** shadow nhận cập nhật đã bỏ phiếu; khi lỗi xảy ra, thiết kế drain lệnh đang chạy, đóng băng shadow, reset pipeline, nạp lại RF/CSR và reload PC. Cách này tạo một giả thuyết kiểm chứng được về tiếp tục ở điểm lệnh nhất quán.
- **Bảo vệ TCM ở cả dữ liệu và controller:** ba controller/RAM cùng nhận command đã bỏ phiếu; phản hồi được vote. Có cơ chế báo lệch controller và resynchronize khi bộ nhớ về trạng thái idle.
- **Có giao diện vận hành và quan sát lỗi:** thanh ghi APB, PLIC, watchdog, bộ đếm và mask cho phép firmware điều khiển recovery và ghi nhận trạng thái.
- **Có cơ sở làm ablation:** immediate recovery, interrupt-driven recovery, watchdog, TCM voter và ITCM scrubber có thể được đánh giá thành các cấu hình riêng.

## Điểm yếu, giới hạn và rủi ro về claim

- **Khối đơn nằm trong đường tin cậy:** voter, recovery controller/sequencer, TCM voter/scrubber, clock/reset, SoC fabric, PLIC và peripheral không được nhân ba. Cần phân biệt “một lỗi core được che/khôi phục” với “SoC chịu được một lỗi bất kỳ”.
- **Có cửa sổ dễ tổn thương:** ở chế độ interrupt-driven, core lỗi chỉ bị vote-out cho tới khi firmware claim PLIC ID 15 hoặc watchdog kích hoạt recovery. Một lỗi thứ hai trong core khác trước khi phục hồi có thể phá giả thiết đa số.
- **Bảo vệ bộ nhớ không đồng đều:** ITCM có scrubber nền; DTCM phát hiện lỗi dữ liệu khi word được đọc. Phần cứng báo lỗi nhưng firmware chịu trách nhiệm sửa. Nếu majority của ba bản sao sai hoặc lỗi nằm ở khối điều khiển đơn, cơ chế voter không đảm bảo phục hồi.
- **Fault injection RTL không phải thử nghiệm bức xạ:** injection vào RF/CSR/PC/controller hữu ích để chứng minh hành vi logic, nhưng không đo cross-section, fluence, MBU vật lý hay lỗi cấu hình FPGA.
- **Recovery latency cần thống nhất:** đặc tả ghi khoảng 40 chu kỳ immediate, 42 chu kỳ interrupt-driven và 46 chu kỳ watchdog; một mục tiêu cũ trong tài liệu là 20–30 chu kỳ. Chỉ công bố số đo mới sau khi chạy lại cùng testbench, định nghĩa start/stop và cấu hình.
- **Không nên công bố “low overhead” trước khi đo:** TMR dự kiến tăng logic và có thể ảnh hưởng Fmax, công suất và throughput. Cần tổng hợp B0–B4 với cùng part, constraints và tool settings.

## Claims tiềm năng

Đây là claims cần kiểm chứng, không phải kết luận sẵn:

1. Với lỗi transient đơn trong miền core được bảo vệ, thiết kế phát hiện bất đồng và khôi phục ba core về trạng thái kiến trúc nhất quán mà không reset toàn SoC.
2. TCM voter và controller resynchronization giảm số lỗi ITCM/DTCM lan tới kết quả phần mềm; scrub ITCM phát hiện thêm lỗi latent so với chỉ kiểm tra theo truy cập.
3. Immediate, interrupt-driven và watchdog recovery tạo các trade-off khác nhau về latency, downtime và cửa sổ dễ tổn thương.
4. Mỗi lớp bảo vệ có mức đóng góp đo được vào fault coverage và overhead tài nguyên/hiệu năng.

Tránh claim “novel TMR”, “space-qualified”, “radiation tolerant” hoặc “fault coverage 100%” khi chưa có bằng chứng, fault model và phạm vi tương ứng.

## Hướng phát triển và kế hoạch benchmark

### Các cấu hình đối chiếu

| ID | Cấu hình |
|---|---|
| B0 | E203 nguyên thủy, không hardening. |
| B1 | Ba core + output voter; tắt recovery nếu khả thi để tách masking khỏi restoration. |
| B2 | B1 + shadow RF/CSR/PC và recovery. |
| B3 | B2 + ITCM/DTCM nhân ba và TCM voter/resynchronization. |
| B4 | B3 + ITCM scrubber; sweep `SCRUB_INTERVAL`. |

Giữ nguyên ISA/config, binary firmware, FPGA part, tool version, timing constraints và build settings. Nếu không thể tạo các variant từ cùng source base, ghi rõ sai khác và tránh kết luận nhân quả.

### Chỉ số và chiến dịch lỗi

- **Chi phí:** LUT/FF/BRAM/DSP; Fmax/slack; công suất ước lượng và đo trên board (ghi riêng hai loại); overhead tương đối với B0.
- **Hiệu năng thường:** cycles, wall time, CoreMark/MHz hoặc Dhrystone DMIPS/MHz; throughput và latency TCM; overhead scrubber khi không có lỗi.
- **Độ tin cậy:** detection latency, recovery latency, downtime, tỷ lệ lỗi được che/phục hồi, lỗi không phục hồi, crash/timeout, silent data corruption (SDC), trạng thái PC/RF/CSR sau phục hồi.
- **Fault matrix:** RF, PC, CSR, pipeline/control, bus, dữ liệu ITCM/DTCM, controller TCM, voter/recovery control; transient/permanent; một bit và sau đó nhiều bit; trước/trong/sau interrupt, lệnh multi-cycle, memory request, WFI, drain/restore.
- **Workload:** riscv-tests cho chức năng; workload ALU, branch, memory, IRQ/trap, WFI và lệnh multi-cycle cho FI; CoreMark/Dhrystone cho baseline hiệu năng. Công bố seeds, số mẫu, timeout và định nghĩa thành công.
- **Phân tích thống kê:** báo tử số/mẫu số cho từng nhóm, khoảng tin cậy và sensitivity theo workload/fault location. Không gộp tất cả lỗi thành một tỷ lệ duy nhất.

Ưu tiên tiếp theo: khóa B0 có thể build; dựng B1–B4; chuẩn hóa recovery latency; chạy synthesis/timing; mở rộng FI vào single-point blocks; sau đó mới cân nhắc CRAM/BRAM injection trên FPGA và irradiation. Chỉ bước cuối mới hỗ trợ claim định lượng về radiation tolerance.
