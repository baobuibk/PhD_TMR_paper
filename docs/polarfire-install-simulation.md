# PolarFire SoC: cài đặt, bổ sung IP và mô phỏng

Trang này hướng dẫn chuẩn bị môi trường Libero/Questa, tải IP vendor, tạo project MSS và chạy các test của CPU TMR. Đích phần cứng là **PolarFire SoC Discovery Kit — MPFS095T-1FCSG325E**: ba CPU RV32 nằm trong fabric; hard U54 của MSS chạy Linux để điều khiển thí nghiệm và lưu dữ liệu.

Có thể chạy các test RTL và tổng hợp block lab trước khi có đủ IP của reference MSS. Tạo project MSS thật cần thêm các gói IP vendor trong vault. Tham khảo [kiến trúc và giao thức thu thập](mss-fault-injection.md) cùng [flow PolarFire tổng quát](polarfire-port.md).

## 1. Chuẩn bị môi trường

| Thành phần | Mục đích |
|---|---|
| Libero SoC **2026.1**, gồm Synplify Pro | Tạo project, tổng hợp RTL và tích hợp SmartDesign |
| Questa Microchip Edition trong bộ cài hiện tại | Mô phỏng testbench SystemVerilog |
| License Libero/Synplify/Questa hợp lệ | Cho phép chạy các công cụ tương ứng |
| Python 3 và Git | Chạy script và lấy đúng reference commit |
| GNU RISC-V bare-metal toolchain | Chỉ cần khi rebuild firmware RV32 |
| GCC native | Build collector trên host để kiểm tra phần mềm |
| Toolchain Linux RV64, kernel build tree và `dtc` | Cần thêm khi triển khai collector/UIO trên MSS Linux |

Bộ cài trên server hiện ở `/home/buildmachine/Microchip/Libero_SoC_2026.1/`. Khi cài ở máy khác, chọn đủ các thành phần công cụ bên trên và dùng license dành cho máy/license server đó. Vault IP là phần bổ sung riêng; chỉ cài Libero không đồng nghĩa mọi core trong reference đã có sẵn.

Các lệnh phần cứng dưới đây chạy từ thư mục port:

```bash
cd /home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/polarfire_tmr
export LIBERO_HOME=/home/buildmachine/Microchip/Libero_SoC_2026.1/Libero_SoC
```

Các script có giá trị mặc định `LIBERO_HOME` như trên. Chúng giữ các biến license đã cấu hình; nếu chưa có thì dùng `1702@localhost`, kể cả `SALT_LICENSE_SERVER` cho Questa. Máy khác phải thay địa chỉ license server cho phù hợp. Nếu cần giữ cấu hình qua mỗi lần login, đặt các biến môi trường đã kiểm tra vào `~/.bashrc`; không ghi đè cấu hình license đang dùng.

`common.py` áp dụng workaround thư viện C++ và Qt offscreen trong tiến trình con của công cụ trên server này. Không cần đặt `LD_PRELOAD` toàn hệ thống. Libero vẫn cảnh báo host Debian chưa được vendor hỗ trợ; các kết quả batch đã chạy không chứng minh GUI, USB programming hay toàn bộ môi trường board đã được xác nhận.

## 2. Tải và import IP vào vault

### Tải gói offline

Trên máy có Internet, truy cập các index chính thức:

- [DirectCore](https://www.microchip-ip.com/cwps/download_index/DirectCore).
- [SgCore](https://www.microchip-ip.com/cwps/download_index/SgCore).

Tìm **tên core và phiên bản** trong bảng ở phần 3 rồi tải file `.cpz`. Giữ nguyên file để import; không chỉ đổi tên hay giải nén vào thư mục source RTL. Với nhiều core, có thể dùng MegaVault để bổ sung một tập IP lớn, sau đó kiểm tra lại các phiên bản cụ thể mà reference yêu cầu. Xem [hướng dẫn MegaVault của Microchip](https://onlinedocs.microchip.com/oxy/GUID-AFCB5DCC-964F-4BE7-AA46-C756FA87ED7B-en-US-21/GUID-81018F02-8302-4611-903F-7967206C7EB6.html).

Thư mục nhận gói trên server đã được chuẩn bị:

```bash
# Chạy trên PC chứa các file .cpz; thay SERVER_IP bằng địa chỉ server.
scp ./*.cpz buildmachine@SERVER_IP:/home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/polarfire_tmr/build/vendor-ip/incoming/
```

Thư mục `incoming` chỉ chứa file nhận, **chưa phải vault đã cài IP**. Các file trong `build/` là dữ liệu cục bộ, không đưa vào mã nguồn của paper.

### Import bằng Libero GUI

Theo [hướng dẫn import core của Microchip](https://support.microchip.com/s/article/How-to-Add-User-Defined-Cores-and-Microchip-IP-Cores-to-the-Libero-SoC-Catalog): mở **View → Catalog**, chọn **Options → Add Core to Vault**, rồi chọn file `.cpz` và vault đích. Sau khi import, kiểm tra core/version đã xuất hiện trong Catalog. Tên menu có thể hiện là `Option` hoặc biểu tượng settings tùy phiên bản GUI.

Vault người dùng đang có trên server nằm tại `/home/buildmachine/microchip/common/vault/`; kiểm tra vault đang được Libero chọn trước khi import. Nếu import ở một user hoặc vault khác, tiến trình build có thể vẫn báo thiếu core. Một core xuất hiện trong Catalog cũng chưa chứng minh mọi dependency hay yêu cầu license của nó đã được thỏa mãn.

### Import không dùng GUI bằng batch Tcl

Libero 2026.1 trên server hỗ trợ `import_core -core /absolute/path/core.cpz`. Script `scripts/import_vendor_ip.tcl` import lần lượt các file `.cpz` trong `build/vendor-ip/incoming/` vào vault đang cấu hình cho user chạy Libero. Không cần mở project hay program FPGA để gọi script này.

```bash
# Chạy từ RISCV/polarfire_tmr/.
mkdir -p build/vendor-ip
"$LIBERO_HOME/Designer/bin/libero" \
  SCRIPT:"$PWD/scripts/import_vendor_ip.tcl" \
  > build/vendor-ip/import.log 2>&1
```

Nếu shell chưa có `LIBERO_HOME`, đặt biến theo phần 1 hoặc dùng đường dẫn tuyệt đối đến executable. Trên server, khi chạy trực tiếp có thể cần môi trường tương thích như `common.py`; lệnh dưới dùng chính môi trường của các runner đã kiểm chứng:

```bash
python3 - <<'PYTHON'
from pathlib import Path
import subprocess, sys
sys.path.insert(0, 'scripts')
from common import tool_home, environment
script = Path('scripts/import_vendor_ip.tcl').resolve()
log = Path('build/vendor-ip/import.log')
log.parent.mkdir(parents=True, exist_ok=True)
with log.open('w') as stream:
    result = subprocess.run(
        [tool_home() / 'Designer/bin/libero', 'SCRIPT:' + str(script)],
        env=environment(), stdout=stream, stderr=subprocess.STDOUT)
raise SystemExit(result.returncode)
PYTHON
```

Đổi thư mục gói bằng biến `TMRO_IP_DIR` nếu cần. Kiểm tra `IMPORT_IP_SUMMARY` và marker `IMPORT_IP_PASS` trong log; script báo lỗi nếu một gói import thất bại. Import thành công chưa chứng minh bộ dependency đầy đủ hoặc version tương thích. Không có lệnh `set_vault_location` trong phiên Libero đã probe; script dùng vault hiện hành, không giả định có thể đổi vault bằng lệnh đó.

Các module HDL của dự án như `tmro_fi_lab` và `tmro_apb_router` được tạo bằng script HDL/SmartDesign, không import qua chức năng dành cho gói IP Microchip.

## 3. Danh sách 33 IP của reference design

Nguồn danh sách là các lệnh `download_core` trong [reference Discovery Kit](https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design/blob/f09b6e0d545c69406dd1e3b4582c3827d6d79efd/MPFS_DISCOVERY_KIT_REFERENCE_DESIGN.tcl), commit **`f09b6e0d545c69406dd1e3b4582c3827d6d79efd`**.

Bảng này giữ nguyên thứ tự, chữ hoa/thường, version và repository trong script. Đây là **danh sách tải của toàn reference**, chưa phải danh sách dependency tối thiểu sau khi loại các cấu hình không dùng. Các mục Mi-V, PCIe, DSP hoặc DDR3 không có nghĩa CPU TMR của ta sử dụng hết những chức năng đó. Hard MSS không phải soft core `MIV_RV32`.

- Version cụ thể: tải đúng version đó, không tự thay bằng bản mới nhất.
- `*`: reference không khóa version. Chọn bản tương thích Libero 2026.1, rồi ghi lại version thực tế khi tích hợp thành công; chưa có bộ version wildcard đã được xác nhận đầy đủ trên server.
- `DC` và `SG` là repository **DirectCore** và **SgCore**, độc lập với cột Library. Ví dụ `CORESPI` thuộc Library `DirectCore` nhưng script tải từ repository `SgCore`; bảng giữ nguyên thông tin này để đối chiếu.

Tải [danh sách TSV](data/mss-lab/mss-ip-requirements.tsv). Bản nguồn trong repository là `RISCV/polarfire_tmr/filelist/mss_ip_requirements.tsv`.

| # | Vendor | Library | Core | Version | Repo |
|---|---|---|---|---|---|
| 1 | Actel | SgCore | `PF_OSC` | `*` | SG |
| 2 | Actel | SgCore | `PF_CCC` | `*` | SG |
| 3 | Actel | DirectCore | `CORERESET_PF` | `*` | DC |
| 4 | Microsemi | SgCore | `PFSOC_INIT_MONITOR` | `*` | SG |
| 5 | Actel | DirectCore | `COREAXI4INTERCONNECT` | `2.9.100` | DC |
| 6 | Actel | SgCore | `PF_CLK_DIV` | `*` | SG |
| 7 | Actel | SgCore | `PF_DRI` | `*` | SG |
| 8 | Actel | SgCore | `PF_NGMUX` | `*` | SG |
| 9 | Actel | SgCore | `PF_PCIE` | `*` | SG |
| 10 | Actel | SgCore | `PF_TX_PLL` | `*` | SG |
| 11 | Actel | SgCore | `PF_XCVR_REF_CLK` | `*` | SG |
| 12 | Actel | DirectCore | `CoreAPB3` | `4.2.100` | DC |
| 13 | Actel | DirectCore | `COREAXI4DMACONTROLLER` | `2.2.107` | DC |
| 14 | Actel | DirectCore | `CoreGPIO` | `3.2.102` | DC |
| 15 | Actel | SystemBuilder | `PF_SRAM_AHBL_AXI` | `*` | SG |
| 16 | Actel | Simulation | `CLK_GEN` | `*` | SG |
| 17 | Actel | Simulation | `RESET_GEN` | `*` | SG |
| 18 | Actel | DirectCore | `corepwm` | `4.5.100` | DC |
| 19 | Actel | DirectCore | `COREI2C` | `7.2.101` | DC |
| 20 | Actel | DirectCore | `CoreUARTapb` | `5.7.100` | DC |
| 21 | Actel | DirectCore | `CoreTimer` | `2.0.103` | DC |
| 22 | Actel | DirectCore | `COREJTAGDEBUG` | `4.0.100` | DC |
| 23 | Actel | DirectCore | `COREAXITOAHBL` | `3.6.101` | DC |
| 24 | Actel | DirectCore | `COREAHBTOAPB3` | `3.2.101` | DC |
| 25 | Actel | DirectCore | `CoreAHBLite` | `6.1.101` | DC |
| 26 | Microsemi | MiV | `MIV_RV32` | `3.1.200` | DC |
| 27 | Actel | SystemBuilder | `MIV_ESS` | `2.0.200` | SG |
| 28 | Actel | SystemBuilder | `PF_DDR3` | `2.4.124` | SG |
| 29 | Actel | DirectCore | `CORESPI` | `5.2.104` | SG |
| 30 | Actel | DirectCore | `COREUART` | `5.7.100` | DC |
| 31 | Actel | DirectCore | `COREFFT` | `8.1.100` | DC |
| 32 | Actel | DirectCore | `COREFIR_PF` | `3.0.121` | DC |
| 33 | Microchip | MiV | `MIV_IHC` | `2.0.100` | DC |

Lỗi đã gặp là download `PF_OSC` không thành công và sau đó không tìm được `CORERESET_PF` trong vault. Đây là các điểm chặn đã quan sát, không phải kết luận chỉ còn thiếu đúng hai core: nhóm lệnh tải của reference dừng khi gặp lỗi đầu tiên.

## 4. Chạy mô phỏng RTL trước khi có đầy đủ IP MSS

Các test dưới đây mô phỏng APB master, controller FI và CPU TMR trong Questa; không boot Linux và không thay thế mô phỏng/bring-up của hard MSS. `run_lab_tests.py` tự bật `FPGA_SOURCE` và `TMRO_BOARD_FI`.

Mỗi lần chạy dùng thư mục output mới. Đoạn lệnh sau tạo một prefix riêng để không ghi đè các kết quả trước:

```bash
lab_run="build/tutorial-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$lab_run"

python3 scripts/run_lab_tests.py --top tb_rf_lab --work "$lab_run/rf"
python3 scripts/run_lab_tests.py --top tb_lab --work "$lab_run/apb"
python3 scripts/run_lab_tests.py --top tb_apb_router --work "$lab_run/router"
python3 scripts/run_lab_tests.py --top tb_lab_soc --work "$lab_run/soc"
```

| Test top | Kiểm tra |
|---|---|
| `tb_rf_lab` | Mutation vào RF đang giữ giá trị, trùng write-back, x0 và điều kiện reset |
| `tb_lab` | APB khác clock, FIFO, hai slot, timeout trigger/ACK, abort, khóa descriptor khi busy, overflow |
| `tb_apb_router` | Biên cửa sổ lab và chuyển tiếp các địa chỉ APB của reference |
| `tb_lab_soc` | APB nạp/đọc ITCM/DTCM, CPU chạy firmware, hai lỗi và log tồn tại qua fail-safe/reset |

### Critical task PI: một và hai lỗi

Chuyển image byte-addressed có sẵn thành binary để loader Linux sử dụng và word hex cho testbench:

```bash
python3 scripts/prepare_lab_image.py \
  --input ../e203_tmr/e203_tmr/sw/images/critical-control.riscv.verilog \
  --out "$lab_run/critical-control.bin" \
  --hex "$lab_run/critical-control.hex"

python3 scripts/run_lab_tests.py --top tb_lab_pi \
  --image "$lab_run/critical-control.hex" --work "$lab_run/pi-single"
python3 scripts/run_lab_tests.py --top tb_lab_pi \
  --image "$lab_run/critical-control.hex" --double --work "$lab_run/pi-double"
```

Một lỗi: test kiểm tra 32 kết quả PI, CSR echo và checksum độc lập. Hai lỗi: test quan sát fail-safe/reset, đợi reboot/ready rồi kích một **job mới** và kiểm tra lại chữ ký. Job sau reboot hoàn thành không có nghĩa job bị gián đoạn đã hoàn thành.

Đây là firmware điều khiển chạy trên RTL thật trong mô phỏng; APB master vẫn là testbench. Chi tiết marker critical/ready, reset vector ITCM và giới hạn phép tiêm RF nằm trong [trang kiến trúc lab](mss-fault-injection.md).

### Kiểm tra phần mềm xử lý dữ liệu

```bash
gcc -O2 -Wall -Wextra -Werror -std=c11 linux/tmro_collect.c \
  -o "$lab_run/tmro_collect-native"
TMRO_RTL_EVENTS="$lab_run/soc/events.hex" \
TMRO_COLLECTOR="$PWD/$lab_run/tmro_collect-native" \
  python3 -m unittest discover -s tests -v
```

Các kiểm tra dùng event do RTL tạo, kiểm tra lỗi dữ liệu/ACK/hash, oracle PI và hành vi collector khi ABI sai. Đây không phải kết quả thu thập trên board.

### Đọc kết quả

Mỗi thư mục case có `compile.log`, `simulation.log` và `results.json`; các top có ghi sự kiện tạo thêm `events.hex`. Một case đạt khi command trả về 0, `results.json` ghi `passed: true`, log có `TEST_PASS` và không có `TEST_FAIL`. `events.hex` là record sự kiện, không phải waveform liên tục của mọi tín hiệu.

Các regression ISA/FI/benchmark của baseline dùng `run_questa.py` hoặc `run_suite.py`; xem [hướng dẫn PolarFire](polarfire-port.md). Khi chạy profile IMC, dùng bộ firmware rebuild đúng profile. Fixture `cpu-csr-id` cũ trong `build/tmro-v1/images` còn kỳ vọng bit A của `misa`, từng gây FAIL do không khớp profile.

## 5. Tổng hợp block lab và kiểm tra API SmartDesign

Hai lệnh sau cũng dùng output mới; không cần lấy đủ IP của reference MSS để chạy các kiểm tra độc lập này:

```bash
python3 scripts/build_libero.py --top lab --work "$lab_run/synthesis"
python3 scripts/test_mss_overlay.py --work "$lab_run/overlay-api"
```

Flow tổng hợp lab dùng **block project**, vì APB là tín hiệu nội bộ khi ghép với MSS. Flow này không cấp chân I/O vật lý cho toàn bus APB. Script kiểm tra netlist có ba core, ba nhóm SRAM, sáu TCM controller và ba bank supervisor.

Test overlay dùng interface vendor giả lập và chạy script SmartDesign thật. `overlay-result.json` ghi `vendor_interfaces_stubbed: true`; PASS ở đây xác nhận Tcl/HDL-core và kết nối interface, chưa xác nhận các IP MSS/DDR/Ethernet thật.

## 6. Tạo reference MSS thật sau khi cài IP

Lấy reference đúng commit và giữ checkout sạch. Nếu thư mục clone đã tồn tại, kiểm tra revision/trạng thái thay vì clone đè lên nó.

```bash
git clone https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design.git \
  build/discovery-reference
git -C build/discovery-reference checkout f09b6e0d545c69406dd1e3b4582c3827d6d79efd

python3 scripts/prepare_mss.py --reference build/discovery-reference \
  --work "$lab_run/mss-reference" --generate
```

Script tạo MSS `.cxz`, project vendor và ghép lab tại FIC3 APB `0x40010000–0x40010FFF`. Các địa chỉ khác được chuyển về ngoại vi reference. Bước này tạo project, **không tự chạy place-and-route, tạo bitstream hay program kit**.

Kiểm tra `generation.log`, `generation-result.json` và `provenance.json`. Chỉ ghi nhận generate thành công khi script trả về 0 và có marker `TMRO_MSS_GENERATION_PASS`. Nếu thiếu core/version, bổ sung vào đúng vault rồi chạy lại với một `--work` mới; giữ log lỗi cũ để truy vết.

Sau khi generate được reference thật, còn phải kiểm tra constraints/clock/reset và implementation của toàn hệ thống. HSS, U-Boot, Linux BSP, DTB và module UIO phải tương ứng cấu hình board. Hướng dẫn build collector, driver, filesystem và SCP nằm tại `RISCV/polarfire_tmr/linux/README.md`, được tóm tắt trong [trang MSS Linux](mss-fault-injection.md#chay-va-lay-du-lieu).

## 7. Trạng thái đã kiểm chứng

Bảng dưới phản ánh bằng chứng đã lưu của đợt hiện thực lab ngày 11-11-2026; việc thêm trang hướng dẫn này không chạy lại mô phỏng hay cập nhật số đo phần cứng.

| Bước | Trạng thái |
|---|---|
| Sáu test RTL RF/APB/router/SoC/PI single/PI double | PASS |
| Tám kiểm tra phần mềm, ba regression đối chứng | PASS |
| Tổng hợp block lab và kiểm tra netlist TMR | PASS |
| SmartDesign với interface vendor giả lập | PASS |
| Tạo MSS `.cxz` | Đã chạy được |
| Generate toàn reference MSS với IP vendor thật | Còn bị chặn bởi IP chưa có trong vault/download thất bại |
| Bitstream toàn hệ thống, timing signoff, boot Linux và SCP trên kit | Chưa được xác nhận |

Bằng chứng và hash nguồn nằm trong [validation.json](data/mss-lab/validation.json). Kết quả mô phỏng và tổng hợp block không phải phép thử bức xạ hay chứng nhận chạy ổn định trên kit.

## 8. Chạy hệ thống tích hợp với IP thật sau import — 14-11-2026

Log import của user ghi **34 gói thành công, 0 lỗi**, bao gồm cả `PF_CLK_DIV` đúng tên. Tuy nhiên, lượt generate đầu bằng vault các gói CPZ riêng dừng ở `PF_CCC` với `Incompatible Family Configuration`. Thử pin riêng version 2.2.220 cũng chưa giải quyết được. Khi chọn bộ **MegaVault 2026.1 đầy đủ**, cùng cấu hình PLL và version 2.2.222 đã qua validate/generate. Vì vậy, chỉ đếm đủ tên core trong vault chưa đủ để kết luận môi trường SgCore đã sẵn sàng.

MegaVault được lấy từ [archive chính thức của Microchip](https://ww1.microchip.com/downloads/aemdocuments/documents/fpga-direct/liberosoc/2026.1/90-main/linux/MegaVault/2026.1.0.17megavault.7z), đối chiếu [checksum archive](https://ww1.microchip.com/downloads/aemdocuments/documents/fpga-direct/liberosoc/2026.1/90-main/linux/MegaVault/2026.1.0.17megavault.7z.sha1) và kiểm tra CRC khi giải nén. SHA-1 archive: `305c72f22376bf3321f5fc8ceb079753145d996b`. Bộ này được giải nén riêng trong `build/vendor-ip/megavault-2026.1/`, không chuyển vault mặc định của user sang vị trí khác.

Generator `COREAXI4DMACONTROLLER:2.2.107` là executable **i386 32-bit**. Trên server Debian, nó cần GTK2/X11, zlib và các thư viện 32-bit; `libpng12.so.0` 32-bit được lấy từ bộ Libero đã cài. Runtime Debian được giải nén vào `build/vendor-ip/runtime-i386/root/`; danh sách 147 gói và hash lưu trong `build/vendor-ip/runtime-i386/provenance.json`. Đây là runtime **trên máy build**, không phải thư viện cho CPU RV32 hay Linux U54.

Generator legacy còn cần một X display. Lượt chạy này dùng Xvfb riêng, không mở cửa sổ trên desktop. Nếu dùng lại cache trên server, khởi động một display chưa sử dụng trước khi chạy flow. Ví dụ `:201` chỉ dùng khi display này còn trống:

```bash
# Chạy từ RISCV/polarfire_tmr/.
runtime="$PWD/build/vendor-ip/runtime-i386/root"
vault="$PWD/build/vendor-ip/megavault-2026.1/extracted/MegaVault/Libero_SoC_v2026.1_MegaVault"

LD_LIBRARY_PATH="$runtime/usr/lib/i386-linux-gnu:$runtime/lib/i386-linux-gnu" \
  PATH="$runtime/usr/bin:$PATH" \
  "$runtime/usr/bin/Xvfb" :201 -screen 0 1024x768x24 -nolisten tcp \
  > build/vendor-ip/runtime-i386/xvfb.log 2>&1 &
```

Sau khi Xvfb hoạt động, chạy trong cùng shell với một thư mục output mới:

```bash
DISPLAY=:201 python3 scripts/prepare_mss.py \
  --reference build/discovery-reference \
  --work build/mss-real-ip-new \
  --offline --vault "$vault" --pf-ccc-version 2.2.222 \
  --legacy-runtime "$runtime" --synthesize
```

`build/discovery-reference` phải ở đúng pinned commit của phần 6. Trên server, lượt kiểm chứng dùng checkout sạch `build/mss-reference-01` tại cùng commit. Cache MegaVault/runtime nằm trong `build/`, không có sẵn khi clone repository sang máy mới.

Các tùy chọn mới của runner:

| Tùy chọn | Ý nghĩa |
|---|---|
| `--offline` | Bỏ nhóm download của reference; dùng các core trong vault đã chuẩn bị |
| `--vault PATH` | Đặt `MSCC_IDE_VAULT_LOCATION` cho tiến trình Libero của lượt build này |
| `--pf-ccc-version VERSION` | Khóa version PLL thay vì để wildcard chọn ngầm |
| `--legacy-runtime PATH` | Bổ sung đường dẫn thư viện i386 cho generator legacy trong tiến trình con |
| `--synthesize` | Generate reference + lab, derive lại constraints rồi chạy tổng hợp toàn hệ thống |

Flow đã bổ sung refresh hierarchy sau khi ghép SmartDesign và derive lại SDC cho top-level cuối. Các define `FPGA_SOURCE`, `POLARFIRE`, `TMRO_BOARD_FI` được đưa vào source staging để frontend HDL/SDC và Synplify dùng cùng cấu hình FPGA. Việc kiểm tra SDC vẫn được giữ bật.

Kết quả được lưu trong `generation.log`, `generation-result.json` và `provenance.json`. JSON tách `generation_passed` khỏi `synthesis_passed`; không dùng marker generate để suy ra tổng hợp đã thành công. Sau khi runner kết thúc, tạo báo cáo kiểm tra netlist:

```bash
python3 scripts/report_mss_build.py --work build/mss-real-ip-new \
  --vault-provenance build/vendor-ip/megavault-2026.1/provenance.json \
  --out build/mss-real-ip-new/audit.json
```

Báo cáo chỉ đánh dấu PASS khi tổng hợp hoàn tất, netlist giữ đúng cấu trúc TMR và có instance hard MSS. Đây là kiểm tra cấu trúc sau synthesis; vẫn cần place-and-route, timing signoff và chạy Linux/thu thập dữ liệu trên board. Các cảnh báo AXI address-space/ID-width có trong reference phải được xem xét trước bring-up.

### Kết quả synthesis toàn hệ thống

Lượt `build/mss-imported-04/` đã generate reference với **16 instance IP được configurator tạo/cấu hình**, tổng hợp bằng Synplify và kiểm tra netlist **PASS**. Đây là số instance được log cấu hình, khác với 34 package đã import vào vault. Top là `MPFS_DISCOVERY_KIT`, thiết bị `MPFS095T-1FCSG325E`, có hard primitive `MSS` thật.

| Kiểm tra/cấu trúc | Kết quả |
|---|---|
| Synplify mapping | `Mapper successful!`; lượt tiếp tục dùng lại database các compile point |
| Ba soft CPU replica | Đủ core0, core1, core2 |
| SRAM TMR | Ba nhóm riêng, mỗi nhóm 64 RAM1K20 |
| TCM controller | Sáu instance ITCM/DTCM |
| Supervisor | Ba bank, mỗi bank 138 bit lưu trữ |
| Libero tiếp tục sau ngắt | `Synthesis completed`, native netlist compile hoàn tất, `Tool successfully run`, save/close project |
| Tổng tài nguyên toàn hệ thống sau mapping | 67.758 LUT; 25.724 SLE; 215 RAM1K20; 148 RAM64x12 |

Tài nguyên trên bao gồm reference MSS/peripheral và lab có instrumentation; không phải diện tích riêng CPU, không dùng để tính overhead so với baseline fabric-only. Đây là số trước phần logic interface RAM bổ sung ở P&R; các con số “after P&R” trong báo cáo mapper chỉ là ước tính, chưa phải kết quả implementation.

Orchestration Python/Libero ban đầu bị ngắt trong lúc synthesis; tiến trình Synplify còn chạy và hoàn tất. Vì vậy lượt này **không có `generation-result.json` gốc hoàn tất**. Lệnh COMPILE riêng được chấp nhận nhưng trạng thái flow vẫn là chưa chạy; vì vậy tiếp tục bằng SYNTHESIZE để Libero ghi nhận kết quả. Báo cáo phục hồi dựa trên log generate, `Mapper successful!`, netlist và marker sau SYNTHESIZE/save trong `resume-synthesis.log`; giữ `exit_code: null` cùng `original_orchestration_interrupted: true`, không gán mã thoát thành công cho runner đã bị ngắt. Có thể tạo lại audit của chính lượt này bằng:

```bash
python3 scripts/report_mss_build.py --work build/mss-imported-04 \
  --resume-synthesis-log build/mss-imported-04/resume-synthesis.log \
  --vault-provenance build/vendor-ip/megavault-2026.1/provenance.json \
  --out build/mss-imported-04/audit.json
```

[Báo cáo kiểm chứng và hash artifact](data/mss-lab/mss-system-synthesis.json) lưu riêng với campaign mô phỏng ngày 11-11. Chưa thực hiện place-and-route, timing signoff, tạo bitstream hay chạy Linux/fault injection/SCP trên board. Cảnh báo reference về AXI address-space/ID-width và reset output chưa nối vẫn được giữ trong audit để rà soát trước bring-up.
