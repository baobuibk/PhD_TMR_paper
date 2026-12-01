# Chuyển CPU TMR sang PolarFire và Libero

**Revision F-5 (15-11-2026):** [SoC với ngoại vi mã nguồn mở và DMA](tmr-open-soc.md) bổ sung bus/DMA và khôi phục APB GPIO-A. Các kết quả baseline/MSS bên dưới thuộc revision được ghi trong manifest tương ứng; không đại diện cho synthesis hay chạy board của F-5.

Hướng dẫn từng bước: [Cài đặt Libero/IP và chạy mô phỏng](polarfire-install-simulation.md).

Thư mục triển khai mới là `RISCV/polarfire_tmr/`, nhắm tới fabric của PolarFire SoC Discovery Kit, chip **MPFS095T-1FCSG325E**. CPU mềm tiếp tục sử dụng ba replica, PLIC, shadow state, TCM triplication, retained fail-safe supervisor và peripheral isolation. Hard CPU MSS của PolarFire SoC không thay thế CPU mềm trong bản tích hợp này.

RTL, firmware, testbench và danh sách test được dùng chung với `RISCV/e203_tmr/e203_tmr/`. Phần mới chứa wrapper I/O, constraints, build Libero/Synplify và runner Questa. Kết quả mới nằm trong `RISCV/polarfire_tmr/build/`; các kết quả Xilinx đã công bố vẫn thuộc công cụ và thiết bị đã đo.

## Thay đổi cần thiết

| Phần | Cách chuyển |
|---|---|
| Synthesis | Libero 2026.1 + Synplify Pro, MPFS095T/FCSG325/−1 |
| Simulation | QuestaSim Pro Microchip Edition 2025.3 thay cho XSim |
| RTL | Bổ sung include/import tự chứa ở SoC top, triple unit và voter để không phụ thuộc macro của compilation unit khác |
| Fault injection | Bật `TB_FAULT_INJECT` trực tiếp; giữ stored-bit mutation, force/release và kiểm tra DUT |
| Signature | Tiếp tục so sánh từng bản sao với reference của ISA/architectural test |
| PI control | Host oracle độc lập kiểm tra 32 lệnh điều khiển, GPIO thực, CSR echoes và checksum của cả ba bản sao |
| RAM | Giữ giao diện RAM và byte write mask; dùng inference của Synplify cho LSRAM |
| Clock | Bản synthesis dùng `FPGA_SOURCE` để bypass clock gating trong core; có chế độ simulation kiểm tra nhánh FPGA |
| Pad | Wrapper mới dùng tri-state suy diễn, không bật nhánh `FPGA_BOARD` chứa Xilinx IOBUF |
| TMR preservation | Source staging thêm thuộc tính Synplify tại các vị trí DONT_TOUCH; checker kiểm tra instance và storage thực sau mapping |
| Formal | Giữ Yosys/SMT/Icarus; Libero synthesis không thay thế kiểm chứng formal |

Libero từng gặp xung đột C++ runtime trên Debian 12. Các script mới đặt `LD_PRELOAD` tới runtime đi kèm Synplify trong riêng tiến trình tool, đồng thời cấu hình các biến license, gồm `SALT_LICENSE_SERVER` cho Questa. Không sửa thư viện hệ thống hoặc đặt preload toàn cục trong shell. Debian vẫn có cảnh báo hệ điều hành ngoài danh sách hỗ trợ của bộ cài.

Questa chẩn đoán việc testbench cố ý ghi vào trạng thái khai báo `always_ff` là lỗi 7061. Runner chỉ suppress diagnostic này để hỗ trợ fault injection, đồng thời giữ các lỗi compile/elaboration khác, exit code và các oracle. Đây là thao tác kiểm thử trạng thái lỗi, không phải cho phép nhiều driver trong phần cứng synthesis.

## Chạy build và regression

Chạy từ thư mục mới:

```bash
cd RISCV/polarfire_tmr
python scripts/build_images.py --prefix riscv64-unknown-elf- --work build/images
python scripts/run_questa.py --check --images build/images/firmware/images --work build/check
python scripts/run_questa.py --images build/images/firmware/images --work build/tmr --timeout 900
python scripts/run_questa.py --core single --groups isa cpu arch \
  --images build/images/firmware/images --work build/single --timeout 900
python scripts/run_supervisor.py --work build/supervisor
python scripts/build_libero.py --top soc --work build/soc
```

`--prefix` nhận đường dẫn tuyệt đối tới GNU RISC-V toolchain. Server hiện có một toolchain nằm trong bộ AMD; sử dụng compiler đó không gọi Vivado và không làm firmware phụ thuộc vào FPGA Xilinx.

`--check` chỉ xác nhận danh sách và input đầy đủ, không tính là test PASS. Với profile TMR-oriented, danh sách hiện có 232 case TMR và 127 case single-core; 10 bài RV32A dương tính được tách sang profile legacy. Có thể lọc bằng `--groups`, `--only` hoặc thay danh sách qua `--cases`. Các thư mục output phải mới. Với license một seat, nên chạy các chiến dịch mô phỏng tuần tự.

Bản chọn đại diện `sim/qualification.txt` bao phủ các nhóm chính, dùng cùng plusargs của danh sách gốc. Nó không thay thế full regression:

```bash
python scripts/run_questa.py --cases sim/qualification.txt \
  --images build/images/firmware/images --dump probes --timeout 900 --work build/qualification
```

Mỗi case cần tool exit thành công, có `TEST_PASS`, không có `TEST_FAIL` và signature đúng nếu có metadata. Host timeout được ghi là incomplete/failure của lượt chạy; không suy thành CPU sai hoặc bỏ case khỏi mẫu. Log raw, log chuẩn hóa, CSV, signature và VCD/WLF tùy chọn được giữ trong output. Bật `--fpga-model` để kiểm tra thêm nhánh RTL `FPGA_SOURCE`; đây chưa phải mô phỏng netlist sau place-and-route.

## Chuyển các chiến dịch mở rộng

```bash
python scripts/generate_cases.py --benchmarks build/images/benchmarks --out build/plans
python scripts/run_questa.py --cases build/plans/matched-tmr.txt \
  --images build/images/benchmarks/images --work build/bench-tmr --timeout 900
python scripts/run_questa.py --core single --cases build/plans/matched-single.txt \
  --images build/images/benchmarks/images --work build/bench-single --timeout 900
python scripts/run_questa.py --cases build/plans/stored-state.txt \
  --images build/images/benchmarks/images --work build/state --timeout 900
python scripts/run_questa.py --cases build/plans/control-fi.txt \
  --images build/images/benchmarks/images --work build/control --timeout 900
```

Generator tái sử dụng kế hoạch stored-state đã có, đồng thời xuất matched workload cho cả profile mới và legacy. Có thể đưa trực tiếp danh sách benchmark đầy đủ do builder tạo vào `--cases`. Những campaign tìm counterexample có thể chứa DUT failure dự kiến; cần giữ và phân loại kết quả, không đổi thành PASS chỉ vì tool chạy xong. Các case stored-state được đưa qua classifier gốc: latent state error vẫn là finding và làm aggregate thất bại dù signature ứng dụng đúng.

## Kết quả chuyển tool đã thực hiện

**55/55 lượt CPU/SoC/benchmark được chọn đã PASS trên Questa**, trong đó có 32 lượt benchmark. Hai testbench supervisor cũng PASS. Số này không bao gồm lần scrub host-timeout đã được chạy lại, và không bao gồm các case chỉ được kiểm tra input. Hai case stored-state bổ sung đã qua classifier gốc (`clean`, `detected_recovered`).

[Chi tiết kết quả và provenance](data/polarfire/port-results.json), [netlist SoC](data/polarfire/soc-netlist-check.json) và [netlist supervisor](data/polarfire/supervisor-netlist-check.json) ghi lại phạm vi và hash của artifact.

![Waveform đo trên Questa: lỗi RF thứ hai, fail-safe và boot release](img/polarfire/double-fault-questa.svg)

Waveform trên được vẽ từ [CSV đo thực](data/polarfire/double-fault-questa.csv.gz), không phải timing sketch. Bài lỗi thứ hai đưa hệ thống qua safe reset rồi chạy lại tác vụ sau boot; bài lỗi đơn giữ kết quả điều khiển đúng trước restoration.

Full SoC đã synthesis thành công bằng Libero 2026.1 / Synplify Y-2026.03M. Kiểm tra netlist thực xác nhận:

| Thành phần | Kết quả |
|---|---|
| Ba core replica | 1.764 SLE mỗi core, ba instance riêng |
| Ba nhóm SRAM | 64 RAM1K20 mỗi nhóm, tổng 192 |
| TCM controller | Ba ITCM và ba DTCM controller riêng |
| Supervisor storage | Ba bank, mỗi bank 138 bit |
| Tổng SoC sau synthesis | 42.515 LUT, 16.969 SLE, 192 RAM1K20, 11 RAM64x12, 0 DSP |
| Pad suy diễn | 20 BIBUF, 7 INBUF, 6 OUTBUF |

Đây là số liệu **toàn SoC sau synthesis**, không cùng boundary với số liệu CPU OOC trên Kintex trong paper. Phần interface logic bổ sung mà synthesis dự báo cho P&R chưa phải tài nguyên sau route đã đo.

**Timing chưa đạt mục tiêu:** báo cáo synthesis có worst slack −13,509 ns với constraints clock tạm thời. Báo cáo chứa các đường giữa HF/LF/debug clock và đường rise-to-fall; cần phân tích clock/CDC, generated-clock và đường dữ liệu trước khi kết luận timing. Không dùng kết quả mapping thành công để claim Fmax hay đạt 50 MHz, và không thêm false path hàng loạt để che vi phạm.

Các bài đã chạy trên Questa gồm ISA/profile/architectural signature, RF fault, ưu tiên PLIC, watchdog, scrub bộ nhớ, SPI loader, lỗi thứ hai/fail-safe, PI sau recovery và reboot; có kiểm tra thêm nhánh FPGA, single-core, legacy controls, benchmark và hai testbench supervisor. Một lần scrub bị host timeout 180 giây; lần chạy lại với ngân sách phù hợp đã PASS và log cũ được giữ lại. Firmware rebuild tạo 160 image; 159 byte-identical với bộ frozen V1, khác biệt `cpu-csr-id` là oracle ISA đã được sửa trong source. Cả bảy benchmark image byte-identical với bộ matched benchmark trước đó.

Full regression 232/127 case và campaign stored-state đầy đủ chưa được chạy lại toàn bộ trong lượt port này. `--check` xác nhận input của chúng đầy đủ; không cộng các case chỉ kiểm tra input vào số PASS. Hai bài tương thích XSim (ISA add và PI/RF) đã PASS sau thay đổi include/import.

## Phạm vi bản nạp board

`polarfire_tmr_top` đưa ra tám chân thấp của mỗi GPIO bank, bốn QSPI DQ, QSPI SCK/CS, reset, boot selection, clock cao/thấp và debug JTAG của soft CPU. Clock constraints hiện là mục tiêu 50 MHz/32.768 kHz và clock debug giả định; chưa phải kết quả đo board.

Trước khi tạo bản nạp, cần PDC đã đối chiếu revision board: chân package, điện áp bank, clock-capable pin, reset và quyền truy cập flash. Không được mặc định rằng QSPI nối với MSS trên kit có thể nối trực tiếp vào soft SPI master trong fabric. SPI flash model hiện chứng minh protocol/loader của SoC, không chứng minh đường dây của board.

```bash
python scripts/build_libero.py --top soc --stage route \
  --pdc /absolute/path/reviewed-discovery-kit.pdc --work build/route
python scripts/build_libero.py --top soc --stage bitstream \
  --pdc /absolute/path/reviewed-discovery-kit.pdc --work build/bitstream
```

Script chặn physical stages nếu chưa cung cấp PDC. Không tự gọi programmer. Timing closure, bitstream, chạy board, công suất và radiation testing cần các kết quả riêng. NVM configuration của PolarFire không loại bỏ lỗi trong user RAM, flip-flop hoặc shared control.
