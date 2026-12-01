# Lợi ích và chi phí của trì hoãn recovery (defer)

Trang này ghi lại thực nghiệm trực tiếp đo xem việc **trì hoãn recovery sau PLIC claim** (RCV_MODE=1) mang lại gì so với **recovery tức thì** (RCV_MODE=0), và phải trả giá gì. Số liệu do RTL simulation `e203_soc_top` sinh ra; chưa có kết quả trên kit.

## Thiết kế thí nghiệm

- Cùng một firmware PI (`sw/fi_tests/critical_control.S`), dựng hai bản: mặc định ghi `HMR_ENABLE=7` (claim), bản `-DRCV_IMMEDIATE` ghi `HMR_ENABLE=1` (tức thì).
- Một lỗi lưu trữ duy nhất: đảo bit 0 của RF x21 (setpoint) ở core 0, tại 0, 300, 600, 1200 chu kỳ hfclk sau khi job critical được release (`+FOLLOWUP_DELAY`).
- Mười ca trong `sim/defer_cases.txt` (2 ca không lỗi, 8 ca có lỗi); testbench `tb/tb_followup.svh` (case 16 = immediate) in thêm `inject_delay`, `done_first`, `max_cmd_gap`.
- Mỗi ca phải có chữ ký PI đúng, 32 lệnh actuator và không reset vận hành.

Chạy lại (từ thư mục dự án):

```sh
export XILINX_VIVADO=<vivado> RISCV_PREFIX=$XILINX_VIVADO/gnu/riscv/lin/bin/riscv64-unknown-elf-
mkdir -p build/defer-latency/images
CRITICAL_IMAGE_DIR=$PWD/build/defer-latency/images bash sw/fi_tests/build_critical_control.sh
vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl -tclargs -group all \
  -cases sim/defer_cases.txt -images build/defer-latency/images -work build/defer-latency/run -dump probes
python3 scripts/sim/report_defer_latency.py build/defer-latency/run   # ghi docs/data/defer-latency/
```

Chỉ chạy **một** phiên Vivado tại một thời điểm với cùng work dir; hai phiên song song va chạm snapshot xsim (`shm_open: File exists`).

## Kết quả (10/10 PASS)

| Chính sách | Offset lỗi | Response | Khoảng cách lệnh tối đa | Exposure |
|---|---:|---:|---:|---:|
| Không lỗi | — | 1885 | 58 | — |
| Defer (claim) | 0 / 300 / 600 / 1200 | 1885 | 58 | 1922 / 1622 / 1322 / 722 |
| Immediate | 0 | 1927 | 58 | 45 |
| Immediate | 300 / 600 / 1200 | 1927 | 100 | 93 / 83 / 63 |

Dữ liệu: [results.csv](data/defer-latency/results.csv), [results.json](data/defer-latency/results.json). Đơn vị là chu kỳ hfclk; tần số thực chưa được chứng minh nên không quy đổi sang micro giây.

## Diễn giải

1. **Lợi ích:** defer loại hẳn 42 chu kỳ restoration (2,2% response; khoảng cách giữa hai lệnh actuator từ 58 lên 100 khi recovery rơi giữa hai lệnh) khỏi đường critical. Lợi ích bị chặn trên bởi thời gian restoration (~40–45 chu kỳ) và không phụ thuộc offset lỗi trong các ca này.
2. **Chi phí:** cửa sổ exposure (chỉ còn hai replica tin cậy) kéo dài từ 45–93 lên 722–1922 chu kỳ, bằng thời gian còn lại của job cộng ~54 chu kỳ phục vụ claim. Lỗi quan sát được thứ hai trong cửa sổ này dẫn tới isolate và reboot (xem [fail-safe](fail-safe-testing.md)).
3. **Khi nào đáng dùng defer:** chỉ khi deadline hoặc giới hạn khoảng cách lệnh nằm trong khoảng giữa hai giá trị đo (response 1885–1927, khoảng cách 58–100) và ứng dụng chấp nhận exposure dài hơn. Với ràng buộc lỏng hơn, immediate đạt yêu cầu với exposure ngắn hơn.
4. **Phạm vi:** một workload, một mục tiêu, tất định; không phải ước lượng thống kê. Rủi ro bổ sung = tốc độ upset thứ hai × exposure; chưa có tốc độ upset đo được. Benchmark Monte Carlo trước đó cho thấy chính sách claim là chính sách duy nhất trượt deadline ở workload periodic (nguyên nhân chưa được tách riêng).

## Phân tích trượt deadline của chính sách claim (Monte Carlo periodic)

Trong pilot Monte Carlo, chính sách `claim` là chính sách duy nhất trượt deadline periodic (3/16 trial: `periodic-rf-0003/0005/0007`, đều là lỗi x14/x15 trong frame 0). Đã tái tạo trên xsim (`mc-bench-periodic`, core 2, x14 bit 24, offset 389) với commit trace; kết quả khớp số liệu Questa: frame 0 = 8398 chu kỳ (response 8419 > 8350) cho claim, 8289 (response 8310) cho immediate. Trace: [claim-trace.txt](data/defer-latency/claim-trace.txt).

**Slack rất mỏng.** Frame sạch 8247 chu kỳ, response 8256–8268 (jitter lên tới 21 ở frame 0) so với deadline tổng hợp 8350, tức slack 82 chu kỳ ở frame 0 (khoảng 94 ở các frame sau). Lỗi trong pilot chỉ rơi vào frame 0 (offset < 512).

**151 chu kỳ của đường claim** (trap đầu ở chu kỳ 1193, chương trình chính chạy lại ở 1344):

| Chặng | Chu kỳ |
|---|---:|
| ISR1 trước khi claim có hiệu lực (vào ngắt, lưu 16 thanh ghi, đọc claim) | 29 |
| Restoration (drain + reset pipeline + restore RF/CSR + nạp PC) | 45 |
| ISR1 sau khi resume (khôi phục 16 thanh ghi, `mret`) | 22 |
| Vào lại ngắt | 2 |
| ISR2: lần gọi handler thứ hai, không recovery | 55 |
| **Tổng** | **151** |

Immediate chỉ tốn restoration: 42 chu kỳ.

**Nguyên nhân của ISR2.** `irq_pend_q` (`csr_triple_controller.sv`) chỉ bị xóa khi `recover_complete`, tức 45 chu kỳ sau claim. ISR1 ghi PLIC complete ngay trước lúc core bị freeze (lệnh `sw` đã commit trước resume PC), khi nguồn còn mức cao, nên gateway PLIC đặt pending lại. Sau `mret`, MIE bật và ngắt thứ hai xảy ra; không có lần restore thứ hai (`rcv_count=1`). Đây là suy luận từ trace (giá trị trả về của lần claim thứ hai không được in), nhất quán với tổng 151.

**Kết luận.**
1. Trượt deadline không phải do defer: workload không có ngắt cạnh tranh nên claim chạy sau khoảng 5 chu kỳ. Đường claim chỉ là immediate cộng chi phí phần mềm (≈51 chu kỳ mỗi lần handler, vì lưu/khôi phục 16 thanh ghi).
2. Có hai nguyên nhân độc lập: overhead handler vốn có (tổng ≈96 với một lần gọi, vẫn vượt slack 82) và lần gọi thừa ISR2 (55).
3. Các cách sửa đã được thử và đo (mục bên dưới): chỉ sửa ISR2 hoặc chỉ rút gọn handler đều chưa đủ; cần cả hai và khi đó chỉ đạt deadline với biên 1 chu kỳ.
4. Chính sách watchdog và immediate không chạy handler nên chỉ cộng đúng khoảng restoration; watchdog đổi lại exposure khoảng 10 000 chu kỳ.
5. Chi phí handler chỉ biến mất khỏi đường critical khi claim thực sự bị trì hoãn sau công việc critical, như thí nghiệm PI ở trên.

## Thử các cách sửa và đo lại

Phân tích ở trên thực hiện trên controller **trước K-31**. K-31 sửa RTL: `irq_pend_q` hạ ngay khi firmware claim. Đo lại bằng `scripts/sim/run_claim_fix.py` trên cùng ba lỗi (rf-0003/0005/0007):

| Biến thể | Mô tả | Trước K-31 (thêm / response) | Sau K-31: frame 0 | Sau K-31: thêm | Response | Trượt (deadline 8350) |
|---|---|---|---:|---:|---:|---|
| `imm` | immediate, không handler | +42 / 8310 | 8289 | +42 | 8310 | không |
| `claim-base` | handler lưu 16 thanh ghi | +151 / 8419 | 8344 | +97 | 8365 | **có (15)** |
| `claim-clearpend` | thêm ghi W1C `HMR_STATUS[9]` | +105 / 8373 | 8352 | +105 | 8373 | có |
| `claim-min` | handler chỉ lưu 4 thanh ghi | +103 / 8371 | 8320 | +73 | 8341 | không (biên 9) |
| `claim-min-clearpend` | cả hai | +81 / 8349 | 8328 | +81 | 8349 | không (biên 1) |

Giá trị là của rf-0003; rf-0005 và rf-0007 lệch tối đa 1 chu kỳ. Số lần vào handler của mọi biến thể sau K-31 là 1. Dữ liệu: [sau K-31](data/defer-latency/claim-fix.csv), [trước K-31](data/defer-latency/claim-fix-prefix.csv).

Ghi chú:

- Với RTL mới, việc ghi xóa pending bằng phần mềm là thừa và còn tốn thêm khoảng 8 chu kỳ.
- `claim-holdcomplete` làm thay đổi bố trí mã (ca sạch cũng tăng khoảng 1024 chu kỳ), nên không dùng để so sánh.
- Đường claim tốt nhất (+73) vẫn chậm hơn immediate (+42) 31 chu kỳ. Chi phí handler chỉ biến mất khỏi đường critical khi claim thực sự bị trì hoãn sau công việc critical.
- Kết quả này là đo có định hướng trên ba tuple lỗi, không phải cận trên xấu nhất.
