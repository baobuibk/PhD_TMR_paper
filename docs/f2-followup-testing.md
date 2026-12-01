# F-2: chạy lại CPU, critical task và lỗi thứ hai

**Đây là campaign trước sửa.** Bản F-2H đã bảo vệ trạng thái lưu của supervisor và vượt qua hai ca lỗi nêu dưới đây; xem [bản sửa và kết quả riêng](supervisor-hardening.md). Dữ liệu trước sửa được giữ nguyên.

Kết quả trên RTL fail-safe tích hợp, ngày 8 November 2026: **97/97 CPU/architectural PASS; 20 ca toàn SoC có 18 PASS, 2 DUT FAIL, không có ca bỏ dở**. Trong 18 PASS, 17 ca kiểm tra hành vi yêu cầu và một ca xác nhận CSR bị lỗi tiềm ẩn. Hai FAIL chứng minh supervisor hiện tại cần được bảo vệ thêm. Không sửa RTL sản phẩm để làm thay đổi các kết quả này.

[Manifest và hash nguồn/ảnh/log](data/f2-followup/results.json) giữ riêng mẫu số của từng campaign; [manifest CPU/arch](data/f2-followup/cpu-arch.json) ghi 29 CPU và 68 architectural tests. Các ca architectural có đối chiếu signature độc lập. Tám ca architectural đã bị loại trừ trong flow cũ vẫn chưa được chạy; xem [phạm vi CPU/arch](cpu-arch-testing.md).

## Sáu nhóm đã thực hiện

| Nhóm | Số ca | Kết quả và phạm vi |
|---|---:|---|
| CPU và architectural trên RTL F-2 | 97 | 97 PASS; 29 CPU, 68 arch |
| Critical task sạch / một RF SEU / một CSR SEU | 3 | 3 PASS; đủ 32 lệnh điều khiển và signature ba bản RAM |
| Hai SEU RF/CSR | 4 | 4 PASS; ba khoảng chờ RF và một CSR, fail-safe rồi chạy lại task |
| Hai CSR không được task đọc | 1 | PASS quan sát: hai CSR vẫn sai, chưa phát hiện hoặc phục hồi |
| Lỗi thứ hai theo pha recovery | 8 | 8 PASS; bị che hoặc được recovery thông thường, không phải tất cả đều reset |
| Boot flash sau fatal / ảnh không boot được | 2 | 2 PASS; reload thực từ flash / LOCKED khi không có ACK |
| SEU supervisor trong SoC | 2 | **2 DUT FAIL**, GPIO mở sớm hoặc reset bị giữ |

Một thí nghiệm riêng trên đúng module supervisor gồm một control không lỗi PASS và **17 thử nghiệm bit-flip có chủ đích: 15 ca có ít nhất một vi phạm hợp đồng**. Đây là các phản ví dụ được chọn, không phải xác suất lỗi; các vi phạm gồm an toàn đầu ra, tiến triển/reset, thời gian và tính đúng chẩn đoán. Hai ca state upset trong BOOT vẫn giữ an toàn bằng cách khởi động lại reset. Không cộng 17 ca này vào 20 ca SoC.

## Critical task thực sự làm gì?

Firmware `sw/fi_tests/critical_control.S` cấu hình PLIC cho GPIO priority 3, recovery ID 15 priority 1 và watchdog 30.000 chu kỳ. IRQ chạy bộ điều khiển PI nguyên 32 mẫu, ghi lệnh 8 bit ra GPIOB qua APB, lưu từng kết quả vào DTCM và lưu checksum có trọng số. Đầu vào tổng hợp là `180 + (7*i)%50`, setpoint 220, integral giới hạn ±128, command giới hạn 0–255. Đây là workload điều khiển minh họa; chưa có mô hình plant vật lý hoặc deadline nhiệm vụ bay.

Oracle Python độc lập tính 32 command và checksum **91.088**; checker đối chiếu giao dịch GPIO, mức pad, signature và CSR echo của cả ba bản RAM. Pilot sạch đo **1.885 cạnh hfclk** từ release IRQ đến kết thúc; deadline tổng hợp **2.400 cạnh** được chọn sau pilot và trước ma trận lỗi. Một RF/CSR SEU vẫn hoàn thành trong 1.885 cạnh; task sau reboot hoàn thành trong 1.884 cạnh. Đây không phải chứng minh WCET. Task bị fatal được hủy; kết quả task mới sau reboot được kiểm tra riêng.

![GPIO và oracle độc lập](img/f2-followup/control-oracle.svg)

## Lỗi được chèn vào đâu?

Testbench `tb/tb_followup.svh` đảo trực tiếp bit lưu trong flop RF (`qout_r`) hoặc CSR `mscratch`, đọc lại trước/sau và kiểm tra đúng một bit thay đổi. RF đầu tiên nằm ở setpoint x21 của core 0 khi critical handler đang chạy; lỗi thứ hai tác động core 1. Đây là stored-state SEU, khác với ép đầu ra PC trong [13 ca ban đầu](fail-safe-testing.md).

Ba nhãn `gap1/8/32` chỉ số cạnh chờ thêm **sau khi ghi nhận suspect**, không phải khoảng cách thực giữa hai SEU. Log lưu chính xác cycle của cả hai lần chèn. CSR được handler đọc gây mismatch rồi fail-safe. Biến thể `critical-latent` không đọc CSR bị chèn: task đúng nhưng hai `mscratch` còn sai (`55aa33cd`, `55aa33ce`), không có suspect/recovery. PASS của ca này chỉ xác nhận hiện tượng, không chứng minh phát hiện lỗi.

![Hai RF SEU và fail-safe](img/f2-followup/stored-rf-double.svg)

Tám trigger theo pha gồm drain, freeze, core reset, RF restore, CSR restore, PC reload, done và settle. Lỗi thứ hai đảo bit heartbeat RF x23. Năm trigger đầu cho kết quả MASKED; ba trigger cuối cho RECOVERED. Freeze và core-reset cùng kích ở cạnh 2.057 nên đây là tám điều kiện trigger, không phải tám thời điểm khác nhau. Khôi phục có thể ghi đè lỗi hoặc mismatch tiếp theo kích recovery thông thường. Các ca này kiểm tra signature task và heartbeat hội tụ; chưa quét mọi FF, mọi offset pha hoặc mọi lỗi kéo dài.

## Boot flash sau fatal

Ca `f2-flash-fatal-reboot` dùng SPI loader fixture hiện có, xóa cả ba ITCM sau fatal và yêu cầu loader nạp lại từ flash. Không nạp lại ITCM bằng testbench sau lần xóa này. Boot counter trong DTCM được giữ, task sau boot thứ hai có đủ oracle PASS. Fatal ở cạnh 60.064; IRQ mới được release ở 120.055; task kết thúc ở 121.939. Manifest ghi hash loader thực tế (`ccc47263…fec85`), khác ảnh loader rebuild của campaign tương thích trước.

![Boot lại từ flash và boot ACK](img/f2-followup/flash-reboot.svg)

Ca `f2-flash-bad-image` thay bốn byte đầu payload bằng `FFFFFFFF` sau fatal. Firmware không ACK và BOOT timeout đưa hệ thống vào LOCKED, GPIO giữ safe. Chỉ một ảnh không boot được đã được thử; chưa có authenticated boot hoặc bảo đảm với mọi nội dung flash sai.

## Hai lỗi supervisor đã xác nhận trên SoC

| Test | Chèn lỗi | Hành vi đo được | Đánh giá |
|---|---|---|---|
| `f2-supervisor-state-seu` | Trong ISOLATE, đảo bit 0 của state: 1 → 0 (RUN) | Safe bỏ ngay; GPIO từ 0 trở lại 160 trước ACK | **DUT FAIL: vi phạm giữ đầu ra safe** |
| `f2-supervisor-timer-seu` | Trong RESET, đảo bit 8 của timer: 2 → 258 | Sau thêm 40 cạnh vẫn RESET | **DUT FAIL: vi phạm tiến triển reset; GPIO vẫn safe** |

![Phản ví dụ toàn SoC: GPIO mở lại trước ACK](img/f2-followup/supervisor-release-violation.svg)

Waveform lấy từ mẫu RTL và snapshot ngay sau mutation, gồm cả thay đổi giữa hai cạnh clock. Giá trị cuối ở mép phải cho thấy trạng thái RUN, safe=0 và GPIO=160; không kéo dài dữ liệu sau khi mô phỏng dừng.

Supervisor hiện là một bản, ngoài vùng operational reset nhưng không được TMR hay mã hóa trạng thái để chịu mọi SEU. Vì vậy kết quả 13 ca ban đầu và các ca lỗi core mới không đủ để khẳng định fail-safe khi chính supervisor bị lỗi. Cần harden state/suspect/counter, ưu tiên latch giữ safe có bảo vệ và bảo đảm thời hạn reset; sau đó chạy lại cả hai phản ví dụ và regression trước khi kết luận đã sửa.

Thử nghiệm unit dùng cùng RTL supervisor, rút BOOT timeout xuống 40 cạnh để kiểm tra có giới hạn; SoC vẫn dùng 65.536 cạnh. Monitor kiểm tra safe đến ACK hợp lệ, isolation khi state bất hợp lệ, reset đủ 16 mẫu, tiến triển có giới hạn và chẩn đoán được nhắm tới. Số lần monitor báo vi phạm lặp lại không phải số lỗi độc lập. Trường hợp đảo healthy counter rồi đưa ACK sớm dưới đây chỉ được xác nhận ở unit, chưa xảy ra trong firmware SoC đang dùng.

![Unit: healthy counter và ACK sớm](img/f2-followup/supervisor-early-ack.svg)

## Tái lập và dữ liệu

Chạy từ `RISCV/e203_tmr/e203_tmr/`, dùng thư mục output mới:

```bash
export XILINX_VIVADO=/home/buildmachine/AMD/2026.1/Vivado
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
python scripts/sim/run_f2_followup.py --work build/f2-followup-repeat --jobs 3
```

Runner tạo ảnh critical task, chạy CPU/arch, 20 ca SoC và 18 lần unit (gồm control), rồi xuất báo cáo. Cần ảnh CPU/arch đã build theo flow tương ứng và Icarus tại đường dẫn mà runner ghi. Wrapper mới được kiểm tra cú pháp; kết quả công bố là các bước tương đương đã chạy riêng, không phải một lần chạy wrapper trọn gói. Exit khác 0 khi còn DUT FAIL là kết quả đúng của campaign này.

Các run thực tế: CPU tại `build/f2-followup-cpu-arch/20261108_222724_565222/`; SoC tại `build/f2-followup-run/shard-{0,1,2}/`; unit tại `build/f2-supervisor-fi/`. [Manifest](data/f2-followup/results.json) liên kết tag với verdict, confirmed SEU, hash ảnh/log/trace và source snapshot chụp sau chạy. RTL sản phẩm không đổi trong campaign. CSV nén, log và signature được giữ cùng manifest; WDB/VCD gốc nằm dưới `build/`.

Chỉ tái tạo oracle/báo cáo từ dữ liệu đã chạy:

```bash
python scripts/sim/report_f2_followup.py \
  --cpu-work build/f2-followup-cpu-arch/20261108_222724_565222
```

## Phần vẫn chưa thực hiện

Chưa chạy lại toàn bộ G5 và formal trên RTL F-2, campaign Monte Carlo, random instruction đối chiếu ISS, lỗi configuration FPGA/clock/nguồn, lỗi vĩnh viễn hoặc common-mode có hệ thống, mọi tổ hợp bit/pha, timing/power sau route cho F-2 và irradiation. Sáu ưu tiên bổ sung đã được thực hiện với phạm vi trên; hai lỗi supervisor còn mở tại thời điểm campaign trước sửa. Bản F-2H và phép kiểm chứng sau sửa được báo cáo riêng ở liên kết đầu trang.
