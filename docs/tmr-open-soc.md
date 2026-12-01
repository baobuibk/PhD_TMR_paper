# SoC TMR với ngoại vi mã nguồn mở E203

Bản F-5 hoàn thiện SoC điều khiển dùng CPU TMR: ba replica tạo thành một hart RV32IMC, dùng chung bus ngoại vi sau voter. UART, SPI, I2C, PWM, GPIO và interconnect được tái sử dụng từ nguồn E203 trong repository. Các IP này được tổng hợp thành logic fabric; chúng không phụ thuộc IP UART/SPI/I2C/DMA thương mại của Libero.

Nguồn E203 hiện có **không chứa DMA**. `tmro_icb_dma.sv` là DMA mới của dự án, phát hành với SPDX Apache-2.0; không ghi nhận nó là IP gốc E203. Những file tái sử dụng giữ nguyên thông báo bản quyền/license Apache-2.0 hoặc Solderpad 0.51 ở đầu file.

```mermaid
flowchart TB
  CPU[Ba core TMR: một logical hart] --> V[Voter / bus CPU]
  V --> PLIC[PLIC: ưu tiên và critical task]
  V --> CFG[Decode MMIO DMA: 0x10043000]
  CFG --> DMA[DMA ICB một kênh]
  CFG --> ARB[Bộ phân xử PPI E203]
  DMA --> ARB
  ARB --> FAB[Fabric ICB / cầu APB E203]
  FAB --> UART[3 UART]
  FAB --> SPI[2 SPI + QSPI boot]
  FAB --> I2C[2 I2C]
  FAB --> PWM[4 timer / 16 kênh PWM]
  FAB --> GPIO[GPIO-A / GPIO-B và pin-mux]
  UART --> GPIO
  SPI --> GPIO
  I2C --> GPIO
  PWM --> GPIO
  DMA --> TARB[Bộ phân xử cổng DTCM ngoài]
  LOADER[Loader / test port] --> TARB
  TARB --> DTCM[Ba DTCM: broadcast write / voted read]
  DMA --> IRQ[IRQ chung ID 16]
  GPIO --> IRQ
  I2C --> IRQ
  IRQ --> PLIC
  SAFE[Supervisor fail-safe] -->|dừng phát lệnh DMA| DMA
  SAFE -->|override mức và OE| GPIO
  SAFE --> RESET[Reset hệ thống DUT]
```

TMR bảo vệ core, TCM và các khối bảo vệ đã mô tả trong kiến trúc CPU. Ngoại vi APB và DMA là **khối dùng chung một bản**; việc tích hợp không làm chúng trở thành ngoại vi TMR. Bộ phân xử PPI ưu tiên CPU hơn DMA; cổng ngoài DTCM ưu tiên loader hơn DMA. CPU truy cập DTCM qua controller gốc. DMA có thể phải chờ khi các master ưu tiên cao truy cập liên tục; chưa có bảo đảm thời gian hoàn tất cho mọi tải bus.

## Những kết nối đã hoàn thiện

GPIO-A của bản trước bị ngắt cổng APB vì địa chỉ `0x10012000` đã chuyển sang thanh ghi HMR. Điều này khiến UART0/SPI1/I2C0 không ra được chân qua pin-mux, dù các module đã có trong RTL. F-5 giữ nguyên ABI HMR và đưa GPIO-A về page riêng `0x11000000–0x11000FFF`; phần còn lại của cửa sổ sysper vẫn được chuyển ra giao diện mở rộng.

Wrapper `polarfire_tmr_top` mở rộng hai bank GPIO từ 8 lên 20 chân để dùng đầy đủ các chức năng IOF hiện có. Đây là thay đổi giao diện top-level; PDC bên ngoài phải được cập nhật theo đúng connector/điện áp của board. Chưa gán số chân FPGA bằng suy đoán.

| Khối | Base MMIO | IRQ PLIC |
|---|---|---|
| HMR / supervisor ABI cũ | `0x10012000` | Core lỗi: 15; bộ nhớ: 14 |
| GPIO-A, bao gồm IOF | `0x11000000` | Chung 16 |
| GPIO-B, bao gồm IOF | `0x10040000` | Chung 16 |
| UART0 / UART1 / UART2 | `0x10013000` / `0x10023000` / `0x10033000` | 3 / 4 / 5 |
| QSPI0 cấu hình boot | `0x10014000` | 6 |
| SPI1 / SPI2 | `0x10024000` / `0x10034000` | 7 / 8 |
| PWM, bốn timer | `0x10015000` | 9–12 |
| I2C0 / I2C1 | `0x10025000` / `0x10035000` | 13 / chung 16 |
| DMA | `0x10043000` | Chung 16 |
| ITCM / DTCM | `0x80000000` / `0x90000000` | Lỗi bộ nhớ: 14 |

ISR ID 16 phải kiểm tra **tất cả** trạng thái GPIO-A, GPIO-B, I2C1 và DMA, xóa nguồn đã phục vụ rồi complete PLIC. Không thể suy ra thiết bị chỉ từ claim ID. Firmware vẫn cấu hình priority ID 16 như nguồn ngắt thông thường; ID 14/15 và cơ chế critical task không đổi ID.

| Chân logic | GPIO-A khi IOF=1 | GPIO-B khi IOF=1 |
|---|---|---|
| 0–3 | PWM timer0 CH0–CH3 | PWM timer2 CH0–CH3 |
| 4–7 | PWM timer1 CH0–CH3 | PWM timer3 CH0–CH3 |
| 8, 9 | SPI1 SCK, CS0 | SPI2 SCK, CS0 |
| 10–13 | SPI1 DQ0–DQ3 | SPI2 DQ0–DQ3 |
| 14, 15 | I2C0 SCL, SDA | I2C1 SCL, SDA |
| 16, 17 | UART0 RX, TX | UART1 RX, TX |
| 18, 19 | UART2 RX, TX | GPIO thông thường |

IOF tại offset `0x1C` của từng GPIO bank chọn chức năng cho mỗi bit. SPI một đường dùng DQ0 làm MOSI, DQ1 làm MISO; mỗi port đưa CS0 ra pin-mux. I2C dùng open-drain/OE và cần pull-up bên ngoài. Init UART phải cấu hình divisor/LCR rồi xóa FIFO RX/TX trước khi dùng để bỏ mẫu nhận trong giai đoạn pin-mux chưa ổn định.

## DMA và giao diện phần mềm

DMA thực hiện một read 32-bit rồi một write 32-bit, một giao dịch đang chờ, tối đa 16.384 word mỗi descriptor. Hỗ trợ tăng địa chỉ hoặc giữ cố định riêng cho source/destination; có thể sao chép DTCM → DTCM, DTCM → thanh ghi ngoại vi hoặc ngoại vi → DTCM. Không hỗ trợ linked-list, scatter/gather, truy cập byte/halfword, hardware request pacing hay tự polling mức đầy/rỗng FIFO. Với ngoại vi, phần mềm phải bảo đảm FIFO có đủ dữ liệu/chỗ trống, hoặc chia transfer thành đoạn phù hợp; một lần ghi UART đơn lẻ đã được kiểm tra trong firmware.

DMA chỉ được truy cập DTCM `0x90000000–0x9000FFFF` và các page UART/SPI1–2/I2C/PWM trong bảng. Kiểm tra địa chỉ/căn chỉnh diễn ra trước mỗi word. Không cho DMA ghi PLIC, HMR/supervisor, DMA descriptor, GPIO hoặc boot flash. Đây là giới hạn chức năng bằng decode, chưa phải khẳng định bảo vệ khỏi mọi SEU trong trạng thái DMA.

| Offset | Thanh ghi | Ý nghĩa |
|---|---|---|
| `0x00` | ID | Read-only `0x54444D31` |
| `0x04` | CTRL | Bit0 START; bit1 IRQ enable; bit2 source increment; bit3 destination increment; bit4 software ABORT |
| `0x08` | STATUS | Bit0 BUSY; bit1 DONE; bit2 ERROR; bit3 ABORTED. Bits1–3 write-one-to-clear |
| `0x0C`, `0x10` | SOURCE, DESTINATION | Địa chỉ byte, căn chỉnh 4 byte |
| `0x14` | WORDS | Số word, từ 1 đến 16.384 |
| `0x18` | REMAINING | Số write còn lại |
| `0x1C` | COMPLETED | Số write đã có phản hồi thành công |

Ghi cấu hình yêu cầu đủ bốn byte enable. Descriptor đang BUSY không cho sửa source/destination/count hoặc start lại; software ABORT vẫn được chấp nhận. Trạng thái lỗi/hủy/hoàn tất giữ đến khi W1C hoặc start descriptor mới. API địa chỉ và helper có tại `RISCV/e203_tmr/e203_tmr/sw/soc/tmro_soc.h`; caller phải kiểm tra kênh rảnh, sở hữu buffer và xử lý timeout. Dùng `fence iorw,iorw` trước START và trước khi dùng kết quả.

Khi supervisor bật `safe_active`, DMA ngừng phát lệnh mới ngay. Read/write đã được bus chấp nhận phải nhận phản hồi trước khi DMA về ABORTED; một write đã được chấp nhận không thể thu hồi. Pad override và reset DUT tiếp tục do supervisor hiện có điều khiển. Nếu target không bao giờ trả phản hồi, DMA vẫn BUSY nhưng không phát lệnh mới; reset mới xóa được giao dịch kẹt. Không có watchdog DMA riêng trong revision này. Các giá trị `SAFE_GPIO*_VALUE/OE` mặc định của SoC vẫn cần chọn theo ngoại vi thực tế: CS không chọn, UART idle, I2C nhả đường và PWM ở mức an toàn; chưa có phép đo điện tại chân kit.

## Chạy kiểm chứng

Từ `RISCV/polarfire_tmr/`, dùng thư mục output mới:

```bash
python3 scripts/build_soc_smoke.py --work build/soc-fw-new \
  --prefix /home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
python3 scripts/run_lab_tests.py --top tb_soc_open \
  --image build/soc-fw-new/program.hex --work build/soc-open-new
python3 scripts/run_lab_tests.py --top tb_soc_dma --work build/soc-dma-new
python3 scripts/build_libero.py --top soc --work build/soc-open-synth-new
```

Prefix compiler có thể đổi theo máy; bản firmware này dùng RV32IMC + Zicsr/Zifencei, không cần libc. Testbench dùng lab loader để nạp firmware thật vào ITCM. Mô hình môi trường nối UART TX→RX, kéo lên các đường I2C được nhả và quan sát SPI/PWM; không force bus CPU hoặc trạng thái peripheral. Inventory test bổ sung ở `sim/soc-cases.txt`, độc lập với inventory chạy `tb_top`. Dùng `build_soc_smoke.py --variant b` để kiểm tra UART1/SPI2/I2C1/PWM2 trên GPIO-B; truyền thêm `--plusarg +BANK_B` cho runner. Dùng `--variant uart2` và `--plusarg +UART2` để kiểm tra UART2. Variant mặc định `a` chạy UART0/SPI1/I2C0/PWM0.

Test SoC xác minh byte UART, byte SPI `0xA5` và số bit trên pin, START/STOP I2C + NACK khi không có slave, các cạnh PWM, đủ 16 word DMA, hai đường DTCM ↔ UART và claim/complete PLIC16. Test DMA riêng kiểm tra backpressure, FIFO địa chỉ cố định, lỗi bus, descriptor sai/cross-boundary, ABORT, fail-safe ở bốn pha và reset khi target kẹt. Đây chưa phải kiểm tra mọi mode UART/SPI/I2C/PWM hoặc thử trên board.

Kết quả và hash nguồn của revision này được lưu riêng, không cộng vào các số liệu regression/synthesis của baseline cũ. Kết quả MSS tích hợp ngày 14-11-2026 trong `mss-system-synthesis.json` thuộc nguồn trước F-5; cần generate và tổng hợp lại toàn MSS nếu muốn xác nhận chính revision mới với Linux platform. Trong bản F-5, phép tổng hợp SoC fabric độc lập không chứa vendor DMA/UART/I2C/SPI của reference MSS.

### Kết quả mô phỏng revision F-5

Ngày 15-11-2026, các phép chạy sau đã PASS trên Questa Microchip Edition:

| Phép chạy | Kết quả |
|---|---|
| Firmware SoC, bank A | UART0; SPI1 `0xA5` đủ 8 bit; I2C0 START/STOP + NACK; PWM0; DMA 16 word + hai chiều UART; PLIC16 |
| Firmware SoC, bank B | UART1; SPI2; I2C1; PWM2; DMA 16 word + hai chiều UART; PLIC16 |
| Firmware SoC, UART2 | UART2 loopback và hai chiều DMA qua GPIO-A bits18–19 |
| DMA độc lập | Copy/FIFO, backpressure, descriptor/range, lỗi bus, ABORT, kill bốn pha, reset khi target kẹt |
| Lab SoC smoke | Nạp ITCM/DTCM, chạy CPU, hai mutation, fail-safe và giữ log |
| PI critical, một lỗi | Kết quả PI theo oracle vẫn đúng |
| PI critical, hai lỗi | Fail-safe/reset, reboot và một job PI mới |
| Compatibility, instrumentation tắt | `rf-c1`, `cpu-csr-id`, `f2-rf-double-gap8`: 3/3 PASS |
| QSPI boot | `spi-sum-nofault`: nạp/so sánh đủ 8.208 byte ITCM trên ba bản, chạy firmware PASS |
| Header C cho firmware | GCC RV32IMC, `-Wall -Wextra -Werror -fsyntax-only`: PASS |

Có **11 case mô phỏng** hoàn tất trong bảng (ba variant SoC, DMA, lab smoke, hai PI, ba compatibility và QSPI boot); không coi từng assertion trong một case là một bài test độc lập. Các lần FAIL UART ban đầu được giữ trong `build/soc-open-01` đến `-08`: chúng dẫn đến phát hiện APB GPIO-A bị ngắt và sửa trình tự init UART/FIFO. Lượt `-08` đã qua UART nhưng chưa qua I2C khi prescaler quá nhỏ so với đường đồng bộ/lọc; fixture cuối dùng prescaler 32 và xóa IRQ trước giao dịch. Những kết quả này không chứng minh tất cả mode SPI, tất cả PWM channel, I2C với slave ACK/read/clock-stretch hoặc mọi mẫu lỗi của DMA.

### Kết quả tổng hợp F-5 trên PolarFire SoC

Libero SoC 2026.1 đã hoàn tất `Synthesis completed` và `POLARFIRE_BUILD_PASS`
cho top `polarfire_tmr_top`, part **MPFS095T-1FCSG325E** của Discovery Kit.
Cả Synplify mapping và native netlist compile đều hoàn tất, mã thoát runner 0.

| Hạng mục sau mapping | Kết quả |
|---|---|
| LUT | 44.831 |
| SLE | 18.088 |
| RAM1K20 | 192 / 308 |
| RAM64x12 | 20 / 876 |
| UART / SPI / I2C | 3 / 2 / 2 instance |
| Advanced timer / GPIO / DMA | 1 / 2 / 1 instance; timer gồm 4 timer con, 16 PWM channel |
| TMR CPU / SRAM | Ba core, ba nhóm SRAM riêng, mỗi nhóm 64 RAM1K20 |
| TCM controller / supervisor | Sáu controller; ba bank supervisor, mỗi bank 138 bit |

Các số tài nguyên trên là **synthesis counts trước P&R**, chưa bao gồm logic
interface RAM mà mapper ước tính sẽ thêm ở implementation. Không dùng con số
“after P&R” trong file `.srr` như số đo placement/routing đã thực hiện.
57 cổng I/O logic đã tổng hợp; chưa có PDC được duyệt cho giao diện GPIO mở rộng.
Native compile đã chuyển một số global net sang row/global routing phù hợp;
điều này không thay thế kiểm tra clock/reset, constraints và timing sau P&R.

[Báo cáo F-5 với hash nguồn, log, netlist và 11 case mô phỏng](data/open-soc/validation.json)
lưu riêng với các kết quả baseline/MSS. Runner kiểm tra đủ số instance ngoại vi,
đủ cấu trúc TMR và source hash không thay đổi sau khi chạy. Auditor cũng được
kiểm tra đối chứng: transcript có `TEST_FAIL` phải bị loại dù chứa `TEST_PASS`.
Chưa chạy place-and-route, timing signoff, tạo bitstream hoặc nạp/chạy trên kit.

## Xuất file để nạp Discovery Kit

Đường đưa thiết kế lên board là **board wrapper + pin/clock constraints + firmware
boot → place-and-route → kiểm tra timing/coverage → programming data → FlashPro
Express `.job`**. Netlist `.vm` sau synthesis không phải file nạp FPGA.

Revision F-5 hiện có chưa phải một board image tự khởi động: wrapper còn input
`clk_32khz`, boot-select và cổng QSPI/debug chung; SRAM không có firmware được
khởi tạo trong bitstream này. ROM mặc định nhảy vào ITCM. Mô phỏng đã nạp ITCM
qua lab loader, nhưng bản fabric-only không có MSS/lab loader đó. Cần chốt một
đường boot thật, chẳng hạn ROM bring-up chứa firmware, loader/JTAG ngoài hoặc
bản tích hợp MSS, và kiểm tra nó trước khi nạp kit.

Đã đối chiếu [User Guide DS50003630E của Microchip](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.pdf)
và constraints của reference pinned: clock fabric 50 MHz ở R18; UART/LED,
mikroBUS và Raspberry Pi có bảng chân riêng. Các file reference có chi tiết
cần rà soát, ví dụ comment device cũ ở `RV32_IO.pdc` và direction UART trong một
file PDC; không chép nguyên các file này sang top khác. Chưa chốt mapping của
GPIO-A/B mở rộng cho revision PCB của user. Bank voltage/jumper, hướng UART,
reset và boot cần khớp board thực tế.

Sau khi đã có **project được implementation đúng board**, dùng helper xuất job:

```bash
# Từ RISCV/polarfire_tmr/. Thay đường project bằng project đã route đúng kit.
python3 scripts/export_discovery_job.py \
  --project /absolute/path/to/implemented_project.prjx \
  --work build/discovery-job-new
```

Có thể thêm `--prepare-only` để tạo Tcl/manifest cho review trước khi chạy
Libero. Helper kiểm tra part MPFS095T/FCSG325, yêu cầu place-and-route thành công,
chạy VERIFYTIMING và yêu cầu trạng thái `Timing constraints met`, rồi chạy
GENERATEPROGRAMMINGDATA và `export_prog_job` với thành phần FABRIC. Script chỉ
xuất programming job, không gọi PROGRAMDEVICE hoặc ghi SPI flash. Kết quả và
hash file xuất nằm trong `result.json`; file `.job` thực nằm dưới `programming/`.
Tool state không chứng minh constraints đã bao phủ đủ mọi đường timing hoặc
pinout đã đúng; phải review các báo cáo này cho board profile.

Kiểm tra helper ngày 15-11-2026: Python syntax PASS; tạo Tcl/manifest PASS;
thử trên project `build/soc-open-synth-01/project/polarfire_tmr.prjx` bị từ chối
đúng với `DISCOVERY_ROUTE_STATE=Tool has not run yet`. Log nằm ở
`build/discovery-export-negative-01/export.log`. **Chưa có file `.job` được xuất**;
đường export thành công chỉ có thể kiểm tra sau khi implementation đạt yêu cầu.

Khi có `.job`, chuyển sang PC nối kit qua USB-C J4, dùng FlashPro Express và
onboard FlashPro5 để mở programming job, chọn đúng programmer rồi thực hiện
PROGRAM theo Appendix A của User Guide. Sau đó kiểm tra UART/LED hoặc giao diện
đã định nghĩa trong firmware bring-up. Server hiện chỉ thấy USB QEMU, chưa thấy
kit/FlashPro được chuyển tiếp qua USB; chưa có phép nạp hay chạy thử phần cứng.

Bản bring-up Bank-0 có ROM firmware và board wrapper riêng được mô tả tại [Discovery Kit: UART/LED](discovery-kit-bringup.md). Đây là profile khác với wrapper fabric-only tổng quát F-5 ở trên.
