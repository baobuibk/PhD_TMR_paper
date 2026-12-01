# TMR-oriented CPU V1: hiện thực và kiểm chứng

V1 là lõi điều khiển dẫn xuất từ E203, dùng cho điều khiển/giám sát và phối hợp recovery, trong khi các tác vụ tính toán lớn có thể chạy trên bộ xử lý payload riêng. [Kiến trúc chi tiết](control-core-architecture.md) phân biệt baseline một core và ba replica TMR. Bản này giữ pipeline IFU/EXU, 32 GPR, M, C, OITF hai entry và TCM 64 KiB; loại A và chuẩn hóa biên trạng thái/phục hồi.

## Thay đổi thực tế

| Thành phần | V1 |
|---|---|
| Core top | `rtl/core/tmro_ctrl_core.sv`; dùng execution body kế thừa `e203_core_body.vh` |
| Contract | `tmro_core_pkg.sv`: recovery command, voted CSR và observation; strobe là enable, không phải ACK ready/valid |
| ISA | RV32IMC_Zicsr_Zifencei, ABI ilp32; `misa=0x40001104` |
| CSR restore | 16 địa chỉ thay 21; bỏ ghi các hằng nhận dạng/profile |
| TMR | Ba core độc lập, qualified voting, shadow và TCM triplicated; giữ PLIC recovery và F-2H supervisor |
| Đối chứng | `TMRO_LEGACY_E203` / simulator `-profile e203`: A bật và 21 CSR restore slot |

Không bỏ divider, debug, predictor hay chuyển LSU sang blocking trong V1. NICE vốn đã tắt. Giảm slot CSR không chứng minh giảm latency tổng thể vì RF 32 slot vẫn chạy song song. Không coi pipeline variable-latency là một cơ chế chịu lỗi riêng.

## Phương pháp kiểm thử

Các run mới nằm ở `build/tmro-v1/`, tách khỏi toàn bộ kết quả F-2/F-2H trước đó. Regression một core và TMR dùng firmware build lại với IMC; ký hiệu PASS architectural yêu cầu host so sánh signature độc lập. Mười test A dương tính được chạy trên profile đối chứng. Một chương trình V1 kiểm tra 44 raw encoding LR/SC/AMO, yêu cầu trap illegal instruction, EPC đúng và không đổi register đích/bộ nhớ.

Monitor restore dùng tập địa chỉ độc lập với bảng trong RTL, phát hiện địa chỉ trùng/sai/thiếu và kiểm tra 16 strobe tại cả ba core khi hoàn tất. Follow-up dùng cùng oracle PI số nguyên độc lập: 32 command trên GPIO pad, kết quả ba bản memory, checksum và deadline tổng hợp. Một observation về CSR latent vẫn được phân loại riêng; PASS của case đó không có nghĩa phát hiện/repair được CSR latent.

Benchmark so sánh cùng binary IMC giữa hai profile: sáu kernel trên single/TMR và bốn tình huống recovery trên mỗi profile TMR. Functional PASS và deadline miss là hai kết quả riêng. Không công bố CoreMark score từ các kernel này.

## Kết quả regression V1

[Manifest kiểm chứng chức năng](data/tmro-v1/validation.json) giữ hash log/image và hai lần sửa kỳ vọng test.

| Campaign mới | Kết quả sau sửa oracle | Phạm vi |
|---|---:|---|
| V1 single core | 127/127 | 39 ISA, 20 CPU, 68 architectural signature |
| V1 TMR tích hợp | 232/232 | 127 trường hợp trên + 66 FI + 6 SPI + 13 safety + 20 follow-up |
| Đối chứng E203 | 12/12 | 10 A dương tính + 2 bài PI cùng binary |

Lượt đầu có hai FAIL ở `cpu-csr-id` (single/TMR) vì test còn yêu cầu `misa=0x40001105` của IMAC. V1 trả đúng `0x40001104`. Test được sửa theo `__riscv_atomic`, build lại và chạy lại cả hai; log FAIL ban đầu được giữ, không gán thành PASS. RTL/TB/filelist không thay đổi giữa campaign và rerun.

Monitor xác nhận **63 chuỗi CSR restore hoàn tất**, mỗi chuỗi đủ 16 địa chỉ và 16 strobe tại từng core. Trong 20 follow-up, **19 case có đủ oracle PI/GPIO/memory**, response 1.884–1.885 edge ≤ deadline 2.400; case flash image lỗi còn lại kiểm tra LOCKED. Một case trong 19 là **latent CSR observation**, không phải bằng chứng phát hiện hay repair lỗi đó. Hai case supervisor state/timer từng lỗi trước F-2H đều PASS khi tích hợp V1. Không chạy lại hay cộng 453 trial unit F-2H lịch sử vào các mẫu số này.

## Critical task và lỗi thứ hai trên V1

![32 command PI so với oracle độc lập](img/tmro-v1/pi-outputs.svg)

![Stored RF SEU và phục hồi sau critical task](img/tmro-v1/f2-control-rf-single.svg)

Case stored RF SEU hoàn thành đủ 32 command đúng tại GPIO pad và ba bản memory, checksum 91.088; response 1.885 hfclk edge ≤ deadline tổng hợp 2.400 edge. Firmware giữ critical handler trước khi claim HMR; restore vẫn hoàn tất theo policy.

![Hai stored RF SEU: safe escalation và reset](img/tmro-v1/f2-rf-double-gap8.svg)

![Phóng to: ISOLATE trước RESET](img/tmro-v1/f2-rf-double-gap8-zoom.svg)

`critical` là marker phần mềm trong RF, có thể còn bằng 1 khi CPU đang reset; dùng `state`/`reset` để đọc trạng thái thực thi.

Trong case gap8, mutation thứ hai ở edge 186, fatal quan sát được ở edge 236. Supervisor đưa đầu ra về safe và reset; job đang chạy bị hủy, job mới sau boot hoàn thành đúng trong 1.884 edge. Khoảng cách này cho thấy lỗi vật lý thứ hai không nhất thiết được phát hiện ngay khi bit bị lật. Waveform là mẫu RTL thực đo, không phải sơ đồ thời gian minh họa.

## Benchmark cùng binary

[Manifest benchmark và hash từng log/image](data/tmro-v1/benchmarks.json).

**32/32 lượt PASS về chức năng**: 24 lượt không lỗi (sáu kernel × hai profile × single/TMR) và tám lượt recovery (bốn tình huống × hai profile). Các giá trị chu kỳ dưới đây giống nhau ở cả bốn cấu hình không lỗi:

| Kernel | Chu kỳ vùng đo |
|---|---:|
| CRC | 36.932 |
| FIR | 12.626 |
| Matrix | 13.206 |
| Sort | 10.576 |
| Copy | 6.333 |
| Periodic, năm frame | 48.274 |

| Tình huống TMR | Chu kỳ E203 = V1 | Restore E203 = V1 |
|---|---:|---:|
| CRC immediate | 36.984 | 40 |
| CRC claim IRQ | 37.092 | 45 |
| CRC watchdog | 36.984 | 40 |
| Periodic claim IRQ | 48.286 | 45 |

Case periodic có lỗi trả kết quả đúng nhưng frame đầu có response **8.418 > deadline 8.350 chu kỳ** ở cả hai profile; bốn frame sau không miss. Đây là một deadline miss trên năm frame của từng lượt, không phải tất cả tác vụ đã đáp ứng thời gian thực. Benchmark dùng clock mô phỏng 4 ns để đo chu kỳ; không coi đó là Fmax FPGA. Việc rút năm slot CSR chưa giảm latency toàn recovery trong các trường hợp đối chứng này.

## Kết quả implementation CPU OOC

[Manifest tổng hợp, source hash và báo cáo Vivado](data/tmro-v1/results.json). Vivado 2026.1, Kintex-7 `xc7k325tffg900-2`, cùng top `e203_cpu_top`, clock 20 ns và directives; cả bốn cấu hình route đầy đủ, không có routing error.

| Profile | Cấu hình | LUT synth | LUT route | FF route | BRAM36 | DSP | WNS ns | WHS ns |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| e203 | single | 4,066 | 4,172 | 1,967 | 32 | 0 | +1.162 | +0.149 |
| e203 | tmr | 19,533 | 19,974 | 10,881 | 96 | 0 | +0.426 | +0.071 |
| tmro | single | 3,791 | 3,808 | 1,928 | 32 | 0 | +1.084 | +0.111 |
| tmro | tmr | 18,692 | 19,108 | 10,758 | 96 | 0 | +0.316 | +0.083 |

V1 giảm **8,72% LUT / 1,98% FF** ở baseline single, và **4,34% LUT / 1,13% FF** ở TMR so với đối chứng. BRAM/DSP không đổi. Cả bốn đạt ràng buộc setup/hold OOC 50 MHz (TNS = 0); setup margin V1 thấp hơn nhẹ. Không coi đây là tăng Fmax. Synthesis xác nhận ba core TMR riêng: E203 1.812 FF/core, V1 1.771 FF/core; điều này không chứng minh physical separation chống MBU.

Đối chứng là profile A/21-slot trên cùng source revision, gồm các refactor dùng chung; không phải netlist stock E203 upstream. Đây là một implementation cho mỗi cấu hình, không phải thống kê nhiều seed hoặc ablation để tách riêng lợi ích bỏ A, CSR schedule và contract. Giao diện typed chủ yếu cải thiện ranh giới thiết kế; phần trăm tài nguyên là kết quả của toàn bộ thay đổi V1. Top OOC không gồm PLIC/supervisor/ngoại vi SoC; không suy ra cải thiện power hoặc radiation cross-section.

Rebuild từ source cuối cùng cho 160 byte image V1: chỉ `cpu-csr-id` thay đổi do sửa oracle; 159 image còn lại, SPI loader và 10 image A đối chứng giống bản đã chạy. Hai smoke case trên mỗi single/TMR xác minh default profile và lọc A sau thay đổi tooling. [Đối chiếu rebuild](data/tmro-v1/rebuild-equivalence.json) và [kết quả smoke](data/tmro-v1/tooling-results.json) được giữ riêng với mẫu số regression chính.

## Tái tạo

Chạy từ `RISCV/e203_tmr/e203_tmr/`; cài Vivado, đặt `XILINX_VIVADO` và prefix GCC RISC-V trước. Script build không ghi đè fixture cũ:

```bash
python scripts/sim/build_tmro_v1.py --work build/tmro-rebuild --prefix riscv64-unknown-elf-
```

Dùng runner theo profile cho các nhóm ISA/CPU/arch; runner loại test A dương tính khi chọn V1:

```bash
python scripts/sim/run_cpu_arch.py --groups isa cpu arch --profile tmro --core single --images build/tmro-rebuild/images --work build/tmro-single --jobs 3
python scripts/sim/run_cpu_arch.py --groups isa cpu arch fi spi safety --profile tmro --core tmr --images build/tmro-rebuild/images --work build/tmro-tmr --jobs 3
```

Chạy thêm toàn bộ follow-up/flash/fail-safe và đối chứng A trên các image vừa build:

```bash
python scripts/sim/run_tmro_validation.py --work build/tmro-recheck --images build/tmro-rebuild/images --legacy-images build/tmro-rebuild/legacy-atomic/images --jobs 3
```

Campaign tích hợp đầy đủ dùng `run_tmro_validation.py` và manifest `sim/cases.txt`, bao gồm cả `followup`/`followup_spi`. Báo cáo giữ nguyên snapshot nguồn, hash image/log và đối chứng; không dùng số PASS của campaign trước làm kết quả V1.

## Phạm vi FPGA

`measure_tmro_v1.tcl` so sánh bốn cấu hình (`e203|tmro` × `single|tmr`) tại top `e203_cpu_top`, cùng part `xc7k325tffg900-2`, clock 20 ns và implementation directives. Top OOC gồm CPU/TCM/TMR, **không gồm PLIC, safety supervisor và ngoại vi toàn SoC**. Báo cáo kiểm tra ba bank FF core được giữ độc lập. Timing OOC không thay thế signoff board/full-SoC; chưa đo power, chiếu xạ hoặc reliability theo bitstream.

```bash
vivado -mode batch -nojournal -nolog -source scripts/vivado/measure_tmro_v1.tcl -tclargs tmro tmr build/tmro-route route
```
