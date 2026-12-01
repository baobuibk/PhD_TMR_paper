# DTCM: ECC SECDED kết hợp TMR

DTCM hiện có ECC trên từng bản sao RAM, trước tầng majority voting. ITCM không thay đổi. Đường ECC này độc lập với macro ECC stock E203 vốn chưa có implementation đầy đủ.

## Tổ chức và phạm vi bảo vệ

Mỗi byte dùng extended Hamming **(13,8)**: 8 bit dữ liệu, 4 bit Hamming và 1 bit parity tổng. Một từ DTCM 32 bit có **20 bit kiểm tra**, tương ứng 52 bit lưu trữ logic mỗi bản sao. TMR giữ ba bản sao, tổng cộng 156 bit cho mỗi từ dữ liệu logic 32 bit, chưa tính chi phí ánh xạ RAM FPGA.

SECDED theo byte giữ nguyên write mask: ghi byte/halfword chỉ cập nhật dữ liệu và check bits của byte được chọn, không cần đọc–sửa–ghi cả từ. Giao thức vẫn dùng lịch đọc RAM hiện có; chưa có bằng chứng timing sau place-and-route cho đường decode ECC mới.

| Tình huống trong một codeword 13 bit | Kết quả |
|---|---|
| Không lỗi | Trả dữ liệu bình thường |
| Lật một bit dữ liệu | Sửa dữ liệu ở đầu ra, báo corrected |
| Lật một bit kiểm tra | Giữ dữ liệu đúng, báo corrected |
| Lật hai bit | Báo uncorrectable; không cam kết dữ liệu trả về đúng |
| Mỗi byte có một lỗi riêng | Các byte được sửa độc lập |
| Từ ba bit trong cùng codeword | Ngoài bảo đảm SECDED; có thể bị sửa nhầm hoặc không phát hiện |

ECC không bảo vệ mọi lỗi địa chỉ, controller hoặc lỗi chung giữa các replica. Các khối đó vẫn dựa vào cơ chế TMR và giới hạn fault model của hệ thống.

## Báo lỗi và sửa nội dung

Dữ liệu đã giải mã đi vào DTCM controller rồi mới được vote. Lỗi không sửa được được gắn vào **phản hồi đọc tương ứng**, giữ ổn định khi backpressure; phản hồi ghi không nhận nhầm lỗi tồn từ lần đọc trước. Một replica báo lỗi có thể được hai replica còn lại outvote. Nếu majority báo lỗi, đường bus/trap hiện có nhận lỗi; ECC không tự tạo thêm một trigger fail-safe mới.

Trong TMR, một lần đọc corrected hoặc uncorrectable được chấp nhận cũng tạo sự kiện trên cờ `HMR_MEM_STATUS.DTCM_ERR[2:0]`, địa chỉ lỗi, bộ đếm và memory IRQ hiện có. Đây là cờ tổng hợp lỗi ECC/voting/controller, không phải các bộ đếm CE/UE riêng. `DTCM_MULTI` có thể được đặt khi nhiều replica cùng được ECC sửa đúng; không được diễn giải riêng bit này thành mất majority hay lỗi thứ hai cần reset.

**Sửa đầu ra không sửa nội dung RAM.** Firmware cần căn địa chỉ về đầu từ (`địa_chỉ_lỗi & ~3`), đọc dữ liệu corrected/voted rồi ghi lại bằng store bình thường để tái tạo check bits. Sau khi ghi sửa mới clear các cờ W1C và complete memory IRQ. Chỉ ghi sửa khi lần đọc trả dữ liệu tin cậy; majority uncorrectable đi theo đường bus/trap, không được coi payload là dữ liệu đã sửa. Chưa bổ sung bộ scrub tự động cho DTCM. Reset hoạt động giữ cả dữ liệu lẫn check RAM. Firmware/loader phải khởi tạo đầy đủ bốn byte của mỗi từ sẽ được đọc bằng ghi bình thường, kể cả trước một lệnh load byte/halfword, vì decoder kiểm tra cả từ 32 bit; việc testbench zero cả data/parity không phải cơ chế khởi tạo phần cứng.

## Tương thích tiêm lỗi

Trong profile `TMRO_BOARD_FI`, cổng FI đã quiesce dùng `ecc_raw` khi bộ tiêm DTCM đang busy:

- Đọc raw trả dữ liệu vật lý, không trả dữ liệu đã ECC sửa.
- Mutation ghi dữ liệu và **giữ nguyên check bits**, tạo lỗi thực sự đối với decoder.
- Trở lại truy cập bình thường thì ECC hoạt động trở lại trước voting.

Cổng MSS hiện tiêm vào data bits. Testbench riêng tiêm cả data/check bits; chưa có giao diện MSS tiêm tùy ý mọi bit của codeword.

## Kiểm chứng và tái lập

Chạy từ `RISCV/polarfire_tmr/`, dùng cùng môi trường Questa/Libero đã cấu hình:

```bash
python scripts/run_lab_tests.py --top tb_dtcm_ecc --work build/ecc-unit
python scripts/run_lab_tests.py --top tb_dtcm_ecc_ctrl --work build/ecc-controller
python scripts/run_lab_tests.py --top tb_tcm_ecc_lab --work build/ecc-tmr-lab
python scripts/run_questa.py --work build/ecc-regression \
  --images ../e203_tmr/e203_tmr/build/tmro-v1/images --groups all \
  --only 'rv32ui-p-l*,rv32ui-p-sb,rv32ui-p-sh,rv32ui-p-sw,mem-dtcm-*,mem-core-rf-c0-dtcm-*,mem-nofault,f2-control-clean,f2-control-rf-single,f2-rf-double-gap8,ecc-dtcm-*'
python scripts/run_questa.py --core single --groups isa \
  --work build/ecc-single --images ../e203_tmr/e203_tmr/build/tmro-v1/images \
  --only 'rv32ui-p-lb,rv32ui-p-lbu,rv32ui-p-lh,rv32ui-p-lhu,rv32ui-p-lw,rv32ui-p-sb,rv32ui-p-sh,rv32ui-p-sw'
python scripts/run_questa.py --fpga-model --work build/ecc-fpga \
  --images ../e203_tmr/e203_tmr/build/tmro-v1/images \
  --only 'f2-control-rf-single,f2-rf-double-gap8'
python scripts/build_libero.py --top cpu --work build/ecc-cpu-synthesis
```

Mỗi `--work` phải là thư mục mới. Test tops unit/controller được liệt kê trong `filelist/dtcm_ecc_tb.f` của project canonical; runner cũng hỗ trợ tìm top trong `tb/` canonical.

- `tb_dtcm_ecc`: 256 giá trị byte × 4 lane × (13 lỗi đơn + 78 cặp lỗi kép), cùng byte masks, giữ địa chỉ và raw FI; **93.451 kiểm tra**.
- `tb_dtcm_ecc_ctrl`: corrected read, lỗi kép chỉ ở parity vẫn phải báo bus error, backpressure, masked store và giữ RAM qua reset.
- `tb_tcm_ecc_lab`: tiêm lỗi dữ liệu vật lý vào cả ba replica; ECC phục hồi dữ liệu ngay cả khi majority của dữ liệu raw sai; ghi lại dữ liệu xóa điều kiện lỗi ECC; lỗi kép ở parity vẫn tạo sự kiện có địa chỉ, và majority uncorrectable trả bus error.
- Hồi quy tích hợp: tải/lưu byte, halfword, word; lỗi DTCM từng replica; kết hợp lỗi RF/DTCM và phục hồi/fail-safe của workload điều khiển.

Kết quả mới được ghi riêng với các snapshot F-6/F-7 trước ECC. Số tài nguyên và các tổng regression lịch sử trong paper không tự trở thành phép đo của cấu hình ECC mới. Các kết quả thực thi xem [báo cáo ECC](data/dtcm-ecc/validation.json).


### Phạm vi tổng hợp CPU

`build_libero.py --top cpu` dùng **block mode** vì các cổng ICB/APB của CPU là giao diện nội bộ. Không ánh xạ các bus này thành chân package. Với project CPU cũ, bật bằng `project_settings -block_mode TRUE` rồi tổng hợp lại; không chèn `set_option -disable_io_insertion` vào Additional Options vì Libero quản lý tùy chọn này. Cách dùng block flow được mô tả trong [tài liệu Microchip](https://onlinedocs.microchip.com/oxy/GUID-AFCB5DCC-964F-4BE7-AA46-C756FA87ED7B-en-US-22/GUID-FDAEB233-DEC2-417A-BE54-07259F52AB82.html).

## Kết quả kiểm chứng của bản ECC

| Phạm vi | Kết quả |
|---|---|
| Codeword, data/check-bit injection, masked stores và raw FI | PASS — 93.451 kiểm tra |
| DTCM controller: backpressure, bus error, ghi byte và reset | PASS |
| SoC lab: ECC trước voting, parity-only event, majority UE và ghi sửa | PASS |
| CPU TMR: load/store, FI DTCM/RF và control recovery/fail-safe | 21/21 PASS |
| CPU một core: load/store byte, halfword, word | 8/8 PASS |
| Profile RAM FPGA: control workload với lỗi đơn/kép | 2/2 PASS |
| Libero/Synplify: CPU TMR ở block mode | SYNTHESIS PASS |
| Audit netlist với checker ECC cập nhật | PASS — ba nhóm RAM, mỗi nhóm có 64 LSRAM dữ liệu và 20 LSRAM ECC |

Tổng cộng **31 ca tích hợp PASS**, ngoài ba testbench chuyên biệt. Netlist CPU dùng **252 RAM1K20**. Audit yêu cầu đủ 20 khối parity trong từng replica, không chỉ tăng ngưỡng tổng RAM để bỏ qua sai khác so với cấu hình trước ECC. Các hash nguồn/kết quả nằm trong [validation.json](data/dtcm-ecc/validation.json).

**Timing chưa đạt:** báo cáo synthesis CPU block với clock suy diễn yêu cầu 100 MHz có slack **−18,917 ns**, tần số ước lượng **20,9 MHz**. Đây là ước lượng trước định tuyến của khối CPU, không phải tần số đo trên kit và không xác lập khả năng chạy ở 50 MHz. Synthesis thành công không đồng nghĩa timing closure. Chưa tổng hợp lại toàn bộ MSS system với ECC, chưa place-and-route và chưa chạy trên board cho bản mở rộng này.
