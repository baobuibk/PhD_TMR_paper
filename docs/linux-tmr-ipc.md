# F-8 — Thông điệp ứng dụng giữa MSS Linux và CPU TMR

Đã hiện thực mailbox hai chiều trong FPGA, firmware dịch vụ RV32 và client Linux RV64. Linux có thể gửi lệnh và nhận phản hồi khi CPU TMR đang chạy, không cần HOLD hoặc đọc/ghi TCM cho từng thông điệp. Phiên bản này phục vụ lệnh điều khiển và kết quả ngắn; không dùng shared DDR, RPMsg/OpenAMP hoặc streaming payload lớn.

![Kiến trúc IPC Linux–TMR](img/polarfire-design/ipc.svg)

Phạm vi đã kiểm chứng: RTL module, thực thi firmware trên ba core trong SoC, software CRC/protocol, build RV64, SmartDesign API với vendor stubs và synthesis riêng khối IPC. Chưa chạy Linux/UIO trên kit, chưa route/timing closure toàn hệ thống mới. Các số liệu F-6/F-7 và Monte Carlo trước đó thuộc snapshot riêng, không được cộng thêm các test IPC vào mẫu số cũ.

## 1. Kiến trúc và đường bus

| Thành phần | Hiện thực |
|---|---|
| MSS/Linux | `tmro_ipc_client.c`, UIO và FIC3 APB |
| Router | Lab tại `0x40010000`; IPC tại `0x40011000`; địa chỉ còn lại chuyển tới vendor peripherals |
| CDC | Request/ack toggle của `tmro_apb_cdc`, giữ bundle tới khi phản hồi |
| Mailbox | `tmro_ipc.sv`, hai queue độc lập, mặc định 4 slot/queue |
| Endpoint CPU TMR | `0x10012800–0x10012fff`, qua đường PPI/ICB/APB sau majority voter |
| Firmware mẫu | `ipc_start.S`, `ipc_service.c`, `ipc.ld` |
| Thông báo CPU | Level RX-nonempty, ghép vào PLIC source 16 dùng chung GPIO A/B, I2C1 và DMA |
| Thông báo Linux | Trạng thái RX-nonempty; client polling. IRQ tổng vẫn chưa nối tới MSS interrupt fabric |

Queue 0 có Linux là producer, CPU TMR là consumer; queue 1 có chiều ngược lại. Mỗi phía có vùng staging TX riêng, chỉ consumer của queue mới được POP. Không trao pointer hay địa chỉ DDR cho bên còn lại. Một write PUSH hợp lệ công bố toàn bộ frame tại một cạnh clock; ghi từng word vào staging chưa làm frame xuất hiện ở receiver.

Khối IPC và CDC chạy trong miền lab/clock hiện có, nằm ngoài reset pipeline phục hồi thông thường. APB CPU sử dụng kết quả đã vote và bị chặn bởi safety isolation của CPU. IPC storage/control là khối dùng chung, **không được triplicate**; CRC phát hiện các lỗi frame được kiểm tra, không bảo vệ mọi lỗi control/voter hoặc cung cấp xác thực mật mã.

## 2. Định dạng frame

Một slot gồm 9 word 32 bit, tổng 36 byte:

| Word | Nội dung |
|---|---|
| 0 | Epoch/session hiện tại |
| 1 | Sequence, bắt đầu từ 1, tăng dần trong phiên |
| 2 | Opcode; bit31 chỉ response; bit30 cùng bit31 chỉ error response |
| 3 | Độ dài payload có ý nghĩa, 0–16 byte |
| 4–7 | 16 byte payload cố định |
| 8 | CRC-32/IEEE: polynomial phản chiếu `0xEDB88320`, init/final XOR `0xffffffff` |

CRC tính trên **32 byte đầu**, little-endian theo từng word; gồm cả các byte payload ngoài độ dài có ý nghĩa. Header chung ở `include/tmro_ipc_protocol.h`. Phần cứng kiểm tra epoch và giới hạn length trước PUSH; firmware/client kiểm tra CRC và nội dung trước khi sử dụng kết quả hoặc thực hiện lệnh.

Service mẫu hỗ trợ:

| Opcode | Chức năng |
|---|---|
| 1 — ECHO | Trả lại payload và length |
| 2 — SUM | Cộng tối đa 4 uint32 theo modulo 2^32; length phải chia hết cho 4 |
| 3 — STATUS | Trả số ECHO/SUM đã thực hiện trong phiên; request không có payload |

Error response giữ sequence, dùng opcode `request_opcode | 0xc0000000`, payload 4 byte chứa code: 1 CRC/epoch, 2 sequence trùng/không hợp lệ, 3 opcode không hỗ trợ, 4 length không phù hợp. Frame sai CRC hoặc sequence không làm tăng execution counter. Một frame hợp lệ CRC với opcode/length sai bị từ chối nhưng đã tiêu thụ sequence đó.

Đây là service mẫu để tích hợp và kiểm tra transport; chưa phải chương trình điều khiển actuator của ứng dụng cụ thể.

## 3. Thanh ghi hai endpoint

Cùng offset ở Linux base `0x40011000` và CPU base `0x10012800`:

| Offset | Thanh ghi / ý nghĩa |
|---|---|
| `0x00` | ID `0x54495043` |
| `0x04` | ABI `0x00010000` |
| `0x08` | EPOCH, chỉ đọc |
| `0x0c` | STATUS: bit0 link-up, bit1 TX có chỗ, bit2 RX có dữ liệu, bit3 host sync, bit4 CPU sync, bit5 operational reset đã nhả; bits15:8 TX free, bits23:16 RX count |
| `0x10` | SYNC: ghi epoch đang đọc được để xác nhận phiên |
| `0x14` | IRQ_ENABLE, 0 hoặc 1 |
| `0x18` | PUSH: ghi epoch; frame staging phải có cùng epoch và length ≤16 |
| `0x1c` | POP: ghi epoch; ACK_SEQ phải khớp sequence của head hiện tại |
| `0x20` | ACK_SEQ: sequence dự định POP |
| `0x24` | ERRORS, sticky/W1C: bit0 truy cập không hợp lệ; bit1 PUSH bị từ chối; bit2 POP bị từ chối; bit3 SYNC không hợp lệ |
| `0x28` | NEW_SESSION: chỉ Linux, ghi `0x49504352` để hủy phiên cũ và mở phiên mới |
| `0x40–0x60` | 9 word TX staging, đọc/ghi |
| `0x80–0xa0` | 9 word RX head, chỉ đọc; đọc không tự POP |

Queue đầy hoặc epoch không khớp làm command bị từ chối và ghi ERRORS; không ghi đè frame cũ. Những lỗi giao thức này không phát APB bus error để Linux có thể xử lý race với reset. Sai địa chỉ, lệch alignment hoặc ghi thanh ghi read-only phát PSLVERR phía MSS; endpoint CPU ghi nhận sticky error vì APB bridge hiện không có đường trả bus error riêng. Đọc RX rỗng trả 0; caller phải kiểm tra STATUS.

Khi full và POP/PUSH cùng cạnh, PUSH vẫn bị từ chối theo trạng thái full trước cạnh; POP hợp lệ vẫn giải phóng slot. Khi queue chưa đầy, PUSH và POP đồng thời được hạch toán đúng count, không mất frame.

## 4. Trình tự gửi và nhận

Producer đọc epoch/status, tạo đủ 9 word, ghi TX staging, thực hiện I/O fence rồi PUSH. Receiver kiểm tra RX count, đọc head, kiểm tra lại epoch và CRC/sequence. ACK_SEQ + POP loại frame đã đọc. Linux chỉ POP response sau khi oracle xác nhận nội dung.

Firmware kiểm tra còn slot response trước khi lấy request, vì vậy receiver chậm gây backpressure có giới hạn thay vì mất phản hồi. Service loại request không hợp lệ trước khi thực hiện chức năng ứng dụng. PLIC notification là level: nếu dùng ISR, phần mềm phải xử lý trạng thái IPC cùng các nguồn dùng chung source 16 và hoàn tất PLIC claim/complete đúng thứ tự. Firmware mẫu hiện polling với global machine interrupts tắt; test SoC kiểm tra đường doorbell thực sự tới shared PLIC input, không tuyên bố đã kiểm tra ISR IPC.

Đường thông điệp không dùng cacheable DDR hay shared memory trực tiếp; hai phía truy cập MMIO 32 bit với fence. Không dùng `sleep` của Linux làm cơ chế đồng bộ word/slot.

## 5. Reset, duplicate và giới hạn thực thi một lần

- **Khôi phục core do một lỗi có thể sửa:** operational reset không được assert; epoch và queue giữ nguyên. Test thực thi thêm lệnh sau mutation RF và kiểm tra epoch không đổi.
- **Reset toàn miền vận hành:** bridge và epoch counter vẫn sống; epoch tăng một lần, hai queue/staging bị flush về mặt logic, cờ sync và IRQ-enable bị xóa. Firmware chạy lại và xác nhận epoch mới. Host phải đồng bộ lại trước khi gửi tiếp; dữ liệu cũ không được dùng làm phản hồi cho phiên mới.
- **Khởi động lại ứng dụng Linux:** client độc quyền chủ động NEW_SESSION; firmware nhận epoch mới và xóa sequence/execution counter cục bộ. Mỗi lần gọi CLI là một phiên mới; `--count` gửi nhiều lệnh trong cùng phiên.
- **Global fabric reset:** counter khởi tạo lại từ 1; epoch không phải ID duy nhất qua mọi power cycle. Cần lưu thêm boot/build identity trong log chiến dịch.

Trong một phiên sống, firmware chỉ chấp nhận sequence tăng dần và không thực hiện lại lệnh trùng. Ứng dụng phải mở phiên mới trước khi sequence 32 bit wrap; epoch cũng là bộ đếm 32 bit có giới hạn, không phải định danh bền vững vô hạn. Không có bảo đảm exactly-once qua reset toàn miền: actuator có thể đã nhận lệnh trước khi phản hồi bị mất. Client báo lỗi khi timeout/epoch đổi, **không tự phát lại lệnh**; ứng dụng phải đối soát trạng thái trước khi quyết định gửi lệnh mới.

Phần cứng dùng link-up hai phía để chặn PUSH/POP trong giai đoạn đồng bộ. Khi đọc nhiều word, kiểm tra epoch trước/sau bảo vệ khỏi reset giữa chừng; POP kèm epoch và sequence tránh tiêu thụ nhầm head của phiên mới. Không coi cơ chế này là cách ly Linux không tin cậy: Linux vẫn có quyền quản lý lab/loader trong profile hiện tại.

## 6. Build và chạy

Các lệnh dưới chạy từ `RISCV/polarfire_tmr/`, mỗi output dùng thư mục mới.

```bash
python scripts/build_ipc_firmware.py \
  --prefix /path/to/riscv64-unknown-elf- --work build/ipc-firmware-new
python scripts/build_ipc_bundle.py \
  --cc /path/to/riscv64-unknown-linux-gnu-gcc \
  --firmware build/ipc-firmware-new/ipc.bin --work build/ipc-bundle-new
python scripts/build_libero.py --top ipc --work build/ipc-synthesis-new
```

`--top ipc` chỉ tổng hợp khối IPC/CDC. Full MSS dùng flow `prepare_mss.py` hiện có, nhận RTL IPC từ `filelist/lab.f`. Phải build lại full system, route và kiểm tra timing trước khi lập trình kit; không dùng programming file F-6/F-7 cũ để chạy F-8.

Trên kit: dùng HSS/Linux đúng MSS configuration, áp DT có hai node `tmro-fi` và `tmro-ipc`, build `tmro_uio.ko` đúng kernel, giải nén `tmro-ipc-linux.tar.gz` vào `/opt/`. Chọn device bằng tên, không giả định số UIO:

```bash
insmod /lib/modules/$(uname -r)/extra/tmro_uio.ko
cat /sys/class/uio/uio*/name
# Ví dụ: /dev/uio0 = tmro-fi, /dev/uio1 = tmro-ipc
/opt/tmro-ipc/tmro_ipc_client \
  --lab-uio /dev/uio0 --firmware /opt/tmro-ipc/ipc.bin \
  --uio /dev/uio1 --op sum --data 1,2,3,4 --count 10 \
  > /data/tmro/ipc-sum-001.jsonl
```

Client khóa endpoint IPC trước khi đụng loader, kiểm tra ID/ABI và hủy phiên cũ **trước khi firmware mới được chạy**, rồi nạp image và kiểm tra majority ITCM readback, xác nhận boot counter mới và READY, rồi trao đổi frame. Loader chỉ dùng trong bước triển khai firmware; những lệnh tiếp theo không cần HOLD. Ví dụ gửi ECHO khi firmware đã chạy:

```bash
/opt/tmro-ipc/tmro_ipc_client --uio /dev/uio1 \
  --op echo --data 0x12345678,42 --count 100 \
  > /data/tmro/ipc-echo-001.jsonl
```

FIC3 và clock/reset của fabric phải hoạt động trước MMIO. Timeout của client chỉ giới hạn các vòng polling có phản hồi; nó không cứu một MMIO load bị kẹt vì bus không có clock.

Mỗi dòng JSON chứa epoch, sequence, opcode, length, payload và `verified=true`. Client kiểm tra độc lập ECHO/SUM, response CRC và thứ tự. Nếu lỗi, exit khác 0 và ghi lý do ra stderr. Trước khi khởi chạy/handoff loader, ứng dụng có DMA tự trị phải dừng hoặc hoàn tất DMA như hợp đồng QUIET hiện có.

## 7. Kiểm chứng và artifact

```bash
python scripts/run_lab_tests.py --top tb_ipc --work build/ipc-unit-new
python scripts/run_lab_tests.py --top tb_ipc_soc \
  --image build/ipc-firmware-new/ipc.hex --work build/ipc-soc-new
python -m unittest discover -s tests -p test_ipc_protocol.py -v
```

Các top IPC đăng ký trong `sim/lab-cases.txt`. Testbench SoC thực hiện nạp/readback firmware rồi chạy ba core thật, không thay CPU bằng behavioral model. Host MSS được mô hình hóa bằng APB master; đó không phải Linux chạy trên U54 trong simulator.

<!-- IPC_RESULTS_START -->
Đã PASS **6 run RTL** gồm module IPC, SoC chạy firmware thật, router và các kiểm tra tương thích lab/PI. Module có **63** kiểm tra; SoC có **362** kiểm tra, **23 phản hồi** qua hai epoch, bao gồm mutation RF được xác nhận và full operational reset.

Software: **7 unit test** so với CRC độc lập `zlib` (512 frame, 288 single-bit mutation và 3 invalid header), native client self-test PASS; static RV64 Linux client build PASS. SmartDesign API với vendor stubs PASS. Synthesis riêng IPC/CDC: **2,684 LUT, 2,881 SLE, 6 RAM64x12** trước P&R interface logic; không dùng số này làm overhead toàn MSS system. Chưa chạy kit hoặc xác nhận timing toàn hệ thống.
<!-- IPC_RESULTS_END -->

Thời gian trong CSV là nanosecond mô phỏng; clock stimulus 4 ns không phải tần số đã đạt trên FPGA.

[Dữ liệu kiểm chứng](data/linux-tmr-ipc/validation.json) và [trace phản hồi](data/linux-tmr-ipc/messages.csv) ghi riêng campaign F-8. Kết quả synthesis riêng IPC không thay số tài nguyên F-6/F-7 toàn hệ thống. Các lần chạy trước khi sửa linker startup và firmware error-mask được giữ trong `build/`, không tính là test PASS của revision cuối.
