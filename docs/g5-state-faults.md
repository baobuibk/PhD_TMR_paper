# G5 — Chèn lỗi RF, CSR và pipeline

Trang này mở rộng [G5 benchmark/recovery](g5-benchmark.md) từ lỗi PC output sang **bit lưu trữ bên trong core**, dùng lại bảy image và reference độc lập của G5. Mục tiêu là xác định output đúng hay sai, lỗi có được phát hiện/phục hồi hay còn tiềm ẩn. Không dùng tỷ lệ PASS của testbench làm tỷ lệ bao phủ SEU.

## 1. Ma trận đã triển khai

| Nhóm | Target thực tế | Bit | Mô hình |
|---|---|---:|---|
| RF | `x10/a0` hoặc `x14/a4`, cùng `x15/a5`, tại `rf_dffl.qout_r` | 3 | Đảo một bit trạng thái của một core |
| CSR | `mscratch`, `mtvec`, tại các DFF tương ứng | 4 | Đảo một bit trạng thái, giữ cho đến khi có ghi đè/restore |
| Pipeline PC | `u_e203_ifu_ifetch.pc_dfflr.qout_r` | 3 | PC fetch nội bộ, khác `inspect_pc` output của G5 cũ |
| Pipeline instruction | Hai nửa của `ifu_ir_r`; case hiện tại tác động nửa thấp | 5 | Đợi instruction valid rồi đảo bit trong `ifu_lo_ir_dfflr.qout_r` |

Ma trận mặc định `--rf-plan qualified` dùng `a0/a5` cho CRC, FIR, matrix và CoreMark; dùng `a4/a5` cho sort, copy và periodic. Trong ba image sau, `a0` chưa được khởi tạo tại các offset sớm đã chọn. Kế hoạch ban đầu dùng `a0/a5` cho mọi workload vẫn tái lập được bằng `--rf-plan initial`; các trial tác động X được giữ thành invalid, không tính là lỗi đã chèn thành công.

Các phép đảo là **stored-state upset bằng deposit**, không force một output trong một chu kỳ. Logic RTL có thể ghi đè giá trị sau đó; vì vậy lỗi không được phát hiện nhưng output vẫn đúng có thể là masking hoặc overwrite. Không coi tất cả trường hợp đó là recovery.

- CRC, FIR, matrix, sort, copy: 6 target × 3 core × các offset 64/128/256 chu kỳ = **54 trial/workload**.
- Periodic: cùng ma trận, offset 64/4000/8000 chu kỳ = **54 trial**.
- CoreMark một iteration: 6 target × 3 core × offset 128 = **18 trial**.
- Thêm một baseline TMR không lỗi cho mỗi workload: **342 trial có lỗi + 7 baseline = 349 case**.

Tất cả dùng **immediate recovery**, seed 1, mỗi trial một lỗi. IRQ/watchdog của các target mới chưa nằm trong campaign này. Các offset tính từ marker đầu vùng benchmark; với IR, thời điểm thực tế có thể trễ hơn vì đợi `ifu_o_valid`, tối đa 2.000 chu kỳ. Log lưu cả cycle thực tế và trạng thái valid.

## 2. Reference và điều kiện đánh giá

### Output độc lập với DUT

Giữ nguyên `sw/benchmarks/build_benchmarks.py` và các thuật toán G5:

- CRC dùng `zlib.crc32` trên host; FIR/matrix dùng tính toán scalar Python; sort dùng `sorted`; copy so toàn bộ 128 word.
- CoreMark kiểm tra bộ CRC upstream đã pin; một iteration vẫn **không phải điểm CoreMark/MHz hợp lệ**.
- Mỗi signature được kiểm tra ở **cả ba bản ITCM**.
- Periodic bổ sung oracle **từng job**, không chỉ signature cuối: kiểm tra 4 CRC × 3 copy × 5 job = **60 phép so sánh/trial**, bằng giá trị Python từ `.reference`.
- CSR kiểm tra thêm giá trị cuối cả ba core: `mscratch=0` theo trạng thái khởi tạo; `mtvec=trap_entry` lấy từ symbol ELF. Hai CSR này không được workload ghi lại sau boot. Nhờ đó vẫn phát hiện lỗi tiềm ẩn khi signature thuật toán đúng.

Bảy image được rebuild và đối chiếu SHA-256 với campaign G5 trước; không thay thuật toán hay chèn thêm instruction để ép lỗi phải được sử dụng. RF/CSR không được chương trình đọc tại thời điểm lỗi vẫn là kết quả có ý nghĩa và được giữ trong báo cáo.

### Xác nhận lỗi thực sự được chèn

`[FI-INJECT]` ghi target, core, register, bit, giá trị trước/sau, giá trị đọc lại từ phần tử lưu trữ, cycle, `bench_active` và `ir_live`. Trial hợp lệ yêu cầu:

```text
pre XOR post == 1 << bit
observed == post
pre/post/observed không chứa X/Z
bench_active == 1
```

Không chèn được lỗi, không có instruction valid trong giới hạn hoặc lỗi công cụ được giữ thành `invalid`, không chuyển thành PASS.

### Phân loại kết quả

Campaign dùng `BENCH_EXPECT=0`: firmware hoàn tất workload mà không bắt buộc phải đợi một recovery xảy ra. Điều này cho phép đo cả lỗi không kích hoạt recovery; thời gian hoàn tất không nên so trực tiếp với cấu hình cũ bắt buộc đợi recovery.

Case dùng `FI_EXPECT=any` để quan sát hành vi mà không giả định mọi lỗi phải được phát hiện. **Runner campaign áp dụng tiêu chí riêng bên dưới**, không chỉ lấy `TEST_PASS`:

| Phân loại | Ý nghĩa |
|---|---|
| `clean` | Baseline đúng output, các monitor đạt |
| `detected_recovered` | Có detection, số lần start/fall/done khớp nhau, output đúng, voter cuối không báo lỗi, trạng thái cuối đồng thuận và CSR oracle đạt nếu áp dụng |
| `masked_or_overwritten` | Output đúng, không có detection/recovery và không còn sai lệch quan sát được ở cuối |
| `latent_state_error` | Output cuối đúng nhưng các core còn khác trạng thái hoặc CSR không khớp oracle |
| `detected_without_recovery` | Output đúng, có phát hiện nhưng không ghi nhận recovery hoàn tất |
| `detected_failure` / `silent_output_failure` | Output sai hoặc chương trình báo lỗi, có/không có detection quan sát được |
| `undetected_execution_failure` | Firmware báo kết thúc lỗi/trap nhưng không có detection từ monitor FI; không gọi trường hợp này là SDC |
| `timeout` | Không hoàn tất trong giới hạn mô phỏng |
| `timing_protocol_failure` | Periodic không có đủ 5 frame và 60 phép kiểm tra output theo giao thức marker |
| `state_or_monitor_failure` | Output đúng nhưng monitor bổ sung báo lỗi, ví dụ các bản bộ nhớ khác nhau |
| `invalid` | Thiếu bằng chứng injection, dữ liệu/log hoặc phép đo không nhất quán |

`functional_pass` trong JSON biểu thị signature cuối và trạng thái kết thúc firmware đạt; mismatch output từng job cũng làm giá trị này false. `testbench_pass` là verdict log cộng checker signature, có thể vẫn true khi campaign phát hiện lỗi tiềm ẩn. Hãy đọc **classification**, không chỉ hai cột boolean. Lỗi protocol periodic được báo riêng; không xem output cuối đúng là bằng chứng cả năm job đã thực hiện đúng.

Runner trả **exit code 1 khi có finding** ngoài ba nhóm `clean`, `detected_recovered`, `masked_or_overwritten`, hoặc khi worker lỗi. Vẫn xuất đầy đủ JSON/CSV; không bỏ trial có vấn đề để làm tăng tỷ lệ PASS.

## 3. Tự chạy từ terminal

### Build image

```bash
cd /home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr
source /home/buildmachine/AMD/2026.1/Vivado/settings64.sh
export LIBRARY_PATH="/usr/lib/x86_64-linux-gnu${LIBRARY_PATH:+:$LIBRARY_PATH}"
export RISCV_PREFIX=/home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
export E203_PYTHON="$(command -v python3)"
python3 sw/benchmarks/build_benchmarks.py
```

### Chạy pilot hoặc toàn bộ campaign

```bash
# Sáu target trên core 0, cùng offset đầu của CRC.
python3 scripts/sim/run_state_faults.py \
  --jobs 6 --only 'state-crc-*-c0-t64' --dump probes

# Đủ 349 case; tám worker với snapshot và thư mục riêng.
python3 scripts/sim/run_state_faults.py --jobs 8 --rf-plan qualified --dump probes
state_status=$?
printf 'State campaign exit status: %s\n' "$state_status"
```

`--only 'state-periodic-*'` chọn toàn bộ periodic; `--only 'state-coremark-*'` chọn CoreMark. `--prepare-only` chỉ tạo case list và provenance, không mô phỏng. CoreMark dài hơn nhiều kernel còn lại; runner xếp các case này trước để chia tải. Giảm `--jobs` nếu máy thiếu tài nguyên.

Mỗi lượt tạo `build/g5-state/runs/<timestamp>/` gồm:

- `cases.txt`: toàn bộ cấu hình chèn lỗi đã chọn.
- `provenance.json`: hash source, image **và reference**, compiler/flags, tùy chọn chạy.
- `worker-*/logs/`, `waves/`, `signatures/`, summary và log runner.
- `results.json`, `results.csv`: tất cả case và finding, kể cả lỗi/timeout/invalid.

Runner xóa file signature đích của trial trước khi chạy và dùng tên riêng theo tag. Vì vậy trial timeout không thể lấy nhầm signature của trial trước trên cùng image.

### Phân tích và xem waveform

```bash
python3 -m venv build/g5/plot-venv
build/g5/plot-venv/bin/python -m pip install -r sw/benchmarks/requirements-plots.txt
STATE_RUN=build/g5-state/runs/20261104_212719
build/g5/plot-venv/bin/python scripts/sim/analyze_state_faults.py \
  "$STATE_RUN/results.json" --plots

STATE_WDB=$(find "$STATE_RUN" -type f -name 'state-crc-rf-a0-c0-t64_*.wdb' -print -quit)
vivado -mode gui -source scripts/vivado/open_isa_wave.tcl -tclargs "$STATE_WDB"
```

Đổi `STATE_RUN` theo lượt chạy của bạn. Có thể phân loại lại log mà không mô phỏng bằng `python3 scripts/sim/run_state_faults.py --collect "$STATE_RUN"`; report ghi hash phiên bản parser. Analyzer tạo `analysis/summary.json`, `trials.csv` và đồ thị SVG/PNG, giữ mọi nhóm kết quả. Có thể bỏ `--plots` để chỉ dùng Python standard library.

`--dump probes` lưu tín hiệu detection/recovery và PC. Muốn xem trực tiếp bit RF/CSR/IR bị đổi, chạy lại một case với `--dump all`, rồi thêm hierarchy `gen_cores[n].u_e203_core` trong GUI. Đối chiếu cycle injection/detection trong `[FI-INJECT]`, `[FI-RESULT]`; không mặc định detection chỉ trễ một chu kỳ như PC-output campaign cũ.

Đã kiểm tra mở lại WDB đầy đủ của `state-crc-pipeline-ir-c0-t128` và tìm thấy `ifu_lo_ir_dfflr/qout_r` ở cả ba core. Để tạo waveform tương tự:

```bash
python3 scripts/sim/run_state_faults.py --jobs 1 \
  --only state-crc-pipeline-ir-c0-t128 --dump all
# Đổi đường dẫn bên dưới thành thư mục lượt chạy vừa tạo.
STATE_RUN=build/g5-state/runs/20261104_215512
STATE_WDB=$(find "$STATE_RUN" -type f -name '*.wdb' -print -quit)
vivado -mode gui -source scripts/vivado/open_isa_wave.tcl -tclargs "$STATE_WDB"
```

## 4. Kết quả thực thi

Đã chạy **376 lượt**: 349 lượt theo kế hoạch ban đầu và 27 lượt bổ sung RF `a4`. Mọi lượt, kể cả invalid, được giữ trong dữ liệu. Ma trận `qualified` gồm **349 case: 7 baseline và 342 trial có lỗi**; các case được chọn theo tag **và toàn bộ plusargs**, không chọn theo PASS/FAIL.

Trong tập qualified, xác nhận chèn thành công **342/342**. Signature/firmware đạt **349/349**, nhưng đây **không phải** verdict toàn bộ trạng thái đã đúng: xem nhóm latent bên dưới.

| Phân loại | Mọi lượt thực hiện | Tập qualified |
|---|---:|---:|
| `clean` | 7 | 7 |
| `detected_recovered` | 186 | 186 |
| `masked_or_overwritten` | 42 | 42 |
| `latent_state_error` | 114 | 114 |
| `invalid` | 27 | 0 |

Các lỗi CSR tiềm ẩn làm runner campaign trả **exit code 1**; chúng không bị đổi thành PASS dù signature đúng. Pilot ban đầu, kiểm tra periodic riêng và các kiểm tra tương thích không được cộng vào các bảng campaign này.

### Kết quả theo workload trong tập qualified

| Workload | FI được xác nhận | Recovered | Masked/overwritten | Latent | Nhóm khác |
|---|---:|---:|---:|---:|---:|
| crc | 54/54 | 18 | 18 | 18 | 0 |
| fir | 54/54 | 36 | 0 | 18 | 0 |
| matrix | 54/54 | 33 | 3 | 18 | 0 |
| sort | 54/54 | 30 | 6 | 18 | 0 |
| copy | 54/54 | 30 | 6 | 18 | 0 |
| periodic | 54/54 | 27 | 9 | 18 | 0 |
| coremark | 18/18 | 12 | 0 | 6 | 0 |

![Kết quả mọi lượt chèn lỗi, gồm invalid](img/g5-state/state-outcomes.svg)

### Phát hiện đáng chú ý

1. **Output đúng không đồng nghĩa không còn lỗi.** Lỗi ở `mscratch`/`mtvec` có thể không được workload sử dụng, vì vậy không kích hoạt detection/recovery nhưng vẫn sai khi đối chiếu CSR cuối với oracle. Đây là lỗi tiềm ẩn, không phải recovery thành công.
2. **Detection latency phụ thuộc việc sử dụng trạng thái.** Pilot CRC `rf-a0-c0-t64` có detection latency 9.165 chu kỳ; thời gian `start → done` của cùng trial là 41 chu kỳ. Không suy detection latency của RF từ kết quả một chu kỳ của PC-output campaign.
3. **RF chưa khởi tạo không tạo được phép FI hợp lệ.** `a0` còn X trong một số trial sort/copy/periodic của kế hoạch ban đầu. Các lượt đó được giữ riêng; tập qualified dùng `a4` đã khởi tạo và vẫn yêu cầu xác nhận readback sau injection. Không gán giá trị giả vào DUT để làm trial hợp lệ.

### Latency đo được trong tập qualified

| Đại lượng | Số trial có mốc đo | Min | Median | Max |
|---|---:|---:|---:|---:|
| detection_cycles | 186 | 1 | 1.0 | 47956 |
| recovery_cycles | 186 | 40 | 40.5 | 53 |

Đơn vị chu kỳ CPU, 4 ns/chu kỳ trong mô phỏng. Các trial không phát hiện hoặc không recovery **không được gán latency 0**; chúng nằm trong nhóm kết quả tương ứng. Range chỉ áp dụng tập directed này, không phải WCET hay khoảng tin cậy thống kê.

### Kiểm tra và artifact

- Periodic trong tập qualified: **275/275 job đúng output**, **3.300/3.300 phép so sánh word đạt**, **0 deadline miss**. Oracle kiểm tra từng job trên cả ba ITCM; dữ liệu nằm trong `frame_signatures` và `frames` của JSON.
- Kiểm tra tương thích: single-core CRC **1/1 PASS**; `nofi`, `rf-c1`, `spi-add` **3/3 PASS**.
- Kiểm tra signature cũ: case copy tốt PASS, case sau bị ép timeout FAIL và không có signature mới — đúng kỳ vọng.
- Tám kiểm tra âm cho parser PASS (`python3 scripts/sim/test_state_faults.py`).

Tải dữ liệu: [mọi lượt thực hiện](data/g5-state/combined-results.json), [CSV mọi trial FI](data/g5-state/trials.csv), [qualified JSON](data/g5-state/qualified-results.json), [qualified CSV](data/g5-state/qualified-trials.csv), [case list qualified](data/g5-state/qualified-cases.txt), [provenance lượt đầu](data/g5-state/initial-provenance.json), [provenance lượt bổ sung](data/g5-state/supplement-provenance.json), [phiên bản phân tích](data/g5-state/analysis-provenance.json).

Log/WDB gốc: `build/g5-state/runs/20261104_212719/` và `build/g5-state/runs/20261104_214413/`. Để tái lập đúng hai tập thu thập này:

```bash
python3 scripts/sim/run_state_faults.py --jobs 8 --rf-plan initial --dump probes
python3 scripts/sim/run_state_faults.py --jobs 3 --rf-plan qualified \
  --only 'state-*-rf-a4-*' --dump probes
```

Analyzer nhận nhiều report để giữ cả những lượt không hợp lệ của kế hoạch ban đầu:

```bash
build/g5/plot-venv/bin/python scripts/sim/analyze_state_faults.py \
  build/g5-state/runs/20261104_212719/results.json \
  build/g5-state/runs/20261104_214413/results.json --plots
```


### Tái lập một lỗi CSR tiềm ẩn

```bash
python3 scripts/sim/run_state_faults.py --jobs 1 \
  --only state-crc-csr-mscratch-c0-t64 --dump all
```

Trong thư mục lượt chạy vừa in ra, đọc `[FI-INJECT]`, `[FI-CSR]`, `[FI-RESULT]` và `[SIGNATURE]` của log. So giá trị CSR cuối với `FI_CSR_GOLD`, đồng thời kiểm tra `det_cyc`, `rcv_done`, `agree` và classification. Không đổi kỳ vọng sang “recovered” hoặc loại trial chỉ vì CSR chưa được workload sử dụng.

## 5. Giới hạn và bước tiếp theo

Đây là một ma trận directed hữu hạn trên hai GPR được chọn theo workload, hai CSR và hai trạng thái pipeline. Chưa có quét toàn bộ bit RF/CSR/pipeline, ACE analysis, SET logic tổ hợp, lỗi configuration SRAM, nhiều lỗi nối tiếp hoặc chiếu xạ. Các nhóm không phát hiện không được quy thành xác suất masking cho toàn bộ processor.

Oracle output không thay cho mô hình ISS của toàn bộ trạng thái kiến trúc. Ngoài hai CSR có giá trị mong đợi rõ ràng, đồng thuận ba core ở cuối chỉ là monitor bổ sung; nó không chứng minh mọi trạng thái kiến trúc đều đúng. Các finding phải được giữ để xây dựng bài kiểm tra tiếp theo, đặc biệt đọc lại CSR sau một thời gian hoặc dùng CSR đó khi xử lý trap.

Xem thêm [formal FI cho controller/recovery](control-formal-testing.md): 25 query bounded và replay phản ví dụ, cùng các case CRC kiểm tra lỗi trong chính cơ chế recovery.

Hướng mở rộng thống kê: [Monte Carlo phân tầng, ưu/nhược điểm và điều kiện áp dụng](monte-carlo-fault-injection.md).
