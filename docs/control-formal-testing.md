# Formal FI cho controller và trình tự recovery

Đây là pilot kiểm chứng trên **RTL thực tế** của E203 TMR: controller recovery, toàn bộ `shadow_register` cùng RF/CSR shadow, và ITCM scrubber. Golden controls, fault queries, replay phản ví dụ và kiểm tra SoC được báo cáo riêng. Không sửa logic RTL sản phẩm để làm các finding biến mất.

Phương pháp lấy ý tưởng từ *A Novel Formal Fault Injection Methodology for Control-Flow Dominated Digital Blocks*, DOI [10.1109/TCAD.2026.3710633](https://doi.org/10.1109/TCAD.2026.3710633). Phiên bản này dùng **Yosys SMTBMC/Z3 bounded model checking**, chưa tái hiện thuật toán trích golden FSM, chia phase và dichotomy của bài, chưa chứng minh không giới hạn và chưa chạy MBU.

## 1. Phạm vi và mô hình lỗi

- 25 query: controller 12, shadow/restore 9, scrubber 4; trong đó 5 baseline không lỗi và 20 query có fault target.
- Controller: immediate, IRQ claim và watchdog; mỗi mode có baseline cùng target `state_q`, `wd_cnt_q`, `hmr_enable_q`.
- Shadow: `freeze_q`, `crst_cnt_q`, `restore_go_q`, `rf_done_seen_q`, `csr_done_seen_q`, `pc_reload_issued_q`, RF/CSR `wr_cnt`.
- Scrubber: `state_q`, `x_outs_q`, `word_q`.
- Controller/shadow kiểm tra 64 bước; scrubber 32 bước. Đây là số bước từ reset, không phải 64 bước sau mỗi lỗi.

Mỗi query chọn symbolic **một bit bất kỳ trong target register** và **một cạnh clock bất kỳ trong cửa sổ**: controller cycle 7–20, shadow 4–40, scrubber 4–24. Không ép lỗi phải xuất hiện trong mọi trace; cover riêng kiểm tra injection có thể xảy ra. Một query không tương đương một mẫu Monte Carlo hoặc một lượt quét hết bit.

Runner hạ RTL thành FF/mux, giữ cấu trúc state encoding (không chạy FSM recoding), rồi thêm XOR ở D **sau mux hold** của bit được chọn. Khi injection hoạt động, trạng thái mới bằng giá trị bình thường sau cạnh clock XOR mask. Đó là upset lưu trữ tại cạnh, không phải force output liên tục. Lỗi tồn tại cho đến lần cập nhật tiếp theo; reset ban đầu không bị chèn lỗi. RTL gốc không bị sửa.

`BOUNDED_PASS` chỉ nói không có vi phạm trong bound, assumptions và tập property đã khai báo. Timeout/ERROR không được đổi thành PASS. Query có counterexample trả exit code 1, ngay cả khi replay thành công.

## 2. Môi trường và các thuộc tính

Các harness nằm trong `formal/`; monitor và môi trường không thuộc fault population.

| Khối | Môi trường | Property chính |
|---|---|---|
| Controller | Reset hai bước; APB cấu hình watchdog=4, enable/mode; error pulse cycle 7; claim cycle 10 ở IRQ mode; dịch vụ restore trả done sau 8 cạnh enable | Không hạ enable trước done; không bỏ yêu cầu; không recovery trước trigger của mode; kết thúc đúng bound; IRQ xuất hiện |
| Shadow | Recovery giữ từ cycle 3; quiet đến trong cycle 4–8 rồi giữ; resume PC cố định; các input cập nhật datapath được buộc 0 | Không freeze/reset trước quiet; reset đúng 3 cạnh; không ghi restore lặp; đủ 32 RF slot và 21 CSR địa chỉ trước PC reload; PC reload một lần; done đúng thứ tự và hoàn tất |
| Scrubber | AW=16, interval=2; external command đọc địa chỉ 0x40; source giữ valid; một outstanding memory transaction; response xuất hiện trong tối đa 3 bước và receiver luôn ready | Không mất/đổi chủ response; không sai địa chỉ; scrub tuần tự; không nhận thêm khi memory bận; response không treo quá bound |

Controller chưa quét cấu hình watchdog/retry tùy ý, chuỗi APB tùy ý hoặc nhiều recovery. Shadow chưa khảo sát nhánh drain timeout 255 chu kỳ; môi trường quiet đến sớm. Không kiểm tra nội dung toàn bộ datapath shadow ở đây; kiểm tra độc lập tập trung thứ tự/địa chỉ giao dịch restore. Scrubber không chứng minh liveness dưới backpressure vô hạn.

Monitor shadow xây bitmap từ **các lần ghi thực tế** vào RF/CSR. Nó không dùng cờ done đã bị chèn lỗi để tự xác nhận restore đầy đủ. Cover baseline yêu cầu đi tới completion; cover fault yêu cầu đi tới injection, không ép một lỗi gây treo phải hoàn thành.

Các bit `bad` trong waveform:

| Khối | Bit → vi phạm |
|---|---|
| Controller | 0: hạ recovery sớm; 1: không bắt đầu đúng hạn; 2: không hoàn tất; 3: thiếu IRQ; 4: bắt đầu trước trigger |
| Shadow | 0: freeze/reset trước quiet; 1: restore sai số cạnh reset; 2: ghi lặp/CSR không hợp lệ; 3: PC reload thiếu RF/CSR; 4: PC reload lặp; 5: done sai thứ tự; 6: không hoàn tất |
| Scrubber | 0: nhận thêm khi đang pending; 1: mất CPU response; 2: response sai chủ; 3: sai external command; 4: sai scrub address/read; 5: pending quá lâu |

## 3. Chạy từ terminal

Từ project root:

```bash
cd /home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr
# Debian 12: tải và giải nén công cụ vào build/, không cần sudo.
scripts/formal/bootstrap_tools.sh

# Chạy đủ 25 query và tự động replay mọi counterexample.
python3 scripts/formal/run_control_fi.py --timeout 240
formal_status=$?
printf 'Formal runner status: %s\n' "$formal_status"

# Hoặc chọn một nhóm/case.
python3 scripts/formal/run_control_fi.py --only 'controller-*' --timeout 240
python3 scripts/formal/run_control_fi.py --only shadow-m0-rf_done --timeout 240
```

Toolchain đã dùng: Yosys 0.23, Z3 4.8.12, Icarus 11.0; package version được pin trong bootstrap. `--timeout` là giới hạn wall time cho từng lệnh công cụ. Giữ cả TIMEOUT để đánh giá scalability, không loại khỏi báo cáo của lượt chạy đó.

Mỗi run tạo `build/formal/runs/<timestamp>/` với `results.json`, `provenance.json`, source hash, tool version và từng thư mục case chứa:

- `fault-map.json`: target bit ↔ FF sau hạ RTL.
- `mutated.v`, `harness.sv`, snapshot `common.svh`, `model.smt2`, các script `.ys`.
- `bmc.log`, `cover.log`, `trace.vcd` khi có counterexample.
- `replay-harness.sv`, `replay_tb.sv`, `replay.log`, `replay.vcd`.

Replay dùng stimulus trong VCD, deposit vào RTL tại cạnh tương ứng, xác nhận readback, rồi so bit lỗi monitor **ở từng bước** với trace formal. Icarus cần hai biến đổi cú pháp tương đương trên bản sao trong build/: enum ternary → if/else ở controller, và kiểu của hằng RF dương → integer. Assertion phụ của thư viện DFF được tắt cho simulator. RTL sản phẩm không thay đổi.

Có thể replay lại một run đã hoàn tất:

```bash
python3 scripts/formal/run_control_fi.py --replay-only build/formal/runs/<timestamp>
# Nếu đã có GTKWave:
gtkwave build/formal/runs/<timestamp>/shadow-m0-rf_done/replay.vcd
```

## 4. Kiểm tra tích hợp bằng Vivado và workload CRC

`sim/control_fi_cases.txt` chứa hai đối chứng và ba tình huống lỗi controller. Testbench mới `tb/tb_control_fault.svh` chỉ hoạt động khi có `+CONTROL_AUDIT` hoặc `+CONTROL_FI`.

```bash
source /home/buildmachine/AMD/2026.1/Vivado/settings64.sh
export LIBRARY_PATH="/usr/lib/x86_64-linux-gnu${LIBRARY_PATH:+:$LIBRARY_PATH}"
export RISCV_PREFIX=/home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
export E203_PYTHON="$(command -v python3)"
python3 sw/benchmarks/build_benchmarks.py

vivado -mode batch -nojournal -nolog \
  -source scripts/sim/run_sim.tcl \
  -tclargs -cases sim/control_fi_cases.txt -images build/g5/images \
  -work build/formal/soc-replay -dump probes
soc_status=$?
printf 'SoC runner status: %s\n' "$soc_status"
```

Ba case có control upset dùng lỗi PC-output để tạo yêu cầu recovery, rồi đảo bit điều khiển trong recovery. Vì thế đây là **hai sự kiện lỗi ở cấp SoC**, không phải thử nghiệm một SEU duy nhất của CPU. Chúng kiểm tra cùng loại vi phạm với formal; không phải replay nguyên xi stimulus/bit/cycle của mọi counterexample cấp khối.

Các marker `[CONTROL-INJECT]`, `[CONTROL-RESULT]` và `TEST_FAIL [CONTROL]` độc lập với signature workload. Giới hạn 350 chu kỳ là ngưỡng kiểm tra directed trong cấu hình này, không phải WCET đã được chứng minh.

```bash
CONTROL_WDB=$(find build/formal/soc-replay/waves -type f \
  -name 'control-crc-state_*.wdb' -print -quit)
vivado -mode gui -source scripts/vivado/open_isa_wave.tcl -tclargs "$CONTROL_WDB"
```

Xem `pw_control_injected`, `pw_control_pending`, `pw_control_failures`, `pw_recover_en`, `pw_core_rst`, `pw_rf_restore_we`, `pw_csr_restore_we`, `pw_pc_reload`, `pw_recover_done`. Probes có WDB cho cả năm case; VCD cấp khối chứa trace chi tiết của counterexample.

## 5. Kết quả thực thi

Lượt cuối ngày **05/11/2026**, source hash được kiểm tra lại sau chạy: **25 query hoàn tất, 25/25 cover đạt, không TIMEOUT/ERROR**. Có **18 counterexample và 18/18 replay khớp trên RTL**; 7 query đạt trong bound. Trong 7 query này có 5 baseline và 2 fault query của immediate mode (`wd_cnt_q`, `hmr_enable_q`) không vi phạm tập property trong cửa sổ đã chọn.

| Nhóm | Query | Bounded PASS | Counterexample | Replay CEX đạt |
|---|---:|---:|---:|---:|
| controller | 12 | 5 | 7 | 7 |
| shadow | 9 | 1 | 8 | 8 |
| scrubber | 4 | 1 | 3 | 3 |

Các finding tiêu biểu:

- FSM recovery có thể thoát trước done, hoặc bắt đầu trước trigger của IRQ/watchdog mode.
- Lỗi watchdog có thể kích hoạt recovery sớm; lỗi enable có thể làm mất yêu cầu trong WAIT_CLAIM.
- Cờ RF-done sai có thể cho PC reload trước khi RF restore đủ. Cờ CSR-done/PC-issued sai có thể ngăn completion.
- Lỗi index restore gây địa chỉ ghi lặp; monitor kiểm tra giao dịch thực tế bắt được lỗi này.
- Scrubber có counterexample mất response CPU, treo pending và sai địa chỉ scrub.

### Kết quả trên SoC với CRC

| Case | Signature CRC | Monitor control / kết quả runner |
|---|---|---|
| Không lỗi | PASS | PASS |
| Chỉ PC-output trigger | PASS | PASS |
| Trigger + FSM bit 0 | PASS | FAIL: recovery hạ trước done |
| Trigger + reset counter bit 0 | PASS | FAIL: restore sau 2 cạnh reset thay vì 3 |
| Trigger + PC-issued bit 0 | Không có signature hoàn tất | FAIL: recovery không hoàn tất, timeout 200 µs |

**Hai case signature đúng vẫn FAIL** nhờ monitor protocol. Case timeout không sử dụng signature cũ. Cả ba control injection được xác nhận bằng giá trị trước/sau và readback.

Đã mở lại WDB `control-crc-state_1_20261105.wdb` bằng Vivado batch thành công. Kiểm tra tương thích `nofi`, `rf-c1`, `spi-add` với đúng bộ image của baseline trước (`build/cpu-fix-fi-images-v2`) đạt **3/3 PASS**. Lượt thử đầu dùng `sw/images` cũ dừng với `x3=1337`; log của cả hai lượt được giữ, không tính lượt đó là kết quả tương đương với baseline image rebuilt.

### Dữ liệu và tái lập báo cáo

[JSON đầy đủ](data/control-formal/results.json) · [CSV query](data/control-formal/queries.csv) · [SoC provenance](data/control-formal/soc-provenance.json) · [Legacy rebuilt summary](data/control-formal/legacy-rebuilt-images-summary.txt) · [Legacy old-image summary](data/control-formal/legacy-old-images-summary.txt).

Ví dụ bằng chứng: [controller replay log](data/control-formal/controller-m0-state/replay.log), [RF-done replay VCD](data/control-formal/shadow-m0-rf_done/replay.vcd), [scrubber response replay log](data/control-formal/scrubber-m0-state/replay.log). Các thư mục case trong `docs/data/control-formal/` giữ BMC/cover/replay log, VCD và harness.

Artifact gốc của lượt cuối: `build/formal/runs/20261105_112923_final/{controller,shadow,scrubber}/`. Ba nhóm được chạy bằng ba process độc lập với cùng source. SoC log/WDB ở `build/formal/soc-replay/`.

```bash
python3 scripts/formal/report_control_fi.py \
  build/formal/runs/20261105_112923_final/controller \
  build/formal/runs/20261105_112923_final/shadow \
  build/formal/runs/20261105_112923_final/scrubber \
  --soc build/formal/soc-replay --output build/formal/report
python3 scripts/formal/check_control_results.py build/formal/report/results.json
```

`check_control_results.py` kiểm tra **finding đã biết được tái hiện** cùng baseline/cover/replay, không chuyển counterexample thành DUT PASS. Khi sửa/harden RTL, cần review và cập nhật kỳ vọng này. Runner formal và SoC vẫn trả exit code 1 khi có vi phạm.


## 6. Diễn giải và bước tiếp theo

Đặc tả `doc/e203_tmr_spec.md` xác định controller, sequencer, voter và scrubber là phần dùng chung chưa được bảo vệ như các core/shadow storage (K-8). Vì vậy finding ở đây mở rộng đánh giá ra ngoài fault-containment scope hiện tại; không tự động phủ nhận các kết quả ISA hoặc G5 trước đó.

Giữ [G5 RF/CSR/pipeline](g5-state-faults.md) để kiểm tra output và đo latency của workload. Formal pilot bổ sung khả năng tìm lỗi ở chính cơ chế recovery. Tỷ lệ counterexample trên 20 query không phải xác suất hỏng hoặc coverage SEU của toàn CPU.

Bước tiếp theo: lựa chọn hardening cho các target dùng chung, sau đó chạy lại property và replay; mở rộng mode, drain timeout, dữ liệu shadow, CPU pipeline, lỗi đôi và phase-boundary. MBU phải mô hình hóa các replica/voter thực tế, không đơn giản loại target đã được coi là hardened khỏi fault population.
