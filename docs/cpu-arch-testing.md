# Kiểm thử CPU và riscv-arch-test

> **V1 (9-11-2026):** Các số liệu dưới đây thuộc profile E203/RV32IMAC lịch sử. Build/simulator hiện mặc định RV32IMC của [TMR-oriented CPU V1](tmro-v1-testing.md). Khi tái tạo profile cũ, build với `--march rv32imac_zicsr_zifencei` và chạy với `--profile e203` (Tcl: `-profile e203`), dùng image đúng profile.


Thực hiện các lệnh dưới đây từ `RISCV/e203_tmr/e203_tmr/`. Flow chạy chương trình trên toàn SoC E203 TMR bằng XSim, có kiểm tra kết quả và lưu waveform. Xem thêm [flow ISA](isa-testing.md) và [kiến trúc testbench](testbench-architecture.md).

## 1. Phạm vi và nguồn chương trình

| Nhóm | Số case | Nội dung |
|---|---:|---|
| `isa` | 39 | RV32UI baseline từ riscv-tests |
| `cpu` | 29 | 8 RV32M, 10 RV32A, 1 RV32C từ riscv-tests; 10 test CPU cục bộ |
| `arch` | 68 | 30 I, 8 M, 27 C, 1 Zifencei, 2 exception machine mode |

Source `riscv-tests` nằm ở `sw/riscv-tests/isa/`, pin commit `3df703cd52d5f0d8224e3c50bf03c6cb70efff98`. Test cục bộ nằm ở `sw/cpu_tests/`:

| Tag | Kiểm tra |
|---|---|
| `cpu-csr-rw` | CSRRW/CSRRS/CSRRC và dạng immediate |
| `cpu-csr-id` | Các CSR định danh và misa của cấu hình E203 này |
| `cpu-csr-readonly` | Ghi CSR chỉ đọc phải gây illegal instruction |
| `cpu-csr-unimplemented` | Đọc CSR chưa triển khai phải gây illegal instruction |
| `cpu-traps` | Illegal instruction, ECALL, EBREAK, mcause/mepc, MIE và MRET |
| `cpu-misaligned` | Load/store lệch hàng, exception và mtval |
| `cpu-counters` | Đọc/ghi, tiến triển, tràn counter; CSR counterstop riêng của E203 |
| `cpu-csr-access` | Mask đọc bằng zero, write intent với dữ liệu zero, CSR không tồn tại/debug ngoài debug mode |
| `cpu-compressed-hints` | HINT đích x0, C.JR/C.JALR/C.EBREAK và các encoding reserved lân cận |
| `cpu-pipeline` | Phụ thuộc dữ liệu, store/load DTCM, byte và halfword |

Architectural tests lấy nguyên bản từ [riscv-arch-test tag 2.0](https://github.com/riscv/riscv-arch-test/tree/ff9358edda915263426801f485b5be24f788862c), commit `ff9358edda915263426801f485b5be24f788862c`. Source và reference nằm tại `sw/riscv-arch-test/riscv-test-suite/rv32i_m/`; `source-manifest.json` ghi hash, ánh xạ và lý do loại trừ. License được giữ kèm source.

Đây là tích hợp bộ signature legacy có reference upstream cố định, **không phải chứng nhận ACT4 hoặc chứng minh tuân thủ toàn bộ RISC-V**. Đã nhập 76 test, bật 68: sáu test branch I và `jal-01` vượt giới hạn ITCM 64 KiB của adapter; `jalr-01` dùng `la x0,5b` bị assembler GCC 13 từ chối. Tám case này được giữ source và comment trong `sim/cases.txt`, không tính PASS. Nhóm ISA baseline vẫn kiểm tra branch/jump. Chưa bổ sung random/ISS, interrupt campaign hoặc architectural A suite.

## 2. Chuẩn bị và biên dịch

```bash
cd /home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr
source /home/buildmachine/AMD/2026.1/Vivado/settings64.sh
export LIBRARY_PATH="/usr/lib/x86_64-linux-gnu${LIBRARY_PATH:+:$LIBRARY_PATH}"
export RISCV_PREFIX=/home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
export E203_PYTHON="$(command -v python3)"
python3 sw/isa_tests/build_isa_tests.py --group all
```

Đổi đường dẫn Vivado/toolchain theo máy. `LIBRARY_PATH` giúp xelab tìm `crti.o` trên máy hiện tại. `E203_PYTHON` chọn Python cho checker; không dùng biến `PYTHON` vì Vivado đặt biến đó thành thư mục riêng.

Builder `--group all` chỉ build `isa`, `cpu`, `arch`, không build FI/SPI. Dùng `--group cpu`, `--group arch` hoặc `--only 'arch-c-*'` để thu hẹp. `--keep-going` tiếp tục sau lỗi build nhưng vẫn trả mã lỗi khi có case không build được.

Builder kiểm tra hash source/reference, entry `_start=0x80000000`, giới hạn ITCM và kích thước signature. Test kiến trúc C dùng RV32IMAC; các họ còn lại không tự nén lệnh, để giữ đúng độ dài lệnh trong trap handler và test tự sửa mã. ELF giữ địa chỉ CPU, image Verilog được rebase về offset 0.

Kết quả trong `build/isa/`: ELF, build log, manifest chứa command/hash; `build/isa/images/` chứa `.riscv.verilog`, `.dump`, `.tohost`. Nhóm arch có thêm `.signature` (địa chỉ đầu/cuối) và `.reference` (word mong đợi). Image cũ trong `sw/images/` không bị ghi đè.

## 3. Chạy một case và toàn bộ regression

```bash
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -group arch -only arch-i-add-01 \
  -images build/isa/images -work build/arch-add -dump all
status=$?
printf 'Runner exit status: %s\n' "$status"
```

Runner build RTL/testbench từ filelist, nạp image vào ba ITCM, chạy CPU rồi kiểm tra kết quả. `-dump all` lưu toàn hierarchy để debug; `-dump probes` chỉ lưu `pw_*`, nhẹ hơn; `-dump none` tắt waveform. Mã thoát khác 0 là lỗi, cần đọc log kể cả khi log có `TEST_PASS`.

```bash
python3 scripts/sim/run_cpu_arch.py --groups isa cpu arch --jobs 6 --dump probes
status=$?
printf 'Regression exit status: %s\n' "$status"
```

Lệnh chạy 136 case, chia thành sáu tiến trình có snapshot/workdir riêng. Giảm `--jobs 1` nếu thiếu RAM hoặc license. Mỗi lần chạy tạo thư mục timestamp dưới `build/cpu-arch-regression/`, có `validation.json`, `validation-summary.txt`, và từng `shard-N/{logs,waves,signatures}`. Các case không thực thi được được ghi `NOT_RUN`; FAIL không bị loại khỏi tổng kết. Không dùng `run_sim -group all -images build/isa/images` trực tiếp vì lựa chọn đó còn lấy FI/SPI, vốn dùng image khác.

## 4. Kiểm tra signature và xác định lỗi

Adapter ở `sw/arch_tests/` cung cấp boot, linker và completion. Chương trình ghi kết quả vào `begin_signature..end_signature`, rồi so sánh với reference upstream được nhúng vào ELF. Chỉ khi mọi word khớp mới đặt `gp=1` và đến `write_tohost`.

`tb/tb_signature.svh` xuất từng word của **cả ba bản ITCM** thành `.sig`: `address copy0 copy1 copy2`. Sau XSim, runner gọi `scripts/sim/check_signature.py`, so sánh độc lập với `.reference`: sai bất kỳ bản nào, X/Z, thiếu file, sai địa chỉ hoặc thiếu word đều FAIL. Reference không được tạo từ DUT hoặc chỉnh cho khớp DUT.

Kiểm tra lại một dump đã có:

```bash
sig=$(find build/arch-add/signatures -name 'arch-i-add-01_*.sig' -print -quit)
python3 scripts/sim/check_signature.py "$sig" \
  build/isa/images/arch-i-add-01.reference \
  build/isa/images/arch-i-add-01.signature
python3 scripts/sim/test_signature_checker.py
```

Log thành công phải có `TEST_PASS`, `[SIGNATURE] PASS`, và không có `TEST_FAIL`. `[ARCH-STATE]` ghi `s0..s3`: khi mismatch là index/actual/expected/word count; khi unexpected trap (`gp=0x7fffffff`), `s0/s1/s2` là mcause/mepc/mtval. Dùng `.dump` để tra lệnh tại mepc. Chế độ GUI chưa tự chạy Python checker sau khi đóng XSim; kết luận regression dùng batch hoặc gọi checker thủ công.

## 5. Xem waveform

```bash
wdb=$(find build/arch-add/waves -type f -name '*.wdb' -print -quit)
vivado -mode gui -source scripts/vivado/open_isa_wave.tcl -tclargs "$wdb"
```

Lệnh mở WDB đã lưu, không biên dịch hoặc mô phỏng lại. Xem PC/commit của ba core, trap và `gp/x3`; với `-dump all`, mở register file để xem x8/x9/x18/x19 (s0..s3). Với regression nhiều shard, chọn WDB đúng tag trong `shard-N/waves/`. Tín hiệu không được ghi bởi `-dump probes` cần chạy lại case với `-dump all`.

## 6. Sửa RTL và chạy lại

Bản sửa ngày 2026-11-04 thay `csr_access_ilgl=0` bằng kiểm tra địa chỉ được triển khai, quyền ghi CSR chỉ đọc và quyền truy cập debug. Các CSR riêng E203 vẫn được giữ trong danh sách hợp lệ. Decoder chấp nhận C.LI/C.MV/C.ADD đích x0 như HINT, nhưng giữ phân biệt C.JR/C.JALR/C.EBREAK và encoding reserved.

Startup cũ ghi CSR ECC `0xbfc` vốn **không tồn tại trong RTL này**. Khi bật kiểm tra CSR, lệnh đó gây trap trước thân test. Đã bỏ thao tác này trong `sw/riscv-tests/env/p/riscv_test.h`; bắt buộc build lại firmware. Không dùng image cũ trong `sw/images/` để kết luận bản RTL mới FAIL.

Hai case mới `cpu-csr-access` và `cpu-compressed-hints` nâng tổng nhóm CPU lên 29, tổng ISA/CPU/arch lên 136. Chúng kiểm tra cả hành vi hợp lệ và illegal để tránh sửa quá rộng. Năm case từng FAIL và hai case biên mới đã PASS trong lượt smoke sau sửa.

### Kết quả sau sửa

Đã kiểm chứng bằng Vivado 2026.1 / GCC 13.4.0 ngày 2026-11-04:

| Nhóm | PASS | FAIL |
|---|---:|---:|
| ISA baseline | 39 | 0 |
| CPU, gồm hai case biên mới | 29 | 0 |
| Architectural | 68 | 0 |
| Fault injection | 66 | 0 |
| SPI boot/recovery | 6 | 0 |
| **Tổng case duy nhất** | **208** | **0** |

Báo cáo tổng hợp: `build/cpu-fix-verification.json`, có hash RTL/source/image, kết quả, log và waveform cho từng case. Các báo cáo thành phần:

- `build/cpu-fix-regression/20261104_181335_473499/validation.json`: 136/136 ISA/CPU/arch PASS.
- `build/cpu-fix-fi-spi/20261104_181325_077189/validation.json`: lượt FI/SPI đầu với firmware build lại, 71/72 PASS; case C timeout được giải thích bên dưới.
- `build/cpu-fix-fi-c-regression/20261104_182640_837572/validation.json`: chạy lại **toàn bộ 10 case FI C**, 10/10 PASS sau sửa firmware.

Tổng hợp dùng kết quả mới cho cả 10 case C. Đã kiểm tra byte image của các case FI/SPI không viết bằng C không đổi giữa hai bản build, nên giữ kết quả hợp lệ của chúng. Không xóa hoặc đổi FAIL trong báo cáo lần chạy trước. Bộ image FI/SPI cuối trên máy ở `build/cpu-fix-fi-images-v2/`; build manifest kèm hash nằm trong thư mục đó.

Case `irqc-tmo-rf-c1` sau sửa: phát hiện lỗi sau **1 chu kỳ**, recovery bắt đầu ở chu kỳ 27045, hoàn tất ở 27086, đúng một lần recovery; firmware và monitor đều PASS. Các giá trị này là bằng chứng của case cụ thể, không phải giới hạn latency cho mọi trường hợp.

### Chạy lại FI/SPI với firmware mới

Sau khi build `--group all` ở mục 2, dùng cùng `RISCV_PREFIX`:

```bash
export FI_IMAGE_DIR="$PWD/build/cpu-fix-fi-images"
bash sw/fi_tests/build_fi_tests.sh
bash sw/spi_loader/build_spi_loader.sh
cp build/isa/images/rv32ui-p-add.riscv.verilog "$FI_IMAGE_DIR/"
cp build/isa/images/rv32ui-p-add.tohost "$FI_IMAGE_DIR/"
cp build/isa/images/rv32ui-p-add.dump "$FI_IMAGE_DIR/"
python3 scripts/sim/run_cpu_arch.py --groups fi spi \
  --images "$FI_IMAGE_DIR" --work build/cpu-fix-fi-spi --jobs 3 --dump probes
```

Firmware `fi_irq_c.c` dùng inline assembly cho phép cộng tích lũy trên `s0`: GCC 13 trước đó có thể tính qua thanh ghi tạm rồi ghi đè `s0`, làm upset ở đích `FI_REG=8` biến mất trước khi được sử dụng. Bản sửa giữ phép cập nhật tại đúng thanh ghi đích; oracle về kết quả tính toán, detection và recovery vẫn giữ nguyên.

Đây là 66 case FI và 6 SPI; runner dùng thư mục image riêng vì builder ISA không build các firmware này. `FI_IMAGE_DIR` giúp giữ nguyên image cũ. Script FI đã cập nhật ISA flags cho GCC 13, tắt build-id và rebase image bằng objcopy.

## 7. Kết quả trước khi sửa RTL (lưu đối chiếu)

Đã chạy ngày **2026-11-04**, Vivado 2026.1, RISC-V GCC 13.4.0, `--jobs 6 --dump probes`:

| Nhóm | PASS | FAIL | Tổng |
|---|---:|---:|---:|
| ISA baseline | 39 | 0 | 39 |
| CPU mở rộng | 25 | 2 | 27 |
| Architectural | 65 | 3 | 68 |
| **Tổng** | **129** | **5** | **134** |

Không có case NOT_RUN trong 134 case đã chọn. Đã tạo **134 WDB** và **68 signature dump**. Regression trả mã **1** do năm FAIL còn mở; đó không phải kết quả toàn bộ PASS.

Artifact trên máy, tính từ thư mục dự án:

- Manifest build hiện tại ở `build/isa/build-manifest-all.json` đã được cập nhật cho lần build mới; kết quả lịch sử 134 case nằm trong validation JSON bên dưới.
- `build/cpu-arch-regression/20261104_173723_955089/validation.json`: kết quả từng case và đường dẫn log.
- Cùng thư mục: `validation-summary.txt`, `shard-N/logs/`, `shard-N/waves/`, `shard-N/signatures/`.
- `build/signature-negative/run/logs/`: thử nghiệm cố ý đổi một word trong **bản sao** reference; firmware PASS nhưng host phát hiện mismatch và runner trả 1. Reference gốc được giữ nguyên.

Tám unit test của checker PASS, gồm sai một bản ITCM, cả ba bản cùng sai, X/Z, thiếu word, sai địa chỉ, thiếu file và thiếu bản sao. MkDocs build strict thành công.

 Các test phát hiện khác biệt kiến trúc vẫn được giữ trong regression và trả FAIL; không chuyển thành expected-pass hoặc sửa reference để che lỗi.

### Sai khác đã xác định ở bản RTL trước sửa

| Case | Quan sát trên RTL hiện tại |
|---|---|
| `cpu-csr-readonly` | Không gây illegal instruction khi ghi mvendorid |
| `cpu-csr-unimplemented` | Không gây illegal instruction khi đọc CSR 0x7ff |
| `arch-c-cadd-01` | mcause=2 tại `0x800001ea`: `c.add x0,t5` (0x907a) |
| `arch-c-cli-01` | mcause=2 tại `0x80000178`: `c.li x0,0` (0x4001) |
| `arch-c-cmv-01` | mcause=2 tại `0x80000224`: `c.mv x0,t1` (0x801a) |

Trước sửa, `rtl/core/e203_exu_csr.v` buộc `csr_access_ilgl=0`. Decoder trước sửa cũng từ chối ba encoding compressed đích x0 nêu trên, trong khi bộ reference này yêu cầu đi tiếp và ghi zero vào signature. Bản sửa ở mục 6 thay đổi RTL theo hành vi của bộ reference này. PC trong bảng ứng với image/build đã ghi nhận, có thể đổi khi toolchain hoặc adapter thay đổi.

Chạy lại một case từng lỗi với đầy đủ waveform:

```bash
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -group arch -only arch-c-cli-01 \
  -images build/isa/images -work build/debug-cli -dump all
```

Trong quá trình tích hợp, `ebreak` và `fence.i` từng FAIL do assembler tự nén lệnh của bộ non-C. Cấu hình build cuối đã tắt nén cho các họ này; cả hai đã PASS với reference nguyên bản. Đây là lỗi tích hợp đã xử lý, không nằm trong danh sách sai khác RTL còn mở.
