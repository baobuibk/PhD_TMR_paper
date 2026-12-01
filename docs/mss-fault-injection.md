# Điều khiển và thu thập fault injection bằng MSS Linux

**F-8:** đã bổ sung [IPC ứng dụng hai chiều](linux-tmr-ipc.md) tại `0x40011000`, với queue, epoch, sequence và CRC. Lab/FI giữ page `0x40010000`; việc trao đổi thông điệp bình thường không cần HOLD/QUIET. Các kết quả F-6 trong trang này vẫn thuộc snapshot riêng.
**Revision hiện tại F-7:** [CSR, ITCM/DTCM và hard MSS injection](extended-fault-injection.md) mở rộng hook/ABI. Các kết quả F-6 bên dưới giữ nguyên snapshot; synthesis F-6 không đại diện cho RTL mới.

**Revision F-6 (15-11-2026):** Luồng Linux bổ sung baseline không tiêm lỗi, watchdog loader có quarantine và verifier theo kịch bản. Kiểm chứng mới dùng SoC có ngoại vi F-5; xem [kết quả F-6](data/mss-lab/linux-campaign-validation.json). Các số liệu lịch sử bên dưới giữ nguyên phạm vi nguồn đã ghi.

**Revision F-5 (15-11-2026):** [SoC với ngoại vi mã nguồn mở và DMA](tmr-open-soc.md) bổ sung bus/DMA và khôi phục APB GPIO-A. Các kết quả baseline/MSS bên dưới thuộc revision được ghi trong manifest tương ứng; không đại diện cho synthesis hay chạy board của F-5.

Hướng dẫn từng bước: [Cài đặt Libero/IP và chạy mô phỏng](polarfire-install-simulation.md).

Thiết kế bổ sung một hệ thống thí nghiệm bên cạnh CPU TMR trong fabric. CPU hard IP U54 của **PolarFire SoC** chạy Linux, nạp chương trình cho CPU TMR, cấu hình lỗi, đọc FIFO sự kiện và lưu kết quả vào filesystem. Máy tính lấy một campaign đã hoàn thành qua SSH/SCP. CPU TMR tiếp tục chạy chương trình điều khiển RV32; Linux chạy trên MSS, không chạy trên ba replica của DUT.

Mã nguồn nằm tại `RISCV/polarfire_tmr/`. Phiên bản này hiện thực tiêm lỗi vào **trạng thái lưu trữ GPR x1–x31** của từng replica. Đây là emulation SEU trong fabric, chưa phải tiêm lỗi vào hard CPU MSS, CSR, RAM hoặc bộ nhớ cấu hình FPGA.

## Sơ đồ kết nối

![MSS Linux điều khiển nạp và đánh giá SoC TMR](img/mss-lab/linux-controlled-soc.svg)

Sơ đồ hiện tại được tạo bằng `RISCV/polarfire_tmr/scripts/draw_mss_linux_architecture.py`; hình sự kiện lịch sử được tạo bằng `scripts/report_lab.py`.

Kit cần là **PolarFire SoC Discovery Kit**, có MSS và DDR. USB-C của kit dùng nguồn, debug/programming và UART; đường SCP ở đây đi qua cổng RJ45, có thể nối với USB–Ethernet adapter ở phía PC. Thiết kế không hiện thực USB Ethernet gadget trên USB-C. Xem [mô tả kit của Microchip](https://www.microchip.com/en-us/about/media-center/blog/2024/inside-polarfire-soc-discovery-kit).

## Phân chia clock, reset và độ chính xác thời gian

`tmro_mss_lab_component.sv` ghép toàn bộ DUT và lab vào reference design Linux. APB dùng FIC3 clock; CPU/lab dùng clock HF của DUT. `tmro_apb_cdc.sv` dùng handshake toggle và chờ APB để truyền lệnh giữa hai miền clock. Timestamp 64 bit được ghi nguyên khối vào mỗi bản ghi trong miền clock DUT; thời gian Linux đọc FIFO không quyết định thời điểm tiêm lỗi.

Linux driver `tmro_uio.c` giữ FIC3 clock enabled khi thiết bị được bind, và cung cấp UIO polling. Overlay khai báo clock `clkcfg`, ID 30 (`CLK_FIC3` trong [Linux clock binding](https://github.com/torvalds/linux/blob/master/include/dt-bindings/clock/microchip,mpfs-clock.h)). Boot firmware/reference design vẫn phải cấu hình và nhả reset FIC3 đúng; driver không thay thế HSS hay cấu hình clock fabric. Cần kernel/DTB tương ứng BSP của board.

Lab/FIFO và MSS không bị xóa bởi operational reset/fail-safe của DUT. Global fabric reset vẫn xóa lab và FIFO. Nếu SD chưa được flush trước mất điện toàn board, không thể bảo đảm giữ bản ghi cuối. FIFO có 256 bản ghi mặc định; overflow và bộ đếm dropped làm trial không hợp lệ.

Injector hỗ trợ count=0 để chạy baseline với cùng trigger critical-active mà không phát mutation. Hai slot FI chạy tuần tự bằng phần cứng. Trigger có thể là immediate, critical-active hoặc recovery-done. Delay slot hai tính từ ACK slot trước, có thêm chu kỳ FSM; phải dùng timestamp ACK trong kết quả để báo khoảng cách thực tế. ACK xác nhận dữ liệu RF đã đổi từ `pre` sang `pre XOR mask`. Ghi RF bình thường trùng thời điểm tiêm được thực hiện trước phép XOR. Không cho tiêm x0.

## Luồng thực nghiệm

1. Boot reference design có MSS, DDR, SD và Ethernet; nạp đúng FPGA design có lab. Linux kiểm tra UIO đúng `name=tmro-fi`, ID `0x54464931`, ABI `0x00010000`.
2. Collector giữ CPU ở trạng thái quiet, nạp binary RV32 vào ITCM qua APB/ICB broadcast và đọc lại kiểm tra. Binary phải bắt đầu tại `0x80000000`, tối đa 64 KiB; đây không phải ELF loader. Boot counter DTCM được khởi tạo trước khi launch.
3. Sau lần launch đầu tiên, build lab dùng cờ started được giữ ngoài reset DUT để chọn reset vector từ thanh ghi entry, để reboot quay lại ITCM thay vì QSPI chưa gắn trong wrapper. CPU chạy firmware điều khiển. Firmware `critical_control.S` cấu hình PLIC, cung cấp ready marker x25=`0x1234`, critical marker x26 và boot counter x24. Các marker là hợp đồng của fixture, không phải detector critical task cho mọi firmware tùy ý.
4. Collector cấu hình target/mask/delay/timeout, ARM rồi đưa yêu cầu interrupt. Lab tự hạ yêu cầu khi critical marker lên; timing Linux không giữ IRQ vô hạn.
5. Phần cứng thực hiện mutation, ghi ACK và các thay đổi supervisor/critical/reset/GPIO. Collector liên tục drain FIFO vào `events.bin`, đồng thời định kỳ sync file.
6. Khi hết cửa sổ quan sát, collector tắt capture, drain phần còn lại, kiểm tra overflow/timeout/số mutation. Sau đó giữ CPU quiet để đọc chữ ký DTCM qua majority voter vào `memory.csv`.
7. Với trial hai lỗi, collector có thể kích một job mới sau khi thấy reboot/ready và thoát safe. Chữ ký cuối có thể thuộc **job sau reboot**; không được dùng chữ ký đó để kết luận critical task bị ngắt bởi lỗi hai đã hoàn thành.
8. Campaign ghi metadata, firmware sử dụng, thông tin Linux, hash collector và manifest SHA-256. Host tải campaign hoàn chỉnh rồi kiểm tra manifest trước khi phân tích.

TCM loader có watchdog mặc định 65.536 chu kỳ DUT, tính tổng thời gian từ request đến response. Khi timeout, trạng thái DONE/ERROR/QUARANTINED được giữ, ngừng phát request và chặn launch cũng như giao dịch tiếp theo. Phản hồi muộn không được dùng lại. Chỉ reset miền lab/fabric mới xóa quarantine; reset operational của DUT không xóa nó. Collector phát hiện lỗi rồi dừng campaign. Watchdog này không xử lý được một truy cập APB treo do FIC3 mất clock/reset; FIC3 phải hoạt động trước khi Linux truy cập MMIO.

## Luồng tự động Linux và verify theo kịch bản (F-6)

Hard U54 khởi động Linux bằng nền HSS/U-Boot/BSP phù hợp reference MSS. CPU TMR không chạy Linux. Sau khi Linux chạy, `run_campaign.py` gọi collector qua UIO để thực hiện **HOLD → QUIET → nạp ITCM → đọc lại toàn bộ binary → đặt ENTRY → LAUNCH → READY → ARM/IRQ → capture → HOLD → đọc chữ ký DTCM → verify**. Chương trình vẫn nằm trong ITCM qua operational reset; entry được giữ ngoài reset DUT để CPU reboot vào firmware đã nạp.

`pi-plan.example.json` hiện có ba trial, mỗi trial nạp lại firmware và seed boot counter sao cho giá trị boot mới khác marker cũ đang giữ trong RF. Collector chờ đúng counter mới rồi mới chấp nhận READY; test reload thực hiện hai lần launch trên cùng DUT để kiểm tra vòng đời nhiều trial, không phụ thuộc marker giữ lại ở thời điểm quiet. Collector đọc ID, ABI và capabilities trước mọi MMIO write. Nó dùng `fence iorw,iorw` trên RISC-V, khóa UIO độc quyền giữa các collector hợp tác, và dừng campaign khi acquisition không hợp lệ.

QUIET hiện xác nhận ba CPU đã dừng; nó không phải handshake idle của mọi ngoại vi tự trị. Firmware dùng DMA phải hoàn tất/abort DMA trước khi bàn giao để nạp lại hay đọc snapshot DTCM. Fixture PI không khởi chạy DMA. Các phép thử reload hiện tại vì vậy không chứng minh nạp đồng thời với DMA đang hoạt động.

| Kịch bản | Verifier độc lập yêu cầu |
|---|---|
| `baseline` / collector `-N` | 0 ACK, critical interval đóng, chữ ký PI/CSR đúng; không có safe/reset |
| `single` | 1 ACK xác nhận đúng replica/GPR/bit trong critical task; chữ ký đúng; recovery-done sau ACK; không có safe/reset |
| `double` | 2 ACK trong critical task; safe-active trước hoặc cùng tick reset-request; GPIO-B quan sát bằng 0 khi safe; boot counter tăng; job mới được kích riêng và chữ ký cuối đúng |

`verification.json` tách `acquisition_valid` và `dut_functional_pass`; `campaign.json` lưu exit code của cả collector và verifier. Verifier chạy được ngay trên Linux U54 và có thể chạy lại trên PC. Campaign trả mã lỗi nếu acquisition hoặc verification thất bại; chỉ lỗi acquisition mới bắt buộc dừng các trial tiếp theo. Manifest SHA-256 bao gồm cả verification. Chữ ký sau reboot thuộc job mới, không chứng minh job bị lỗi hai đã hoàn thành; GPIO là quan sát logic lấy mẫu, chưa phải đo chân điện.

Có thể tạo gói triển khai bằng `scripts/build_linux_bundle.py --cc PATH_TO_RV64_LINUX_GCC --sysroot PATH_TO_SYSROOT --image PATH_TO_RV32_BINARY --work build/linux-bundle-new`. Gói có ELF Linux RV64 static, collector/campaign/verifier, binary RV32, DT overlay và source UIO driver. Driver phải build theo **đúng kernel của board**; gói không thay thế HSS/Linux/DTB toàn board hoặc FPGA programming image. Lệnh triển khai chi tiết nằm trong `RISCV/polarfire_tmr/linux/README.md`.

## Thanh ghi APB và bản ghi

Router dành cửa sổ `0x40010000–0x40010FFF`; địa chỉ ngoài cửa sổ chuyển nguyên vẹn đến ngoại vi reference design. Các offset dưới đây tương đối với base đó.

| Offset | Nội dung |
|---|---|
| `0x00`, `0x04` | ID, ABI |
| `0x08` | Command: ARM=1, ABORT=2, CLEAR=4, DUT_RESET=8; mỗi lần một command |
| `0x0C` | Status: busy bit0, done bit1, failed bit2, overflow bit3; số mutation bits11:10 |
| `0x10` | Count bits1:0 (0 baseline / 1 / 2), trigger bits3:2 (0 immediate / 1 critical / 2 recovery-done) |
| `0x14`, `0x18`, `0x1C` | Timeout chu kỳ DUT, sample period (0=tắt), trial ID |
| `0x20/24/28`, `0x30/34/38` | Hai slot: descriptor `(GPR<<8) \| core`, XOR mask, delay |
| `0x40/44` | Tick low/high để chẩn đoán; hai lần đọc này không atomic |
| `0x48/4C` | FIFO count, dropped |
| `0x50/54/58/5C` | Ready, boot counter, monitor, PC |
| `0x60/64`, `0x68/6C` | GPIO output A/B, GPIO stimulus A/B |
| `0x70`, `0x78` | Software IRQ, capture enable |
| `0x80–9C`, `0xA0` | Head FIFO 8 words ổn định đến khi POP; command POP |
| `0xB0/B4/B8/BC/C0` | TCM address, data, command (1 read/0 write), status, result |
| `0xC4/C8` | Hold=1/launch=2; read bits0 hold/1 quiet. Entry PC |
| `0xCC` | Capabilities: bit0 baseline count=0; bit1 loader watchdog. Collector mới yêu cầu cả hai |

TCM status `0xBC`: bit0 busy, bit1 done, bit2 error, bit3 quarantined. ABI 1.0 giữ nguyên; capabilities là phần mở rộng tương thích để collector nhận diện RTL mới.

TCM address bit16 chọn DTCM; lower16 là byte offset. Ví dụ `0x10000` chỉ DTCM offset0. Ghi broadcast tới các bản sao; đọc majority, không phải dump riêng từng replica. Readback khớp toàn bộ binary xác nhận nội dung majority; chưa chứng minh từng replica riêng biệt không có lỗi.

`events.bin` gồm các record **32 byte little endian**: flags, tick-low, tick-high, monitor, PC, GPIOB, payload0, payload1. Flags low8 lần lượt là ACK0, ACK1, monitor-change, GPIO-change, periodic, ARM, DONE, timeout. Bits31:16 chứa descriptor khi có ACK. Khi ACK: payload0/1 là pre/post RF; các record khác chứa trial ID/GPIOA. Nhiều nguyên nhân đồng thời được gộp trong một record.

Monitor bits: 0 critical, 1 HMR IRQ, 2 claim, 4 memory IRQ, 5 recovery-done, 6 safe-active, 7 isolate, 8 reset-request, 11:9 supervisor state, 14:12 suspect, 17:15 pair-difference, 18 main-reset-n. Bit3 và các bit cao còn lại reserved.

GPIO được lấy mẫu theo thay đổi, không ghi mọi store. Hai store liên tiếp cùng giá trị không tạo hai record; vì vậy log này không chứng minh toàn bộ chuỗi actuator transactions. Logical GPIO quan sát trong fabric chưa chứng minh điện áp/trạng thái an toàn tại chân ngoại vi thật.

## Chạy và lấy dữ liệu

Hướng dẫn build/deploy chi tiết nằm trong `RISCV/polarfire_tmr/linux/README.md`. Ví dụ khi BSP, DTB và driver đã được triển khai:

```sh
# Trên MSS Linux; chọn đúng /dev/uioN từ /sys/class/uio/uio*/name.
python3 /opt/tmro/run_campaign.py \
  --collector /opt/tmro/tmro_collect --verifier /opt/tmro/analyze_events.py --plan /opt/tmro/pi-plan.example.json \
  --uio /dev/uio0 --out /data/tmro/campaign-001
```

```sh
# Trên host; user/IP chỉ là ví dụ, SSH phải được cấu hình trước.
python3 RISCV/polarfire_tmr/host/fetch_results.py \
  --host user@192.168.10.2 --remote /data/tmro/campaign-001 \
  --out results/campaign-001
python3 RISCV/polarfire_tmr/host/analyze_events.py \
  results/campaign-001/campaign/trial-0001 --pi --out results/pi-001.json
```

Nếu SSH server chỉ hỗ trợ legacy SCP, thêm `--legacy-scp`. Không sao chép một campaign đang chạy: manifest chỉ được tạo sau khi kết thúc. `acquisition_valid` đánh giá tính đầy đủ của thu thập; `pi_majority_signature_pass` đánh giá chữ ký tính toán độc lập; `sampled_safe_output_pass` kiểm tra các mẫu GPIO khi safe-active. Một DUT cho kết quả sai vẫn có thể là một phép thu thập hợp lệ. Không đồng nhất hai giá trị này.

## Kết quả revision F-6

[Manifest F-6](data/mss-lab/linux-campaign-validation.json) ghi nguồn, hash và các kết quả riêng của revision hiện tại:

| Kiểm tra | Kết quả |
|---|---|
| 11 case RTL: RF, APB/CDC/loader watchdog, router, SoC, PI baseline/single/double/reload, ba biến thể UART/GPIO | PASS |
| 13 kiểm tra phần mềm, gồm replay ba acquisition RTL qua campaign/verifier và các trường hợp dữ liệu sai | PASS |
| Collector native và bundle ELF Linux RV64 static / DT overlay | BUILD PASS |
| SmartDesign API với vendor-interface stubs | PASS |
| Full Discovery reference + hard MSS + F-6 lab/SoC, IP vendor thật | SYNTHESIS PASS; netlist giữ ba core, ba nhóm TCM và supervisor |

PI baseline ghi 37 sự kiện và 0 mutation; single ghi 87 sự kiện, 1 mutation và recovery-done sau ACK 1.920 chu kỳ DUT. Double ghi 60 sự kiện: hai ACK cách 11 chu kỳ, safe-active sau ACK thứ hai 50 chu kỳ và reset-request sau 52 chu kỳ. Cả ba chữ ký PI/CSR khớp oracle; double có boot counter tăng và một job mới sau reboot. Đây là dữ liệu mô phỏng RTL chạy firmware thật, không phải phép đo board/Linux. Xem [baseline](data/mss-lab/linux-baseline-verification.json), [single](data/mss-lab/linux-single-verification.json), [double](data/mss-lab/linux-double-verification.json).

[Full-MSS synthesis F-6](data/mss-lab/linux-mss-system-synthesis.json) sử dụng MPFS095T-1FCSG325E, ghi nhận **69.293 LUT, 26.668 SLE, 215 RAM1K20 và 153 RAM64x12** trước P&R interface logic. Netlist có hard MSS, UART3/SPI2/I2C2/PWM/GPIO2/DMA1 của DUT, ba nhóm TCM 64 RAM1K20/nhóm và ba bank supervisor 138 bit. Đây là tài nguyên toàn nền Linux-reference cộng lab và DUT, không phải CPU OOC. Flow mới kết thúc SYNTHESIZE bình thường, không dùng kết quả resume lịch sử. Các warning address/ID của reference AXI được giữ trong manifest để xem xét trước board bring-up.

F-6 sửa default payload của UART TX khi valid=0 để loại tám latch không chủ ý. Ba biến thể UART/GPIO vẫn PASS. Hash RTL mới khác F-5; không dùng số tài nguyên F-5 để mô tả revision này.

## Trạng thái kiểm chứng và giới hạn

| Kiểm tra | Kết quả |
|---|---|
| RF storage: held register, trùng write-back, x0, reset qualification | PASS |
| APB CDC/FIFO, timeout, invalid target, overflow | PASS |
| Router: biên aperture và chuyển tiếp APB cũ | PASS |
| SoC: nạp/đọc ITCM/DTCM, chạy CPU, hai mutation, giữ log qua reset | PASS |
| PI critical task: một lỗi RF, 32 mẫu + CSR echo + checksum độc lập | PASS |
| PI critical task: lỗi hai trên replica khác khi critical-active, fail-safe/reset, reboot và job PI mới | PASS |
| Ba regression cũ với firmware IMC rebuild khi tắt instrumentation: CSR ID, RF single, RF double-gap8 | PASS |
| Tám kiểm tra phần mềm: RTL events, truncated/reordered, thiếu ACK, PI oracle, hash, ABI sai, báo cáo invalid từ CLI, tách lỗi DUT khỏi lỗi acquisition | PASS |
| Collector C native và Linux RV64 static; `dtc` overlay | BUILD PASS |
| UIO driver với headers Debian Linux 6.1 amd64 | BUILD PASS; chưa build/run với kernel RISC-V của board |
| Libero: tổng hợp block lab và kiểm tra netlist TMR | PASS; không phải place-and-route hay timing signoff |
| SmartDesign Tcl/HDL-core với interface vendor giả lập | PASS; chưa kiểm tra IP MSS/DDR/Ethernet thật |
| Tích hợp reference MSS, boot Linux, SCP trên kit | Chưa đạt trong đợt 11-11; cập nhật synthesis ngày 14-11 bên dưới; boot/SCP vẫn chưa chạy |

Trong test PI một lỗi, RF x21 của core0 đổi `0xDC → 0xD4`; 32 kết quả vẫn đúng. Trong test hai lỗi, core1 đổi `0xDC → 0xCC` khi critical task đang chạy. Hai ACK cách nhau **11 chu kỳ DUT**, dù delay descriptor là 8; khác biệt đến từ handshake/FSM. Quan sát safe-active và reset-request sau lỗi hai; sau đó test chờ boot counter tăng/ready, kích một job mới và kiểm tra lại đủ chữ ký PI. Việc này không chứng minh job đang chạy lúc lỗi hai đã hoàn thành. Đây là kết quả mô phỏng RTL với firmware thật, không phải kết quả đo trên FPGA.

![Sự kiện lỗi thứ hai trong critical task PI](img/mss-lab/critical-double.svg)

Hình dựng lại từ các record sự kiện, không phải waveform chân I/O. Dữ liệu máy đọc được và hash nguồn/test nằm trong [validation.json](data/mss-lab/validation.json), [PI single events](data/mss-lab/critical-pi-single-events.json) và [PI double events](data/mss-lab/critical-pi-double-events.json). Không cộng các test này vào số liệu regression/benchmark đã công bố cho baseline khác.

Regression điều khiển dùng `--images build/images-01/firmware/images`. Một lần kiểm tra dùng nhầm thư mục image cũ `build/tmro-v1/images` đã FAIL ở `cpu-csr-id`: fixture đó còn kỳ vọng bit A trong `misa`, còn profile hiện tại là IMC. Log FAIL được giữ lại; dùng image rebuild đã đúng profile thì cả ba case PASS.

Script `prepare_mss.py` dùng reference Discovery Kit ở commit `f09b6e0d545c69406dd1e3b4582c3827d6d79efd`, ghép router/lab vào FIC3 và giữ phần Linux của vendor. Đợt 11-11 bị chặn ở IP chưa có trong vault/download thất bại. **Cập nhật 14-11-2026:** toàn project đã generate và tổng hợp bằng IP vendor thật sau khi chọn MegaVault 2026.1 và bổ sung runtime i386 riêng cho generator DMA. Netlist có hard MSS, ba core, ba nhóm SRAM 64 RAM1K20, sáu TCM controller và ba bank supervisor 138 bit. Sau lần ngắt orchestration, flow tiếp tục bằng SYNTHESIZE và lưu project; báo cáo ghi rõ trạng thái phục hồi này. Xem [hướng dẫn chạy và kết quả](polarfire-install-simulation.md#8-chay-he-thong-tich-hop-voi-ip-that-sau-import-14-11-2026) và [bằng chứng synthesis](data/mss-lab/mss-system-synthesis.json). Chưa chạy place-and-route, timing signoff, tạo bitstream, boot Linux hay SCP thực tế trên kit.

Block lab đã tổng hợp thành công bằng Libero/Synplify. Kiểm tra VM netlist xác nhận ba core riêng, ba nhóm SRAM (64 RAM1K20 mỗi nhóm), sáu TCM controller và ba bank supervisor 138 bit. Đây là cấu trúc logic sau tổng hợp, chưa chứng minh khoảng cách placement, timing closure hay bitstream MSS hoàn chỉnh. Lần chạy trước bị giới hạn I/O do APB bị coi là chân chip; flow đã sửa sang block project và lần tổng hợp cuối PASS.

Không dùng tài nguyên/timing của baseline để đại diện cho build có instrumentation. Lab hooks tạo thêm mux/logic/đường đọc RF; cần tổng hợp và implementation riêng trước khi đo overhead hay tần số. Kết quả emulation không phải thử nghiệm bức xạ, cross-section hay chứng nhận space qualification.

Xem [port PolarFire](polarfire-port.md) cho baseline và [kiến trúc fail-safe](fail-safe-testing.md) cho cơ chế vận hành DUT.

## Lặp lại kiểm chứng F-6

Từ `RISCV/polarfire_tmr/`, tạo word image bằng `scripts/prepare_lab_image.py`, sau đó chạy `scripts/run_lab_tests.py --top tb_lab_pi --image IMAGE.hex --work FRESH_DIR` cho single; thêm `--double` cho double hoặc `--plusarg +BASELINE` cho baseline. Thêm cả `--plusarg +BASELINE --plusarg +RELOAD` để kiểm tra hai lần nạp/launch trên cùng DUT. Dùng `scripts/verify_lab_trial.py --trial RUN_DIR --expect baseline|single|double` để chạy oracle trên DTCM/sự kiện thật từ simulation. Các case còn lại được liệt kê trong `sim/lab-cases.txt`; ba case UART dùng `tb_soc_open` và firmware variant tương ứng.

Lệnh tổng hợp full MSS vẫn dùng `scripts/prepare_mss.py --synthesize` với reference đã pin, vault/IP thật và runtime generator. Kết quả hiện tại ở `build/mss-linux-f6-system-02/`; gói userspace ở `build/mss-linux-f6-bundle-02/tmro-linux.tar.gz`. `scripts/report_linux_campaign.py --system-report PATH_TO_MSS_REPORT` kiểm tra hash nguồn của 11 run trước khi công bố evidence. Build lại ở thư mục mới trên server khác; không dùng JSON PASS của nguồn cũ làm kết quả cho nguồn đã đổi.
