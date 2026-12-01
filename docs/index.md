# E203 TMR: Research Notes

**Cập nhật F-2H:** đã sửa trạng thái lưu và latch giữ safe của supervisor. [Kết quả sau sửa](supervisor-hardening.md): 97/97 CPU/arch và 20/20 ca SoC PASS; hai phản ví dụ supervisor đã vượt qua. [Kết quả trước sửa](f2-followup-testing.md) được giữ riêng để đối chiếu.

Tài liệu này tập hợp phân tích thiết kế E203 TMR, đối chiếu với các công trình về TMR/lockstep RISC-V, hardening chọn lọc, fault injection và scrubbing, cùng bản thảo mở đầu cho một paper.

## Nội dung

- [Thiết kế chi tiết PolarFire SoC: Linux MSS, CPU TMR, DTCM ECC, ngoại vi và fail-safe](polarfire-system-design.md)

- [Sơ đồ khối thiết kế: mức SoC và mức CPU TMR](block-diagram.md)
- [Đề xuất lõi điều khiển mới: baseline một core và kiến trúc TMR chi tiết](control-core-architecture.md)
- [Fail-safe tích hợp: kiến trúc, testbench toàn SoC và waveform](fail-safe-testing.md)
- [Chạy kiểm thử ISA trên terminal: image, mô phỏng, log và waveform](isa-testing.md)
- [Kiểm tra CPU mở rộng và riscv-arch-test: source, signature và kết quả](cpu-arch-testing.md)
- [Mô hình kiểm thử và kiến trúc testbench E203 TMR](testbench-architecture.md)
- [Lộ trình triển khai: ISA mở rộng, recovery, fault injection và benchmark](test-implementation-plan.md)
- [Tổng quan tài liệu, điểm mạnh/yếu và lộ trình benchmark](literature-review.md)
- [Bản thảo paper: Introduction, Related Work, Design và khung đánh giá](paper/draft.md)
- [Danh mục tài liệu tham khảo](references.md)

## Phạm vi và quy ước

Đối tượng là thiết kế trong `RISCV/e203_tmr/e203_tmr/`; đặc tả thiết kế chính là `RISCV/e203_tmr/e203_tmr/doc/e203_tmr_spec.md`. Bài báo được soạn bằng tiếng Anh; ghi chú nghiên cứu bằng tiếng Việt. Các mục `[PLACEHOLDER: ...]` là dữ liệu hoặc diễn giải cần bổ sung sau khi hoàn tất benchmark. Chúng không phải kết quả đã đo.

Các kết quả fault injection ở RTL, mô phỏng FPGA và thử nghiệm chiếu xạ là những cấp bằng chứng khác nhau. Không suy rộng từ một cấp sang cấp khác nếu chưa có thí nghiệm tương ứng.

- [G5 — Benchmark hiệu năng và recovery](g5-benchmark.md): flow terminal, baseline single/TMR, deadline, số liệu và đối chiếu literature.

- [G5 — Chèn lỗi RF, CSR và pipeline](g5-state-faults.md): ma trận trạng thái, oracle độc lập và phân loại lỗi tiềm ẩn.

- [Formal FI cho controller/recovery](control-formal-testing.md): bounded checking, replay phản ví dụ và kiểm tra SoC với CRC.

- [Áp dụng Monte Carlo vào fault injection](monte-carlo-fault-injection.md): lấy mẫu phân tầng, tiêu chí thống kê, ưu/nhược điểm và lộ trình triển khai.

[TMR-oriented CPU V1: hiện thực, regression và đối chứng FPGA](tmro-v1-testing.md).

Bản chuyển sang PolarFire có thư mục triển khai riêng và dùng chung RTL/test: [Libero và Questa](polarfire-port.md).

- [Monte Carlo phân tầng và Pareto: phương pháp, pilot và tái lập](monte-carlo-pareto-testing.md).

- [F-8: thông điệp ứng dụng MSS Linux–CPU TMR](linux-tmr-ipc.md).
