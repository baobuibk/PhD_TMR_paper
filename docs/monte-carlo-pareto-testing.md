# Monte Carlo phân tầng và Pareto cho chính sách phục hồi

Trang này mô tả campaign RTL được hiện thực bằng `RISCV/polarfire_tmr/scripts/mc_pareto.py`. Monte Carlo ước lượng kết quả dưới phân bố lỗi đã công bố; Pareto so sánh các chính sách từ những ước lượng đó. Đây là pilot trên cùng thiết kế TMR có ECC DTCM, không phải đo bức xạ trên kit hoặc so sánh diện tích giữa các kiến trúc.

## Không gian thử nghiệm

| Thuộc tính | Cấu hình pilot |
|---|---|
| Workload | CRC và periodic 5 frame; cùng binary cho ba chính sách |
| Chính sách | immediate; PLIC claim; watchdog fallback 10.000 cycle |
| Tầng lấy mẫu | `crc/rf`, `crc/csr`, `periodic/rf`, `periodic/csr` |
| Trọng số | 0,25 mỗi tầng; đây là hỗn hợp thực nghiệm lựa chọn trước |
| RF | x10, x14, x15 của core 0, 1, 2 |
| CSR | mscratch, mtvec của core 0, 1, 2; bit lưu trữ 0–31 |
| Thời điểm | Offset 64–512 từ benchmark marker; không đổi theo kết quả trial lỗi |
| Điều kiện hợp lệ | Tuple target–core–cycle đã khởi tạo, lấy giao của cả ba golden policy |
| Lấy mẫu | Có hoàn lại; đều trên tuple hợp lệ rồi đều trên 32 bit |
| Seed generator | 20261122; độc lập với seed simulator |
| Quy mô | 8 draw mỗi tầng = 32 draw; chạy lại cùng draw với 3 policy = 96 trial |
| Theo dõi | 12.000 cycle sau tiêm; clock mô phỏng 4 ns, không phải Fmax FPGA |
| Oracle | Chữ ký độc lập, trạng thái RF/CSR cuối, FI readback, frame response/deadline |

Mỗi workload có 129.312 cặp bit–cycle RF và 86.208 cặp bit–cycle CSR đủ điều kiện. Phân bố không đều trên toàn bộ FF của CPU và không đại diện SER vật lý. Số mẫu độc lập cho một policy là 32, không phải 96; các policy được ghép cặp để kiểm soát khác biệt do chọn lỗi. Mỗi trial bắt đầu từ reset và image sạch.

Sáu golden run kiểm tra chữ ký và điều kiện khởi tạo trước khi tạo manifest. Firmware benchmark khởi tạo GPR và mscratch để không đưa giá trị X đã lưu trên stack vào ECC DTCM. Mailbox timer của testbench cập nhật đồng thời dữ liệu và parity ECC như một phép ghi bình thường. Các golden thất bại trước chỉnh sửa được giữ tại `build/mc-pareto-pilot-01/`; không đưa vào mẫu thống kê của campaign mới.

## Ước lượng và mục tiêu Pareto

Với policy `m`, tầng `h`, `k` kết quả bất lợi trong `n` trial và trọng số `w`:

<div class="math">
\[
\widehat p_{\mathrm{adv}}(m)=\sum_{h=1}^{S}w_h\frac{k_h(m)}{n_h},\qquad \sum_{h=1}^{S}w_h=1.
\]
</div>

`adverse` bao gồm sai kết quả, timeout/hang/reset không hoàn tất tác vụ và **latent state error**. Kết quả đúng nhưng CSR vẫn sai không được gộp thành thành công phục hồi. Endpoint adverse ở đây đánh giá chức năng/trạng thái; deadline miss đơn thuần được tính riêng ở endpoint timing. Bảng phân loại và `functional_pass` được lưu riêng để phân biệt hai khía cạnh.

Mỗi tầng dùng khoảng Clopper–Pearson hai phía với mức sai số `alpha/S`; tổng có trọng số của các cận tạo khoảng bảo thủ ít nhất 95% cho **một endpoint của một policy**. Không công bố khoảng này là đồng thời cho mọi policy/endpoint. Với deadline, chỉ hai tầng periodic được dùng và chuẩn hóa trọng số 0,5; một trial miss khi bất kỳ frame nào trễ hoặc chương trình không hoàn thành đủ năm frame. Năm frame trong một trial không được xem là năm mẫu lỗi độc lập.

<div class="math">
\[
[L(m),U(m)]=\left[\sum_h w_h L_h(m),\;\sum_h w_h U_h(m)\right].
\]
</div>

Độ phơi nhiễm được đo bằng số cycle trong cửa sổ cố định mà **giá trị target được tiêm** không đồng thuận giữa ba replica:

<div class="math">
\[
E_H=\sum_{t=1}^{H}\mathbf{1}\{x_0(t),x_1(t),x_2(t)\ \mathrm{disagree\ or\ unknown}\}.
\]
</div>

Đây là target-state disagreement, không phải thời gian toàn hệ thống mất khả năng chịu lỗi thứ hai. Target còn sai sau `H` vẫn chỉ đóng góp tối đa `H`; quan sát đủ cửa sổ không đồng nghĩa đã phục hồi ở cuối cửa sổ. Nếu DUT kết thúc sớm và chưa quan sát đủ `H`, gán bảo thủ `E_H=H` và đánh dấu censored. Thiếu log monitor, lỗi simulator, sai target hoặc sai offset làm campaign không hợp lệ; không xuất Pareto. Latent state hợp lệ vẫn là kết quả bất lợi và được giữ trong mẫu.

Bốn mục tiêu cùng được giảm thiểu:

1. Xác suất adverse có điều kiện theo hỗn hợp lỗi trên.
2. Xác suất deadline miss của periodic.
3. Trung bình completion cycles chia golden cycles tương ứng policy/workload; nếu không hoàn tất, dùng ngân sách timeout 250.000 cycle đã công bố.
4. Trung bình `E_H` theo trọng số bốn tầng.

`a` trội `b` khi không kém ở cả bốn mục tiêu và tốt hơn nghiêm ngặt ít nhất một mục tiêu. Chính sách không bị trội tạo **empirical Pareto front**. Khoảng tin cậy xác suất được vẽ cạnh điểm ước lượng; pilot không chứng nhận dominance ở mức tổng thể. Đồ thị 2D chỉ chiếu hai mục tiêu, việc lọc vẫn dùng đủ bốn. Không gán area/power khác nhau cho ba policy trên cùng RTL.

## Lệnh tái lập

Từ root repository, dùng một thư mục output mới cho mỗi lần chạy. `BENCH` dưới đây là đường dẫn tuyệt đối tới output firmware mới:

```bash
RISCV_PREFIX=/home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf- \
RISCV_MARCH=rv32imc_zicsr_zifencei \
G5_BUILD_DIR="$PWD/RISCV/polarfire_tmr/build/mc-firmware-new" \
python RISCV/e203_tmr/e203_tmr/sw/benchmarks/build_benchmarks.py

BENCH="$PWD/RISCV/polarfire_tmr/build/mc-firmware-new"
MC="$PWD/RISCV/polarfire_tmr/build/mc-new"
python RISCV/polarfire_tmr/scripts/mc_pareto.py golden \
  --benchmarks "$BENCH" --work "$MC/golden"
python RISCV/polarfire_tmr/scripts/mc_pareto.py plan \
  --benchmarks "$BENCH" --golden "$MC/golden/run" --out "$MC/plan" \
  --samples 8 --seed 20261122
python RISCV/polarfire_tmr/scripts/mc_pareto.py run \
  --plan "$MC/plan" --work "$MC/faults"
venv/bin/python RISCV/polarfire_tmr/scripts/report_mc_pareto.py \
  --plan "$MC/plan" --run "$MC/faults" \
  --out docs/data/monte-carlo-pareto --figure docs/img/monte-carlo-pareto.svg --update-docs
python -m unittest discover -s RISCV/polarfire_tmr/tests -p test_mc_pareto.py -v
```

Chạy report cần `matplotlib` trong venv tài liệu; generator, estimator và unit test dùng thư viện chuẩn Python. Questa dùng môi trường license của PolarFire flow. `run_questa.py` có thể báo FAIL cho latent CSR; đây là phát hiện của DUT. `mc_pareto.py` chỉ báo `ANALYSIS_VALID=True` khi toàn bộ dữ liệu lấy mẫu hợp lệ, không đồng nghĩa tất cả trial DUT PASS.

Hai prerequisite smoke case `mc-crc-clean`, `mc-periodic-clean` đã đăng ký trong `sim/cases.txt`, image ở `sw/images/mc-bench-*`. Có thể chạy trực tiếp với `run_questa.py --groups bench --only 'mc-*-clean' --images RISCV/e203_tmr/e203_tmr/sw/images --fpga-model --work <fresh-output>`. Chúng là directed controls, không cộng thêm vào mẫu Monte Carlo.

## Kết quả và dữ liệu

<!-- MC_RESULTS_START -->
Đã chạy đủ **96 trial** từ 32 draw ghép cặp; **6/6 golden PASS**. Có **96/96** execution qua functional oracle; **48** trial có latent-state error. Hai con số có thể chồng lấp: đầu ra đúng vẫn có thể kèm CSR/RF sai. Không loại các trial này khỏi thống kê adverse.

| Policy | Adverse [95% CI] | Periodic miss [95% CI] | Completion/golden | Target disagreement (cycles) | Sample Pareto |
|---|---|---|---|---|---|
| immediate | 50.00% [26.51, 73.49] | 0.00% [0.00, 42.18] | 1.000253 | 8433.19 | Yes |
| claim | 50.00% [26.51, 73.49] | 18.75% [3.30, 60.66] | 1.000573 | 8443.25 | No |
| watchdog | 50.00% [26.51, 73.49] | 0.00% [0.00, 42.18] | 1.000253 | 10132.44 | No |

Empirical Pareto: **immediate**. Có 0 cửa sổ theo dõi bị cắt ngắn. Khoảng tin cậy rộng vì chỉ có 8 draw mỗi tầng; chưa chứng nhận một policy trội ở mức tổng thể.

![Xác suất và Pareto projection](img/monte-carlo-pareto.svg)
<!-- MC_RESULTS_END -->

Manifest lưu toàn bộ draw, seed, eligibility population nén, trọng số, golden cycles và SHA-256 của firmware, testbench, log và nguồn. [Dữ liệu trial](data/monte-carlo-pareto/trials.csv), [kết quả](data/monte-carlo-pareto/results.json), [mutation/frame evidence](data/monte-carlo-pareto/trial-evidence.json), [chữ ký thu được](data/monte-carlo-pareto/signatures.json), [reference độc lập](data/monte-carlo-pareto/reference-signatures.json) và [validation](data/monte-carlo-pareto/validation.json) là artifact xuất bản; log/wave tạm nằm trong `build/`.

`immediate` không bị trội trong pilot này; không suy ra đây là policy tốt nhất cho mọi ứng dụng. Hai kernel chưa lấy mẫu lợi ích của việc cho critical ISR ưu tiên cao hoàn tất trước recovery. Các PI directed test đã có kiểm tra thứ tự này; cần campaign Monte Carlo riêng với response của critical handler làm ràng buộc.

## Giới hạn và mở rộng

Pilot mới đánh giá single stored SEU trong RF/CSR của hai workload, chưa bao gồm TCM, shared controller, lỗi kép, permanent fault hoặc Linux hard MSS. DTCM đã bật ECC trong DUT nhưng không được lấy mẫu ở đây. Các directed test fail-safe/ECC đã có vẫn là bằng chứng riêng. Không suy ra WCET, MTTF, physical SER hoặc AVF/FPVF toàn kiến trúc từ tỷ lệ pilot. Muốn tối ưu phần cứng, cần thêm các cấu hình RTL thực sự khác nhau, chạy cùng manifest tương thích, tổng hợp cùng boundary/constraints và đo area/power trước khi thêm chúng vào vector Pareto.

Mở rộng campaign bằng số mẫu định trước và nhiều seed độc lập; không dừng tùy ý khi vừa thấy kết quả mong muốn. Nếu đổi tập target, time window hoặc trọng số, cần công bố đó là một phân bố thí nghiệm mới. Các policy ghép cặp có tương quan: phân tích chênh lệch phải giữ cấu trúc pair thay vì coi ba nhóm độc lập.

Phương pháp tham khảo: [Prabakaran et al., IEEE Access 2019](https://doi.org/10.1109/ACCESS.2019.2945622) về khám phá không gian đa mục tiêu; [Cukier, Powell và Arlat, IEEE TC 1999](https://terpconnect.umd.edu/~mcukier/pubs0416.html) về fault-injection phân tầng; [Clopper và Pearson, Biometrika 1934](https://doi.org/10.1093/biomet/26.4.404) về khoảng nhị thức.
