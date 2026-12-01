# Lộ trình triển khai kiểm thử E203 TMR

**Cập nhật F-2H:** đã sửa trạng thái lưu và latch giữ safe của supervisor. [Kết quả sau sửa](supervisor-hardening.md): 97/97 CPU/arch và 20/20 ca SoC PASS; hai phản ví dụ supervisor đã vượt qua. [Kết quả trước sửa](f2-followup-testing.md) được giữ riêng để đối chiếu.

Trang này chuyển các đề xuất kiểm thử thành các giai đoạn triển khai có đầu vào, công việc, tiêu chí nghiệm thu và artifact. Đây là lộ trình triển khai; phần G1 đã có test CPU và architectural tests, kết quả thực tế được tách riêng tại [CPU và riscv-arch-test](cpu-arch-testing.md). G5 đã có số liệu RTL và campaign directed RF/CSR/pipeline; các phần chưa đạt đủ phạm vi vẫn được giữ trong kế hoạch.

Phạm vi dự án: `RISCV/e203_tmr/e203_tmr/`. Đọc cùng [hướng dẫn chạy ISA](isa-testing.md), [kiến trúc testbench](testbench-architecture.md) và đặc tả `doc/e203_tmr_spec.md` trong thư mục dự án.

**Cập nhật Monte Carlo/Pareto:** đã hiện thực pilot RF/CSR cho CRC/periodic, ba policy ghép cặp và khoảng tin cậy phân tầng. Xem [phạm vi, kết quả và tái lập](monte-carlo-pareto-testing.md). Đây là 32 draw/96 policy trial, chưa thay cho các campaign rộng hơn trong lộ trình.

## 1. Điểm xuất phát và thứ tự ưu tiên

| Hạng mục hiện tại | Trạng thái đã biết |
|---|---|
| 39 chương trình ISA RV32UI | Đã bổ sung source có provenance, build lại, chạy 39/39 PASS và xuất 39 WDB ngày 2026-11-04 |
| 66 case FI, 6 case SPI | Đã chạy lại sau sửa CSR/decoder/startup: 66 FI và 6 SPI PASS; xem báo cáo CPU/arch |
| Builder ISA | Hỗ trợ `--group isa/cpu/arch/all`; đã thêm M/A/C, CSR/exception và adapter signature |
| Runner | Có `-images`, `-only`, `-work`, `-dump`; nhóm đang dùng là `isa`, `cpu`, `arch`, `fi`, `spi` |
| ISS đối chiếu, random instruction, campaign thống kê | Chưa tích hợp trong flow vừa kiểm chứng |

Thứ tự triển khai đề xuất:

```text
G0: baseline và yêu cầu
  → G1: RV32M → RV32C → CSR/exception → RV32A
  → G2: recovery tại biên lệnh và giao dịch bus
  → G3: shadow/voter/controller và lỗi vĩnh viễn
  → G4: workload có signature và campaign FI thống kê
  → G5: benchmark hiệu năng, overhead và deadline
```

Đối chiếu ISS có thể bắt đầu sau G1, phát triển song song với G2/G3. Không cần chờ tích hợp toàn bộ UVM mới bổ sung directed tests. Không dự kiến ngày hoàn thành ở đây; chỉ chuyển giai đoạn khi đạt tiêu chí nghiệm thu tương ứng.

## 2. G0 — Chốt baseline và yêu cầu kiểm chứng

### Công việc

1. Ghi revision RTL, cấu hình `rtl/core/config.v`, phiên bản compiler/simulator, linker script và checksum image.
2. Đối chiếu cấu hình RTL, `misa` và phiên bản ISA/privileged được thiết kế hỗ trợ; không mặc định E203 cũ đáp ứng mọi yêu cầu của đặc tả mới nhất.
3. Giữ kết quả 39 ISA đã có làm baseline. Chạy lại nhóm FI và SPI để lập baseline hiện tại cho phần phục hồi.
4. Tạo ma trận yêu cầu → tình huống → test tag → kết quả → log/WDB. Gắn ID `K-nn`/`REQ-*` khi có căn cứ trong đặc tả; giữ ID nội bộ cho yêu cầu mới.
5. Chốt mô hình lỗi: transient/permanent, vị trí, số lỗi đồng thời, các pha được phép chèn và hành vi mong đợi nếu vượt khả năng sửa lỗi.

Lệnh hiện có để chạy FI/SPI, sau khi nạp môi trường Vivado theo trang ISA:

```bash
cd /home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -group fi -work build/baseline-fi -dump probes

vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -group spi -work build/baseline-spi -dump probes
```

Hai lệnh trên mô tả flow dùng image sẵn trong `sw/images/`. **Với RTL đã bật kiểm tra CSR, phải build lại firmware và thêm `-images build/cpu-fix-fi-images` theo [hướng dẫn CPU/arch](cpu-arch-testing.md); image cũ có startup ghi CSR không tồn tại.** Không truyền `-images build/isa/images` vì thư mục đó không chứa đủ firmware FI/SPI. Kết quả từ image sẵn phải được ghi rõ; để tuyên bố tái lập hoàn toàn từ source cần kiểm chứng riêng script build FI/loader và toolchain của chúng.

### Tiêu chí nghiệm thu

Baseline có summary đầy đủ, các FAIL được phân loại và không bị bỏ qua. Mỗi yêu cầu sắp kiểm tra có một tiêu chí đúng/sai cụ thể, không chỉ là “chương trình chạy xong”.

## 3. G1 — Mở rộng kiểm thử CPU

**Đã triển khai:** 29 case CPU và 68 case riscv-arch-test, builder, kiểm tra signature độc lập ba bản ITCM, runner song song và waveform. [Hướng dẫn và kết quả](cpu-arch-testing.md) ghi rõ các loại trừ và lịch sử sửa năm FAIL. Sau sửa CSR/decoder/startup, 136/136 case ISA/CPU/arch PASS. Checklist bên dưới vẫn là phạm vi nghiệm thu đầy đủ, gồm coverage chưa được các case hiện tại chứng minh.

### 3.1. Chuẩn bị flow build trước khi thêm case

1. Chọn bộ source phù hợp từ `riscv-tests` hoặc architectural tests; pin commit, giữ license và ghi checksum. Nếu dùng framework khác, bổ sung adapter thay vì giả định macro tương thích.
2. Mở rộng `sw/isa_tests/build_isa_tests.py`: ánh xạ họ test sang thư mục source và cấu hình build; bỏ giới hạn cứng chỉ nhận `rv32ui-p-*` theo cách có kiểm tra rõ ràng.
3. Giữ kiểm tra `_start = 0x80000000`, tắt build-id, kiểm tra phạm vi image và lấy `write_tohost` thực tế. Với test dùng signature/protocol khác, thêm đường thu kết quả phù hợp.
4. Thêm case vào `sim/cases.txt` sau khi source và image có thể tạo được. Tiếp tục dùng nhóm `isa` ở giai đoạn đầu; không đặt tên nhóm mới rồi coi runner/build đã tự hỗ trợ đầy đủ.
5. Chạy từng case mới trước, sau đó chạy regression toàn bộ để kiểm tra môi trường startup/trap dùng chung không bị ảnh hưởng.

### 3.2. Ma trận test cần bổ sung

Cập nhật ngày **2026-11-04**, đối chiếu `sim/cases.txt`, source và `build/cpu-fix-verification.json`. Các bộ dưới đây đã có test thực thi; cột cuối ghi phần cần mở rộng. **PASS của các case hiện tại không đồng nghĩa đã phủ hết mọi tình huống của bộ lệnh hoặc vi kiến trúc.**

| Bộ test | Case đã có và kết quả | Phạm vi đã kiểm tra | Cần bổ sung / tiêu chí kiểm chứng tiếp theo |
|---|---|---|---|
| RV32M | `rv32um-p-*`: 8/8 PASS; `arch-m-*`: 8/8 PASS | `mul/mulh/mulhsu/mulhu`, `div/divu/rem/remu`; directed tests và signature upstream | Quét stall, flush, ngắt và recovery quanh phép toán nhiều chu kỳ; kiểm tra kết quả không bị mất hoặc commit hai lần |
| RV32C | `rv32uc-p-rvc`: 1/1 PASS; `arch-c-*`: 27/27 PASS; `cpu-compressed-hints`: 1/1 PASS | Lệnh nén số nguyên trong bộ đã tích hợp; HINT đích x0; C.JR/C.JALR/C.EBREAK và một số encoding reserved | Lập coverage cho mọi encoding hợp lệ/reserved theo phiên bản ISA đã chọn; quét chuỗi 16/32 bit và fetch vắt qua biên word khi stall/flush/recovery; kiểm tra PC kế tiếp và không mất/lặp lệnh |
| CSR/exception | `cpu-csr-*`, `cpu-traps`, `cpu-misaligned`: 7/7 PASS; `arch-privilege-*`: 2/2 PASS | CSR read/write/set/clear/immediate, CSR định danh, quyền truy cập chỉ đọc/không tồn tại/debug ngoài debug mode; illegal, ECALL/EBREAK, MRET; load/store lệch hàng và thông tin trap | Hoàn thiện ma trận CSR theo cấu hình và chế độ debug; kiểm tra không có side effect khi truy cập illegal; quét ngắt/recovery quanh CSR và trap/MRET, đối chiếu cause, EPC và trạng thái ngắt |
| RV32A | `rv32ua-p-*`: 10/10 PASS | Các AMO word và LR/SC trong riscv-tests đã nhập | Thêm kiểm tra hủy reservation quanh trap/recovery và tranh chấp bộ nhớ khi cấu hình hỗ trợ; kiểm chứng `aq/rl` bằng tình huống có oracle về thứ tự bộ nhớ. Chưa tích hợp architectural A suite |
| Counter | `cpu-counters`: 1/1 PASS | Đọc/ghi `mcycle/minstret` và phần high; dừng qua `counterstop` 0xbff riêng E203; kiểm tra tăng khi bật lại và carry từ low sang high | Đếm chính xác instruction retire bằng trace/monitor độc lập; xác minh freeze trong một khoảng thời gian, đọc 64 bit nhất quán khi rollover, hành vi khi WFI/debug/trap/recovery theo thiết kế. Test hiện tại chỉ yêu cầu counter tăng, chưa đo chính xác CPI |
| Pipeline | `cpu-pipeline`: 1/1 PASS | Store → load DTCM, load-use, chuỗi phụ thuộc ALU và branch vòng lặp; tổng 1–100 bằng 5050; đọc byte và ghi halfword | Điều khiển bus backpressure/response trễ; mở rộng dependency và branch liên tiếp, stall/flush/exception/recovery; dùng monitor commit và giao dịch để kiểm tra không deadlock, không mất/lặp instruction hoặc request/response |

Counter và pipeline là **hai test riêng**, không còn là hạng mục chưa triển khai. Source tương ứng: `sw/cpu_tests/counters.S` và `sw/cpu_tests/pipeline.S`. Các kiểm tra ngắt/bus/recovery đã có trong nhóm FI chưa thay thế cho coverage kết hợp có hệ thống của hai test này.

Ma trận trên liệt kê phần mở rộng G1; ngoài ra còn 39 ISA baseline, 30 architectural I và 1 Zifencei, đưa tổng ISA/CPU/arch lên **136/136 PASS**. Toàn bộ regression sau sửa đạt **208/208 case PASS**, gồm 66 FI và 6 SPI; kết quả FI C dùng lượt chạy lại với firmware đã sửa. Tám architectural case bị loại trừ vẫn được ghi riêng, không tính PASS. Xem [nguồn test, lệnh build/chạy và báo cáo](cpu-arch-testing.md).

Ưu tiên tiếp theo cho counter/pipeline: thêm monitor retire và kiểm tra freeze counter trước; sau đó stimulus bus stall/response trễ và scoreboard giao dịch; cuối cùng quét kết hợp với ngắt/recovery theo G2. Mỗi bước phải có oracle độc lập và tiêu chí mất/lặp rõ ràng trước khi ghi nhận coverage.

Misaligned access, privilege mode và CSR phải được kiểm tra theo cấu hình đã chốt ở G0. Không thêm mặc định test F/D, S-mode hoặc MMU nếu thiết kế không hỗ trợ.

### Tiêu chí nghiệm thu

- Mỗi tình huống có kiểm tra trạng thái kiến trúc, không chỉ xác nhận PC đã đi qua một đoạn code.
- Test exception mong đợi trap vẫn phải kết thúc bằng PASS nếu đúng cause/state; không nhầm với lỗi mô phỏng.
- Chạy lại bộ 39 ISA và các case mới; lưu manifest compiler, source, image và summary.
- Lưu waveform đại diện từng nhóm và waveform mọi FAIL; không bắt buộc dump toàn bộ mọi lượt phát triển.

## 4. G2 — Recovery ở biên lệnh và giao dịch bus

Giai đoạn này dùng các workload đã kiểm tra đúng khi không có lỗi. Mỗi tình huống FI phải có một lần chạy đối chứng cùng chương trình, input và cấu hình.

| Case đề xuất, chưa đăng ký | Cách tạo tình huống | Tiêu chí nghiệm thu |
|---|---|---|
| `fi-recover-fetch-boundary` | Quét thời điểm lỗi quanh lệnh 16/32 bit và biên word fetch | Resume đúng PC, signature cuối đúng; đưa các tình huống K-30 vào regression tái lập |
| `fi-recover-muldiv` | Lỗi trước/trong/sau phép toán nhiều chu kỳ | Không mất kết quả hoặc commit hai lần |
| `fi-recover-bus-stall` | Điều khiển backpressure và response trễ khi đang load/store/fetch | Không deadlock; số request/response và thứ tự phù hợp giao thức |
| `fi-drain-timeout` | Giữ điều kiện chưa quiet đủ lâu để chạm timeout | Flag/counter đúng; đánh giá PC/state sau forced freeze, không tự giả định phục hồi chính xác |
| `fi-mmio-once` | Chèn lỗi quanh ghi ngoại vi có side effect | Một thao tác logic gây đúng số side effect mong đợi, không ghi lặp |
| `fi-irq-phase-sweep` | Quét ngắt quanh drain, reset pipeline, restore và done | Không mất hoặc sinh ngắt giả; kiểm tra claim/complete và CSR |

### Công việc triển khai

1. Bổ sung điểm đồng bộ theo sự kiện phần cứng hoặc marker firmware; không chỉ chọn một `FI_TIME` cố định cho mọi workload.
2. Thêm monitor giao dịch vào `tb/`: đếm request được nhận (`valid && ready`), response và side effect thực sự tại peripheral model.
3. Bổ sung delay/backpressure có kiểm soát; mỗi thay đổi phải đúng giao thức và có seed hoặc lịch kích thích tái lập.
4. Dùng đặc tả K-16/K-24/K-26/K-27/K-30 làm đầu vào truy vết khi phù hợp. Phân biệt bài đã từng được ghi nhận trong đặc tả với bài hiện có trong regression tái lập.
5. Chạy đối chứng, FI một core, rồi quét đủ core và các pha liên quan.

### Tiêu chí nghiệm thu

Signature chương trình, trạng thái trap, giao dịch bộ nhớ và side effect đều đạt yêu cầu; timeout/recovery latency có giới hạn và được đo bằng clock CPU xác định rõ. Nếu đường drain timeout không đảm bảo trạng thái chính xác, ghi thành giới hạn/issue của thiết kế thay vì nới checker để PASS.

## 5. G3 — Kiểm tra chính cơ chế bảo vệ

Các tag dưới đây là tên đề xuất, chưa có lệnh chạy tương ứng trước khi triển khai.

| Case đề xuất | Phạm vi | Kết quả cần thu |
|---|---|---|
| `fi-shadow-rf`, `fi-shadow-csr` | Lỗi một bản shadow; lỗi tồn tại trước lần restore tiếp theo | Vote/restore có đúng không; lỗi được phát hiện hoặc còn tiềm ẩn bao lâu |
| `fi-voter`, `fi-controller` | Lỗi vào voter và FSM/counter điều khiển phục hồi | Phạm vi lỗi được phát hiện, lỗi làm sai trạng thái chung và lỗi không thể sửa |
| `fi-tcm-voter`, `fi-scrubber` | Logic vote bộ nhớ, địa chỉ và điều khiển scrub | Không sửa nhầm dữ liệu tốt; phát hiện/sửa lỗi theo yêu cầu |
| `fi-permanent-recur` | Lỗi lặp lại trước/sau cửa sổ retry và sau khi core bị mask | Retry, cờ permanent và ảnh hưởng của core bị mask lên voting |
| `fi-second-fault` | Lỗi thứ hai trong drain/reset/restore, cùng hoặc khác miền | Phân loại đúng phục hồi, phát hiện không sửa được, timeout hoặc sai âm thầm |
| `fi-scrub-collision` | CPU ghi/đọc vùng đang scrub, fault ngay trước/sau giao dịch | Không mất dữ liệu mới; trạng thái và địa chỉ lỗi đúng |

### Công việc triển khai

1. Mở rộng target injection và probe trong `tb/tb_fault_inject.svh`; ghi rõ thanh ghi/net được tác động và thời gian tồn tại lỗi.
2. Kiểm tra injection thực sự đã xảy ra: so sánh trước/sau, xác nhận force/release hoặc bit flip đúng đối tượng.
3. Tách lỗi một core, lỗi RAM, lỗi shadow và lỗi khối dùng chung thành các lớp riêng.
4. Bổ sung checker về tính hợp lệ của state, địa chỉ scrub, dữ liệu khôi phục và sự kiện voting; tránh chỉ dùng “ba core bằng nhau”.
5. Đối chiếu các vấn đề còn mở ở mục 8 của `doc/e203_tmr_spec.md`, đặc biệt K-8 và các giới hạn về permanent masking/shadow.

### Tiêu chí nghiệm thu

Mỗi lớp lỗi có kết quả và giới hạn được ghi rõ. Không đặt yêu cầu “mọi lỗi hai core đều phải sửa được”: trước hết phải xác định khả năng chịu lỗi được thiết kế cam kết. Nếu tìm thấy điểm lỗi đơn, giữ test phát hiện vấn đề và mở issue; không loại case khỏi thống kê để tăng tỷ lệ PASS.

## 6. G4 — Workload và campaign FI có thống kê

Đã có [runner directed RF/CSR/pipeline trên workload G5](g5-state-faults.md), với reference độc lập, xác nhận injection và phân loại lỗi tiềm ẩn. Đây là nền tảng cho G4; chưa phải campaign lấy mẫu thống kê hoặc quét ACE đầy đủ.

### 6.1. Workload có kết quả tham chiếu

Chuẩn bị CRC, FIR số nguyên, nhân ma trận nhỏ, sort và memory copy/checksum. Mỗi workload cần input cố định hoặc seed, vùng output và kết quả tham chiếu độc lập từ tính toán host hoặc mô hình đã kiểm chứng. Kiểm tra đầy đủ output khi khả thi; nếu dùng checksum/signature phải ghi rõ giới hạn phát hiện va chạm.

### 6.2. Phần còn lại để có campaign thống kê

1. Tạo danh sách trial trước khi chạy: workload, seed, target, core/copy, bit/address, thời điểm và pha chèn.
2. Chạy workload không lỗi để kiểm tra reference và xác định thời gian hoàn tất bình thường.
3. Chạy trial FI trong thư mục độc lập, có timeout hữu hạn và lưu toàn bộ cấu hình.
4. Thu output signature và báo cáo phần cứng, không lấy riêng x3 hoặc sự đồng thuận của ba core làm oracle duy nhất.
5. Tái chạy mọi FAIL/timeout với waveform; lưu seed và manifest để điều tra.
6. Tổng hợp theo lớp lỗi, miền trạng thái và pha thực thi trước khi đưa ra tỷ lệ chung.

Schema kết quả đề xuất:

```text
trial_id, rtl_revision, image_sha256, workload, input_seed,
fault_seed, target, core_or_copy, bit_or_address, fault_mode,
injection_time, injection_phase, injection_confirmed,
detected, recovery_completed, output_matches_reference,
timeout, classification, detection_cycles, recovery_cycles,
log_path, waveform_path
```

| Phân loại | Điều kiện diễn giải |
|---|---|
| Masked/no observable effect | Output đúng, không quan sát thấy sai lệch theo các monitor đã định nghĩa |
| Detected and recovered | Có phát hiện, hoàn tất recovery, output đúng |
| Detected but not recovered | Có phát hiện nhưng không đáp ứng tiêu chí phục hồi/kết quả |
| Silent data corruption | Output sai mà cơ chế phát hiện đang xét không báo lỗi |
| Timeout/hang | Không hoàn tất trong thời gian giới hạn |
| Invalid trial | Chưa chèn được lỗi, lỗi công cụ hoặc thiếu dữ liệu cần thiết để phân loại |

### Tiêu chí nghiệm thu

Tổng các nhóm kết quả khớp số trial; invalid trial được báo riêng, không tính thành PASS. Báo rõ mẫu số khi tính tỷ lệ phát hiện/phục hồi, phương pháp lấy mẫu và khoảng tin cậy phù hợp. Không suy rộng số lượng trial RTL thành độ tin cậy bức xạ hoặc cross-section vật lý.

Số trial nên bắt đầu bằng pilot đủ bao phủ các lớp dự kiến rồi tăng theo độ chính xác thống kê cần đạt; không coi một con số tùy ý là bằng chứng đã đủ coverage.

## 7. Nhánh bổ sung — Random instruction và đối chiếu ISS

Sau G1, có thể tích hợp bộ sinh như [RISCV-DV](https://github.com/chipsalliance/riscv-dv) hoặc một flow tương đương, pin phiên bản và cấu hình đúng E203. Đây là công việc mới, chưa có trong runner hiện tại.

Các bước cần làm:

1. Chốt ISA extensions, CSR, privilege, memory map và các hành vi không xác định/implementation-defined được phép.
2. Thêm trace retirement đáng tin cậy: PC, instruction, register write, trap và memory effect khi cần; dùng handshake và clock đúng.
3. Chuẩn hóa trace hoặc signature giữa DUT và ISS, kể cả mô hình ngắt và MMIO; không so sánh thời gian chu kỳ nếu ISS không mô hình hóa timing.
4. Chạy chuỗi ngắn trước, sau đó tăng độ dài và tổ hợp load/store/branch/dependency.
5. Lưu seed và rút gọn chương trình gây mismatch thành directed regression.

Nghiệm thu bằng khả năng tái lập và phát hiện mismatch thực, cùng báo cáo coverage theo tính năng. Chạy nhiều seed nhưng không biết đã kích thích gì không thay thế coverage.

## 8. G5 — Benchmark hiệu năng và ảnh hưởng của recovery

Đã bổ sung source, baseline single-core chạy được, runner, phép đo độc lập với CSR restore và phân tích kết quả. Xem [G5: flow terminal, dữ liệu và đối chiếu bài báo](g5-benchmark.md). Điểm CoreMark hợp lệ và PPA sau implementation vẫn là phần việc riêng chưa hoàn tất.

| Workload | Mục đích đo |
|---|---|
| CoreMark | Hiệu năng số nguyên của CPU, theo quy tắc công bố điểm của benchmark |
| CRC/FIR/matrix/sort | Hiệu năng ứng dụng và output correctness khi có lỗi |
| Memory copy/checksum | Ảnh hưởng của voting, scrubber và lưu lượng bộ nhớ |
| Tác vụ định kỳ có deadline | Jitter, thời gian đáp ứng và số lần trễ hạn khi recovery |

### Các bước

1. Port workload, kiểm tra output/reference, chốt compiler/flags/input và cách đo.
2. Xây dựng cấu hình so sánh: E203 single-core cùng checkout, TMR không lỗi, TMR có lỗi. Nếu cần đối chiếu upstream nguyên bản, tạo thêm baseline riêng và ghi revision. Xác nhận cấu hình single-core thực sự chạy được với testbench; không chỉ đổi macro rồi coi baseline tương đương.
3. Giữ clock, memory layout, wait-state và toolchain tương đương. Tách chi phí boot/startup khỏi vùng đo.
4. Dùng bộ đếm trên miền CPU hoặc timer đã hiệu chuẩn. Không dùng trực tiếp tỷ số `cycle_count/valid_ir_cycle` của testbench để công bố IPC.
5. Đo latency phát hiện/phục hồi, overhead và deadline miss theo từng lỗi/workload; ghi phân phối thay vì chỉ một giá trị trung bình.
6. Lưu cấu hình và artifact để tái tạo các bảng/đồ thị trong paper.

### Tiêu chí nghiệm thu

Mọi số liệu có đơn vị, điều kiện đo và baseline. Bản chạy rút ngắn để kiểm tra chức năng CoreMark phải được phân biệt với điểm benchmark hợp lệ theo [quy tắc CoreMark](https://github.com/eembc/coremark). Tài nguyên FPGA và timing sau implementation là phép đo riêng, không suy ra từ runtime XSim.

## 9. Quy trình chung khi thêm một test

1. **Định nghĩa yêu cầu:** trạng thái đầu, stimulus, kết quả mong đợi, timeout và reference.
2. **Thêm source:** ISA trong cây source có provenance; workload/FI đặc thù vào thư mục phù hợp trong `sw/`. Không giữ source lâu dài chỉ trong `build/`.
3. **Mở rộng build:** hỗ trợ đúng họ test, tạo ELF/image/`.tohost` hoặc adapter signature; giữ log và checksum.
4. **Thêm stimulus/monitor:** sửa `tb/` khi cần; thêm nguồn mới vào file list phù hợp. Đánh dấu thay đổi RTL stock bằng HMR/TMR theo quy ước dự án.
5. **Đăng ký case:** dùng `group|tag|image|plusargs`, tên lower-case và dấu gạch nối. Source/image phải tồn tại hoặc tái tạo được trước khi đưa case vào regression chính thức.
6. **Chạy có kiểm soát:** case không lỗi → case mới → nhóm liên quan → regression bảo vệ các chức năng dùng chung.
7. **Đánh giá:** phân biệt lỗi firmware, lỗi DUT, lỗi checker và lỗi môi trường. Khi sửa DUT, giữ lại case đã phát hiện lỗi.
8. **Cập nhật tài liệu:** trạng thái, revision, manifest, summary và các giới hạn chưa được kiểm chứng.

Tài liệu/test metadata nên được quản lý cùng source. ELF, log và WDB giữ trong `build/` hoặc kho artifact. Mặc định lưu waveform có chọn lọc; dump đầy đủ khi điều tra lỗi hoặc tạo bằng chứng đại diện, vì riêng 39 WDB ISA hiện tại đã khoảng 9,79 GiB.

## 10. Checklist theo dõi triển khai

| Mốc | Trạng thái tại thời điểm lập kế hoạch | Bằng chứng cần có khi hoàn tất |
|---|---|---|
| Baseline 39 ISA từ source | Đã kiểm chứng | Manifest build, 39 PASS, 39 WDB — xem trang ISA |
| G0: baseline FI/SPI hiện tại và ma trận yêu cầu | FI/SPI đã PASS sau sửa; ma trận truy vết đầy đủ còn cần hoàn thiện | Báo cáo CPU/arch và ma trận truy vết |
| G1: M/C/CSR/A/counter/pipeline | Đã sửa năm FAIL; 136/136 ISA/CPU/arch PASS; còn phạm vi coverage cần mở rộng | Source, manifest, signature, log/WDB và kết quả tại trang CPU/arch |
| G2: recovery boundary/bus/side effect | Cần mở rộng từ các case hiện có | Monitor giao dịch, phase sweep, kết quả reference |
| G3: lỗi trong cơ chế bảo vệ | Cần mở rộng từ các case hiện có | Campaign directed, báo cáo giới hạn và issue liên quan |
| G4: workload + campaign thống kê | Đã chạy 342 FI hợp lệ trên G5: 186 recovered, 42 masked/overwritten, 114 latent CSR. Phần thống kê/ACE chưa tích hợp | [Manifest, oracle độc lập, phân loại và waveform](g5-state-faults.md) |
| Random instruction + ISS | Chưa tích hợp | Trace/signature adapter, seed và mismatch regression |
| G5: benchmark và deadline | Đã đo RTL: 194/194 PASS; có deadline miss được báo cáo riêng. CoreMark hợp lệ/PPA chưa đo | [Source, flow, CSV/JSON, đồ thị và đối chiếu literature](g5-benchmark.md) |

Không chuyển trạng thái sang “đã kiểm chứng” chỉ vì đã viết source hoặc build thành công. Mỗi mốc phải có kết quả thực thi phù hợp với tiêu chí ở trên.

## 11. Nguồn tham khảo triển khai

- `doc/e203_tmr_spec.md`: các yêu cầu và vấn đề K-8, K-16, K-24, K-26, K-27, K-30, cùng mục còn mở; đối chiếu RTL hiện tại trước khi kết luận lỗi vẫn tồn tại.
- [riscv-tests](https://github.com/riscv-software-src/riscv-tests): source directed tests; pin revision khi tích hợp.
- [RISC-V architectural tests](https://github.com/riscv/riscv-arch-test): tham khảo kiểm chứng kiến trúc; lựa chọn cấu hình/phạm vi phù hợp phiên bản E203.
- [RISCV-DV](https://github.com/chipsalliance/riscv-dv): tham khảo bộ sinh lệnh và flow kiểm chứng.
- [CoreMark](https://github.com/eembc/coremark): benchmark, cách port và quy tắc đo/công bố.

## Formal FI cho các khối điều khiển dùng chung

Đã bổ sung [flow formal/replay cho controller, shadow sequencer và scrubber](control-formal-testing.md). Kết quả bounded, counterexample và replay được báo riêng; chưa có proof không giới hạn, CPU pipeline formal hay MBU. Các finding ở controller dùng chung thuộc phạm vi K-8 cần đánh giá hardening tiếp.

## Thiết kế campaign Monte Carlo

[Phương pháp Monte Carlo cho E203 TMR](monte-carlo-fault-injection.md) mô tả MC1–MC5: population, manifest, pilot, confidence interval và so sánh hardening. Đây là kế hoạch triển khai; các runner directed/formal hiện tại chưa tạo campaign Monte Carlo phân tầng.
