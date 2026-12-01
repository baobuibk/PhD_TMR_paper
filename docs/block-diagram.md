# Sơ đồ khối thiết kế

Đề xuất lõi dẫn xuất mới được tách riêng tại [kiến trúc baseline V1 và V1 TMR](control-core-architecture.md); các sơ đồ tại trang đó chưa phải RTL đã triển khai.

Thiết kế trong `RISCV/e203_tmr/e203_tmr/` đã bổ sung F-2: giám sát mất đồng thuận của cặp core còn lại, ép đầu ra safe và reset miền vận hành. F-2H đã bảo vệ 138 bit supervisor bằng TMR và thêm latch giữ safe có bảo vệ; xem [bản sửa và xác minh](supervisor-hardening.md). Sơ đồ đầu trang mô tả kiến trúc hiện tại; các mục 1–4 bên dưới giữ cấu trúc nền và logic recovery F-1 để đối chiếu. Đây là sơ đồ RTL, chưa đối chiếu với netlist sau synthesis. Các số tài nguyên cuối trang thuộc synthesis trước F-2 ngày 2026-11-03.

![Kiến trúc SoC hiện tại đã tích hợp fail-safe](img/f2-hardened/architecture.svg)

![FSM fail-safe, reset và boot](img/f2-hardened/flow.svg)

Chi tiết giao diện, testbench toàn SoC và waveform thực đo nằm ở [Fail-safe tích hợp](fail-safe-testing.md). Lỗi đơn tiếp tục dùng PLIC–shadow recovery; mất đồng thuận quan sát được của cặp còn lại sẽ kích hoạt supervisor độc lập với PLIC. Operational reset bao gồm CPU, bus, PLIC, ngoại vi và debug, giữ lại AON/supervisor và nội dung RAM. Mức safe GPIO là parameter theo board; BOOT chỉ mở lại GPIO sau ACK hợp lệ.

## 1. Mức SoC: `e203_soc_top`

![Sơ đồ khối e203_soc_top](img/soc-top.svg)

- `e203_soc_top` gần như chỉ là lớp vỏ: nó nối `e203_subsys_top` với các chân ngoài (JTAG, GPIO A/B, QSPI0, reset/boot/PMU) và, khi định nghĩa `FPGA_BOARD`, thêm bộ đệm tri-state cho GPIO và `dq` của QSPI.
- CPU nằm trong `e203_subsys_main` qua `e203_cpu_top`. Mặc định `e203_cpu_top` chọn `e203_cpu_triple` (CPU TMR); nếu định nghĩa `TRIPLE_CASE` thì dùng `e203_cpu` gốc một lõi. Tên macro dễ gây hiểu nhầm.
- Khối HMR (điều khiển TMR) được truy cập qua APB tại `0x1001_2000`, dùng lại cầu APB của GPIOA. Hai nguồn ngắt của TMR vào PLIC: ID 15 (lỗi lõi, `hmr_irq`) và ID 14 (lỗi bộ nhớ TCM, `hmr_mem_irq`).
- `e203_subsys_top` cũng chứa `sirv_aon_top` (miền always-on).
- Các khối `mems`, `clint`, `hclkgen` và nội dung của `sirv_aon_top` trong sơ đồ dựa trên tên module, chưa đọc chi tiết.

## 2. Mức CPU: `e203_cpu_triple`

![Sơ đồ khối e203_cpu_triple](img/cpu-triple.svg)

| Thành phần | Vai trò |
|---|---|
| `gen_cores[0..2]` | Ba lõi `e203_core` chạy lockstep, nhận cùng đầu vào; chỉ đầu ra được vote. Có `DONT_TOUCH` để Vivado không gộp các bản sao giống nhau (K-28). |
| `voter_logic` | Vote theo bit đầu ra ba lõi; `error_o[2:0]` cho biết lõi nào lệch đa số. |
| `csr_triple_controller` | Thanh ghi HMR, FSM phục hồi, ngắt, watchdog, giới hạn số lần thử lại. |
| `shadow_register` | Lưu bản sao bảo vệ (RF ×3, CSR ×3) và thực hiện chuỗi drain, freeze, reset pipeline, restore RF/CSR, nạp lại PC. |
| `gen_tcm[0..2]` + `tcm_voter` | Ba bộ điều khiển ITCM/DTCM; `tcm_voter` vote và so sánh ba đáp ứng bộ nhớ. |
| `tcm_scrubber` | Đọc nền ITCM để phát hiện sai khác; firmware thực hiện sửa bằng ghi lại hoặc nạp lại mã. |
| `reset_ctrl`, `clk_ctrl`, `irq_sync` | Một bản, nằm ngoài vùng nhân bản (K-8: voter và bộ điều khiển phục hồi cũng là một bản). |

Luồng hoạt động: bình thường ba lõi chạy song song, `shadow_register` ghi lại trạng thái đã vote mỗi chu kỳ. Khi một lõi lệch, bộ điều khiển phục hồi ngay (`RCV_MODE=0`) hoặc phát ngắt ID 15 rồi chờ phần mềm claim hoặc watchdog (`RCV_MODE=1`). Chi tiết ở spec §3.3 và §5.

Ba bản RAM ITCM/DTCM (`e203_srams`) nằm ngoài `e203_cpu_triple`, trong `e203_cpu_top`; CPU điều khiển chúng qua các cổng `itcm_ram_*` / `dtcm_ram_*` rộng 3 bản.

## 3. Đường dữ liệu và điều khiển PLIC–recovery nền F-1

![Kiến trúc hiện tại: TMR, shadow, TCM và PLIC–recovery](img/recovery-architecture.svg)

*Sơ đồ baseline trước F-2, chưa có safety supervisor. Khối màu xanh lá chứa các bản sao được nhân ba; khối điều khiển màu xanh dương là một bản. [Mở SVG](img/recovery-architecture.svg).*

Ba core chạy lockstep. `voter_logic` chuẩn hóa các trường không hợp lệ trước khi vote đầu ra, tạo lệnh bus và cập nhật trạng thái đã vote. RF/CSR shadow được cập nhật trong hoạt động bình thường và trong giai đoạn drain; tại freeze, cập nhật bị khóa để phục hồi. Lệnh truy cập TCM đi vào ba bộ điều khiển/RAM; bộ vote TCM trả về đáp ứng đa số. Scrubber đọc nền ITCM, còn sửa nội dung bộ nhớ do firmware đảm nhiệm.

HMR nối với PLIC qua ba đường chính: `hmr_irq` tới nguồn ID 15, claim ID 15 quay về controller để bắt đầu recovery, và retract để xóa yêu cầu đã hết hiệu lực. Ngắt lỗi TCM dùng ID 14 và không trực tiếp kích hoạt phục hồi core. Firmware cấu hình priority, enable, threshold của PLIC cùng mode, mask và timeout của HMR. Ví dụ GPIO priority 3, recovery priority 2, UART priority 1 cho thứ tự claim `16 → 15 → 3` khi cả ba nguồn cùng pending và đủ điều kiện. Đây là ưu tiên phục vụ ngắt; PLIC không tự lập lịch tác vụ hoặc tự bật nested preemption.

## 4. Logic hoạt động và chuỗi phục hồi

![FSM recovery và các pha shadow restore hiện tại](img/recovery-flow.svg)

*Bốn trạng thái thuộc `csr_triple_controller`; các pha bên trong `ST_RECOVER` do `shadow_register` thực hiện. [Mở SVG](img/recovery-flow.svg).*

| Trạng thái / pha | Điều kiện và hành vi hiện tại |
|---|---|
| `ST_IDLE` | Chạy và vote bình thường. Khi `RCV_EN=1`, có mismatch không bị mask và chưa hết retry, chọn phục hồi ngay (`RCV_MODE=0`) hoặc chờ claim (`RCV_MODE=1`). |
| `ST_WAIT_CLAIM` | Đặt `IRQ_PEND`; phát IRQ nếu `IRQ_EN=1`. Chỉ bắt đầu recovery khi claim ID 15 hoặc watchdog hết hạn. Xóa `RCV_EN` thì hủy chờ. Timeout mặc định 10.000 chu kỳ; ghi timeout bằng 0 tắt watchdog. |
| Drain | Chặn dispatch mới, chờ công việc đang thực thi kết thúc; shadow vẫn nhận cập nhật đã vote. |
| Freeze / reset pipeline | Khi cores quiet hoặc đạt ngưỡng drain timeout 255, khóa shadow và chốt resume PC; reset pipeline ba core. Timeout bị cưỡng bức được ghi vào `DRAIN_TMO`, không bảo đảm điểm tiếp tục chính xác. |
| Restore / PC reload | Ghi RF và CSR từ shadow đã vote vào cả ba core, nạp lại PC rồi phát `recover_done`. PLIC, HMR, bộ nhớ và ngoại vi không bị reset bởi `hmr_core_rst`. |
| `ST_COOLDOWN` | Hạ `recover_en`; pending đã được xóa khi hoàn tất. Recovery do watchdog có retract trễ để dọn yêu cầu PLIC; hết cooldown trở về IDLE. |
| Retry limit | Được xét ở IDLE sau các lần recovery lặp lại: vector mismatch one-hot thì auto-mask index đó và đặt `PERM`; nếu không one-hot thì đặt `UNREC`. Bộ đếm retry được xóa tại limit-hit. Không nhánh nào yêu cầu reset toàn SoC. |

Retract còn được phát khi phần mềm xóa `IRQ_PEND` hoặc hủy chờ bằng cách tắt recovery. Trong lúc critical handler đang chạy với machine interrupts bị khóa, ngắt recovery có thể pending cho đến khi handler kết thúc; watchdog vẫn có thể kích hoạt recovery trước thời điểm đó.

### Giới hạn baseline và phần mở rộng F-2

Baseline F-1 **không có đường `second fault → emergency system reset`**. F-2 đã bổ sung đường giám sát cặp core, override pad và operational reset ở đầu trang. Nếu lỗi thứ hai vẫn chỉ ảnh hưởng core đã lỗi, cặp còn lại có thể tiếp tục cung cấp đa số đúng. Nếu lỗi trên core khác làm cặp đó mất đồng thuận ở đầu ra quan sát được, supervisor chuyển sang fail-safe/reset; lỗi tiềm ẩn và common-mode vẫn không được bảo đảm phát hiện.

`error[2:0]` biểu thị khác biệt với đa số, không xác định chắc chắn core hỏng khi đã có hai replica lỗi. Hai core lỗi cùng giá trị có thể khiến core đúng bị đánh dấu khác biệt. Tương tự, nhiều bit mismatch không tự chứng minh hai sự kiện lỗi vật lý. Bộ đếm lỗi chỉ đếm cạnh lên của OR các mismatch không bị mask, nên lỗi thứ hai khi tín hiệu OR đang cao không nhất thiết tạo lượt đếm mới. `UNREC` là cờ trạng thái theo điều kiện retry, không phải bộ phát hiện lỗi kép tức thời và không nối tới system reset.

### Đối chiếu RTL và kiểm thử

| Nội dung | Nguồn trong project root `RISCV/e203_tmr/e203_tmr/` |
|---|---|
| Majority vote và vector mismatch | `rtl/redundancy_cell/voter_logic.sv`, `rtl/redundancy_cell/voter/TMR_voter_detect.sv` |
| FSM, watchdog, retract, retry, `UNREC` | `rtl/redundancy_cell/csr_triple_controller.sv` |
| Drain/freeze/reset/restore/PC | `rtl/redundancy_cell/shadow_reg.sv` |
| Reset pipeline, kết nối core/shadow/TCM | `rtl/redundancy_cell/e203_cpu_triple.sv` |
| Claim/retract PLIC và ánh xạ ID | `rtl/perips/sirv_plic_man.v`, `rtl/subsys/e203_subsys_plic.v` |
| Firmware kiểm tra thứ tự claim | `sw/fi_tests/fi_irq.S`, `sw/fi_tests/fi_irq_c.c` |

Các case `irq-prio*`, `irqc-prio*`, `irq-nested*`, `irqc-nested*`, `irq-tmo*`, `irqc-tmo*` cung cấp bằng chứng kiểm thử priority, deferred recovery và watchdog; xem [paper §IV-D](paper/draft.md#d-software-configurable-plic-recovery) và [bản ghi regression](cpu-arch-testing.md). Nhóm `safety` bổ sung kiểm thử toàn SoC cho F-2; [waveform và phạm vi lỗi](fail-safe-testing.md) được báo cáo riêng.

## 5. Kết quả synthesis (tham khảo)

Synthesis `e203_cpu_top` out-of-context, `xc7k325tffg900-2`, 50 MHz, Vivado 2026.1, ngày 2026-11-03, không có lỗi hay critical warning:

| Tài nguyên | Đã dùng | Tổng | % |
|---|---|---|---|
| Slice LUTs | 18,101 | 203,800 | 8.9 |
| Slice Registers | 10,891 | 407,600 | 2.7 |
| Block RAM tile | 96 | 445 | 21.6 |
| DSP | 0 | 840 | 0 |

Chưa có báo cáo timing, chưa chạy place and route, và chưa synthesize `e203_soc_top`.

Sơ đồ chi tiết hơn (có luồng tín hiệu) nằm ở `RISCV/e203_tmr/e203_tmr/doc/e203_tmr_architecture.svg`.
