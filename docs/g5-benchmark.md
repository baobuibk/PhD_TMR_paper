# G5 — Benchmark hiệu năng và ảnh hưởng của recovery

G5 đo thời gian thực thi tại RTL, kiểm tra output và đối chiếu cơ chế recovery với các bài báo. Source, cấu hình, checker, báo cáo CSV/JSON và waveform đều có thể tái tạo bằng terminal. Đây là phép đo XSim; tần số stimulus không phải Fmax sau place-and-route.

## 1. Phạm vi và cấu hình đo

Chạy từ `RISCV/e203_tmr/e203_tmr/`. Toàn bộ workload dùng cùng compiler GCC 13.4.0, `-O2 -march=rv32imac_zicsr_zifencei -mabi=ilp32`, không libc, boot tối giản trong `sw/benchmarks/start.S`. Các flags đầy đủ và SHA-256 image nằm trong `build/g5/build-manifest.json`.

| Thành phần | Cấu hình |
|---|---|
| Công cụ | Vivado/XSim 2026.1; seed runner 1, không chọn fault ngẫu nhiên |
| Single-core | `-core single` → `TRIPLE_CASE`, một `e203_cpu`, một bản TCM; các input restore/HMR không dùng được buộc về 0 |
| TMR | `-core tmr`, ba core, voting và shadow recovery hiện tại |
| Baseline | Cùng core E203 **đã có các bản sửa của repository**, không phải checkout upstream nguyên bản |
| Bộ nhớ | Code/data/signature ITCM; stack và buffer DTCM; cùng địa chỉ và cùng ELF giữa các chế độ |
| Clock | Đo trực tiếp miền CPU không gated: 4 ns/chu kỳ trong lượt chạy này, tương đương stimulus 250 MHz |
| Clock gating | Boot ghi CSR `0xbfe=3` để tắt core/TCM clock gating ở cả hai baseline; không đo lợi ích low-power |
| Không lỗi | Single, TMR, TMR bật scrub interval 64, IRQ-clean, watchdog-clean |
| Chèn lỗi | Đảo bit 3 của `inspect_pc` tại output một core trong một chu kỳ (`FI_TARGET=pcout`) |
| Recovery | Immediate; IRQ qua PLIC claim/complete; watchdog khi IRQ không được CPU phục vụ |
| Sweep | Core 0/1/2 × ba thời điểm × ba chế độ = 27 trial/workload |
| Thời điểm | 64/128/256 chu kỳ sau marker đầu; periodic dùng 64/4000/8000 |

Đây là **microbenchmark kích hoạt recovery**: lỗi PC output kích thích voter/controller nhưng không nhất thiết làm hỏng trạng thái kiến trúc bên trong core. 162 trial có lỗi không đại diện cho campaign SEU toàn bộ RF/CSR/pipeline, không cho xác suất bao phủ lỗi hay kết quả chiếu xạ. Các điểm sweep là xác định; min/median/max là mô tả tập điểm, không phải khoảng tin cậy thống kê.

### Workload và reference

Input chung gồm 128 word `input[i]=(37*i+11)&255`. Source ở `sw/benchmarks/kernels.c`; reference độc lập được tạo bằng Python trong `build_benchmarks.py`.

| Workload | Công việc trong vùng đo | Kiểm tra |
|---|---|---|
| CRC | CRC32 IEEE 128 byte, lặp 4 lần | `zlib.crc32` |
| FIR | 64 output, 8 taps hệ số 1…8 | Tổng scalar Python |
| Matrix | Nhân hai ma trận 8×8 | Ba vòng lặp Python |
| Sort | Insertion sort 64 phần tử | `sorted()` |
| Copy | Copy 128 word, lặp 8 lần; xuất 128 word | So sánh toàn bộ output |
| Periodic | 5 job CRC32 32 byte ×4, period 10.000 chu kỳ | Signature cuối và timing từng job |
| CoreMark | Source upstream, 2.000 byte, một iteration | CRC `e714`, `1fd7`, `8e3a`, `e9f5` |

Mỗi workload thường có 32 case: 5 cấu hình không lỗi và 27 trial recovery. CoreMark chỉ chạy single/TMR không lỗi, tổng cộng **194 case**. Signature của ba bản ITCM đều được đối chiếu ở TMR; single kiểm tra một bản. Periodic kiểm tra output cuối, chưa có signature riêng cho từng job trung gian.

CoreMark được pin ở commit `1f483d5b8316753a742cbf5590caf5bd0a4e4777`; source upstream và license trong `sw/coremark/`, port trong `sw/benchmarks/coremark_port/`. Builder kiểm tra checksum source. Một iteration dùng để kiểm tra chức năng và so sánh chu kỳ trên cùng image, **không phải điểm CoreMark/MHz hợp lệ**: chưa đạt thời gian đo tối thiểu 10 giây của [quy tắc CoreMark](https://github.com/eembc/coremark). Không dùng kết quả này để xếp hạng với điểm CoreMark công bố của processor khác.

## 2. Cách đo và ý nghĩa số liệu

`tb/tb_benchmark.svh` nhận địa chỉ marker từ symbol ELF. Bắt đầu/kết thúc vùng đo khi instruction tại marker có handshake commit `valid && ready`; boot, tạo input và cấu hình HMR nằm ngoài vùng đo. Timer host chạy trên clock CPU không gated, không bị rollback cùng CSR `mcycle`. Analyzer kiểm tra `elapsed_ns = cycles × period_ns`.

- `cycles`: thời gian hoàn tất vùng đo, bao gồm marker/call overhead chung.
- `delta_cycles = cycles_fault − cycles_clean_same_mode`; IRQ và watchdog có baseline không lỗi riêng.
- `overhead_pct = 100 × delta_cycles / cycles_clean_same_mode`.
- Detection: `det_cyc − inj_cyc`.
- Chờ kích hoạt: `rcv_start − det_cyc`.
- Recovery: `rcv_done − rcv_start`, từ cạnh lên `recover_en` đến `o_recover_done`.
- Cửa sổ chưa hoàn tất recovery: `rcv_done − inj_cyc`. Không đồng nghĩa toàn bộ khoảng này CPU ngừng làm việc.

Case có lỗi đợi `HMR_RCV_CNT` khác 0 trước `bench_end`. Vì vậy phép đo completion yêu cầu recovery đã hoàn tất kể cả khi kernel ngắn hơn thời gian watchdog; chi phí polling phần mềm này cũng nằm trong delta. Không diễn giải delta là riêng số chu kỳ stall phần cứng. `retire_events` trong raw log là tín hiệu chẩn đoán; không dùng để công bố IPC.

### Deadline và jitter

Periodic dùng mailbox DTCM `0x90000020` do testbench cập nhật bằng timer độc lập mỗi chu kỳ. Đây là **mô hình platform timer trong mô phỏng**, không phải CLINT đã được kiểm chứng; chạy trên FPGA cần thay bằng timer phần cứng phù hợp. Firmware công bố release đầu tại config ITCM `0x8000e010`, các release sau cách nhau 10.000 chu kỳ.

- Service time: marker cuối job trừ marker đầu job.
- Jitter: marker đầu job trừ thời điểm release đã định.
- Response: marker cuối job trừ release; bằng service + jitter.
- Miss: response **lớn hơn 8.350 chu kỳ**. Deadline được chốt từ pilot single-core (response tối đa 8.268, khoảng 1% headroom), trước campaign fault; đây là stress deadline của thí nghiệm, không phải yêu cầu ứng dụng vệ tinh đã xác nhận.

Mỗi trial có 5 job. Không gộp tất cả job thành một xác suất miss ngoài phạm vi tập thử này. PASS chức năng và deadline miss được báo cáo riêng: output đúng vẫn có thể trễ hạn.

## 3. Tự build và chạy trên terminal

### Chuẩn bị môi trường, biên dịch

```bash
cd /home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr
source /home/buildmachine/AMD/2026.1/Vivado/settings64.sh
export LIBRARY_PATH="/usr/lib/x86_64-linux-gnu${LIBRARY_PATH:+:$LIBRARY_PATH}"
export RISCV_PREFIX=/home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
export E203_PYTHON="$(command -v python3)"
python3 sw/benchmarks/build_benchmarks.py
awk -F'|' '$1 == "bench" {n++} END {print "G5 cases:", n}' build/g5/cases.txt
```

Thay đường dẫn Vivado/compiler nếu cài ở nơi khác. Builder tạo ELF, disassembly, image Verilog, địa chỉ `tohost`, signature/reference và case list trong `build/g5/`. Không cần download source tại thời điểm build.

### Chạy một bài để kiểm tra flow

```bash
vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -cases build/g5/cases.txt -core single \
  -only crc-single -images build/g5/images \
  -work build/g5/manual-single -dump all

vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -cases build/g5/cases.txt -core tmr \
  -only crc-immediate-c0-t64 -images build/g5/images \
  -work build/g5/manual-recovery -dump probes
```

Runner compile RTL bằng `xvlog`, elaborate bằng `xelab`, truyền `TESTCASE`, marker và FI plusargs cho XSim. Testbench nạp image vào ITCM; boot chạy kernel, checker xuất/so sánh signature sau `tohost`. Log cần có `TEST_PASS`, `[SIGNATURE] PASS`, `[BENCH-RESULT]`; case recovery còn phải có `[FI-RESULT] verdict=PASS` và một recovery.

### Chạy đủ ma trận

```bash
python3 scripts/sim/run_benchmarks.py --jobs 6 --dump probes
run_status=$?
printf 'G5 exit status: %s\n' "$run_status"
```

`--jobs 6` tạo sáu worker TMR và một worker single-core, mỗi worker có snapshot/workdir riêng. Giảm `--jobs` nếu thiếu RAM. Dùng `--only 'periodic-*'` để chạy riêng periodic; `--dump all` để dump toàn bộ hierarchy, tốn dung lượng hơn. Runner in đường dẫn `build/g5/runs/<timestamp>/`, lưu `results.json`, `results.csv`, summary/log/WDB của từng worker. Phiên bản runner hiện tại kiểm tra hash image trước khi chạy và lưu `provenance.json` gồm hash source, case list và tùy chọn. Giữ đường dẫn của **đúng lượt chạy**, không trộn log pilot và campaign chính.

### Phân tích và vẽ đồ thị

```bash
python3 -m venv build/g5/plot-venv
build/g5/plot-venv/bin/python -m pip install -r sw/benchmarks/requirements-plots.txt
G5_RUN=build/g5/runs/20261104_204527
build/g5/plot-venv/bin/python scripts/sim/analyze_benchmarks.py \
  "$G5_RUN/results.json" --plots
```

Đổi `G5_RUN` theo lượt chạy của bạn. Analyzer từ chối campaign có case FAIL/INVALID/NOT_RUN, kiểm tra tính nhất quán timer/deadline rồi tạo `analysis/summary.json`, `clean.csv`, `recovery-trials.csv`, `periodic-jobs.csv` và hình SVG/PNG. Có thể bỏ `--plots` để chỉ dùng Python standard library. Script phân tích đầy đủ cần các baseline; với `--only`, chọn cả nhóm workload như `periodic-*`, không chỉ một fault trial.

### Xem waveform đã lưu

```bash
G5_RUN=build/g5/runs/20261104_204527
G5_WDB=$(find "$G5_RUN" -type f -name 'crc-immediate-c0-t64_*.wdb' -print -quit)
vivado -mode gui -source scripts/vivado/open_isa_wave.tcl -tclargs "$G5_WDB"
```

Tên script chứa `isa` nhưng mở được WDB của benchmark. Xem `pw_voter_error`, `pw_recover_en`, `pw_cores_quiet`, `pw_restore_active`, `pw_rf_restore_idx`, `pw_csr_restore_we`, `pw_pc_reload`, `pw_recover_done`. IRQ thêm `pw_hmr_irq`, `pw_plic_claim_hmr`; watchdog thêm `pw_hmr_wd_cnt`, `pw_hmr_timeout`. `-dump probes` lưu các `pw_*`; muốn xem biến `bench_active`, marker/commit hoặc single-core chi tiết, chạy bài riêng với `-dump all` rồi thêm `/tb_top/bench_*` và hierarchy core trong GUI.

## 4. Kết quả campaign

Campaign `20261104_204527`: **194/194 PASS**, gồm 162 trial có lỗi; tất cả worker trả exit code 0. Kiểm tra tương thích `nofi` (image ADD), `rf-c1`, `spi-add`: **3/3 PASS**. Runner có provenance được kiểm tra thêm bằng `crc-single -dump all`: **1/1 PASS**. Mở lại WDB recovery bằng Vivado thành công.

Dữ liệu tải về: [raw results JSON](data/g5/results.json), [summary JSON](data/g5/summary.json), [clean CSV](data/g5/clean.csv), [162 recovery trial CSV](data/g5/recovery-trials.csv), [160 periodic job CSV](data/g5/periodic-jobs.csv), [case list](data/g5/cases.txt), [snapshot hash source sau campaign](data/g5/source-snapshot.json). Raw log/WDB nằm trong `build/g5/runs/20261104_204527/`; không đưa waveform vào cây tài liệu.

### Không lỗi: cùng clock, cùng binary

| Workload | Single (cycles) | TMR (cycles) | TMR + scrub (cycles) | Scrub so với TMR |
|---|---:|---:|---:|---:|
| crc | 36,932 | 36,932 | 37,491 | 1.514% |
| fir | 12,626 | 12,626 | 12,678 | 0.412% |
| matrix | 13,206 | 13,206 | 13,265 | 0.447% |
| sort | 10,576 | 10,576 | 10,684 | 1.021% |
| copy | 6,333 | 6,333 | 6,408 | 1.184% |
| periodic | 48,274 | 48,274 | 48,427 | 0.317% |
| coremark | 556,298 | 556,298 | — | — |

Cả 7 cặp single/TMR không lỗi có cùng số chu kỳ trong cấu hình này (**0% overhead chu kỳ**). Điều này không có nghĩa 0% overhead tài nguyên, power hay thời gian thực trên FPGA nếu Fmax khác nhau. CoreMark ở bảng chỉ là một iteration chức năng, không phải điểm chuẩn hợp lệ.

![Chu kỳ không lỗi, chuẩn hóa theo single-core](img/g5/clean-cycles.svg)

### Có lỗi: completion overhead

Mỗi ô là **median [min–max] chu kỳ tăng thêm**, 9 trial/workload/mode; baseline theo đúng chế độ. Periodic đo tổng 5 job, có thời gian chờ release.

| Workload | Immediate | IRQ | Watchdog |
|---|---:|---:|---:|
| crc | 52 [52] | 160 [160] | 52 [52] |
| fir | 52 [52] | 163 [163–168] | 52 [52] |
| matrix | 52 [52] | 170 [160–175] | 52 [52] |
| sort | 52 [52] | 160 [160–161] | 52 [52] |
| copy | 52 [52–53] | 160 [160] | 3852 [3788–3980] |
| periodic | 12 [12] | 12 [9–12] | 12 [12] |

![Completion overhead với median và range](img/g5/recovery-overhead.svg)

Trục đứng dùng symlog để thể hiện cả delta nhỏ và thời gian chờ lớn. Copy ngắn hơn thời gian watchdog: phần tăng mạnh chủ yếu đến từ điều kiện phải hoàn tất recovery trước `bench_end`, không phải kernel bị stall suốt 10.000 chu kỳ. Với CRC dài, watchdog có thể chờ song song với tính toán nên completion overhead nhỏ hơn rất nhiều cửa sổ chưa recovery. Periodic có slack giữa các release nên tổng thời gian 5 job có thể che mất một job trễ hạn.

### Tách các khoảng latency

| Chế độ (54 trial/chế độ) | Injection → detect | Detect → start | Start → done | Injection → done |
|---|---:|---:|---:|---:|
| immediate | 1 | 1 | 40–53 | 42–55 |
| irq | 1 | 34–35 | 45 | 80–81 |
| watchdog | 1 | 10001 | 40–54 | 10042–10056 |

Đơn vị: chu kỳ CPU (4 ns trong mô phỏng). Range phản ánh các điểm sweep và trạng thái pipeline/drain; không phải cam kết WCET cho mọi chương trình hoặc lỗi.

### Deadline của periodic

| Cấu hình | Số job | Response tối đa (cycles) | Jitter tối đa (cycles) | Job trễ deadline |
|---|---:|---:|---:|---:|
| single | 5 | 8268 | 21 | 0/5 |
| tmr | 5 | 8268 | 21 | 0/5 |
| scrub | 5 | 8424 | 21 | 5/5 |
| irq-clean | 5 | 8268 | 21 | 0/5 |
| watchdog-clean | 5 | 8268 | 21 | 0/5 |
| immediate | 45 | 8310 | 21 | 0/45 |
| irq | 45 | 8419 | 21 | 9/45 |
| watchdog | 45 | 8300 | 21 | 0/45 |

![Response từng job và deadline](img/g5/periodic-response.svg)

Với deadline cố định 8.350 chu kỳ, scrub làm trễ cả 5 job của lượt không lỗi; IRQ làm trễ một job mỗi trial (9/45 job). Đây là số đếm trong tập thử này, không phải xác suất lỗi ngẫu nhiên. Các miss không bị loại khỏi đồ thị và không đổi verdict chức năng PASS.


## 5. Đối chiếu với các bài báo

So sánh phải giữ rõ điểm bắt đầu/kết thúc recovery, kiến trúc và workload. Số chu kỳ trên các chương trình/input khác nhau không phải thước đo tốc độ trực tiếp giữa processor.

| Công trình và nguồn gốc số liệu | Số liệu công bố | Đối chiếu hợp lệ với G5 |
|---|---|---|
| Iturbe et al., Arm TCLS, 2019, §4.2, tr. 7:20 ([DOI](https://doi.org/10.1145/3323917)) | Full resynchronization 2.351 cycles = save 1.171 + restore 1.180; selective <400 cycles; full <8 µs tại 300 MHz | Cơ chế software save/restore và phạm vi Cortex-R5 khác shadow restore E203. Không lấy tỷ số 2.351/G5 để tuyên bố speedup tương đương |
| Barbirotta et al., dfT03, 2023, §7, tr. 10 ([PDF](https://ris.utwente.nl/ws/portalfiles/portal/292613090/jlpea_13_00002.pdf)) | Recovery trung bình 4 cycles, đưa lại instruction bị lỗi vào pipeline | Recovery cấp instruction trong core đa luồng, khác restore RF/CSR/reset của E203; không thể nói E203 tốt/xấu hơn chỉ bằng 4 so với khoảng recovery G5 |
| Barbirotta et al., Table 1 | CRC32: T03 18.563, fT03 20.037, dfT03 15.042 cycles; FIR: 64.653 / 72.566 / 49.140 cycles | So overhead **trong cùng bài báo**, với T03 làm baseline; không so absolute cycles với kernel tự viết ở đây |
| Santos et al., 2021, Table IV ([DOI](https://doi.org/10.1016/j.microrel.2021.114346)) | TMR+Hamming: LUT 1,70×, FF 1,19×, Fmax 49,99 MHz | Đây là dữ liệu tài nguyên/timing implementation. G5 RTL chưa đo PPA nên chưa có giá trị tương ứng để xếp hạng |

Từ Table 1 của Barbirotta, fT03 tăng khoảng **7,94% CRC32** và **12,24% FIR** so với T03; dfT03 giảm khoảng **18,97%** và **23,99%**. Các tỷ lệ này được tính lại từ bảng, không phải số đo G5. dfT03 hoạt động DMR khi không lỗi rồi chuyển sang TMR; T03 là core interleaved-multithreading với một thread hoạt động, hai thread WFI. Do khác kiến trúc, tỷ lệ không thể quy hoàn toàn cho cùng một cơ chế voting.

Kết luận có thể dùng trong paper: G5 cung cấp dữ liệu timing cùng binary cho single/TMR và cho thấy khác biệt giữa recovery latency, completion overhead và deadline. Muốn so sánh hiệu năng/PPA định lượng ngang hàng với literature cần port cùng workload/input, đủ thời gian CoreMark, cùng điều kiện memory, và báo cáo timing/tài nguyên sau implementation. Chưa có dữ liệu để tuyên bố thiết kế này nhanh hơn hoặc tiết kiệm hơn các bài báo.

## 6. Phần còn lại để công bố đầy đủ

- CoreMark đủ thời gian, port được thẩm định và báo cáo đầy đủ flags/memory; có thể cần chạy FPGA thay vì RTL để đủ 10 giây đo.
- Cùng device/constraints: single/TMR utilization, post-route timing/Fmax, power với hoạt động phù hợp.
- Mở rộng lỗi RF/CSR/pipeline, bus, bộ nhớ và lỗi liên tiếp; output từng periodic job; workload lớn hơn và nhiều deadline/slack.
- Đổi timer mailbox sang platform timer thực cho thử nghiệm FPGA; workload ứng dụng có yêu cầu deadline đã xác định.
- Các số đo hiện tại không thay thế [G2/G3/G4 và coverage còn thiếu](test-implementation-plan.md).

## 7. Mở rộng lỗi trạng thái

[Xem campaign RF/CSR/pipeline](g5-state-faults.md): stored-state upset, reference độc lập, kiểm tra CSR cuối và output từng job periodic. Campaign này báo cả lỗi tiềm ẩn, không thay thế số liệu PC-output của trang hiện tại.
