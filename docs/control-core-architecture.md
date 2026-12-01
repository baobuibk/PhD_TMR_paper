# TMR-oriented CPU V1: baseline và kiến trúc TMR

**Trạng thái: đã hiện thực RTL V1; kết quả kiểm thử và implementation được ghi riêng trong [báo cáo V1](tmro-v1-testing.md).** Module `tmro_ctrl_core` là lõi điều khiển dẫn xuất từ E203. V1 có profile RV32IMC, giao diện trạng thái/phục hồi đóng gói bằng SystemVerilog và lịch restore CSR rút gọn. Datapath và pipeline kế thừa E203; V2 bên dưới vẫn là đề xuất.

Mục tiêu là giảm logic và trạng thái không cần cho điều khiển, đồng thời làm rõ capture/quiesce/restore để giữ critical service, PLIC recovery và fail-safe. Phần pipeline và ISA kế thừa từ E203 phải được ghi rõ trong paper; đổi tên module hoặc tắt tính năng không tự tạo một kiến trúc độc lập.

Đọc cùng [kiến trúc RTL hiện tại](block-diagram.md), [supervisor F-2H đã kiểm chứng](supervisor-hardening.md) và [paper](paper/draft.md). Các kết quả PASS trên E203/F-2H chỉ là baseline tham chiếu, không tự động trở thành kết quả V1.

## 1. Phạm vi baseline và các phiên bản

Trong trang này, **baseline** là cấu hình một core, dùng để đo ISA, hiệu năng và chi phí trước khi nhân ba. Ba replica trong TMR thực hiện một logical hart; đây không phải ba hart SMP chạy ba chương trình độc lập.

| Phiên bản | Nội dung | Trạng thái |
|---|---|---|
| E203 tham chiếu | Cấu hình RV32IMAC của repository, các hook HMR đã sửa và hệ thống F-2H hiện tại | Đã có RTL; xem kết quả ở các trang kiểm thử |
| V1 baseline | Một `tmro_ctrl_core`: giữ pipeline nông, 32 GPR, C, M và OITF hai entry; loại A; chuẩn hóa CSR và recovery interface | Đã có RTL và regression riêng |
| V1 TMR | Ba bản V1 + qualified voting + shadow triplicated + PLIC recovery + retained F-2H supervisor | Đã tích hợp; kế thừa các cơ chế đã có |
| V2 experiments | OITF một entry hoặc blocking execution; Zmmul-only; các biến thể predictor/CSR/memory | Các thí nghiệm sau V1; không mặc định đã được chọn |

Mỗi thay đổi phải được đo riêng. Bỏ một khối khỏi source list không bảo đảm giảm diện tích nếu khối đó vốn không được instantiate hoặc đã được synthesis loại bỏ.

## 2. E203 tham chiếu: cấu trúc CPU một bản

![E203 tham chiếu: IFU, EXU, LSU, BIU và bộ nhớ](img/control-core/e203-reference.svg)

[Mở SVG đầy đủ](img/control-core/e203-reference.svg). Đây là sơ đồ chức năng dựa trên cấu hình và RTL đang có; các hook HMR thuộc bản E203 đã sửa trong repository. Vị trí dọc của các khối không biểu thị các tầng pipeline bổ sung.

| Khối | Chức năng và ràng buộc cần giữ |
|---|---|
| IFU / PC redirect | Reset vector, fetch, alignment lệnh C, branch/trap/mret và resume PC sau recovery |
| Lite BPU | Dự đoán tĩnh và xử lý JAL/JALR; không phải bảng BHT/BTB lớn |
| Decode / dispatch | Giải mã, chọn execution unit và kiểm tra dependency |
| RF | 32 GPR 32 bit; x0 cố định bằng 0 |
| ALU / AGU / branch | Số học, logic, dịch bit, so sánh, tính địa chỉ và kết quả nhánh |
| Shared MULDIV | Nhân/chia nhiều chu kỳ, dùng tài nguyên adder chung với ALU |
| OITF | Theo dõi đích ghi/PC của lệnh dài; hỗ trợ kiểm tra RAW/WAW; cấu hình hiện tại sâu hai entry |
| Write-back / commit / trap | Trọng tài kết quả ngắn/dài và tác động kiến trúc; không suy ra mọi kết quả đều ghi theo thứ tự lệnh |
| Machine CSR | Interrupt enable, trap state, scratch, counters và CSR đặc thù E203 |
| LSU / BIU | Một outstanding LSU access, routing địa chỉ, handshake và lỗi bus |
| ITCM / DTCM | Cấu hình tham chiếu 64 KiB mỗi vùng; ITCM phục vụ cả fetch và các truy cập data/loader cần thiết |

NICE đã tắt. FPU/cache/MMU không có trong cấu hình được rà. Macro ECC gốc `E203_CFG_HAS_ECC` vẫn không bật đường ECC stock E203. DTCM hiện có [SECDED theo từng byte](dtcm-ecc.md), hiện thực riêng trong RAM và kết hợp với triplication/voting; ITCM giữ cơ chế triplication/voting và quét nền.

## 3. V1 baseline: lõi điều khiển dẫn xuất từ E203

![Baseline V1 một core với recovery interface V1](img/control-core/baseline-v1.svg)

[Mở SVG đầy đủ](img/control-core/baseline-v1.svg). Khối màu tím là giao diện `recovery_i`, `voted_csr_i`, `observation_o` đã hiện thực. Baseline một core không có đảm bảo TMR; khi chạy bình thường, các đầu vào restore không được kích hoạt. Test controller có thể dùng giao diện này để kiểm tra chức năng capture/restore.

### 3.1. Profile đã hiện thực

| Hạng mục | Quyết định V1 | Điều kiện / tác động |
|---|---|---|
| ISA | `RV32IMC_Zicsr_Zifencei` | A bị loại; firmware được build lại không có A, test kiểm tra illegal instruction; chưa audit RTOS bất kỳ |
| Privilege / RF | Machine mode, 32 GPR | Giữ ABI `ilp32`, không chuyển sang RV32E trong V1 |
| Pipeline | Hai tầng chính IFU và EXU | Giữ sự tương thích ban đầu; không cam kết CPI hoặc WCET mới |
| MULDIV | Giữ M | Firmware PI hiện có dùng `mul`; divider chỉ được cắt sau profiling và đo thư viện software division |
| C-extension | Giữ | So sánh tổng chi phí decoder và ITCM triplicated trước khi cân nhắc bỏ C |
| OITF / LSU | Giữ hai entry / một outstanding access | Giảm rủi ro sửa dispatch, write-back và exception đồng thời |
| CSR | Giữ trap/interrupt/scratch và counters đang dùng | Đồng bộ core, shadow và firmware khi thay CSR |
| Debug | Profile development có debug; deployment có thể bỏ | Không chỉ tắt JTAG macro: cần xử lý DM, debug CSR, halt/step và ROM/RAM tương ứng |
| ICB / address map | Giữ các route boot, ITCM/DTCM, PLIC, CLINT và MMIO cần thiết | FIO hoặc route bỏ đi phải trả lỗi xác định; không làm request treo |
| Memory size | Đo theo image, stack, dữ liệu và dự phòng nhiệm vụ | Chưa chọn kích thước nhỏ hơn 64 KiB; không cắt theo một chương trình demo duy nhất |

Cấu hình compiler mục tiêu là `-march=rv32imc_zicsr_zifencei -mabi=ilp32`. Firmware V1 được build riêng với cấu hình này; không dùng lại kết quả ISA A của baseline. Các macro, decoder và `misa`/shadow phải cùng mô tả đúng profile; không được tắt khối mà vẫn báo hỗ trợ instruction tương ứng.

Các thành phần PLIC, CLINT, QSPI và ngoại vi nằm ngoài core. Việc chọn ngoại vi cho board là một quyết định SoC riêng. Đặc biệt, không bỏ đường QSPI boot hoặc TCM loader khi firmware và các test reboot vẫn phụ thuộc vào chúng.

### 3.2. Tối ưu CSR và restore schedule

Tách ba nhóm: trạng thái kiến trúc có thể thay đổi; hằng nhận dạng/profile; và các bit phản ánh nguồn interrupt bên ngoài. Chỉ checkpoint/restore những bit có ngữ nghĩa yêu cầu lưu trạng thái. Các hằng như `misa`, `mvendorid`, `marchid`, `mimpid`, `mhartid` có thể được sinh lại theo cấu hình, không cần chiếm các lượt ghi restore không có tác dụng.

Giữ định nghĩa chính xác cho `mstatus`, `mie`, `mtvec`, `mscratch`, `mepc`, `mcause`, địa chỉ lỗi và phần software-writable của các CSR khác. Giá trị pending từ nguồn ngoài không được ghi đè bằng một snapshot cũ một cách máy móc. Các CSR `0xbfe`/`0xbff` hiện được startup/counter tests sử dụng nên chưa thể xóa độc lập khỏi firmware.

`tmro_core_pkg::restore_address()` là inventory địa chỉ dùng chung cho sequencer: **16 slot thay cho 21**, bỏ lượt ghi vào `misa` và bốn CSR nhận dạng. Ba bank shadow chọn dữ liệu theo địa chỉ, thay vì nhân bản thứ tự slot. Decoder CSR và writable mask vẫn kế thừa E203; chưa có bộ sinh CSR tự động toàn diện.

RF vẫn restore 32 slot song song với CSR. Vì vậy giảm năm lượt ghi CSR **không đồng nghĩa giảm năm chu kỳ phục hồi toàn hệ thống**. Monitor độc lập kiểm tra 16 địa chỉ không trùng và đúng 16 strobe tại từng core khi CSR restore hoàn tất. Không suy ra giảm năm thanh ghi CSR: các giá trị nhận dạng trước đó vốn là hằng.

### 3.3. Giao diện trạng thái và recovery

Các hook RF/CSR, quiet/resume và restore được đóng gói trong `tmro_core_pkg.sv`. Ba port typed thay thế nhóm port HMR phẳng ở biên core; bus/debug/platform vẫn giữ hợp đồng cũ.

| Port / type thực tế | Hướng | Nội dung |
|---|---|---|
| `recovery_i: recovery_cmd_t` | Controller → core | Quiesce, select restore, RF write/address/data, CSR channel, resume và resume PC |
| `voted_csr_i: csr_channel_t` | Voter → core | CSR enable/read/write/address/data đã vote |
| `observation_o: observation_t` | Core → controller | RF write-back, CSR update/read data; trap EPC/cause/address/status, instret và mret; quiet và resume PC |
| Strobe trong `observation_o` | Core → monitor | `restore_rf_strobe`, `restore_csr_strobe`, `resume_strobe`; tín hiệu enable được lấy mẫu tại clock tương ứng |
| Command/response ICB | Hai chiều | Ready/valid/error và qualification bus giữ nguyên |

Các strobe **không phải ACK theo protocol ready/valid mới**. Controller hiện hữu vẫn quản lý cửa sổ restore, clock và completion. Trap là bundle cập nhật ngầm riêng, không bị thu gọn thành lệnh CSRRW. Testbench vẫn có đường hierarchy để chèn SEU vào storage thật; monitor contract quan sát giao diện mới.
V1 giữ các đường kết quả ngắn/dài của E203. Giao diện trên là các **kênh cập nhật trạng thái kiến trúc**, chưa phải tuyên bố có một retirement stream duy nhất theo thứ tự. Cần giữ đúng thứ tự cập nhật và bundle đồng thời, nhất là trap, load lỗi và CSR. Các hiệu ứng MMIO đã được ngoại vi chấp nhận không thể được undo bằng restore RF/CSR.

## 4. V1 TMR: ba replica và hệ thống recovery/fail-safe

![Kiến trúc V1 TMR chi tiết: voting, shadow, PLIC, bộ nhớ và fail-safe](img/control-core/tmr-v1.svg)

[Mở SVG đầy đủ](img/control-core/tmr-v1.svg). Đây là sơ đồ chức năng của V1 đã tích hợp; không phải ảnh placement FPGA. Các đường response/IRQ quay về khối common inputs để phát đồng bộ đến ba replica; restore data được broadcast nhưng handshake/quiet được quan sát theo từng replica và qualification của hệ thống.

Màu xanh lá biểu thị thực thi/trạng thái được nhân ba; tím biểu thị hợp đồng recovery; cam biểu thị đường safety. Màu không có nghĩa toàn bộ logic điều khiển đã được harden hoặc mọi khối đều là RTL mới.

### 4.1. Thực thi và ranh giới vote

Ba core chạy cùng chương trình với cùng logical hart ID. Mỗi core giữ ALU, RF, CSR, IFU và trạng thái LSU riêng; không chia sẻ một ALU hoặc MULDIV không được bảo vệ chỉ để tiết kiệm diện tích. IRQ, ready/response và reset phải đến các replica theo quy tắc đồng bộ đã xác minh để tránh tạo divergence giả.

Command được so sánh với valid/enable phù hợp và vote trước khi đi đến bộ nhớ hoặc MMIO. Sơ đồ gộp isolation vào đường command vote để thể hiện rằng mọi đường CPU còn hoạt động đều phải được kiểm soát; không chỉ nhánh APB. RTL thực tế có thể phân bố các gate ở các module khác nhau. So sánh address/data/control không hợp lệ trong chu kỳ idle có thể tạo lỗi giả và phải được tránh.

RF/CSR/trap updates được vote để cập nhật shadow triplicated. Giữ các đường ITCM/DTCM controller/RAM nhân ba và vote/resync response theo thiết kế hiện tại. Loader và scrubber phải qua arbitration đã định, không bypass cơ chế bảo vệ. ITCM content scrubbing và DTCM error observation trên truy cập có phạm vi khác nhau; không suy ra có background DTCM scrubber mới.

### 4.2. PLIC-coordinated recovery

Lỗi có thể phục hồi tạo HMR interrupt ID 15. Firmware cấu hình priority của nó so với critical interrupt, ví dụ GPIO ID 16. Khi policy và trạng thái interrupt cho phép, critical service được phục vụ trước trong khi majority vẫn cung cấp kết quả đúng. Claim ID 15 khởi động shadow restoration; watchdog là đường fallback nếu claim không đến. Retract/cleanup xóa yêu cầu recovery cũ sau các trường hợp hoàn tất hoặc hủy tương ứng.

Priority PLIC điều khiển arbitration, không tự tạo nested interrupt nếu MIE đang tắt. Các test phải tách thứ tự claim khi nhiều nguồn pending, lỗi khi handler đang chạy, watchdog và thay đổi policy giữa các chế độ hoạt động. Chưa coi mọi thay đổi priority giữa một handler là đã được xác minh.

Trình tự recovery hiện tại là drain → quiet/freeze → reset pipeline → restore RF/CSR → resume PC → đồng bộ trở lại. `quiescent` không chỉ là `OITF empty`; còn phải xét fetch, write-back, phép toán dài, giao dịch bộ nhớ và hiệu ứng đã được bus chấp nhận. Controller kế thừa có forced freeze tại ngưỡng drain timeout 255 và ghi `DRAIN_TMO`; điều này không tự chứng minh mọi giao dịch bus đều đã hoàn tất. Các ca in-flight được kiểm tra riêng, không suy rộng sang ngoại vi bất kỳ không trả lời.

### 4.3. Fail-safe và reset domains

Kế thừa F-2H: giữ suspect đầu tiên theo giả thiết lỗi đầu chỉ ảnh hưởng một replica, rồi giám sát cặp còn lại. Khi cặp đó mất đồng thuận ở các tín hiệu được quan sát, supervisor ưu tiên cao hơn policy recovery và đi vào fail-safe. Không đồng nhất mọi sự kiện lỗi vật lý thứ hai với một fatal có thể quan sát ngay; lỗi latent/common-mode có thể không hiện ra.

| Miền / đối tượng | Khi operational reset | Khi boot lại |
|---|---|---|
| Core, bus, PLIC, ngoại vi và debug nếu có | Được reset theo tích hợp F-2 hiện tại | Thực thi boot và khởi tạo lại |
| Supervisor F-2H | Được giữ; state lưu có TMR và safe latch | Giữ GPIO safe tới qualified ACK |
| AON chức năng | Được giữ theo thiết kế hiện tại | CDC/queue bus được flush và release có đồng bộ |
| ITCM/DTCM RAM | Reset không tự xóa nội dung | Dùng chính sách retained boot hoặc reload đã chọn |
| GPIO/pad override | Ép safe value và OE theo board | Vẫn safe trong BOOT; release sau ACK đúng khóa và đủ điều kiện healthy |
| QSPI | Inactive trong isolation/reset/lockout | Cho phép boot traffic trong BOOT |

Nếu mất đồng thuận: ISOLATE → RESET → BOOT. Firmware chỉ được release đầu ra qua ACK hợp lệ sau các kiểm tra boot và mẫu healthy cần thiết; boot timeout hoặc disagreement dẫn đến LOCKED. Task bị reset được coi là hủy/gián đoạn; task mới chạy đúng không chứng minh job trước reset đạt deadline.

Supervisor F-2H bảo vệ trạng thái lưu, nhưng majority gates, logic bước kế tiếp, clock/reset, PLIC, bus và pad mux vẫn có phần dùng chung. Thiết kế này không được gắn nhãn full TMR cho toàn SoC. Reset CPU/SoC hoặc reload ITCM cũng không sửa bit cấu hình LUT/routing FPGA; configuration scrubbing/reconfiguration là một lớp khác.

## 5. Các thí nghiệm V2 chưa chốt

| Biến thể | Lợi ích cần đo | Rủi ro / điều kiện |
|---|---|---|
| OITF hai → một entry | Ít state/tag/CAM hơn | Throughput, arbitration và thời gian quiet |
| Blocking execution thay long-result overlap | Đơn giản dependency/commit | Độ trễ IRQ khi load/store hoặc phép toán dài; cần thay dispatch/WB/exception đầy đủ |
| M → Zmmul | Giảm logic divider nếu có lợi trên FPGA | WCET/code size/năng lượng software division; đổi ISA và build firmware |
| Bỏ lite predictor | Ít đường điều khiển | Branch penalty; predictor hiện nhỏ nên lợi ích có thể thấp |
| RV32E | Ít RF và shadow bits | ABI, x16–x31, spill và interrupt context; không phải V1 |
| Bỏ C | Giảm fetch/alignment/decode | Code lớn hơn trong ba ITCM; phải sửa fetch và misa nhất quán |
| Giảm TCM | Giảm BRAM nếu qua được ngưỡng mapping | Stack, boot image, workload lớn nhất và dung lượng dự phòng |

V2 không mặc nhiên tốt hơn V1. Không công bố phần trăm giảm diện tích hay năng lượng khi chưa có implementation trên cùng FPGA, clock và workload.

## 6. Nguồn RTL và nghiệm thu

Các đường dẫn sau tính từ `RISCV/e203_tmr/e203_tmr/`:

| Nội dung tham chiếu | Source |
|---|---|
| Core V1 / contract / shared datapath | `rtl/core/tmro_ctrl_core.sv`, `tmro_core_pkg.sv`, `e203_core_body.vh` |
| Profile và tham số | `rtl/core/config.v`, `rtl/core/e203_defines.v` |
| IFU / prediction | `rtl/core/e203_ifu*.v` |
| Decode / ALU / MULDIV / OITF / commit | `rtl/core/e203_exu*.v` |
| LSU / BIU | `rtl/core/e203_lsu*.v`, `rtl/core/e203_biu.v` |
| Core TMR wrapper / vote | `rtl/redundancy_cell/e203_cpu_triple.sv`, `voter_logic.sv` |
| Shadow và restore | `rtl/redundancy_cell/shadow_reg.sv`, `e023_rf_shadow.sv`, `e203_csr_shadow.sv` |
| TCM | `rtl/redundancy_cell/tcm_voter.sv`, `tcm_scrubber.sv`, controller/RAM trong `rtl/core/` |
| PLIC / HMR / safety integration | `rtl/perips/sirv_plic_man.v`, `rtl/redundancy_cell/csr_triple_controller.sv`, `safety_supervisor.sv`, `rtl/subsys/e203_subsys_main.v` |

Default build chọn V1. `-profile e203` trong simulator thêm `TMRO_LEGACY_E203`, bật A và lịch CSR 21 slot để làm đối chứng. Hai top core dùng chung `e203_core_body.vh`, tránh hai bản execution logic bị lệch khi bảo trì; attribution E203 được giữ nguyên.

[Nghiệm thu V1](tmro-v1-testing.md) tách regression một core, TMR, đối chứng A, benchmark cùng binary và implementation cùng FPGA/clock. Các kết quả F-2H trước đó vẫn giữ snapshot và mẫu số riêng. Bản V1 chưa được đo power, chạy board hoặc chiếu xạ; không coi việc giảm feature là bằng chứng tiết kiệm năng lượng đã đo.
## 7. Tái tạo hình và build docs

Từ thư mục hardware project:

```bash
python scripts/sim/draw_control_core_architecture.py
```

Script tạo ba SVG dạng vector, có thể chỉnh sửa và phóng to, tại `docs/img/control-core/` của archive. Đây là công cụ vẽ tài liệu, không elaborate hoặc sửa RTL.

Từ thư mục archive có `mkdocs.yml`:

```bash
venv/bin/python -m mkdocs build --strict
```
