# Áp dụng Monte Carlo vào fault injection E203 TMR

Monte Carlo phù hợp để **ước lượng tỷ lệ kết quả khi lỗi được lấy mẫu theo một phân bố đã công bố**. Đề xuất cho repository là Monte Carlo phân tầng trên các workload G5, kết hợp test directed để kiểm tra yêu cầu cụ thể và formal để tìm phản ví dụ điều khiển.

**Trạng thái cập nhật:** đã hiện thực campaign Monte Carlo RF/CSR ghép cặp ba policy và phân tích Pareto; xem [pilot và lệnh tái lập](monte-carlo-pareto-testing.md). Các miền lỗi rộng hơn dưới đây vẫn là lộ trình, không được gộp với pilot. Các số liệu G5 directed không phải mẫu Monte Carlo.

## 1. “Phương pháp truyền thống” trong dự án là gì?

Trong trang này, “truyền thống” chủ yếu chỉ **directed simulation**: kỹ sư chọn trước lỗi và chạy testbench. Quét toàn bộ không gian lỗi là một phương án khác để đối chiếu. Monte Carlo cũng là phương pháp FI lâu đời; không phải một cơ chế vật lý mới để chèn lỗi.

| Phương pháp | Câu hỏi chính | Điểm mạnh | Điểm yếu |
|---|---|---|---|
| Directed simulation | Lỗi cụ thể này có được xử lý đúng không? | Dễ debug, tái hiện và dùng làm regression; kiểm tra chính xác tình huống theo spec | Phụ thuộc lựa chọn của người viết test; tỷ lệ PASS của bộ test không đại diện xác suất toàn bộ không gian lỗi |
| Quét toàn bộ | Trong phạm vi bit × cycle đã định, trường hợp nào gây hỏng? | Bao phủ đầy đủ tập hữu hạn đã định | Chi phí tăng rất nhanh; vẫn phụ thuộc workload, oracle và fault model |
| Monte Carlo | Với phân bố lỗi này, tỷ lệ SDC/recovery/latent/timeout là bao nhiêu? | Điều chỉnh chi phí bằng số mẫu; khảo sát rộng vị trí/thời điểm; báo được độ bất định thống kê | Có sai số lấy mẫu; dễ bỏ sót lỗi hiếm; kết quả lệch nếu lấy mẫu hoặc phân loại sai |
| Formal FI | Có tồn tại diễn biến gây vi phạm thuộc tính trong mô hình không? | Tìm tổ hợp điều khiển khó gặp; tạo counterexample để replay | Phụ thuộc assumptions/property; khó mở rộng datapath; kết quả không phải xác suất hỏng |

Monte Carlo thay **cách chọn trial**. Testbench vẫn phải chèn đúng bit, xác nhận readback, chạy workload và kiểm tra kết quả bằng reference độc lập.

## 2. Tận dụng những gì đã có?

[Campaign G5 RF/CSR/pipeline](g5-state-faults.md) đã có 342 trial FI hợp lệ, 7 baseline, reference trên host, signature ba bản ITCM và kiểm tra từng job periodic. Nó tìm được 114 lỗi CSR còn tiềm ẩn dù output đúng. Các con số này thuộc ma trận directed, **không được gắn khoảng tin cậy Monte Carlo sau khi đã chạy**.

[Formal controller/recovery](control-formal-testing.md) đã có 25 query bounded và 18 counterexample được replay. Giữ chúng làm bộ kiểm tra tình huống nguy hiểm đã biết; không trộn các counterexample được solver chủ động tìm vào mẫu ngẫu nhiên để tính tỷ lệ hỏng.

| Thành phần hiện có | Tái sử dụng | Phần cần bổ sung cho Monte Carlo |
|---|---|---|
| `sw/benchmarks/build_benchmarks.py` | Image, symbol marker, reference độc lập | Ghi hash và cố định dữ liệu đầu vào cho từng campaign |
| `scripts/sim/run_state_faults.py` | Cấu hình case, worker, phân loại, provenance | Generator manifest ngẫu nhiên và giao diện nhận manifest |
| `tb/tb_fault_inject.svh` | Deposit RF/CSR/PC/IR và `[FI-INJECT]` | Danh mục target/bit hợp lệ; xử lý chính sách thời điểm IR rõ ràng |
| `tb/tb_benchmark.svh` | Cycle, recovery-related workload timing, periodic output/deadline | Phân tích phân phối latency, không chỉ min/max |
| Runner controller formal | Counterexample và monitor giao thức | Adapter chèn ngẫu nhiên nếu mở campaign controller; chưa có sẵn adapter tổng quát |

Đổi `SEED` của simulator không thay các target/bit/offset đang được hard-code trong generator directed. Cần một seed riêng cho **bộ sinh manifest Monte Carlo**.

## 3. Xác định không gian lỗi trước khi chạy

Một trial nên được định nghĩa bằng:

```text
(workload, recovery_mode, core_or_shared_block,
 target_register, bit, injection_cycle, fault_model)
```

Đề xuất pilot: giữ workload/input cố định, immediate recovery, một stored-state bit flip mỗi trial, bắt đầu lại từ reset và image sạch. Tách IRQ/watchdog, lỗi đôi và lỗi trong controller dùng chung thành campaign riêng.

Các quyết định cần ghi vào manifest:

- **Fault population:** những FF/bit nào được phép chèn? RF không gồm x0; CSR chỉ gồm bit lưu trữ thực sự, không chọn mọi bit của giá trị đọc CSR một cách máy móc.
- **Time population:** cycle trong vùng benchmark của golden run. Không dùng độ dài chương trình sau lỗi để chọn lại thời điểm vì lỗi có thể kéo dài hoặc làm treo chương trình.
- **Distribution:** mặc định nghiên cứu là đều trên các cặp bit–cycle trong từng tầng. Nếu muốn mô hình lỗi vật lý, cần dữ liệu nhạy lỗi và trọng số tương ứng.
- **Observation horizon:** thời điểm kết thúc/timeout và các phép kiểm tra latent state. Một CSR chưa được sử dụng vẫn có thể chứa lỗi.
- **Eligibility:** tiêu chí loại trạng thái X hoặc target không tồn tại phải được xác định từ golden run trước khi thấy kết quả trial lỗi.

Nếu số cycle hợp lệ khác nhau giữa các bit, chọn đều bit rồi chọn đều cycle của bit đó **không tạo phân bố đều trên toàn bộ cặp bit–cycle**. Cần chọn đều từ tập cặp, hoặc chọn bit theo trọng số bằng số cycle hợp lệ của nó.

### Lưu ý riêng về IR và các giá trị X

Injector IR hiện tại đợi `ifu_o_valid`, nên cycle thực tế có thể khác cycle yêu cầu. Không được gọi việc chọn đều offset rồi đợi valid là “uniform injection theo thời gian”. Có hai thiết kế hợp lệ:

1. Lấy mẫu trên các cycle IR valid của golden run, xác nhận injection xảy ra đúng cycle đã chọn; kết luận có điều kiện theo IR valid.
2. Mở rộng injector để chèn tại mọi cycle lưu trữ theo một mô hình lỗi riêng, không tự dịch thời điểm; kiểm tra lại ngữ nghĩa trước khi sử dụng.

Tương tự, nếu RF chưa khởi tạo, giữ trial thành `invalid`; không đổi sang thanh ghi khác sau khi thấy X. Nếu chỉ khảo sát các trạng thái đã khởi tạo, công bố population đã giới hạn đó. Lỗi công cụ và injection không xác nhận không phải lỗi đã được masking.

## 4. Thuật toán đề xuất: Monte Carlo phân tầng

Chia tầng theo `workload × nhóm RF/CSR/pipeline`. Với 7 workload là 21 tầng. Trong từng tầng, chọn ngẫu nhiên core, bit và cycle theo phân bố đã định; cấu trúc dùng chung không có chiều core và nên khảo sát riêng.

Mã giả dưới đây mô tả phần generator cần triển khai, không phải API hiện có:

```python
rng = Random(master_seed)
manifest = []

for stratum in predefined_strata:
    population = eligible_bit_cycle_pairs_from_golden(stratum)
    for draw in range(planned_samples[stratum]):
        pair = uniform_draw(population, rng)
        manifest.append(make_trial(stratum, draw, pair))

save_manifest_with_hashes(manifest)  # tạo trước khi chia worker

for trial in manifest:
    reset_and_load_clean_image(trial)
    inject_at_declared_cycle(trial)
    verify_flip_and_readback(trial)
    run_until_completion_or_timeout()
    compare_independent_reference_and_protocol_monitors()
    save_all_outcomes_including_invalid()
```

Sinh manifest trước giúp số worker và thứ tự hoàn thành không thay mẫu. Lưu phiên bản generator, seed, toolchain, RTL/image/reference hash, cycle yêu cầu/thực tế và trọng số tầng. **Manifest là bằng chứng tái lập chính**, không chỉ seed.

Pilot có thể lấy độc lập có hoàn lại trong từng tầng để dùng mô hình nhị thức đơn giản. Nếu chọn không hoàn lại, lưu số phần tử population và dùng phân tích phù hợp khi tỷ lệ lấy mẫu lớn. Replay phục vụ debug không được cộng như mẫu ngẫu nhiên mới; số cặp bit–cycle duy nhất cũng cần báo riêng.

## 5. Chỉ tiêu và thống kê cần báo cáo

### Tỷ lệ kết quả

Giữ các nhóm của runner hiện tại: recovered, masked/overwritten, latent, detected failure, silent output failure, execution failure, timeout, protocol/monitor failure và invalid. Baseline không nằm trong mẫu FI.

Với tầng h, tỷ lệ một outcome là `p_h = số trial outcome / số trial đủ điều kiện phân tích`. Báo cả mẫu đã lên kế hoạch, đã chạy, injection được xác nhận, invalid và lỗi công cụ. Nếu invalid còn tồn tại, tỷ lệ trên mẫu hợp lệ là tỷ lệ **có điều kiện**; không mặc nhiên suy rộng cho toàn bộ population ban đầu.

Ngoài ra báo:

- Detection coverage và recovery success với mẫu số rõ ràng: trên mọi injection hợp lệ hay chỉ trên lỗi đã phát hiện.
- Detection latency, recovery latency, workload overhead và deadline miss riêng nhau.
- Median, percentile và số mẫu latency; không gán latency 0 cho trường hợp không detection hoặc timeout. Trường hợp chưa quan sát được sự kiện phải được báo riêng.
- SDC dựa trên oracle output; trap/timeout và trạng thái CSR latent có nhóm riêng.

### Tổng hợp các tầng

Dùng `p_total = sum(W_h * p_h)`, với `sum(W_h)=1`. Nếu giả định đều trên bit–cycle toàn population thì `W_h = N_h / sum(N_h)`. Nếu muốn trung bình đều trên workload, định nghĩa trọng số workload trước, rồi phân bổ trọng số nội bộ; đó là một đại lượng khác.

Không lấy tỷ lệ thô từ các tầng được cấp cùng số mẫu nhưng có trọng số khác nhau. Khoảng tin cậy tổng hợp cũng phải tính theo thiết kế phân tầng; không áp dụng trực tiếp Wilson lên tổng số outcome đã gộp. Cơ sở về coverage estimation với phân tầng được trình bày trong [Cukier, Powell và Arlat, 1999](https://doi.org/10.1109/12.780878).

### Số mẫu dự kiến và khoảng tin cậy

Với một tỷ lệ nhị thức, mẫu độc lập, population lớn, công thức lập kế hoạch xấp xỉ là `n = ceil(z² * p * (1-p) / e²)`. Chọn bảo thủ `p=0.5`, `z=1.96` cho mức 95%:

| Sai số tuyệt đối dự kiến | Số mẫu |
|---|---:|
| ±5 điểm phần trăm | 385 |
| ±2 điểm phần trăm | 2.401 |
| ±1 điểm phần trăm | 9.604 |

Đây là ngân sách cho **một tỷ lệ**, không tự bảo đảm cùng độ chính xác ở mọi tầng. Cách lập kế hoạch FI từ kích thước population, mức tin cậy và sai số được trình bày trong [Leveugle et al., DATE 2009](https://past.date-conference.com/proceedings-archive/2009/DATE09/PDFFILES/05.5_4.PDF). Các số trong bảng được tính từ công thức trên, không phải kết quả E203.

Khi báo cáo kết quả, dùng Wilson hoặc khoảng nhị thức exact phù hợp thay vì chỉ `p ± e`. Nếu 0 SDC trong n mẫu nhị thức độc lập, giới hạn trên một phía 95% là `1 - 0.05^(1/n)`, xấp xỉ `3/n`: với 1.000 mẫu, khoảng 0,299%. Không kết luận “SDC bằng 0”. Xem [NIST: confidence intervals cho tỷ lệ](https://itl.nist.gov/div898/handbook/prc/section2/prc241.htm).

CI 95% của từng tầng không phải bảo đảm đồng thời 95% cho tất cả tầng/metric. Cần công bố phân tích riêng lẻ hoặc hiệu chỉnh nhiều phép so sánh. Pilot nên dùng ngân sách cố định; nếu dừng sớm liên tục theo CI đang quan sát, phải dùng quy tắc thống kê tuần tự thích hợp.

## 6. Ưu điểm và nhược điểm trong thiết kế này

**Ưu điểm so với directed:** giảm phụ thuộc vào vài thanh ghi/offset được chọn; cung cấp tỷ lệ kết quả gắn với phân bố lỗi; so sánh trước/sau hardening bằng cùng tập lỗi khi target mapping còn tương thích. Manifest cho phép biến một lỗi ngẫu nhiên tìm được thành regression deterministic.

**Ưu điểm so với quét toàn bộ:** có thể chọn ngân sách mô phỏng phù hợp. Tuy nhiên, số mẫu cần thiết phụ thuộc độ chính xác yêu cầu, không phải cứ chạy vài trăm mẫu là đủ cho mọi mục tiêu.

**Nhược điểm:** workload CoreMark và periodic làm mỗi trial tốn thời gian; lỗi hiếm ở ranh giới recovery có thể không xuất hiện; invalid hoặc thời điểm bị dịch có thể làm lệch mẫu; reference thiếu kiểm tra latent/protocol vẫn bỏ sót lỗi. Khoảng tin cậy chỉ lượng hóa sai số lấy mẫu, không sửa sai fault model, oracle hay phân bố giả định.

**So với formal:** Monte Carlo cung cấp ước lượng theo workload/phân bố, còn formal pilot tìm đường vi phạm trong assumptions/property và bound đã định. Không dùng tỷ lệ 18 counterexample/20 fault query formal làm failure probability. Hai phương pháp bổ sung nhau khi formal tìm case hiếm, simulator replay, còn Monte Carlo đo tác động trên population đã định.

## 7. Lộ trình áp dụng đề xuất

| Bước | Công việc | Điều kiện hoàn thành |
|---|---|---|
| MC1 | Golden baseline, target catalog, eligible bit–cycle population | Population, fault model, horizon và trọng số được ghi rõ |
| MC2 | Generator manifest và adapter vào runner | Cùng manifest cho cùng tập trial bất kể số worker; injection đúng bit/cycle |
| MC3 | Pilot 50–100 mẫu/tầng, tổng 1.050–2.100 trial | Đo chi phí, invalid, độ đúng oracle; chưa tuyên bố đạt ±1% |
| MC4 | Campaign ngân sách cố định theo mục tiêu sai số | Đủ mẫu theo tầng, CI và mọi finding được lưu |
| MC5 | So sánh trước/sau hardening và thêm regression | Cùng fault population hoặc mapping được giải thích; dùng phân tích cặp nếu cùng manifest |

Nếu chọn 385 mẫu cho mỗi tầng trong 21 tầng thì tổng là 8.085 trial FI; đây chỉ là ví dụ ngân sách, không phải bảo đảm confidence đồng thời cho 21 tầng. Ước lượng wall time từ pilot, tính cả compile, reset/boot, timeout và I/O waveform. Lưu probes cho campaign; dump đầy đủ khi replay một finding để tránh chi phí đĩa quá lớn.

Các flow có thể chạy ngay gồm [G5 directed](g5-state-faults.md), [formal/replay](control-formal-testing.md) và [pilot Monte Carlo/Pareto](monte-carlo-pareto-testing.md). Pilot đã có generator lấy mẫu, eligibility từ golden, estimator phân tầng, CLI và kiểm tra acquisition. Những mở rộng về miền lỗi/coverage trong MC1–MC4 vẫn cần campaign riêng.
