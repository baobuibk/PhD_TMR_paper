# F-7 — Tiêm lỗi CSR, ITCM/DTCM và hard MSS

Revision này mở rộng lab F-6 trên cùng giao diện FIC3 tại `0x40010000`. Linux U54 điều khiển CSR/RAM injector của CPU TMR; hard MSS sử dụng luồng debug/ECC riêng. CPU TMR vẫn chạy firmware bare-metal. Các kết quả F-6 là snapshot lịch sử, không đại diện cho RTL F-7 đã thay đổi.

![Các đường tiêm lỗi F-7 và phân chia bộ điều khiển](img/mss-lab/extended-state-fi.svg)

Sơ đồ dựng bằng `scripts/draw_extended_fi.py`.

## Phạm vi và cách xác nhận

| Đối tượng | Cơ chế đã hiện thực | Xác nhận |
|---|---|---|
| GPR | XOR tại storage, giữ cơ chế F-6 | ACK và pre/post |
| CSR | XOR sau cập nhật CSR/trap/restore bình thường, riêng từng replica | Mask whitelist, ACK/error và pre/post trạng thái thực |
| ITCM/DTCM | Quiesce, drain TCM, RMW tại cổng RAM riêng từng replica | Đọc lại chính replica; mask=0 là probe chỉ đọc |
| Hard U54 GPR/CSR | Công cụ PC điều khiển OpenOCD Tcl RPC: halt/read/XOR/write/forced-read/resume | So sánh forced readback; chưa chạy kit |
| MSS L2 | Công cụ Linux yêu cầu ECC injection qua debugfs của BSP, chạy workload và đọc counter | Tách request khỏi ECC event; chưa chạy kit |

Các hook fabric chỉ dành cho profile `TMRO_BOARD_FI` + `FPGA_SOURCE`, RF dùng flip-flop, ITCM 64 bit và DTCM 32 bit. Snapshot F-7 ban đầu chưa có ECC cho TCM; bản mở rộng [DTCM ECC](dtcm-ecc.md) giữ raw readback và bỏ qua cập nhật check bits khi `fi_dtcm_busy`, để mutation không trở thành một lần ghi dữ liệu hợp lệ kèm ECC mới. Clock core/AON/RAM trong profile FPGA này cùng nguồn, clock gate E203 được bypass. Không suy rộng sang cấu hình latch, gated-clock ASIC hoặc cơ chế tiêm mọi bit ECC/codeword qua MSS mà chưa kiểm chứng riêng. Macro tắt giữ đường chức năng bình thường.

## CSR injector

Hook đặt trong `rtl/core/e203_exu_csr.v`, đi qua các interface FI sẵn có tới đúng replica. Nó không giả lập một lệnh CSR ghi từ Linux; nó thay đổi trạng thái flop ngay cả khi CSR đang giữ giá trị. Cập nhật CSR/trap/restore bình thường được chọn trước XOR. Reset có ưu tiên cao hơn mutation.

Whitelist trong `tmro_fi_csr_masks.vh`:

| CSR | Mask trạng thái cho phép |
|---|---|
| `mstatus` `0x300` | `0x88`: MIE/MPIE |
| `mie`, `mip` `0x304/344` | `0x888`: MEI/MTI/MSI |
| `mtvec`, `mscratch`, `mtval` `0x305/340/343` | 32 bit storage của cấu hình này |
| `mepc` `0x341` | `0xFFFFFFFE` |
| `mcause` `0x342` | `0x8000000F` |
| `mcycle/h`, `minstret/h` | 32 bit mỗi half |
| `counterstop` `0xBFF` | `0x7` |
| `mcgstop` `0xBFE` | `0x3` |
| `itcmnohold`, `mdvnob2b` `0xBFD/BF0` | `0x1` |

Không nhận `misa` hoặc bit nối hằng/reserved nằm ngoài whitelist. `mip` bị cập nhật từ input mỗi chu kỳ nên mutation có thể chỉ tồn tại đến lần lấy mẫu tiếp theo; counters cũng tiếp tục thay đổi. Pre/post tại ACK được kiểm tra đúng thời điểm, không suy luận thời gian tồn tại từ một lần đọc muộn. CSR không được ứng dụng sử dụng có thể chứa lỗi tiềm ẩn mà chưa tạo disagreement.

Unit test thực hiện 17 mutation trên 16 địa chỉ CSR, reject mask/CSR không hợp lệ, kiểm tra held state, trùng normal write và reset. Hai case PI bổ sung tiêm `mscratch` khi critical-active; oracle kiểm tra signature PI/CSR, recovery cho một lỗi, safe/reset và job mới sau reboot cho hai lỗi.

## RAM injector và quiescence

`tmro_tcm_fi.sv` chèn giữa mỗi TCM controller và RAM thật. Khi chọn ITCM/DTCM và HOLD:

1. Chặn yêu cầu IFU/LSU/external mới tới TCM và ngừng phát scrub mới; backpressure giữ các yêu cầu chưa được chấp nhận.
2. Để giao dịch đã được chấp nhận hoàn tất; QUIET chỉ lên khi CPU quiet và các TCM controller idle.
3. Injector đọc replica được chọn, XOR word 32 bit rồi ghi lại. ITCM chọn lane 32 bit theo address bit2 và giữ nguyên lane còn lại của word 64 bit.
4. Đọc riêng replica để xác nhận `post = pre XOR mask`, rồi ACK.
5. RAM busy tiếp tục giữ chặn TCM và kéo QUIET xuống đến khi RMW kết thúc, kể cả nếu controller FI đã nhận ABORT hoặc software đổi domain. ABORT không hủy một ghi RAM đã được chấp nhận.
6. Software trả domain về 0 trước loader bình thường hoặc launch. Một yêu cầu scrub đang bị backpressure được tiếp tục sau đó.

Địa chỉ FI là **byte offset 0..65532**, căn chỉnh 4 byte; không phải địa chỉ CPU `0x80000000/0x90000000`. Mask=0 thực hiện probe độc lập không ghi RAM; ACK count khi đó là số operation, không phải số upset. Ghi loader thông thường vẫn broadcast và đọc majority. Injector reject ARM khi địa chỉ sai hoặc chưa HOLD/QUIET.

Case RAM xác nhận 15 operation: lỗi ITCM ở lane cao, giữ lane thấp, probe từng replica, lỗi DTCM trên hai replica khác nhau, address guards và majority ITCM sau lỗi một replica. Monitor kiểm tra không có truy cập RAM bình thường và không báo QUIET khi RMW đang busy. Hai lỗi DTCM trong case này xác nhận trạng thái lưu riêng từng bản sao; chưa chứng minh ứng dụng tiếp tục hoặc fail-safe cho mọi lỗi RAM. Chế độ runtime không quiesce chưa hiện thực.

## APB ABI và event format

ABI 1.0 được mở rộng bằng capabilities; collector F-7 yêu cầu cả bốn bit trước mọi MMIO write:

| Offset | Nội dung |
|---|---|
| `0xCC` | `0xF`: bit0 baseline, bit1 loader watchdog, bit2 CSR FI, bit3 quiesced TCM FI |
| `0xD0` | Domain chung cho hai slot: 0 GPR, 1 CSR, 2 ITCM, 3 DTCM; không đổi khi FI busy |
| `0xD4/0xD8` | Object address slot0/slot1: CSR address hoặc TCM byte offset |
| `0x20/0x30` | Descriptor cũ: replica bits1:0, GPR index bits12:8; GPR index bỏ qua cho CSR/RAM |
| `0x24/0x34` | XOR mask slot0/slot1 |

Hai slot có thể khác replica/object address/mask nhưng dùng chung domain; chưa hỗ trợ cặp lỗi trộn domain trong một ARM.

Event vẫn 32 byte little-endian. Flags bits9:8 ghi domain tại ACK; bit10 ghi hook error. Descriptor bits31:16 trong ACK là `(GPR<<8)|replica` cho GPR, `(CSR_address<<2)|replica` cho CSR, `(byte_offset & 0xFFFC)|replica` cho RAM. Hai payload vẫn là pre/post. Các event không ACK không dùng domain bits để tránh tạo capture liên tục. Host decoder kiểm tra domain/target/mask/error và tách `confirmed_operations` khỏi `confirmed_mutations` khi có probe.

## Lệnh Linux

Collector thêm `-d DOMAIN -a ADDRESS -A SECOND_ADDRESS -M MASK -K SECOND_MASK`. RAM yêu cầu trigger immediate (`-t 0`) và không dùng `-I` trong trial đang quiesce.

```sh
# Critical PI: dùng cùng collector/verifier, CSR campaign thay cho RF campaign.
python3 /opt/tmro/run_campaign.py --collector /opt/tmro/tmro_collect \
  --verifier /opt/tmro/analyze_events.py --plan /opt/tmro/csr-plan.example.json \
  --uio /dev/uioN --out /data/tmro/csr-001

# Giữ DUT, đảo bit4 tại DTCM offset0x100 của replica1.
/opt/tmro/tmro_collect -u /dev/uioN -o /data/tmro/dtcm-001 \
  -d 3 -a 0x100 -c 1 -M 0x10 -t 0 -s 0.1

# Probe replica1, không mutation; bộ nhớ phải đã được khởi tạo.
/opt/tmro/tmro_collect -u /dev/uioN -o /data/tmro/dtcm-probe-001 \
  -d 3 -a 0x100 -c 1 -M 0 -t 0 -s 0.1

# Chạy lại image đang giữ trong ITCM; -L không nạp lại/ghi đè lỗi RAM.
# Firmware phải thực hiện boot-counter/READY contract; chọn workload phù hợp.
/opt/tmro/tmro_collect -u /dev/uioN -o /data/tmro/post-memory-001 -L -N -I
```

Trial RAM không tự chạy chương trình và không tạo PI snapshot 66 word có thể gây đọc/scrub ngoài ý muốn. Nó ghi ACK/events, giữ DUT để người thử quyết định probe, repair hoặc launch. `-L` đọc boot counter trong DTCM và chờ giá trị boot mới, rồi READY; khác với `-l` nạp lại firmware. Việc chương trình ghi đè ô nhớ lỗi trước khi dùng phải được phân loại riêng. QUIET mặc định ở domain GPR/CSR vẫn chỉ qualify CPU; firmware dùng DMA phải hoàn tất/abort DMA trước loader/snapshot thông thường.

## Hard MSS: debugger từ PC

Công cụ `host/mss_debug_inject.py` sử dụng [OpenOCD Tcl RPC](https://openocd.org/doc/html/General-Commands.html), không chèn RTL vào silicon:

```sh
python3 host/mss_debug_inject.py --host 127.0.0.1 --port 6666 \
  --target VERIFIED_HARD_U54_TARGET --register x21 --mask 0x8 --out mss-debug-001.json
```

Cần OpenOCD đã kết nối kit, target name đúng hard U54 và debug được enable. Halt scope phụ thuộc cấu hình SMP của OpenOCD; tên target không chứng minh các hart khác vẫn chạy. Dùng PC làm orchestrator/logger, ưu tiên U54 dành riêng cho firmware thử nghiệm và Linux trên hart khác. CPU offline trong Linux chưa đủ để bàn giao hart cho bare-metal; cần cấu hình boot/HSS/BSP phù hợp.

Tool tạo và fsync report dự kiến trước khi tác động target, rồi cập nhật kết quả sau phép thử. Tool đọc bằng `get_reg -force`, ghi XOR rồi forced-read trước resume. WARL hoặc write caching khiến readback không khớp được báo UNCONFIRMED. Report ghi `mutation_confirmed`, `resumed`, pre/post và thời gian sequence ở host; không gọi đó là số chu kỳ DUT. Khi có lỗi sau halt, tool cố resume và ghi riêng lỗi resume. Nó không tự reset toàn chip. `dut_functional_pass` vẫn null; cần oracle ứng dụng/heartbeat độc lập. Các test server dùng mock RPC và test socket framing, không phải một phép tiêm lỗi trên U54 thật.

## MSS L2 ECC

Microchip mô tả `ECCInjectError` của L2 có thể tác động data/metadata SRAM, và việc chèn lỗi gắn với ghi. Đây là bộ nhớ trong MSS dùng chung, khác với GPR/CSR của một hart. Xem [MSS TRM, mục 3.1.6.3.3](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf) và [driver Linux SiFive cache](https://github.com/torvalds/linux/blob/master/drivers/cache/sifive_ccache.c).

`linux/mss_ecc_campaign.py` chỉ sử dụng injection file do BSP cache driver cung cấp dưới `/sys/kernel/debug/`; không tự đoán địa chỉ MMIO. Xác định hook/counter đúng trên kernel board trước khi chạy:

```sh
python3 /opt/tmro/mss_ecc_campaign.py \
  --inject-file /sys/kernel/debug/ACTUAL_CACHE_DRIVER/ACTUAL_INJECT_FILE \
  --bit 3 --counter /path/to/monotonic_ce_counter \
  --out /data/tmro/mss-ecc-001.json --workload /opt/tmro/mss_cache_workload
```

Cache workload ghi/đọc 4 MiB có mlock và checksum độc lập. Tool ghi request, workload output, counter trước/sau và delta; counter reset/wrap làm observation không hợp lệ. Nếu không có counter hoặc counter không tăng, không kết luận đã tiêm thành công; CLI trả lỗi. Checksum đúng không chứng minh ECC injection đã xảy ra. Shared L2 và các ghi từ kernel/hart khác có thể làm lỗi xuất hiện ngoài workload; counter tăng không xác định chính xác hart/địa chỉ bị lỗi. Metadata injection dùng `--metadata`, cần chiến dịch riêng. Chưa có kết quả hardware MSS.

## Evidence và tái lập

[Kết quả F-7](data/extended-fi/validation.json) ghi các run, hash nguồn, oracle CSR/RF, RAM operations và phạm vi tổng hợp. Không cộng các số này vào mẫu số V1 hoặc F-6. Test tops và biến thể nằm trong `RISCV/polarfire_tmr/sim/lab-cases.txt`; chạy từ project port bằng `scripts/run_lab_tests.py` và `scripts/verify_lab_trial.py`.

Kết quả hiện tại: **12 case lab PASS**, **3 selected compatibility case PASS khi tắt instrumentation**, và **21 kiểm tra phần mềm PASS**. CSR PI một lỗi có recovery-done sau ACK 1.920 chu kỳ DUT. Với hai lỗi CSR, hai ACK cách 131 chu kỳ; safe-active/reset-request xuất hiện sau ACK thứ hai 14/16 chu kỳ. Đây là kết quả RTL của fixture cụ thể.

**Libero/Synplify block synthesis PASS:** 62.668 LUT, 20.099 SLE, 192 RAM1K20 và 100 RAM64x12 trước P&R. Netlist audit giữ ba core, ba nhóm RAM 64 RAM1K20 và ba bank supervisor 138 bit. Phạm vi là block lab + SoC TMR, chưa bao gồm hard MSS và vendor reference platform. Full-MSS synthesis F-6 dùng source snapshot khác; không lấy số F-6 đại diện cho F-7.

Gói triển khai mới nằm ở `build/f7-linux-bundle-03/tmro-linux.tar.gz`. Để chạy đủ kiểm tra software, cung cấp `TMRO_RTL_EVENTS`, `TMRO_COLLECTOR`, `TMRO_PI_BASELINE/SINGLE/DOUBLE` như hướng dẫn cũ và thêm `TMRO_CSR_TRIAL` trỏ đến acquisition CSR RTL đã verify. Không có các fixture này, các test tương ứng skip rõ ràng; report F-7 yêu cầu không có skip. Hard-MSS protocol tests dùng mock, workload native không chèn ECC. Việc cross-build workload RV64 cũng không phải kết quả U54.

Các phép thử board, debug thật, kernel/BSP-matched ECC event, timing signoff và runtime memory injection vẫn chưa được xác nhận. Gói Linux và binary cache workload được cross-build RV64; việc build không chứng minh đã chạy trên hard MSS.
