# F-2H: sửa supervisor và kiểm thử lại

Bản sửa tập trung vào `rtl/redundancy_cell/safety_supervisor.sv`, giữ giao diện HMR và trình tự RUN → ISOLATE → RESET → BOOT. Hai phản ví dụ [trước sửa](f2-followup-testing.md) được giữ nguyên trong dữ liệu lịch sử; lần chạy sau sửa có artifact riêng dưới `data/f2-hardened/`.

## Thay đổi RTL

Toàn bộ 138 bit trạng thái supervisor được lưu thành ba bản: FSM, suspect, cause, fatal count, timer, settle counter, healthy counter và latch giữ safe. Mỗi nhóm dùng majority vote; logic bước kế tiếp đọc giá trị đã vote và ghi lại cả ba bản ở cạnh clock tiếp theo. Một SEU trong một bản vì vậy bị che ngay ở đầu ra và được sửa trong một cạnh clock. `DONT_TOUCH`/`KEEP` giữ các FF riêng khi synthesis.

GPIO được giữ safe bằng **latch có TMR**, ngoài điều kiện `state != RUN`. Fatal đặt latch; operational reset không xóa latch. Chỉ nhánh BOOT với keyed ACK, domain ready, comparison valid, cặp so sánh đồng thuận và đủ tám mẫu healthy mới được xóa latch. External/AON reset vẫn giữ hành vi cold boot như trước.

Timer so sánh `>=` và dừng tăng ở giới hạn timeout BOOT. Điều kiện này giúp tránh bỏ qua ngưỡng, nhưng cơ chế bảo vệ chính là TMR cho counter: chỉ đổi `==` thành `>=` có thể làm reset kết thúc sớm khi bit counter lật lên cao. Trạng thái bất hợp lệ yêu cầu isolation/reset và đi vào LOCKED.

![Kiến trúc F-2H](img/f2-hardened/architecture.svg)

![Trình tự F-2H và safe latch](img/f2-hardened/flow.svg)

Đây là **bảo vệ trạng thái lưu của supervisor**, chưa phải triplicate mọi logic của khối. Majority voter, logic bước kế tiếp, clock/reset và đường mux cuối vẫn là phần dùng chung.

## Kết quả xác minh

**97/97 CPU/arch và 20/20 ca SoC PASS**, không có ca bỏ dở hoặc lỗi oracle. Trong 20 PASS có 19 kiểm tra hành vi và một ca quan sát CSR tiềm ẩn; ca quan sát này vẫn không phát hiện hoặc sửa CSR. [Manifest sau sửa](data/f2-hardened/results.json) giữ hash nguồn, ảnh, log và trace; [manifest CPU/arch](data/f2-hardened/cpu-arch.json) giữ từng kết quả signature.

**Regression tương thích và safety hoàn tất: 124/124 PASS**, gồm 39 ISA, 66 FI, sáu SPI và 13 ca safety ban đầu. [Manifest tương thích sau sửa](data/f2-hardened/compatibility.json) giữ kết quả từng tag và hash ảnh/log/nguồn. Không cộng các campaign trước sửa vào mẫu số này.

| Nhóm sau sửa | Kết quả |
|---|---:|
| CPU / architectural | 97/97 PASS |
| Follow-up toàn SoC | 20/20 PASS, gồm một ca quan sát CSR tiềm ẩn |
| ISA / FI / SPI tương thích | 111/111 PASS |
| Safety ban đầu | 13/13 PASS |
| Supervisor unit | Control PASS; 17/17 SEU không vi phạm |
| Sweep bit lưu | 453/453 PASS; hai ACK guards PASS |

| Phản ví dụ | Trước sửa | Sau sửa |
|---|---|---|
| State bit 0: ISOLATE 1 → RUN 0 trong một bản lưu | GPIO mở lại 160 trước ACK | Raw state đổi 1 → 0; state voted giữ ISOLATE, GPIO giữ 0; reboot/task mới PASS |
| Timer bit 8: 2 → 258 trong một bản lưu | RESET chưa kết thúc sau thêm 40 cạnh | Majority che lỗi; reset request đủ 16 cạnh, reboot/task mới PASS |
| 17 SEU supervisor unit | 15 ca có vi phạm | 17/17 không có vi phạm; control không lỗi cũng PASS |

![State SEU sau sửa](img/f2-hardened/supervisor-state-seu.svg)

![Timer SEU sau sửa](img/f2-hardened/supervisor-timer-seu.svg)

Hai ca SoC vẫn chèn hai lỗi RF trong critical handler trước khi chèn SEU vào một bản supervisor. Task bị fatal được hủy; task mới sau boot được kiểm tra đủ 32 GPIO command, ba bản signature và deadline tổng hợp 2.400 cạnh. Cả hai task mới hoàn thành trong 1.884 cạnh. Không thay failure stimulus bằng force đường voted hoặc bỏ qua chèn lỗi.

![Healthy counter và ACK sớm](img/f2-hardened/supervisor-early-ack.svg)

Unit trace ghi cả healthy counter raw và voted: raw bị đổi 0 → 8 nhưng voted vẫn 0, ACK sớm bị từ chối. Release chỉ xảy ra sau đủ healthy samples và ACK mới. Giá trị ở mép phải là snapshot cuối, không phải dữ liệu kéo dài sau mô phỏng.

Đã kiểm tra riêng 17 ca SEU supervisor cũ cùng một control không lỗi: không ghi nhận vi phạm. Phép quét bổ sung gồm **453 SEU xác nhận một bit**, bao phủ mỗi bit của ba bản lưu (414 lần) và thêm 39 lần cho FSM ở các trạng thái còn lại cùng safe latch khi chưa kích hoạt. Mỗi lần chèn đều bắt đầu từ reset riêng; kiểm tra giá trị voted ngay giữa hai cạnh clock, so với một instance không lỗi, rồi kiểm tra cả ba bản đã hội tụ ở cạnh kế tiếp. Hai kiểm tra ACK riêng chứng minh không release khi `compare_valid=0` hoặc `domain_ready=0`, dù trước đó đã đủ healthy samples.

Đây là quét đầy đủ bit lưu trong các điều kiện pha đã chọn, không phải quét mọi bit tại mọi chu kỳ/pha. Reference không lỗi kiểm tra tính không ảnh hưởng của SEU; 17 ca cũ kiểm tra riêng các yêu cầu safe hold, số mẫu reset, boot progress và diagnostic.

Synthesis riêng supervisor trên `xc7k325tffg900-2` xác nhận **ba bank × 138 FF = 414 FF**, **398 LUT**. Đây là số của riêng khối, chưa đo overhead toàn SoC hoặc timing/power sau place-and-route. [Manifest synthesis](data/f2-hardened/synthesis.json) và [báo cáo tài nguyên](data/f2-hardened/utilization.rpt) ghi cấu hình và hash RTL.

## Tái lập

Chạy từ `RISCV/e203_tmr/e203_tmr/` với output mới:

```bash
export XILINX_VIVADO=/home/buildmachine/AMD/2026.1/Vivado
export PATH="$XILINX_VIVADO/bin:$PATH"
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
python scripts/sim/run_f2_followup.py --hardened \
  --work build/f2-hardened-repeat --jobs 3
```

Lệnh chạy 97 CPU/arch, 20 ca SoC, 17 SEU unit + control, 453 lần sweep và hai ACK guards. Cần ảnh CPU/arch đã build, toolchain RISC-V và Icarus ở đường dẫn trong runner. Nhóm 20 ca vẫn giữ một ca quan sát lỗi CSR tiềm ẩn: PASS của ca này không có nghĩa lỗi CSR đã được sửa.

Regression tương thích và safety ban đầu có thể chạy bằng runner chung, với thư mục image đủ ảnh ISA/FI/SPI và bốn ảnh safety (gồm `safety-aon`):

```bash
python scripts/sim/run_cpu_arch.py --groups isa fi spi safety \
  --images build/f2-hardening-compat/images \
  --work build/f2-hardened-compat-repeat --jobs 3 --dump probes
vivado -mode batch -nojournal -nolog \
  -source scripts/vivado/check_safety_supervisor.tcl
```

Các run đã hoàn tất: `build/f2-hardened-run/cpu/20261108_233155_018664/`, `build/f2-hardened-run/shard-{0,1,2}/` và `build/f2-hardened-run/supervisor/`. Sweep được thực hiện riêng ở `build/f2-hardening/` rồi đưa log/CSV vào campaign; bước xuất báo cáo được chạy lại sau khi bổ sung sweep. Báo cáo cuối ở `build/f2-hardening/report-final.log`; lỗi thiếu file sweep trong lần xuất đầu không phải DUT FAIL. RTL supervisor giữ nguyên từ trước synthesis và mọi lần chạy này. Regression tương thích ở `build/f2-hardening-compat/` dùng shard 0 chạy lại trong `shard-0-retry` sau khi bổ sung ảnh `safety-aon` thiếu ở lần preflight đầu; không có DUT test nào bị bỏ qua. Ảnh của các shard còn lại giống từng byte với bộ image được ghi trong manifest.

Chỉ tái tạo báo cáo từ các run đã hoàn tất:

```bash
python scripts/sim/report_f2_followup.py --hardened \
  --work build/f2-hardened-run \
  --cpu-work build/f2-hardened-run/cpu/20261108_233155_018664 \
  --supervisor-work build/f2-hardened-run/supervisor \
  --images build/f2-hardened-run/images
python scripts/sim/report_supervisor_compat.py
```

`filelist/supervisor_unit.f` cung cấp source cho hai top unit độc lập. Dữ liệu cũ trước sửa vẫn nằm ở [báo cáo follow-up](f2-followup-testing.md); không chạy báo cáo cũ trên RTL mới để thay thế kết quả lịch sử.

## Giới hạn còn lại

Bản sửa nhắm đến một bản lưu bị SEU trong mỗi triplet trước khi được sửa. Hai bản của cùng triplet cùng sai trước cạnh sửa có thể phá majority. G5/formal chưa được chạy lại trên F-2H. Chưa xác minh lỗi logic dùng chung, clock/reset, lỗi cấu hình FPGA, lỗi permanent/common-mode, bố trí vật lý chống multi-cell upset, irradiation hoặc timing/power toàn hệ thống. Lỗi CSR tiềm ẩn trong core vẫn là hạn chế riêng; hardening supervisor không tự phát hiện dữ liệu core chưa được sử dụng.
