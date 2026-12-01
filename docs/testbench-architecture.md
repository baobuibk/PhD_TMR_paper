# Mô hình kiểm thử và kiến trúc testbench E203 TMR

Trang này mô tả mô hình đang được triển khai trong `RISCV/e203_tmr/e203_tmr/`. Các lệnh thực hiện nằm ở [hướng dẫn build và chạy ISA](isa-testing.md). Đây là kiểm thử chức năng bằng mô phỏng RTL, không phải mô hình timing sau place-and-route hay thử nghiệm trên FPGA vật lý.

Xem [lộ trình triển khai kiểm thử](test-implementation-plan.md) để biết thứ tự mở rộng stimulus, monitor, kiểm tra kết quả và coverage.

## 1. Mô hình tổng thể

![Mô hình build, mô phỏng và kiến trúc testbench E203 TMR](img/testbench-architecture.svg)

`tb_top` kết nối toàn SoC, không chỉ gọi ALU riêng lẻ. Chương trình phải đi qua fetch, decode, register file, execute, commit, bus và môi trường trap. Ba core TMR nhận cùng chương trình và chạy lockstep theo thiết kế.

## 2. Phân chia trách nhiệm

| Thành phần | Input / output và nhiệm vụ |
|---|---|
| `sim/cases.txt` | Mỗi dòng `group\|tag\|image\|plusargs`; điều khiển case và cấu hình FI |
| `sw/isa_tests/build_isa_tests.py` | Build ISA từ source đã pin, xác minh entry point/image, ghi manifest |
| `scripts/sim/run_sim.tcl` | Chọn case, đọc file list, dựng snapshot, truyền plusargs, ghi log/summary |
| `filelist/rtl.f`, `filelist/tb.f` | Danh sách nguồn thực sự được compiler mô phỏng đọc |
| `tb/tb_top.v` | Instantiate SoC, clock/reset, loader RAM, monitor kết thúc và verdict |
| `tb/tb_fault_inject.svh` | Task chèn lỗi, theo dõi detection/recovery và báo cáo cuối |
| `tb/tb_spi_flash.svh` | Flash SPI mô phỏng cho nhóm boot SPI |
| `tb/tb_signature.svh` | Xuất vùng signature của ba bản ITCM khi có metadata |
| `scripts/sim/check_signature.py` | Đối chiếu từng word với reference upstream trên host |
| Firmware ISA | Tự tạo toán hạng, thực thi lệnh, đối chiếu kết quả mong đợi |
| `scripts/vivado/wave_debug.tcl` | Nhóm tín hiệu debug trong Waveform |
| `scripts/vivado/open_isa_wave.tcl` | Mở WDB đã lưu, không chạy lại thiết kế |

Không có UVM agent/scoreboard hoặc mô hình Spike trong flow này. Các test ISA/CPU tự kiểm tra trên DUT. Nhóm architectural có thêm checker Python độc lập: testbench xuất signature của ba bản ITCM và runner so sánh với reference upstream cố định. Xem [CPU và riscv-arch-test](cpu-arch-testing.md) để biết adapter, điều kiện PASS và cách chạy.

## 3. Hai giai đoạn biên dịch khác nhau

### Firmware: Assembly thành mã máy RISC-V

Source RV32 include các test dùng chung và macro cục bộ. GCC tạo ELF với `_start = 0x80000000`. Build tắt GNU build-id vì một số toolchain đặt note trước `.text.init`, làm CPU boot vào dữ liệu thay vì lệnh. Script kiểm tra `_start` trước khi cho phép xuất image.

Địa chỉ CPU trong ELF được giữ nguyên để debug. Bản hex xuất ra được trừ `0x80000000` để dùng làm index mảng `itcm_mem`. Symbol `write_tohost` được ghi vào `.tohost`; **đó là địa chỉ code**, khác với biến dữ liệu `tohost`.

### RTL: Verilog/SystemVerilog thành snapshot XSim

`xvlog` biên dịch các module, `xelab` resolve hierarchy/tham số và liên kết snapshot `tb_top_sim`. Đây là bước có thể gặp lỗi host linker `crti.o`. Sau đó `xsim` mới bắt đầu thực thi mô hình phần cứng và chương trình ISA.

Runner đặt `DISABLE_SV_ASSERTION`. Vì vậy kết quả regression hiện tại không được diễn giải thành kết quả assertion coverage hoặc formal verification.

## 4. Clock, reset và boot

`tb_top` tạo clock `clk` với chu kỳ 4 ns và `lfextclk` với chu kỳ 66 ns; `rst_n` được nhả sau 120 ns. CPU còn đi qua logic clock/reset của SoC. Startup E203 cấu hình PLL/bộ chia nên clock CPU không luôn có cùng chu kỳ với clock testbench.

Nhánh ISA/FI thông thường dùng image ITCM đã nạp. Nhóm SPI compile thêm `SPI_LOAD`, nạp loader/payload vào mô hình flash và dùng boot từ SPI. Các tín hiệu boot được chọn trong kết nối instance SoC của testbench.

Trong nhánh ITCM, khi không bật `+BENCH`, sau khi chờ `meie_r` của core 0, testbench còn tạo xung ngắt GPIOA 100 ns. Không có FI_TARGET nghĩa là không chủ động chèn lỗi FI, không có nghĩa mọi kích thích ngoại vi đều bị tắt.

## 5. Bộ nạp bộ nhớ

Trình tự nhánh không có `SPI_LOAD`:

1. `$readmemh` đọc `<TESTCASE>.riscv.verilog` vào mảng byte trung gian.
2. `tcm_zero_all` xóa ITCM/DTCM của ba bản sao.
3. Mỗi tám byte được ghép thành một word ITCM 64 bit little-endian.
4. `tcm_write_itcm` ghi word vào cùng index của ba RAM ITCM.
5. Byte chưa khai báo được thay bằng zero qua `tb_x2zero`.

Đây là truy cập phân cấp trực tiếp vào `mem_r` trong mô phỏng. Không có firmware UART/JTAG downloader trong đường nạp này. Script xuất image kiểm tra byte không vượt dung lượng ITCM của cấu hình hiện tại.

Ví dụ địa chỉ CPU `0x80000008` tương ứng byte offset 8 trong image, tức word ITCM thứ 1. Không nhầm byte offset với index word 64 bit.

## 6. Cách kiểm tra ngữ nghĩa một lệnh

Trong ADD, macro `TEST_RR_OP(testnum, add, expected, a, b)` thực hiện:

```text
nạp a và b vào thanh ghi
    → thực thi add
    → nạp hằng expected
    → ghi testnum vào gp
    → bne result, expected, fail
```

Các source khác dùng macro phù hợp với branch/jump, load/store, immediate, bypass hoặc thanh ghi `x0`. `fence_i` dùng mã tự sửa và đồng bộ instruction fetch. Các tình huống là directed tests; seed không tự biến chúng thành một chiến dịch random ISA.

Đây là cơ chế self-checking: lỗi nghiêm trọng ở lệnh so sánh/điều khiển cũng có thể ảnh hưởng đường báo kết quả. Nó không cung cấp đối chiếu độc lập từng instruction-retirement như differential testing với ISS.

## 7. Completion monitor và PASS/FAIL

Firmware ISA/CPU đặt `x3/gp = 1` khi PASS. Khi FAIL theo macro chuẩn, giá trị là `(testnum << 1) | 1`. Cả hai nhánh ISA/CPU gọi `ecall`, trap handler đi vào vòng lặp `write_tohost`. Adapter architectural dùng nhánh trực tiếp đến `write_tohost` sau khi so sánh signature, không dùng ECALL để báo hoàn tất.

Monitor lấy PC từ đầu vào commit ALU của core 0 và kiểm tra `pc_vld` cùng `pc == tohost_pc`, lấy mẫu theo `hfclk`. Khi bộ đếm đạt 8, nó đọc `x3`, gọi kiểm tra FI cuối nếu đã compile hỗ trợ và đánh giá:

```verilog
(x3 == 1) && fi_ok && spi_ok && signature_ok
```

Tám lần lấy mẫu này không được coi là tám instruction retire độc lập: monitor không dùng đầy đủ handshake commit và clock lấy mẫu có thể khác clock CPU.

`fi_final_check` xuất trạng thái so sánh core, voter và bộ nhớ, đồng thời áp dụng các điều kiện phù hợp chế độ FI. Khi FI tắt, không phải tất cả điều kiện phục hồi dành cho FI đều được áp dụng. Đọc trường `reason` và verdict trong `[FI-RESULT]`, không chỉ nhìn số lần recovery.

Nếu có metadata signature, testbench xuất dump trước khi báo kết quả; `signature_ok` xác nhận vùng địa chỉ/file dump hợp lệ. Python checker được gọi sau XSim để xác nhận nội dung, và ghi thêm `TEST_FAIL` khi mismatch.

Runner đọc log: có `TEST_PASS` và không có `TEST_FAIL` mới là PASS. Thiếu PASS, timeout hoặc simulator không hoàn tất đều không được coi là thành công. Ngoài watchdog của phần FI, `tb_top` có giới hạn thời gian mô phỏng cứng 40 ms.

## 8. Fault injection và SPI trong cùng testbench

Các nhóm hiện tại:

| Nhóm | Số case mặc định | Nhiệm vụ |
|---|---:|---|
| `isa` | 39 | Kiểm tra lệnh trong điều kiện không chủ động chèn lỗi |
| `cpu` | 29 | M/A/C, CSR, trap, counter và phụ thuộc pipeline |
| `arch` | 68 | Signature từ bộ riscv-arch-test 2.0, kiểm tra ba bản ITCM trên host |
| `fi` | 66 | Lỗi RF/CSR/PC/bus, ngắt, TCM/controller/scrubber và phục hồi |
| `spi` | 6 | Boot SPI, chạy chương trình và các kịch bản phục hồi liên quan |

FI đọc `FI_TARGET`, `FI_CORE`, `FI_BIT`, thời điểm và chế độ; chèn lỗi qua đường phân cấp vào DUT. Monitor ghi thời điểm phát hiện, bắt đầu/kết thúc recovery và trạng thái cuối. Các probe `pw_*` đưa những tín hiệu sâu ra top để quan sát thuận tiện.

Nhóm SPI có flash model và kiểm tra boot riêng. Thư mục `build/isa/images` chứa image ISA/CPU/arch đã build; không dùng nó để chạy `-group all` nếu chưa cung cấp cả firmware FI và loader SPI.

## 9. Waveform cần quan sát

| Nhóm tín hiệu | Ý nghĩa khi đọc waveform |
|---|---|
| `clk`, `rst_n`, `pw_clk` | Phân biệt clock testbench, reset và clock CPU |
| `pc`, `pc_vld`, `tohost_pc` | Luồng lệnh và điểm kết thúc quan sát từ core 0 |
| `x3`, `pc_write_to_host_cnt`, `fi_ok`, `spi_ok` | Kết quả và điều kiện hoàn tất |
| `pw_pc_core0/1/2` | So sánh tiến trình PC của ba core |
| `pw_voter_error` | Phát hiện đầu ra core lệch theo voter |
| ITCM `cmd_valid/ready/addr`, `rsp_valid/ready/rdata` | Instruction fetch và đáp ứng |
| DTCM command/response | Load/store dữ liệu |
| HMR/recovery/PLIC/TCM probe | Chỉ số chẩn đoán lỗi, ngắt và phục hồi |

Dùng `.dump` từ cùng ELF với image đang chạy để ánh xạ địa chỉ PC về `test_N`. Nếu cần chứng minh lệnh đã commit, quan sát valid/ready và tín hiệu commit của đúng core trên clock CPU; không chỉ nhìn PC đã xuất hiện ở fetch.

## 10. Phạm vi kết luận và giới hạn

PASS xác nhận các tình huống có trong các chương trình đã chạy trên cấu hình RTL cụ thể. Nó không chứng minh bao phủ đầy đủ ISA, mọi hazard, đặc quyền, M/A/C, tất cả ngoại vi hoặc mọi lỗi TMR. Bộ hiện tại không xuất tỷ lệ functional/code coverage, không kiểm tra timing vật lý và không thay cho thí nghiệm bức xạ.

Các trường `cycle_count`, `valid_ir_cycle` được lấy mẫu theo clock testbench. Do startup đổi clock CPU, không lấy tỷ số của chúng làm IPC/CoreMark/DMIPS. Đánh giá hiệu năng cần bộ đo riêng với miền clock và phạm vi đo được xác định rõ.

## Campaign trạng thái G5

[Flow RF/CSR/pipeline](g5-state-faults.md) bổ sung `FI_TARGET=ir` để đảo bit trong instruction register đang valid, `FI_STATE_AUDIT` để ghi bằng chứng before/after/readback và CSR cuối. `tb_benchmark.svh` hỗ trợ `BENCH_FRAME_CRC` để so output từng periodic job trên cả ba bản ITCM. Các monitor mới bật theo plusarg, không thay stimulus của regression thông thường. Runner lưu signature riêng theo tag và xóa signature tạm trước mỗi trial để tránh sử dụng dữ liệu cũ sau timeout.

## Monitor và injection cho controller recovery

`tb/tb_control_fault.svh` hoạt động khi có `CONTROL_AUDIT`/`CONTROL_FI`, theo dõi recovery không kết thúc trước done, số cạnh reset trước restore và giới hạn hoàn tất directed. `sim/control_fi_cases.txt` chạy CRC với oracle độc lập. Xem [formal FI và replay](control-formal-testing.md) để phân biệt query cấp khối với hai sự kiện lỗi ở cấp SoC.
