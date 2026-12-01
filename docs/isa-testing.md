# Build và chạy kiểm thử ISA trên terminal

> **V1 (9-11-2026):** Các số liệu dưới đây thuộc profile E203/RV32IMAC lịch sử. Build/simulator hiện mặc định RV32IMC của [TMR-oriented CPU V1](tmro-v1-testing.md). Khi tái tạo profile cũ, build với `--march rv32imac_zicsr_zifencei` và chạy với `--profile e203` (Tcl: `-profile e203`), dùng image đúng profile.


Hướng dẫn này chạy đủ flow **source Assembly → ELF → image ITCM → mô phỏng RTL → waveform → PASS/FAIL** cho 39 test trong `sim/cases.txt`. Xem thêm [mô hình kiểm thử và kiến trúc testbench](testbench-architecture.md).

Các bước mở rộng sau bộ 39 test này được mô tả trong [lộ trình triển khai kiểm thử](test-implementation-plan.md).

Nhóm `cpu` và `arch` đã được bổ sung với flow build và kiểm tra signature riêng; xem [kiểm tra CPU mở rộng và riscv-arch-test](cpu-arch-testing.md). Lệnh mặc định trên trang này vẫn chọn 39 case nhóm `isa`.

## 1. Source nằm ở đâu, lấy từ đâu?

Trong thư mục dự án `RISCV/e203_tmr/e203_tmr/`:

| Đường dẫn | Vai trò |
|---|---|
| `sw/riscv-tests/isa/rv32ui/*.S` | 39 source đầu vào RV32; các wrapper chọn chế độ RV32 |
| `sw/riscv-tests/isa/rv64ui/*.S` | 39 file triển khai dùng chung được các wrapper include |
| `sw/riscv-tests/isa/macros/scalar/test_macros.h` | Macro sinh phép kiểm tra, so sánh và nhánh fail |
| `sw/riscv-tests/env/p/riscv_test.h` | Môi trường E203: startup, trap handler, PASS/FAIL |
| `sw/riscv-tests/env/p/link.ld` | Layout bộ nhớ bắt đầu tại `0x80000000` |
| `sw/isa_tests/build_isa_tests.py` | Build các case ISA và kiểm tra image |
| `sw/riscv-tests/isa-source-manifest.json` | Commit upstream và SHA-256 của 78 file `.S` |
| `sw/riscv-tests/SOURCES.md`, `LICENSE.upstream` | Nguồn gốc, khác biệt với image cũ và giấy phép |

Các file `.S` được lấy nguyên trạng từ [riscv-tests chính thức, commit 3df703cd52d5f0d8224e3c50bf03c6cb70efff98](https://github.com/riscv-software-src/riscv-tests/tree/3df703cd52d5f0d8224e3c50bf03c6cb70efff98/isa). Chúng kết hợp với môi trường và macro E203 vốn có trong checkout. Đây là **source cho bộ build mới**, chưa xác minh là phiên bản đã sinh ra các image cũ trong `sw/images/`. Build không cần tải thêm mã từ Internet.

Ví dụ `rv32ui/add.S` include `../rv64ui/add.S` sau khi đổi macro chế độ sang RV32; tên thư mục `rv64ui` không có nghĩa test đang chạy RV64. Xem source:

```bash
cat sw/riscv-tests/isa/rv32ui/add.S
less sw/riscv-tests/isa/rv64ui/add.S
```

`TEST_RR_OP(3, add, 2, 1, 1)` sinh phép tính `1 + 1`, so sánh với `2`, đặt `gp = 3` để nhận diện tình huống nếu lỗi. Source ADD còn có các tình huống biên, thanh ghi trùng nhau và bypass. 39 chương trình không đồng nghĩa chỉ có 39 phép kiểm tra.

## 2. Chuẩn bị terminal

Các lệnh dưới đây dành cho Bash/Linux, Python 3.9 trở lên và cùng một terminal. Vào thư mục dự án trước mọi lệnh build/mô phỏng:

```bash
cd /home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr
source /home/buildmachine/AMD/2026.1/Vivado/settings64.sh
export LIBRARY_PATH="/usr/lib/x86_64-linux-gnu${LIBRARY_PATH:+:$LIBRARY_PATH}"
export RISCV_PREFIX=/home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-

command -v vivado
printf 'Vivado root: %s\n' "$XILINX_VIVADO"
"${RISCV_PREFIX}gcc" --version
ls -l /usr/lib/x86_64-linux-gnu/crti.o
```

Thay đường dẫn nếu dùng máy khác. Máy hiện tại có Vivado 2026.1 và GCC 13.4.0 trong bộ AMD. `RISCV_PREFIX` cũng có thể chỉ là `riscv64-unknown-elf-` nếu toolchain có trong PATH. Không cần board FPGA hoặc chạy synthesis.

`LIBRARY_PATH` giúp linker của Vivado tìm `crti.o` trên Debian/Ubuntu x86-64. Đây là biến lúc liên kết, khác với `LD_LIBRARY_PATH`. Nếu thiếu file, cần gói phát triển libc phù hợp; trên hệ khác hãy dùng thư mục thực tế chứa file. Các biến export chỉ áp dụng cho terminal hiện tại và tiến trình con.

## 3. Biên dịch 39 test từ source

**Sau bản sửa CSR:** cần build lại image. Startup đã bỏ ghi CSR ECC `0xbfc` không tồn tại; image cũ có thể trap trước thân test khi dùng với RTL mới. Xem [bản sửa CPU và lệnh build FI/SPI](cpu-arch-testing.md#6-sua-rtl-va-chay-lai).

```bash
python3 sw/isa_tests/build_isa_tests.py
```

Chỉ build ADD khi đang sửa một case:

```bash
python3 sw/isa_tests/build_isa_tests.py --only 'rv32ui-p-add'
```

Script đọc nhóm `isa` trong `sim/cases.txt`, xác minh SHA-256 các source upstream rồi thực hiện với từng chương trình:

1. GCC tiền xử lý `.S`, assemble và link thành ELF, kiểm tra `_start = 0x80000000` khớp địa chỉ boot phần cứng.
2. `objdump --disassemble-all` tạo `.dump` để đối chiếu PC và tình huống lỗi.
3. `objcopy -O verilog --change-addresses=-0x80000000` xuất byte hex với offset ITCM; ELF giữ nguyên địa chỉ CPU.
4. `nm` lấy địa chỉ lệnh tại nhãn `write_tohost`, ghi `.tohost`.
5. Kiểm tra định dạng byte và giới hạn dung lượng ITCM từ `rtl/core/config.v`.
6. Ghi manifest công cụ, câu lệnh, checksum môi trường, ELF và image.

Các tùy chọn GCC chính:

| Tùy chọn | Mục đích |
|---|---|
| `-march=rv32imac_zicsr_zifencei -mabi=ilp32` | RV32, ABI 32 bit; cho phép lệnh CSR và `fence.i` với assembler mới |
| `-nostdlib -nostartfiles` | Dùng startup của môi trường test |
| `-mcmodel=medany -mno-relax` | Cấu hình địa chỉ/code generation theo flow E203 |
| `-Wl,--build-id=none` | Không để note build-id chiếm đầu ITCM và đẩy mã `_start` lệch địa chỉ boot |
| `-Dmbadaddr=0x343` | Đổi tên CSR cũ thành số CSR để assembler mới nhận diện; không sửa source dùng chung |
| `-Tsw/riscv-tests/env/p/link.ld` | Đặt chương trình tại `0x80000000` và căn chỉnh section |

Source kiểm tra lệnh I nhưng startup có thể dùng lệnh nén và CSR. Build này không bổ sung bộ kiểm tra M/A/C chuyên biệt.

```bash
ls -lh build/isa/rv32ui-p-add.elf \
  build/isa/images/rv32ui-p-add.riscv.verilog \
  build/isa/images/rv32ui-p-add.dump
head -n 5 build/isa/images/rv32ui-p-add.riscv.verilog
cat build/isa/images/rv32ui-p-add.tohost
cat build/isa/rv32ui-p-add.build.log
python3 -m json.tool build/isa/build-manifest.json | less
```

| Đầu ra | Vị trí |
|---|---|
| ELF | `build/isa/<image>.elf` |
| Câu lệnh và log GCC | `build/isa/<image>.build.log` |
| Byte image, disassembly, địa chỉ kết thúc | `build/isa/images/<image>.riscv.verilog`, `.dump`, `.tohost` |
| Thông tin tái lập build | `build/isa/build-manifest.json` |

Manifest mô tả lần build vừa thực hiện; build với `--only` sẽ ghi manifest cho tập được chọn. Để có manifest đủ 39 case, chạy lại lệnh build không có `--only`. Script dừng nếu source upstream bị thay đổi; khi chủ động sửa test cần quản lý lại provenance/checksum tương ứng.

## 4. Chạy test ADD từ image vừa build

```bash
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -group isa -only 'rv32ui-p-add' \
  -images build/isa/images -dump all
isa_status=$?
printf 'Runner exit status: %s\n' "$isa_status"
```

**Phải giữ `-images build/isa/images` để chạy mã vừa biên dịch.** Nếu bỏ tùy chọn này, runner vẫn dùng image cũ trong `sw/images/`.

| Tham số | Ý nghĩa |
|---|---|
| `-group isa` | Chọn nhóm ISA trong `sim/cases.txt` |
| `-only 'rv32ui-p-add'` | Chỉ chạy ADD; hỗ trợ glob và nhiều tag |
| `-images build/isa/images` | Chọn thư mục image build mới, đồng thời đọc `.tohost` từ đó |
| `-dump all` | Elaborate với debug, ghi đầy đủ waveform WDB |
| `-dump probes` | Chỉ ghi `/tb_top/pw_*`, nhẹ hơn nhưng không đủ mọi tín hiệu ISA |
| `-dump none` | Không ghi waveform, là mặc định |
| `-seed 1` | Seed ghi trong log và tên file; mặc định 1 |
| `-work build/sim/my-run` | Chọn thư mục riêng cho snapshot, summary, log và WDB; mặc định `build/sim` |

Runner đọc `filelist/rtl.f` và `filelist/tb.f`, dùng `xvlog`, `xelab`, rồi chạy `xsim`. Một snapshot được dùng chung cho các case trong cùng lượt. Không chạy hai runner đồng thời với cùng thư mục `-work`: chúng sẽ dùng chung snapshot. Muốn chạy các tập tag độc lập đồng thời, mỗi runner phải có `-work` riêng. Các đường dẫn `build/sim/` bên dưới mô tả giá trị mặc định; khi đổi `-work`, thay chúng bằng thư mục đã chọn.

## 5. Chạy đủ 39 case và dump waveform

Build toàn bộ trước nếu mới chỉ build ADD:

```bash
python3 sw/isa_tests/build_isa_tests.py
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -group isa -images build/isa/images -dump all
isa_status=$?
printf 'Runner exit status: %s\n' "$isa_status"
```

Xem danh sách và số case:

```bash
awk -F'|' '$1 == "isa" {print $2}' sim/cases.txt
awk -F'|' '$1 == "isa" {n++} END {print "ISA cases:", n}' sim/cases.txt
```

Chọn một tập nhỏ để debug:

```bash
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -group isa -images build/isa/images \
  -only 'rv32ui-p-add*' 'rv32ui-p-sub' -dump all
```

Đặt glob trong dấu nháy để Bash không mở rộng nó trước khi Tcl nhận được.

## 6. Đọc kết quả

```bash
ls -lt build/sim/summary_*.txt
cat "$(ls -t build/sim/summary_*.txt | head -n 1)"
isa_add_log="$(ls -t build/sim/logs/rv32ui-p-add_1_*.log | head -n 1)"
grep -nE 'TESTCASE=|TOHOST_PC|TEST_PASS|TEST_FAIL|FI-RESULT|final x3|Time Out|ERROR' \
  "$isa_add_log"
```

Summary có dòng `# images:` để xác nhận thư mục image. Log có `TESTCASE=` và địa chỉ `TOHOST_PC`. PASS yêu cầu log chứa `TEST_PASS` và không có `TEST_FAIL`; exit status khác 0 cần kiểm tra cả lỗi build/elaborate. Timeout hoặc thiếu dấu PASS bị đánh FAIL.

Firmware thành công khi `gp/x3 = 1`. Lỗi theo macro chuẩn mã hóa `x3 = (testnum << 1) | 1`; ví dụ 7 tương ứng tình huống 3. Tra source và disassembly **mới build**:

```bash
sed -n '/<test_3>:/,/<test_4>:/p' build/isa/images/rv32ui-p-add.dump
```

Nếu x3 chưa xác định hoặc CPU treo trước điểm kết thúc, không dùng công thức để đoán testnum. Xem PC, trap và bus trên waveform.

| File | Nội dung |
|---|---|
| `build/sim/summary_<ngày>_<giờ>.txt` | Kết quả từng case và thư mục image |
| `build/sim/logs/<tag>_<seed>_<ngày>.log` | Log XSim |
| `build/sim/waves/<tag>_<seed>_<ngày>.wdb` | Dữ liệu waveform |
| `build/sim/snap_base/xvlog*.log`, `xelab.log` | Log biên dịch RTL/elaborate |

Log/WDB cùng tag, seed và ngày sẽ bị ghi đè khi chạy lại. Sao chép kết quả cần giữ sang thư mục khác trong `build/` trước khi chạy tiếp.

## 7. Mở waveform đã lưu, không chạy lại test

Trên terminal có desktop/display và đã nạp môi trường Vivado:

```bash
isa_wdb="$(ls -t build/sim/waves/rv32ui-p-add_1_*.wdb | head -n 1)"
vivado -mode gui -source scripts/vivado/open_isa_wave.tcl \
  -tclargs "$isa_wdb"
```

Script dùng `open_wave_database` và thêm các nhóm tín hiệu qua `wave_debug.tcl`; nó không build hoặc chạy lại mô phỏng. Trong GUI:

1. Chọn cửa sổ **Waveform** và **Zoom Fit** để thấy toàn bộ thời gian đã ghi.
2. Mở nhóm **ISA result / completion (core 0)**: theo dõi `pc`, `tohost_pc`, `pc_vld`, `x3` và `pc_write_to_host_cnt`.
3. Mở **Clock / reset** và **Cores (PC, MIE)**: đối chiếu reset, clock CPU và PC của ba core.
4. Đến vùng cuối test: PC lặp qua `write_tohost`, `x3 = 1`, bộ đếm kết thúc đạt 8. Địa chỉ cụ thể xem trong `.tohost`.
5. Khi cần phân tích một lệnh, tìm địa chỉ `test_N` trong `.dump`, đặt cursor tại PC tương ứng rồi phóng to vài chu kỳ CPU. Dùng **Objects → Add to Wave Window** để thêm tín hiệu đã được ghi; đặt radix hexadecimal cho PC/dữ liệu.
6. Xem nhóm ITCM/DTCM bus để đối chiếu `valid`, `ready`, địa chỉ và dữ liệu; giao dịch được nhận khi `valid && ready` tại cạnh clock của miền tương ứng.

Nhóm có các probe HMR/PLIC phục vụ FI, không phải tất cả tín hiệu đều thay đổi trong ISA test. Các giá trị X ở giai đoạn reset cần đối chiếu thời điểm reset và báo cáo cuối; không tự coi mọi X đầu mô phỏng là lỗi ISA.

Nếu SSH không có display, hãy mở WDB trong phiên desktop/remote desktop có Vivado. File **WDB** chứa lịch sử tín hiệu; **WCFG** chỉ lưu bố cục nhóm/radix/hiển thị, không thay thế WDB. Có thể lưu bố cục qua GUI để dùng lại. Những tín hiệu không được dump từ đầu không thể khôi phục chỉ bằng việc thêm vào cửa sổ.

## 8. Chạy lại trong XSim GUI

```bash
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -gui 'rv32ui-p-add' -images build/isa/images -dump all
```

Khác với mở WDB, lệnh này build snapshot GUI và chạy mô phỏng mới. Nhánh GUI dùng script nhóm tín hiệu và không sinh summary batch. Để có WDB lưu và kết quả regression tái lập, ưu tiên chạy batch `-dump all` rồi mở file theo mục 7.

## 9. Chẩn đoán thường gặp

| Hiện tượng | Kiểm tra |
|---|---|
| Không tìm thấy GCC/objcopy | `RISCV_PREFIX` và quyền thực thi toolchain |
| GCC báo lỗi | `build/isa/<image>.build.log`; kiểm tra hỗ trợ RV32 và `--march` |
| `_start must match hardware boot address` | Kiểm tra linker script, GNU build-id và section đứng trước `.text.init`; ELF entry không tự thay reset vector phần cứng |
| Source checksum mismatch | Source đã thay đổi so với commit; review và cập nhật provenance có chủ đích |
| `cannot find crti.o` | Export `LIBRARY_PATH` như mục 2, sau khi xác nhận file có trên máy |
| `run_sim: missing image` | Build đủ case được chọn, kiểm tra `-images` |
| `xelab failed` | Đọc `build/sim/snap_base/xelab.log`, chưa phải lỗi chạy ISA |
| Test build mới bị timeout | Kiểm tra `.tohost`, offset image, PC/trap; không dùng cố định `0x80000086` |
| GUI không mở trên SSH | Dùng phiên có display; batch/WDB không cần GUI |
| Không tìm thấy tín hiệu khi mở WDB | Kiểm tra đã dùng `-dump all`; chọn đúng WDB của lần chạy |

## 10. Kết quả kiểm chứng

Kiểm chứng ngày **2026-11-04**, Vivado/XSim **2026.1**, GCC **13.4.0**, seed **1**, image build lại từ source đã pin:

| Kiểm tra | Kết quả |
|---|---|
| Build firmware, kiểm tra entry point, byte image và `.tohost` | 39/39 thành công |
| Regression RTL trên image mới với `-dump all` | **39 PASS, 0 FAIL** |
| Bốn nhóm chạy với `-work` độc lập | Tất cả exit status 0 |
| WDB được tạo | 39 file, tổng khoảng 9,79 GiB |
| Mở WDB ADD bằng `open_isa_wave.tcl` ở chế độ batch | Thành công, tạo được các nhóm tín hiệu; không chạy lại mô phỏng |
| Thư mục image mới bị thiếu | Runner báo lỗi trước compile RTL, không fallback sang image cũ |
| MkDocs | Build `--strict` thành công |

Lượt kiểm chứng chia 39 tag thành bốn nhóm để chạy đồng thời, mỗi nhóm có thư mục riêng. Kết quả và WDB đã có trên máy:

```bash
cat build/isa-regression/validation-summary.txt
python3 -m json.tool build/isa-regression/validation.json | less
find build/isa-regression -name '*.wdb' -type f
```

`validation.json` ghi kết quả, đường dẫn log/WDB và kích thước của từng file. Summary gốc của runner nằm trong `build/isa-regression/group-{0,1,2,3}/summary_*.txt`; mỗi summary ghi rõ `# images:` trỏ đến `build/isa/images`. Các nhóm được chọn bằng `-only` và cách ly bằng `-work`, dùng cùng runner với lệnh tuần tự ở mục 5.

Mở trực tiếp waveform ADD đã kiểm chứng, trong terminal có display:

```bash
vivado -mode gui -source scripts/vivado/open_isa_wave.tcl \
  -tclargs build/isa-regression/group-0/waves/rv32ui-p-add_1_20261104.wdb
```

Kiểm tra mở database được thực hiện ở chế độ batch; thao tác tương tác với cửa sổ GUI cần thực hiện trong phiên desktop của người dùng. Artifact sinh ra nằm trong `build/`; không đưa ELF/WDB/log vào source control.

Trong quá trình tích hợp, toolchain ban đầu chèn `.note.gnu.build-id` làm `_start` lệch sang `0x80000040`. Flow cuối đã tắt build-id và kiểm tra entry point bắt buộc trước khi xuất image. Kết quả **39/39 PASS** ở trên là của image đã sửa và build lại đầy đủ, không phải lượt chạy thử bị dừng trước đó.
