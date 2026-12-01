# Quy trình thử nghiệm trên kit Linux (nạp thiết kế → debug console → campaign)

Trang này mô tả **trình tự thao tác** để chạy các bài test có Linux trên **PolarFire SoC Discovery Kit (MPFS-DISCO-KIT)**: nạp thiết kế, mở debug console, boot Linux, triển khai công cụ, chạy campaign và lấy dữ liệu. Nội dung được tổng hợp từ `RISCV/polarfire_tmr/linux/README.md`, [MSS Linux](mss-fault-injection.md), [Linux–TMR IPC](linux-tmr-ipc.md), [F-7](extended-fault-injection.md) và [Discovery Kit](discovery-kit-bringup.md).

!!! warning "Trạng thái bằng chứng"
    Các bước dưới đây là **quy trình**. Repo hiện chưa có kết quả chạy trên kit cho nền Linux: tài liệu nguồn ghi rõ "boot Linux, SCP thực tế trên kit chưa chạy", và máy build không thấy kit/FlashPro qua USB. Những gì đã PASS là mô phỏng RTL với firmware thật (xem [mục 11](#11-phan-nao-a-kiem-chung-phan-nao-chua)). Không dùng trang này để kết luận Linux hay campaign đã PASS trên board.

## 1. Tổng quan luồng

```mermaid
flowchart TB
  A[Build FPGA: MSS reference + lab + DUT] --> B[P&R, timing, xuất .job]
  B --> C[Nạp .job bằng FlashPro Express qua USB-C J4]
  C --> D[Mở debug console UART trên PC]
  D --> E[HSS, U-Boot, Linux trên U54]
  E --> F[Mạng RJ45 + SSH]
  F --> G[Triển khai bundle, insmod tmro_uio.ko]
  G --> H[Kiểm tra UIO: tên, ID, ABI, capabilities]
  H --> I[run_campaign.py hoặc tmro_ipc_client]
  I --> J[fetch_results.py + analyze_events.py trên PC]
```

Vai trò từng CPU:

| Thành phần | Chạy gì |
|---|---|
| U54 hard (MSS) | Linux, collector, campaign, verifier |
| Ba core TMR trong fabric | Firmware bare-metal RV32IMC do collector nạp vào ITCM |
| PC | Nạp bitstream, console, SSH/SCP, phân tích |

Linux **không** chạy trên ba core TMR. Mọi thao tác tới DUT đi qua trang APB `0x40010000` (lab/FI) và `0x40011000` (IPC) qua FIC3.

## 2. Chuẩn bị

**Phần cứng:** kit MPFS-DISCO-KIT, cáp USB-C (nguồn, FlashPro5 on-board, UART), cáp Ethernet RJ45 hoặc adapter USB–Ethernet ở phía PC, thẻ SD đã có HSS/boot image/rootfs.

**Phần mềm trên PC:** FlashPro Express, terminal serial (ví dụ `picocom` hoặc `minicom`), SSH/SCP, Python 3.

**Điều kiện bắt buộc về tính tương ứng:** HSS, U-Boot, kernel, DTB và `tmro_uio.ko` phải khớp **đúng cấu hình MSS** của bitstream bạn nạp. Repo không tạo sẵn Linux boot image. Dùng quy trình Linux reference chính thức của Microchip cho HSS/boot image/SD.

## 3. Build và nạp thiết kế FPGA

### 3.1 Build nền Linux + lab

Từ `RISCV/polarfire_tmr/`:

```bash
git clone https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design.git build/discovery-reference
git -C build/discovery-reference checkout f09b6e0d545c69406dd1e3b4582c3827d6d79efd
python3 scripts/prepare_mss.py --reference build/discovery-reference --work build/mss-lab --generate
```

`prepare_mss.py` giữ DDR/SD/Ethernet/boot của vendor và chèn router APB tại `0x40010000` trên FIC3. Cần IP vendor trong Libero vault; môi trường server đã kiểm tra dùng MegaVault và runtime i386 riêng ([cài đặt](polarfire-install-simulation.md)). Với IPC (F-8) phải **build lại toàn hệ thống**; không dùng file lập trình F-6/F-7 cũ.

### 3.2 File lập trình đã build (25-11-2026)

Hai file `.job` đã qua mô phỏng, place-and-route và timing. **Chưa file nào được nạp hay chạy trên kit.** Hash và số liệu: [kit-builds.json](data/rtl-k31/kit-builds.json).

| Bản | File (từ `RISCV/polarfire_tmr/`) | Nội dung |
|---|---|---|
| A — bring-up UART/LED, không Linux | `build/discovery-k31-02/export2/programming/discovery_tmr_top.job` | Fabric; DUT 12,5 MHz; [cách thử](discovery-kit-bringup.md) |
| B — MSS + lab + DUT TMR | `build/b-mss-12m5/export/programming/MPFS_DISCOVERY_KIT.job` | Fabric + sNVM; DUT 12,5 MHz |

Nạp **A trước** để xác nhận bo và CPU TMR, rồi mới nạp B.

Với bản B cần biết:

- `.job` **không chứa HSS (eNVM)**. Kit phải có HSS khớp cấu hình MSS của reference ở commit `f09b6e0…`; nếu không, nạp HSS riêng theo README của reference.
- Clock DUT là 50 MHz / 4 vì CPU TMR không đạt timing ở 50 MHz. Thời gian tính theo µs của phép đo trên kit bằng số chu kỳ × 80 ns.
- Sau layout: 87.207 / 93.516 4LUT (93%), 275 / 308 RAM1K20. Timing multi-corner đạt; slack hold nhỏ nhất +0,004 ns.
- Độ phủ constraint 99,96%: phần chưa constrain thuộc reference vendor (synchronizer reset, UART/SPI, chân I/O), không có điểm nào trong khối TMR.
- Miền clock DUT được khai báo bất đồng bộ với FIC3, nên timing **không phân tích** các đường giữa hai miền; chúng dựa vào cầu APB/IPC và reset đồng bộ lại.
- Bộ chia clock trong `tmro_mss_lab_component` đã được mô phỏng RTL với clock thật (10 case, `run_lab_tests.py --component`, [dữ liệu](data/rtl-k31/lab-component-sim.json)); đây không phải mô phỏng sau layout. Thời gian chờ phía host xem [mục 7.1](#71-thoi-gian-cho-khi-dut-chay-125-mhz).
- Device tree (`linux/tmro-lab.dts`) và module `tmro_uio.ko` chưa được thử trên phần cứng.

Build lại (cần MegaVault, runtime i386 và một X display như [hướng dẫn cài đặt](polarfire-install-simulation.md)):

```bash
python3 scripts/prepare_mss.py --reference build/discovery-reference --work build/NEW \
  --offline --vault "$vault" --pf-ccc-version 2.2.222 --legacy-runtime "$runtime" --synthesize
python3 scripts/implement_mss.py --work build/NEW --legacy-runtime "$runtime"
python3 scripts/export_discovery_job.py --project build/NEW/MPFS_DISCOVERY/MPFS_DISCOVERY.prjx \
  --work build/NEW/export --components "FABRIC SNVM" --unconstrained-outside TMRO --legacy-runtime "$runtime"
```

Lưu hash file lập trình cùng campaign: phần mềm không tự đọc được danh tính bitstream, nên dùng `--hardware-manifest` trỏ tới provenance của **bitstream thực sự được nạp**.

### 3.3 Nạp bitstream

1. Nối USB-C vào cổng J4 (FlashPro5 on-board), cấp nguồn.
2. Mở FlashPro Express, tạo/mở project, nạp file `.job`.
3. Chọn thao tác **PROGRAM** sau khi đã kiểm tra pinout/profile phù hợp với kit.

Ghi lại hash `.job`, thời điểm và phiên bản Libero.

## 4. Debug console

1. Sau khi cắm USB-C, hệ điều hành PC thấy nhiều cổng serial do FTDI cung cấp. **Không mặc định** số COM hay `/dev/ttyUSB` cố định; xác định bằng tên thiết bị và User Guide DS50003630E của kit.
2. Mở terminal với **115200, 8N1, không flow control**:

   ```bash
   picocom -b 115200 /dev/ttyUSBx
   ```

   (thay `ttyUSBx` bằng cổng đã xác định).
3. Chọn đúng kênh FTDI cho console của MSS (HSS/U-Boot/Linux). Repo **không ghi lại** kênh nào ứng với console Linux của reference design; tra User Guide của kit. Ngược lại, kênh **D** trong [bản chạy thử UART/LED](discovery-kit-bringup.md) là UART0 của profile fabric độc lập, không phải console Linux.
4. Nếu mở terminal sau khi đã boot, nhấn nút reset của kit để thấy lại log HSS.

Quan sát trên console theo thứ tự: log HSS → U-Boot → kernel → prompt đăng nhập. Nếu không thấy log HSS, kiểm tra bitstream/SD và kênh serial trước khi làm tiếp.

## 5. Boot Linux và mạng

1. Boot từ SD theo flow chính thức. DTB phải khớp cấu hình MSS đã generate.
2. Nối RJ45 của kit tới PC (adapter USB–Ethernet nếu cần). USB-C của kit **không** cung cấp Ethernet gadget trong workflow này.
3. Đặt địa chỉ cùng subnet cho PC và board (hoặc dùng DHCP). Bật SSH trong BSP và tạo tài khoản/khóa của riêng bạn.
4. Kiểm tra SSH bình thường **trước** khi chạy campaign. Không tắt host-key verification.

## 6. Build và triển khai công cụ

### 6.1 Build trên PC

```bash
# Collector, driver UIO và overlay
riscv64-linux-gnu-gcc -O2 -Wall -Wextra -Werror -std=c11 \
  linux/tmro_collect.c -o build/linux-tools/tmro_collect
# tmro_uio.ko phải build bằng kernel build tree KHỚP kernel board
make -C /path/to/board/kernel/build M="$PWD/build/linux-tools/module" \
  ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- modules
dtc -@ -I dts -O dtb linux/tmro-lab.dts -o build/linux-tools/tmro-lab.dtbo
```

Yêu cầu kernel: `CONFIG_UIO`, device tree, driver clock MPFS, trang 4 KiB. Overlay khai báo clock `clkcfg` ID 30 (`CLK_FIC3`); root DT phải xuất symbols (`-@`), nếu không hãy hợp nhất node vào DTS của BSP và build lại DTB.

Chuẩn bị chương trình DUT:

```bash
python3 scripts/prepare_lab_image.py \
  --input ../e203_tmr/e203_tmr/sw/images/critical-control.riscv.verilog \
  --out build/linux-tools/critical-control.bin
```

Binary RV32 phải bắt đầu tại `0x80000000`, tối đa 64 KiB, không phải ELF.

Hoặc đóng gói một lần:

```bash
python3 scripts/build_linux_bundle.py --cc /path/to/riscv64-linux-gnu-gcc \
  --sysroot /path/to/sysroot --image build/linux-tools/critical-control.bin \
  --work build/linux-bundle-new
```

Gói chứa collector RV64 static, `run_campaign.py`, verifier, binary RV32, overlay và nguồn driver. Driver `.ko` phải build và triển khai riêng.

### 6.2 Triển khai lên board

```bash
scp tmro-linux.tar.gz user@192.168.10.2:/tmp/
ssh user@192.168.10.2 'tar -C /opt -xzf /tmp/tmro-linux.tar.gz'
```

Địa chỉ IP/user chỉ là ví dụ. Áp overlay bằng cơ chế boot mà BSP hỗ trợ; không có giao diện configfs overlay chung được giả định.

## 7. Kiểm tra trước khi chạy

Trên MSS Linux:

```bash
insmod /lib/modules/$(uname -r)/extra/tmro_uio.ko
cat /sys/class/uio/uio*/name
```

Chọn thiết bị có tên **`tmro-fi`** (và `tmro-ipc` cho F-8). `uio0` chỉ là ví dụ; **chọn theo tên, không theo số**. Collector tự kiểm tra trước mọi ghi MMIO:

- ID = `0x54464931`, ABI = `0x00010000`;
- capabilities tại offset `0xCC` có đủ các bit yêu cầu (collector hiện đòi `0xF`);
- khóa UIO độc quyền (không chạy hai collector cùng lúc).

Nếu ID/ABI không khớp thì collector dừng trước khi ghi. Một truy cập APB treo (FIC3 mất clock/reset) có thể làm kẹt MMIO load mà timeout phần mềm không cứu được; vì vậy xác nhận FIC3 hoạt động trước.

### 7.1 Thời gian chờ khi DUT chạy 12,5 MHz

Đã rà collector, `run_campaign.py` và client IPC: **không cần đổi giá trị mặc định**. Clock LF vẫn là 32,765 kHz thật, chỉ clock DUT chậm đi 4 lần.

| Giới hạn | Giá trị | Thời gian ở 12,5 MHz | Ghi chú |
|---|---|---|---|
| Chờ QUIET (collector) | 5 s | cần khoảng 8,1 ms sau reset fabric (mô phỏng) | Do chuỗi reset theo clock LF |
| Chờ READY/boot (collector) | 10 s | – | Dư |
| `memop` (collector), `--timeout` (client IPC) | 2 s, 5 s | – | Dư |
| Cửa sổ thu `-s` / `seconds` | 2 s | – | Phải dài hơn `-T` × 80 ns |
| Timeout trigger `-T` / `timeout_cycles` | 1.000.000 chu kỳ | 80 ms (trước đây 20 ms ở 50 MHz) | Với `-s 2`, giữ dưới 25.000.000 |
| Watchdog loader | 65.536 chu kỳ | 5,24 ms | Tính theo chu kỳ DUT |
| Boot timeout của safety supervisor | 65.536 chu kỳ | 5,24 ms | Khởi động lại sau fail-safe đạt trong mô phỏng |
| Watchdog recovery của firmware PI | 30.000 chu kỳ | 2,4 ms | Tính theo chu kỳ DUT |

Collector không tự kiểm tra quan hệ giữa `-T` và `-s`; nếu cửa sổ kết thúc trước, trial bị đánh dấu không hợp lệ. Firmware mới dùng `mtime` (clock LF) làm deadline sẽ chỉ có khoảng 381 chu kỳ CPU cho mỗi tick LF, thay vì 1.526 ở 50 MHz.

## 8. Chạy campaign

### 8.1 Campaign tiêm lỗi RF (F-6/F-7)

```bash
mkdir -p /data/tmro        # /data là ví dụ, phải đã mount
python3 /opt/tmro/run_campaign.py \
  --collector /opt/tmro/tmro_collect --verifier /opt/tmro/analyze_events.py \
  --plan /opt/tmro/pi-plan.example.json --uio /dev/uio0 \
  --out /data/tmro/campaign-001
```

Mỗi trial thực hiện: **HOLD → QUIET → nạp ITCM → đọc lại toàn bộ binary → đặt ENTRY → LAUNCH → chờ READY (boot counter mới) → ARM/IRQ → capture → HOLD → đọc chữ ký DTCM → verify**.

`pi-plan.example.json` có ba trial:

| Kịch bản | Yêu cầu của verifier độc lập |
|---|---|
| `baseline` | 0 ACK, critical interval đóng, chữ ký đúng, không safe/reset |
| `single` | 1 ACK đúng replica/GPR/bit trong critical task, chữ ký đúng, recovery-done sau ACK |
| `double` | 2 ACK, safe-active trước hoặc cùng tick reset-request, GPIO-B bằng 0 khi safe, boot counter tăng, job mới kích riêng và chữ ký cuối đúng |

Lưu ý khi đọc kết quả `double`: chữ ký cuối thuộc **job sau reboot**, không chứng minh job bị ngắt đã hoàn thành.

### 8.2 Thông điệp ứng dụng Linux–TMR (F-8)

```bash
/opt/tmro-ipc/tmro_ipc_client \
  --lab-uio /dev/uio0 --firmware /opt/tmro-ipc/ipc.bin \
  --uio /dev/uio1 --op sum --data 1,2,3,4 --count 10 \
  > /data/tmro/ipc-sum-001.jsonl
```

Khi firmware đã chạy, gửi tiếp (không cần HOLD):

```bash
/opt/tmro-ipc/tmro_ipc_client --uio /dev/uio1 \
  --op echo --data 0x12345678,42 --count 100 > /data/tmro/ipc-echo-001.jsonl
```

Mỗi dòng JSON ghi epoch, sequence, opcode, length, payload và `verified=true`. Lỗi thì exit khác 0 và lý do ra stderr.

### 8.3 Tiêm lỗi hard MSS (F-7, tùy chọn)

- **Thanh ghi GPR/CSR của U54:** `host/mss_debug_inject.py` từ PC qua OpenOCD Tcl RPC (halt, đọc, XOR, ghi, đọc lại có force, resume). Cần OpenOCD đã nối kit và target đúng; phạm vi halt phụ thuộc cấu hình SMP, nên dành một hart riêng cho thử nghiệm, và không chạy collector trên hart đang bị halt.
- **L2 ECC:** `linux/mss_ecc_campaign.py` dùng file injection trong `/sys/kernel/debug/` do driver cache của BSP cung cấp; không tự đoán địa chỉ. Xác định hook và counter đúng trên kernel của board trước.

## 9. Lấy dữ liệu và kiểm tra

Sau khi campaign thoát (manifest chỉ tạo khi kết thúc; không sao chép campaign đang chạy):

```bash
python3 RISCV/polarfire_tmr/host/fetch_results.py \
  --host user@192.168.10.2 --remote /data/tmro/campaign-001 \
  --out results/campaign-001            # thêm --legacy-scp nếu Dropbear cũ
python3 RISCV/polarfire_tmr/host/analyze_events.py \
  results/campaign-001/campaign/trial-0001 --pi --out results/pi-001.json
```

`fetch_results.py` đối chiếu mọi file với `sha256.json` và từ chối file thiếu/thừa/hỏng. Manifest chỉ phát hiện sai lệch do truyền/lưu trữ, không phải chữ ký xác thực.

Cấu trúc đầu ra:

```text
campaign-001/
  plan.json, system.json, campaign.json, sha256.json
  trial-0001.log
  trial-0001/ dut.bin, events.bin, metadata.json, memory.csv, verification.json
```

Đọc kết quả theo hai cờ **tách biệt**:

| Cờ | Ý nghĩa |
|---|---|
| `acquisition_valid` | Thu thập đầy đủ (không overflow FIFO, không timeout, đúng số mutation) |
| `dut_functional_pass` | Chữ ký/kịch bản đúng theo oracle độc lập |

Một DUT cho kết quả sai vẫn có thể là một phép thu thập hợp lệ. Lỗi acquisition mới bắt buộc dừng campaign; `memory.csv` là ảnh DTCM theo majority, không phải ba bản dump riêng.

## 10. Xử lý sự cố

| Triệu chứng | Kiểm tra |
|---|---|
| Không có log trên console | Kênh FTDI, baud 115200, bitstream đã nạp, SD |
| Linux boot nhưng không thấy `tmro-fi` | Overlay/DTB, `insmod`, root DT có symbols `-@` |
| Collector từ chối ID/ABI | Bitstream không đúng revision; build lại và nạp lại |
| MMIO bị treo | FIC3 chưa có clock/reset; kiểm tra HSS và clock `CLK_FIC3` |
| Loader quarantine | Watchdog 65.536 chu kỳ DUT; reset miền lab/fabric (reset DUT không xóa) |
| FIFO overflow/dropped | Trial không hợp lệ; chạy lại, giảm sample period |
| `READY` không đến | Boot counter mới không khớp; kiểm tra firmware nạp đúng và entry |

## 11. Phần nào đã kiểm chứng, phần nào chưa

| Hạng mục | Trạng thái |
|---|---|
| 15 case RTL của lab/IPC/TCM/PI, ở clock mặc định và tỷ lệ clock board (25-11-2026) | PASS (mô phỏng) |
| 10 case qua wrapper `tmro_mss_lab_component` với bộ chia clock thật (25-11-2026) | PASS (mô phỏng RTL) |
| 13 kiểm tra phần mềm, replay acquisition RTL qua campaign/verifier | PASS |
| Collector native, bundle RV64 static, DT overlay | BUILD PASS |
| UIO driver | Build với headers Debian 6.1 amd64; chưa build/chạy với kernel RISC-V của board |
| Place-and-route, timing full-MSS với DUT 12,5 MHz | PASS (độ phủ constraint 99,96%, xem [mục 3.2](#32-file-lap-trinh-a-build-25-11-2026)) |
| File `.job` bản bring-up và bản MSS | Đã xuất; **chưa nạp lên kit** |
| Boot Linux, SCP, campaign trên kit | **Chưa** |
| OpenOCD hard-U54 và L2 ECC debugfs | Công cụ có; **chưa chạy trên kit** |

Dữ liệu mô phỏng cho thấy ví dụ PI single ghi 87 sự kiện và recovery-done sau ACK 1.920 chu kỳ DUT; double ghi hai ACK cách 11 chu kỳ. Đây là kết quả RTL với firmware thật, không phải đo trên board. Tiêm lỗi ở đây là emulation SEU trong fabric, không phải thử nghiệm bức xạ.

Khi bạn chạy trên kit thật, hãy lưu cùng campaign: hash `.job`, phiên bản HSS/kernel/DTB, log console và `hardware-manifest`, để kết quả truy vết được tới đúng bitstream.
