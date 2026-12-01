# Fail-safe tích hợp: mô phỏng toàn SoC và waveform

**Cập nhật F-2H:** đã sửa trạng thái lưu và latch giữ safe của supervisor. [Kết quả sau sửa](supervisor-hardening.md): 97/97 CPU/arch và 20/20 ca SoC PASS; hai phản ví dụ supervisor đã vượt qua. [Kết quả trước sửa](f2-followup-testing.md) được giữ riêng để đối chiếu.

## Phạm vi triển khai F-2

F-2 bổ sung vào **RTL SoC thật**, từ `e203_soc_top` qua `e203_subsys_main` đến ba core, PLIC, HMR, bus và ngoại vi. `safety_supervisor` nằm ngoài miền operational reset. Đây không phải testbench chỉ mô hình hóa CPU hoặc ép trực tiếp tín hiệu reset: firmware RISC-V chạy trên ba core, claim nguồn PLIC 16 và thực thi handler critical; testbench tiêm lỗi tại đầu ra `inspect_pc` của từng core.

Các kết quả baseline ngày 4–5 November trong [paper](paper/draft.md) thuộc snapshot trước F-2. Không cộng các chiến dịch đó vào mẫu số của chiến dịch này hoặc coi chúng là regression đã chạy lại trên F-2.

## Sơ đồ khối và trình tự hoạt động

![SoC E203 đã tích hợp fail-safe](img/safety/architecture.svg)

*Kiến trúc đã nối trong RTL. Miền AON và supervisor được giữ hoạt động khi reset miền CPU/bus/ngoại vi/debug. [Mở SVG](img/safety/architecture.svg).*

![FSM fail-safe đã triển khai](img/safety/flow.svg)

*Số chu kỳ trong hình đếm cạnh lên của `e203_subsys_main.hfclk`, không phải luôn là clock ngoài. [Mở SVG](img/safety/flow.svg).*

Monitor so sánh 13 nhóm tín hiệu đã qualification dùng trong voter: các nhóm đầu ra thực thi/bus, commit và thông tin quiet/resume. `pair_diff[0]` so core 0/1, bit 1 so 0/2 và bit 2 so 1/2. Mẫu `011` xác định core 0 nghi lỗi; `101` là core 1; `110` là core 2. Việc xác định này dựa trên giả thiết lỗi đầu tiên chỉ ảnh hưởng một replica. Một khi đã lưu suspect, monitor theo dõi trực tiếp cặp còn lại, kể cả khi hai replica lỗi sau đó tạo cùng giá trị và majority voter đổi ý. Mẫu `111` khi chưa có suspect cũng kích hoạt fatal.

Lỗi đơn tiếp tục đi qua PLIC/recovery hiện có. Restore completion bắt đầu epoch mới và khoảng settle tám chu kỳ; so sánh safety bị tạm dừng trong restore có chủ đích. Khi phát hiện fatal, supervisor chuyển sang ISOLATE tại cạnh clock lấy mẫu: GPIO được ép safe và tám đường lệnh ICB từ CPU bị chặn cả `valid` ra lẫn `ready` về core. Sau hai chu kỳ ISOLATE, operational reset được giữ 16 chu kỳ. Chính sách là **chặn lệnh mới rồi reset các endpoint cùng miền**; không chờ bus drain hoặc xác nhận idle của mọi ngoại vi. Giao dịch đã được chấp nhận trước phát hiện có thể đã gây tác động và không được hoàn tác.

Operational reset đi tới core/TCM controller/shadow/HMR, bus, PLIC, CLINT, ngoại vi và debug. Đường CDC, splitter và hàng đợi phản hồi của giao tiếp AON cũng được flush, với nhả reset được đồng bộ theo clock crossing. Trạng thái chức năng AON/PMU/RTC, bộ giám sát, chân reset ngoài và nội dung RAM không bị xóa. Sau reset, BOOT mở lại bus và QSPI để có thể bootstrap, nhưng GPIO A/B vẫn bị ép safe. Firmware ghi ACK đúng khóa sau kiểm tra RAM scratch và đọc lại `mtvec`; supervisor chỉ nhận ACK nếu đã quan sát tám chu kỳ healthy. Timeout boot hoặc mất đồng thuận trong BOOT đưa hệ thống vào LOCKED, giữ reset và safe cho đến reset từ miền external/AON. Reset từ miền external/AON vẫn vào đường boot cũ/RUN; quy trình ACK áp dụng cho reboot sau fatal.

### Giá trị safe và giao diện firmware

`SAFE_GPIOA_VALUE`, `SAFE_GPIOB_VALUE`, `SAFE_GPIOA_OE`, `SAFE_GPIOB_OE` được truyền từ parameter của `e203_soc_top` tới lớp override sau mux ngoại vi/inspect. Mặc định minh họa là **drive low trên toàn bộ GPIO**; cấu hình board phải chọn mức và OE phù hợp cho từng chân actuator. Các chức năng PWM/UART/I2C/SPI phụ đi qua GPIO cũng chịu override này. QSPI0 được giữ CS=1, SCK=0, DQ output-enable=0 trong ISOLATE/RESET/LOCKED; BOOT cho phép QSPI0 hoạt động để phục vụ khởi động. Chân nguồn/PMU và JTAG không được coi là actuator outputs trong chính sách này.

Các thanh ghi mới dùng chung APB base HMR `0x1001_2000`:

| Offset | Truy cập | Nội dung |
|---|---|---|
| `0x34` | Read | `[0] safe`, `[1] isolate`, `[2] reset_req`, `[5:3] state`, `[8:6] suspect`, `[11:9] cause`; các bit khác bằng 0 |
| `0x34` | Write | `0x53414645` yêu cầu boot ACK; khóa sai hoặc ghi ngoài BOOT không mở đầu ra |
| `0x38` | Read | Bộ đếm fatal, giữ qua operational reset, bão hòa ở `0xFFFFFFFF` |
| `0x3C` | Read | Chữ ký giao diện `0x53414645` |

State: `0 RUN`, `1 ISOLATE`, `2 RESET`, `3 BOOT`, `4 LOCKED`. Cause: `1` cặp còn lại mất đồng thuận, `2` cả ba cặp khác nhau trước khi có suspect, `3` mất đồng thuận lúc boot, `4` timeout boot, `5` mã trạng thái bất hợp lệ. Cause/count không bị xóa khi ACK thành công; reset từ miền external/AON xóa chúng. Cờ `UNREC` cũ vẫn thuộc logic retry HMR và không phải nguồn duy nhất của supervisor.

## Testbench toàn hệ thống

**Kết quả ngày 8 November 2026: 13 PASS / 0 FAIL**, chạy trên snapshot F-2 có flush giao tiếp AON trong `build/safety-verified-20261108/`. [Manifest](data/safety/results.json) giữ hash RTL, ảnh firmware, trace và log cho từng ca.

`tb/tb_safety.svh` được đưa vào `tb_top` khi compile nhóm `safety`. Testbench dùng `e203_soc_top` đầy đủ và firmware `sw/fi_tests/safety_control.S`. Nó kích hoạt GPIO interrupt thật tại đầu vào PLIC, đợi firmware claim ID 16 rồi tiêm lỗi khi thanh ghi `s10` đánh dấu handler critical đang chạy. Không force đầu vào monitor, tín hiệu isolation hoặc reset supervisor.

| Ca | Kiểm tra |
|---|---|
| `safety-clean` | Firmware chạy, GPIO command được xuất, không có suspect/reset ngoài dự kiến |
| `safety-single-c0/c1/c2` | Mỗi core lần lượt bị lỗi đầu ra; handler critical hoàn tất trước recovery PLIC; không phát operational reset |
| `safety-same-core` | Thay đổi tiếp giá trị lỗi trên core đã nghi lỗi không làm mất cặp healthy và không escalation |
| `safety-double-c0-c1/c0-c2/c1-c2` | Lần lượt ba cặp replica: fatal trong critical handler, clamp, isolation, reset, boot và ACK |
| `safety-same-wrong-majority` | Hai core bị ép cùng giá trị sai; cặp còn lại của epoch đầu tiên vẫn phát hiện mất đồng thuận |
| `safety-boot-noack` | Không ghi ACK sau reboot; timeout giữ LOCKED/reset/safe |
| `safety-boot-badack` | Ghi sai khóa; không mở GPIO, cuối cùng timeout LOCKED |
| `safety-boot-disagree` | Lỗi mới trong BOOT; giữ LOCKED/reset/safe |
| `safety-aon-outstanding` | Tiêm lỗi thứ hai khi firmware đang đọc qua giao tiếp AON; flush CDC/response queue, rồi boot và đọc AON lại thành công |

Monitor độc lập trong testbench kiểm tra GPIO B value/OE, GPIO A value, QSPI CS/SCK/DQ OE, tám đường command, các miền reset core/bus/peripheral, reset tới PLIC/peripherals, độ dài pulse, retained fatal count, suspect sau recovery và boot counter trong DTCM. Firmware boot counter tăng từ 1 lên 2 chứng minh CPU thực thi lại chương trình sau reset. Các kiểm tra boot chỉ là scratch RAM và `mtvec`, không phải self-test toàn diện hoặc xác thực mật mã của boot image.

## Waveform đo từ mô phỏng

Các SVG dưới đây được sinh từ CSV lấy mẫu sau từng cạnh lên `hfclk` của cùng ca mô phỏng. Trace VCD/WDB đầy đủ giữ trong `build/`; trace CSV nén và log của từng ca được xuất trong `docs/data/safety/`. Clock ngoài là 4 ns; clock nội bộ có thể chuyển tần số trong reset clock-generation, nên hình dùng số cạnh clock và CSV giữ timestamp nanosecond gốc.

![Lỗi kép trong critical handler: fail-safe rồi reset](img/safety/double-fault.svg)

*`critical` còn cao khi `safe/isolate` bật; sau hai cạnh clock ISOLATE, `reset` được giữ 16 cạnh. `cmd` là OR các đường lệnh CPU sau gate. [Trace CSV nén](data/safety/safety-double-c0-c1.csv.gz), [log](data/safety/safety-double-c0-c1.log).*

![Boot và mở lại GPIO sau ACK](img/safety/boot-release.svg)

*Firmware đã ghi GPIO command trước đó nhưng pad vẫn safe trong BOOT; ACK hợp lệ chuyển về RUN và mở GPIO. [Trace CSV nén](data/safety/safety-double-c0-c1.csv.gz).*

![Lỗi đơn: handler critical kết thúc rồi PLIC recovery](img/safety/single-recovery.svg)

*Claim ID 15 và `recover` xuất hiện sau handler critical; supervisor không phát operational reset. [Trace CSV nén](data/safety/safety-single-c0.csv.gz).*

![Thiếu boot ACK dẫn đến LOCKED](img/safety/boot-timeout.svg)

*Khi hết boot timeout, reset được giữ và GPIO tiếp tục safe. [Trace CSV nén](data/safety/safety-boot-noack.csv.gz), [log](data/safety/safety-boot-noack.log).*

![Hai core cùng giá trị sai vẫn kích hoạt fail-safe](img/safety/false-majority.svg)

*Sau suspect đầu tiên `001`, hai core 0/1 cùng phát giá trị sai làm `pair` chuyển từ `011` sang `110`. Supervisor vẫn giám sát cặp 1/2 và kích hoạt fail-safe, thay vì đổi suspect theo đa số mới. [Trace CSV nén](data/safety/safety-same-wrong-majority.csv.gz).*

| Đại lượng trong ca `safety-double-c0-c1` | Cạnh lên `hfclk` ghi nhận |
|---|---:|
| Yêu cầu tiêm lỗi đầu tiên | 16.318 |
| Safe và isolation được chốt | 16.329 |
| Bắt đầu yêu cầu reset | 16.331 |
| Kết thúc yêu cầu reset, vào BOOT | 16.347 |
| ACK hợp lệ, trở về RUN | 32.632 |

ISOLATE dài hai cạnh clock; pulse reset dài 16 cạnh. Đây là số đo một ca có timing tiêm lỗi xác định, không phải WCET cho mọi trạng thái hệ thống. Với ca boot timeout, trường `resets=2` đếm pulse reset ban đầu và lần assert giữ reset khi vào LOCKED; không có hai lần boot lại thành công. Trường `reset` trong log ghi lần assert reset gần nhất.

**Phân biệt request và reset thực:** pulse 16 cạnh là `safety_reset_req`. Khối `sirv_ResetCatchAndSync_2` hiện có thanh ghi dịch 20 bit, nên `main_rst_n` chỉ được nhả sau thêm 20 cạnh `hfclk` khi request hạ. Trong trace trên, supervisor vào BOOT ở cạnh 16.347 nhưng `domain_reset_n` lên 1 ở 16.367. Reset nội bộ core còn đi qua synchronizer riêng. Tương tự, giao tiếp AON dùng reset catcher này theo crossing clock; không được hiểu tên hậu tố `_2` là chỉ có hai tầng trễ. Supervisor chỉ đếm healthy để nhận ACK khi `domain_ready` đã lên.

Kết quả có thể kiểm tra bằng [manifest và số đo từng ca](data/safety/results.json). Script chỉ xuất manifest PASS khi mọi ca có `TEST_PASS`, không có `TEST_FAIL` và có đúng một bản ghi `[SAFETY-RESULT]`. Số đo của các chiến dịch trước F-2 được giữ riêng.

## Tái lập

Chạy từ project root `RISCV/e203_tmr/e203_tmr/`:

```sh
export XILINX_VIVADO=/path/to/Vivado
export RISCV_PREFIX=/path/to/riscv64-unknown-elf-
python3 scripts/sim/run_safety.py --work build/safety-reproduce-01
```

Dùng một thư mục `--work` mới để giữ provenance. Script build bốn firmware variant, chạy nhóm `safety` với XSim, lưu WDB/VCD/CSV và xuất waveform, log, kết quả, hash RTL cùng hash ảnh firmware. Trên Debian có `crti.o`, script thiết lập `LIBRARY_PATH` khi chưa có để linker GCC đi kèm XSim tìm được startup objects. Có thể phân tích lại thư mục đã chạy bằng `--analyze-only`; không sửa RTL giữa lúc chạy và lúc xuất manifest.

Firmware fixtures trong `sw/images/safety-*.riscv.verilog` cho phép chạy trực tiếp:

```sh
vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl \
  -tclargs -group safety -dump probes -work build/safety-manual
```

Sinh lại sơ đồ cấu trúc/FSM bằng `python3 scripts/sim/draw_safety_architecture.py`. Nhóm `safety` có mặt trong `sim/cases.txt`, được chọn riêng snapshot compile để không bật bộ tiêm lỗi legacy cùng lúc.

### Regression tương thích trên RTL F-2

**Kết quả ngày 8 November 2026: 111 PASS / 0 FAIL**, gồm **39 ISA, 66 FI và 6 SPI**. Đây là regression tương thích riêng, không cộng vào mẫu số 13 ca kiểm thử fail-safe hoặc các campaign G5/formal trước F-2.

Chiến dịch tương thích kiểm tra lại 39 ca ISA, 66 ca FI và sáu ca SPI trên cùng RTL F-2. Các ảnh ISA phải lấy từ lần build ISA thực, không dùng các fixture archive cũ có quy ước kết thúc khác. Các ảnh firmware FI/SPI cũng được rebuild bằng GCC 13.4.0 để bao gồm sửa lỗi firmware C đã ghi nhận trước đó. Kết quả và hash ảnh nằm trong [manifest tương thích](data/safety/compatibility.json); 29 ca CPU và 68 ca architectural-signature của chiến dịch trước không được tính là đã chạy lại ở đây.

Ví dụ tái lập, sau khi đã đặt `XILINX_VIVADO`, `RISCV_PREFIX` và thêm Vivado vào `PATH`:

```sh
python3 sw/isa_tests/build_isa_tests.py --group isa
mkdir -p build/safety-regression-images
cp sw/images/* build/safety-regression-images/
cp build/isa/images/* build/safety-regression-images/
export FI_IMAGE_DIR="$PWD/build/safety-regression-images"
bash sw/fi_tests/build_fi_tests.sh
bash sw/spi_loader/build_spi_loader.sh
python3 scripts/sim/run_cpu_arch.py --groups isa fi spi --jobs 3 \
  --images build/safety-regression-images --work build/safety-regression
```

Trên máy Debian đang dùng, `LIBRARY_PATH=/usr/lib/x86_64-linux-gnu` cần được truyền cho Vivado/XSim như trong runner safety. Lần chạy công bố chia 111 ca thành ba shard riêng trong `build/safety-regression-final/`; sau khi mọi shard hoàn tất, `python3 scripts/sim/summarize_safety_regression.py` đối chiếu từng tag/log/image và xuất manifest. Không dùng kết quả từ các lần debug hoặc snapshot trước khi bổ sung flush giao tiếp AON.

## Giới hạn bằng chứng

Các lỗi được tiêm vào đầu ra PC quan sát của core, không phải campaign SEU ngẫu nhiên trên mọi FF, RAM hoặc FPGA configuration. Lỗi tiềm ẩn chưa xuất hiện trên các nhóm so sánh, common-mode faults, lỗi trực tiếp trong supervisor, lỗi trong vùng restore/settle bị loại khỏi so sánh và tác động ngoài chip đã xảy ra trước phát hiện chưa được bao phủ. Supervisor trong campaign ban đầu là một bản, không có clock hoặc nguồn độc lập. Bản [F-2H](supervisor-hardening.md) bảo vệ trạng thái lưu bằng TMR; clock/reset và logic dùng chung vẫn là giới hạn. 13 ca của campaign này dùng ITCM retained. Campaign bổ sung đã kiểm tra reload flash sau fatal và một ảnh không boot được; xem [kết quả bổ sung](f2-followup-testing.md). Lỗi supervisor và một số pha recovery cũng đã được thử tại đó, với phạm vi và phản ví dụ được ghi riêng. Kết quả không phải bằng chứng qualification bức xạ hoặc đảm bảo an toàn của actuator vật lý.
