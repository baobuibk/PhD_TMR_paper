# Thiết kế chi tiết hệ thống PolarFire SoC Linux–TMR

Trang này mô tả kiến trúc đã hiện thực trong repository trên **MPFS-DISCO-KIT / MPFS095T-1FCSG325E**, cập nhật sau khi bổ sung ECC DTCM và mailbox ứng dụng F-8. Mục tiêu là một SoC dị thể: miền hard CPU chạy Linux phục vụ xử lý và lưu trữ dữ liệu; miền CPU TMR trong fabric thực hiện điều khiển bare-metal và xử lý lỗi theo chính sách phần mềm.

Đây là mô tả thiết kế và bằng chứng hiện có, không phải xác nhận hệ thống đã chạy trên kit. RTL, công cụ Linux và các snapshot tổng hợp đã có; bản mới có ECC chưa hoàn tất triển khai vật lý toàn MSS system. [Bảng trạng thái kiểm chứng](#12-trang-thai-kiem-chung) phân biệt từng phạm vi.

## 1. Nền tảng và phân công xử lý

PolarFire SoC có MSS gồm một E51 và bốn U54; nền HSS dùng E51 cho dịch vụ khởi động, còn Linux chạy trên U54. Việc phân phối hart phụ thuộc HSS/BSP, không mặc định mọi U54 đều dành cho collector. [Tài liệu MSS/HSS của Microchip](https://github.com/polarfire-soc/polarfire-soc-documentation/blob/master/applications-and-demos/asymmetric-multiprocessing/amp.md).

Discovery Kit dùng MPFS095T-1FCSG325E, có DDR4, microSD và Ethernet để xây dựng nền Linux. Đây là tài nguyên nền board/reference; khả năng payload cụ thể phải được đo bằng ứng dụng. [Thông tin kit của Microchip](https://www.microchip.com/en-us/development-tool/mpfs-disco-kit).

| Miền | Bộ xử lý / tài nguyên | Trách nhiệm trong thiết kế |
|---|---|---|
| High-performance | Hard U54, Linux, DDR, SD, Ethernet | Xử lý ảnh/payload, lưu file, truyền dữ liệu, quản lý và thu thập thí nghiệm |
| Điều khiển TMR | Ba replica RV32IMC trong fabric, ITCM/DTCM cục bộ | Một luồng điều khiển, ISR quan trọng, đọc cảm biến và phát lệnh chấp hành |
| Lab | APB control, loader, injector, timestamp và FIFO | Nạp/chạy firmware, phát mutation có thời điểm xác định, giữ log qua reset vận hành |
| Giám sát an toàn | Supervisor và safe latch được bảo vệ | Phát hiện mất tin cậy của cặp còn lại, ép đầu ra an toàn và điều khiển reset/boot release |
| Host PC | Phân tích độc lập, SSH/SCP | Lấy campaign hoàn chỉnh, kiểm tra hash và đối chiếu kết quả |

Ba replica TMR tạo **một logical hart**, không phải ba CPU chạy ba tác vụ độc lập. Hard MSS không được tính vào ba replica và nằm ngoài miền bảo vệ TMR. Linux và CPU TMR chạy hai chương trình khác nhau; CPU TMR không boot Linux.

Việc dùng cấu hình FPGA không bay hơi nhằm giảm rủi ro upset ở configuration. Microchip mô tả configuration PolarFire có tính miễn nhiễm SEE nhờ công nghệ không bay hơi; điều này không bảo vệ mọi trạng thái SRAM, logic dùng chung hay phần mềm. Thiết kế không tiêm lỗi configuration và không nhận là đã được radiation-qualified. [Tài liệu configuration-cell của Microchip](https://onlinedocs.microchip.com/oxy/GUID-A4316BA3-FB6F-4E56-BB63-1CF8AC7EA371-en-US-1/GUID-C34B2DD5-6AB6-49B4-9202-C2DD3219CBDC.html).

## 2. Sơ đồ tổng thể và hierarchy RTL

![Hệ thống PolarFire với miền Linux MSS, miền lab và CPU TMR](img/polarfire-design/system.svg)

[Mở sơ đồ đầy đủ](img/polarfire-design/system.svg). Ranh giới trong hình là ranh giới chức năng/reset; chưa chứng minh cách ly vật lý hoặc thời gian giữa MSS và miền an toàn. GPIO của bản lab hiện được kích thích và quan sát nội bộ, chưa phải kết nối cảm biến/actuator ra connector.

```text
MPFS_DISCOVERY_KIT                      reference Linux của Microchip
├── MSS_WRAPPER_0                       hard MSS, DDR/SD/Ethernet của reference
├── CLOCKS_AND_RESETS_0
└── TMRO_APB_ROUTER                     router trên đường FIC3
    ├── M → FIC_3_PERIPHERALS_0         giữ ngoại vi reference
    └── L → TMRO_LAB                    tmro_mss_lab_component
        └── u_lab                      tmro_mss_lab_top
            ├── lab                    tmro_fi_lab: CDC, loader, FI và FIFO
            └── u_soc                  e203_soc_top: DUT điều khiển
                └── u_e203_subsys_top
                    └── u_e203_subsys_main
                        ├── u_e203_cpu_top
                        │   ├── u_e203_cpu       ba core, voter, shadow, recovery
                        │   └── gen_srams[0..2]  ITCM + DTCM/ECC riêng
                        ├── u_soc_bus           ICB fabric và DMA
                        ├── u_e203_subsys_plic / u_e203_subsys_clint
                        ├── u_e203_subsys_perips APB và pin-mux
                        └── u_safety_supervisor retained, ngoài main reset
```

Đây là hierarchy rút gọn theo chức năng; các tên trung gian bên trong `u_soc` xem trong RTL. `scripts/integrate_mss.tcl` chèn router/lab vào reference được pin tại commit `f09b6e0d545c69406dd1e3b4582c3827d6d79efd` của [Discovery reference design](https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design). Reference được giữ DDR, SD và Ethernet; dự án không viết lại MSS/Linux từ đầu.

## 3. Giao tiếp MSS–fabric

Đường điều khiển là **MSS → FIC3 APB → router → APB CDC → lab**. Router chọn lab tại `0x40010000–0x40010FFF` và IPC ứng dụng tại `0x40011000–0x40011FFF`; địa chỉ ngoài hai aperture chuyển sang ngoại vi reference. `tmro_apb_cdc` giữ command bundle và dùng request/acknowledge toggle để truyền qua clock domain; APB chờ đến khi có phản hồi.

Linux dùng driver `tmro_uio.c` và device-tree overlay `tmro-lab.dts`. Driver giữ clock FIC3 khi bind, cung cấp MMIO qua UIO và collector hiện **polling**. Trong SmartDesign hiện tại, pin `TMRO_LAB:irq` được đánh dấu unused, không nối vào MSS interrupt fabric. Không nhầm IRQ lab này với PLIC bên trong CPU TMR.

| Góc nhìn | Địa chỉ / dữ liệu |
|---|---|
| Linux MMIO lab | Base `0x40010000`, kích thước 4 KiB |
| Linux MMIO IPC | Base `0x40011000`, kích thước 4 KiB |
| CPU TMR IPC | Base `0x10012800`, endpoint sau majority voter |
| CPU TMR ITCM | `0x80000000–0x8000FFFF`, 64 KiB dữ liệu |
| CPU TMR DTCM | `0x90000000–0x9000FFFF`, 64 KiB dữ liệu |
| Loader ITCM | Thanh ghi address chứa byte offset `0x00000–0x0FFFF` |
| Loader DTCM | Address bit16 = 1, lower16 là offset; ví dụ `0x10100` là DTCM offset `0x100` |
| FI RAM | Domain chọn ITCM/DTCM; object address là offset `0..65532`, căn chỉnh 4 byte |

Địa chỉ CPU TMR không phải địa chỉ virtual Linux. Linux không truy cập trực tiếp `0x80000000` để coi đó là ITCM: collector phát giao dịch qua loader. Ghi loader broadcast đến ba bản sao, đọc loader đi qua majority voter. Probe của injector mới đọc riêng từng replica.

Đã có [mailbox ứng dụng hai chiều F-8](linux-tmr-ipc.md): hai queue 4 slot, frame 36 byte với payload tối đa 16 byte, epoch, sequence và CRC-32. Firmware TMR nhận lệnh và trả kết quả qua bus đã vote khi đang chạy; Linux dùng endpoint UIO riêng. RTL/firmware và khối IPC riêng đã được kiểm tra, nhưng chưa chạy trên kit. Shared-DDR ring, RPMsg/OpenAMP và streaming payload lớn vẫn chưa hiện thực. Linux vẫn là miền quản lý tin cậy; chưa có cách ly đầy đủ trước Linux bị lỗi hoặc xâm nhập.

![Mailbox ứng dụng Linux–TMR](img/polarfire-design/ipc.svg)

## 4. CPU TMR và bộ nhớ cục bộ

![Kiến trúc CPU TMR và các giao diện phục hồi](img/control-core/tmr-v1.svg)

Hình CPU thể hiện tổ chức core/recovery; phần ECC DTCM mới được mô tả riêng bên dưới. Các replica dùng profile RV32IMC, 32 GPR, machine-mode CSR và pipeline nông dẫn xuất E203. ITCM phục vụ fetch và truy cập loader; DTCM phục vụ dữ liệu/stack. Đây là lõi điều khiển không có nền MMU/cache để chạy Linux.

| Thuộc tính core điều khiển | Cấu hình hiện tại |
|---|---|
| ISA / ABI | RV32IMC với Zicsr/Zifencei cho toolchain; không bật A/F/D trong profile TMR-oriented |
| Luồng thực thi | Một logical hart trên ba replica, không SMP |
| Pipeline | IFU/EXU nông; load/store và mul/div có thể cần nhiều chu kỳ |
| Trạng thái integer | 32 GPR; x0 giữ bằng 0, không là target FI |
| Theo dõi lệnh dài | OITF hai entry trong profile V1 |
| Khôi phục | Kênh capture/restore GPR, CSR và resume PC; inventory restore 16 CSR slot |
| Bộ nhớ chương trình/dữ liệu | ITCM 64 KiB và DTCM 64 KiB mỗi replica; không dùng DDR của Linux như local RAM mặc định |

Pipeline nông phục vụ lõi điều khiển gọn; không có nghĩa mọi lệnh hoàn tất trong hai chu kỳ, hoặc đã chứng minh tiết kiệm công suất trên kit. Tần số và deadline phải dựa trên implementation/workload cụ thể.

Các giao diện execution-state/restore đưa GPR, CSR và resume PC qua ranh giới phục hồi rõ ràng. Dữ liệu được vote và lưu trong shadow được bảo vệ. Khi phục hồi, hệ thống drain các thao tác đang bay, đạt quiet point, đóng băng shadow, reset pipeline, restore trạng thái rồi tiếp tục tại PC đã lưu. Cập nhật shadow vẫn tiếp tục trong khoảng trì hoãn phục hồi và trong quá trình drain.

ITCM và DTCM có ba controller/RAM riêng. Lệnh ghi bình thường được phát tới các bản sao; dữ liệu và phản hồi đọc được vote. ITCM hiện có bộ quét nền **chỉ đọc** để phát hiện sai khác, chưa tự ghi sửa. Việc reset pipeline không mặc nhiên khôi phục nội dung RAM. Chi tiết core tại [kiến trúc baseline/TMR](control-core-architecture.md).

### DTCM ECC trước voting

![Đường dữ liệu DTCM với ECC riêng từng replica rồi voting](img/polarfire-design/dtcm-ecc.svg)

[Mở sơ đồ ECC đầy đủ](img/polarfire-design/dtcm-ecc.svg).

Mỗi byte dùng SECDED extended Hamming `(13,8)`: sửa một bit và phát hiện hai bit trong codeword 13 bit. Một từ 32 bit có bốn codeword, tổng **32 bit dữ liệu + 20 bit kiểm tra** mỗi replica. Cách này giữ byte/halfword write mask mà không thêm chuỗi đọc–sửa–ghi cho mỗi store.

Dữ liệu được ECC sửa trước khi đi vào controller/voter. Lỗi không sửa được gắn với phản hồi đọc tương ứng; majority error đi theo đường bus/trap. Các sự kiện ECC cũng được tổng hợp vào trạng thái/IRQ bộ nhớ hiện có. `DTCM_MULTI` có thể chỉ ra nhiều replica cùng báo corrected, không tự chứng minh dữ liệu majority sai hoặc phải reset.

ECC sửa **đầu ra đọc**, chưa có DTCM scrub tự động. Firmware cần đọc dữ liệu tin cậy tại địa chỉ căn chỉnh word rồi ghi lại, sau đó mới clear W1C/complete IRQ. Loader/firmware phải khởi tạo đủ bốn byte của mỗi từ trước lần đọc đầu, kể cả load byte, vì decoder kiểm tra cả từ. Dữ liệu/check bits không bị xóa bởi reset vận hành. [Thiết kế và kiểm chứng DTCM ECC](dtcm-ecc.md).

## 5. Phục hồi theo mức ưu tiên PLIC

PLIC của CPU TMR phân xử giữa recovery và các interrupt ứng dụng. Recovery dùng ID 15; IRQ bộ nhớ dùng ID 14. Firmware đặt mức ưu tiên/enable/threshold để lựa chọn nguồn nào được claim trước. Một nguồn ứng dụng được đặt ưu tiên cao hơn recovery có thể được phục vụ trước khi phần cứng bắt đầu restoration.

Luồng lỗi có thể phục hồi:

1. Phát hiện một replica khác hai replica còn lại; voting vẫn cung cấp kết quả đúng theo fault model.
2. Tạo yêu cầu recovery; các critical interrupt được cấu hình cao hơn có thể được phục vụ trước.
3. Claim recovery ID 15 kích hoạt sequencer phần cứng; watchdog cung cấp đường fallback khi chờ claim quá lâu.
4. Drain, freeze shadow, reset/restore pipeline và chuyển tới resume PC.
5. Hoàn tất phục hồi, dọn yêu cầu đã lỗi thời và tiếp tục thực thi.

Việc có nhiều IRQ ưu tiên cao không tự tạo một scheduler RTOS hay bảo đảm schedulability. Deadline, thời gian ISR, mức ưu tiên và thời gian trì hoãn phục hồi vẫn cần phân tích cho ứng dụng. Các hiệu ứng MMIO đã được ngoại vi chấp nhận không bị rollback bởi restore CPU.

### Giữ lệnh GPIO trong restore thông thường

Restore do lỗi có thể sửa dùng reset riêng pipeline/core, không reset GPIO/peripheral bus. Vì vậy, khi không có ghi cập nhật khác, các thanh ghi output/direction GPIO giữ lệnh cuối đã được CPU vote chấp nhận theo fault model một replica lỗi. Trường hợp này không ép GPIO về `SAFE_GPIO*_VALUE` và không cần boot ACK. Với PWM/UART qua IOF, waveform có thể tiếp tục chạy theo ngoại vi; giữ lệnh không có nghĩa đóng băng mọi mức chân.

Các khoảng restoration đã đo trong snapshot benchmark là 40–45 chu kỳ. Thời gian giữ lệnh tổng còn phụ thuộc deferral/drain và clock thực tế; phải so với chu kỳ cập nhật, deadline và giới hạn giữ lệnh của actuator cụ thể. Chưa có phép đo actuator thật để kết luận thời gian này luôn không đáng kể.

Chặn transaction mới và giữ chân qua reset là hai chức năng khác nhau. `safety_isolate` hiện do supervisor tạo; operational reset còn reset các thanh ghi GPIO. Muốn bỏ override safe/boot ACK nhưng vẫn giữ lệnh cuối qua reset toàn DUT, cần bổ sung state ngõ ra ngoài reset đó và điều kiện cập nhật/nhả chặn phù hợp; đây chưa phải hành vi RTL hiện tại.

## 6. Lỗi tiếp theo và đường fail-safe

Supervisor theo dõi disagreement đã được qualify và ghi nhận replica nghi ngờ. Nếu cặp replica trước đó được tin cậy không còn đồng thuận, hoặc trạng thái sai khác trở nên mơ hồ theo detector hiện có, supervisor ưu tiên containment thay cho quyết định trì hoãn của phần mềm. Đây là phát hiện **mất đồng thuận quan sát được**, không phải bộ đếm phát hiện mọi upset vật lý thứ hai; lỗi chưa biểu hiện và lỗi common-mode có thể nằm ngoài khả năng phát hiện.

| Trạng thái | Hành động |
|---|---|
| `RUN` | Theo dõi các so sánh hợp lệ, ghi nhận suspect và theo dõi phục hồi |
| `ISOLATE` | Set safe latch, ép đầu ra GPIO/pin-mux về cấu hình an toàn, ngừng phát DMA mới |
| `RESET` | Giữ safe, yêu cầu reset miền vận hành DUT |
| `BOOT` | Nhả reset để firmware boot, tiếp tục giữ đầu ra safe; chờ boot acknowledgement cùng điều kiện khỏe |
| `LOCKED` | Giữ safe/reset khi boot timeout hoặc lỗi nghiêm trọng theo FSM; cần external reset |

Các giá trị mặc định của module là isolate 2 chu kỳ, reset 16 chu kỳ, settle 8 chu kỳ và boot timeout 65.536 chu kỳ; phải kiểm tra override ở cấu hình sử dụng trước khi đổi sang thời gian thực. Thời gian từ mutation tới safe còn bao gồm latency phát hiện/qualification, không bằng riêng `ISOLATE_CYCLES`.

Supervisor và safe latch có lưu trữ triplicated với majority feedback. Chúng nằm ngoài main operational reset để giữ trạng thái qua reboot. DMA ngừng **phát lệnh mới** khi safe; một write đã được bus nhận không thể thu hồi. Khi boot đủ điều kiện, safe mới được nhả. Cấu hình safe phải chọn theo mạch thật: UART idle, CS không chọn, I2C nhả open-drain, PWM/enable về mức phù hợp; mức điện tại connector chưa được đo trong chiến dịch hiện có.

Đường này reset miền DUT, **không reset toàn bộ chip/MSS/Linux**. Lab/FIFO tiếp tục ghi log. ECC uncorrectable hiện tạo phản hồi bus/trap và sự kiện bộ nhớ, chưa được thêm như một trigger riêng của retained supervisor. [Chi tiết supervisor](supervisor-hardening.md) và [fail-safe toàn SoC](fail-safe-testing.md).

## 7. Clock, reset và tính bền của dữ liệu

| Miền / reset | Thiết kế hiện tại |
|---|---|
| MSS/FIC3 | Clock/reset từ reference; Linux driver giữ clock FIC3, HSS/BSP phải cấu hình đúng trước MMIO |
| Clock HF DUT | Cổng `clk_50mhz`; tên cổng/nguồn 50 MHz không chứng minh timing đã đạt |
| Clock LF | Component chia HF theo 1.526, khoảng 32,765 kHz nếu HF thực là 50 MHz; không phải RTC chính xác |
| FIC3 → DUT | APB CDC toggle; timestamp lấy trong clock DUT |
| Fail-safe operational reset | Reset main DUT, giữ supervisor/safe latch, lab/FIFO và MSS; không xóa nội dung TCM |
| Lab command `DUT_RESET` | Reset ngoài vào DUT qua `lab_dut_reset_n`; khác reset main do supervisor, có thể reset cả AON/supervisor của DUT; lab/MSS vẫn tách biệt |
| Reset chung của lab/fabric | Xóa lab, FIFO và CDC; khác operational reset |
| Mất nguồn toàn board | Không bảo đảm sự kiện chưa drain/fsync còn tồn tại trong filesystem |

Profile FPGA dùng `FPGA_SOURCE` và `TMRO_BOARD_FI`; các hook được kiểm chứng với core/AON/RAM cùng nguồn clock và RF bằng flip-flop. Chưa suy rộng sang gated-clock ASIC hoặc latch RF. Clock/reset/control logic dùng chung vẫn là một phần ranh giới rủi ro.

## 8. Ngoại vi và DMA của miền điều khiển

Các ngoại vi dưới đây là RTL mã nguồn mở trong fabric, khác với ngoại vi hard MSS phục vụ Linux. UART/SPI/I2C/PWM/GPIO tái sử dụng từ E203; DMA `tmro_icb_dma.sv` là IP mới của dự án. Ngoại vi và DMA hiện là một bản dùng chung sau voter, không tự trở thành TMR.

| Khối | Base CPU TMR | PLIC ID |
|---|---|---|
| HMR / recovery / safety ABI | `0x10012000` | Recovery 15, memory 14 |
| GPIO-A / GPIO-B | `0x11000000` / `0x10040000` | Chung 16 |
| UART0 / 1 / 2 | `0x10013000` / `0x10023000` / `0x10033000` | 3 / 4 / 5 |
| QSPI boot | `0x10014000` | 6 |
| SPI1 / 2 | `0x10024000` / `0x10034000` | 7 / 8 |
| PWM, bốn timer / 16 channel | `0x10015000` | 9–12 |
| I2C0 / 1 | `0x10025000` / `0x10035000` | 13 / chung 16 |
| DMA | `0x10043000` | Chung 16 |
| CLINT / PLIC | `0x02000000` / `0x0C000000` | Timer/software interrupt và bộ phân xử |

ISR ID 16 phải kiểm tra mọi nguồn GPIO-A/B, I2C1 và DMA rồi clear nguồn/complete. Pin-mux dùng hai bank GPIO-A/B; wrapper fabric-only mở 20 chân mỗi bank, nhưng bản MSS lab chưa xuất tất cả ra pin top-level.

DMA một kênh truyền word 32 bit, một giao dịch đang chờ, có lựa chọn tăng/giữ địa chỉ và tối đa 16.384 word mỗi descriptor. Nó truy cập DTCM và các page ngoại vi được whitelist; không có scatter/gather, byte transfer hoặc pacing tự động theo FIFO. CPU được ưu tiên trước DMA ở PPI; loader được ưu tiên trước DMA tại cổng DTCM ngoài. Phải drain/abort DMA trước loader hoặc snapshot: `QUIET` xác nhận CPU dừng, chưa xác nhận mọi ngoại vi tự trị idle. [Memory map, IOF và API DMA](tmr-open-soc.md).

## 9. Lab: nạp firmware, tiêm lỗi và thu thập

### Giao diện điều khiển

Các offset dưới đây tương đối với Linux base `0x40010000`; không trộn với base HMR của CPU TMR.

| Offset | Chức năng |
|---|---|
| `0x00/04` | ID `0x54464931`, ABI `0x00010000` |
| `0x08/0C` | ARM/ABORT/CLEAR/DUT_RESET và status |
| `0x10–1C` | Count 0/1/2, trigger, timeout, sample period, trial ID |
| `0x20–38` | Hai descriptor replica/object, XOR mask và delay |
| `0x40–4C` | Tick diagnostic, FIFO count và dropped |
| `0x50–6C` | Ready/boot/monitor/PC, GPIO output và stimulus |
| `0x70/78` | Software IRQ yêu cầu công việc và capture enable |
| `0x80–9C`, `0xA0` | Head FIFO 8 word và POP |
| `0xB0–C0` | Loader address/data/command/status/result |
| `0xC4/C8` | HOLD/LAUNCH, QUIET và ENTRY PC |
| `0xCC` | Capabilities F-7 = `0xF`: baseline, loader watchdog, CSR FI, TCM FI |
| `0xD0/D4/D8` | Domain và object address của hai slot |

Collector kiểm tra ID/ABI/capabilities trước các lệnh ghi. Loader có watchdog 65.536 chu kỳ mặc định; timeout vào quarantine, không dùng lại response muộn và chặn launch/giao dịch tiếp theo cho tới reset lab/fabric. Watchdog này không cứu được APB khi FIC3 mất clock/reset.

### Đối tượng tiêm lỗi

| Domain | Đối tượng | Cơ chế / giới hạn |
|---|---|---|
| 0 | GPR x1–x31 | XOR tại storage từng replica, không tiêm x0; ACK chứa pre/post |
| 1 | CSR whitelist | Mutate storage sau cập nhật bình thường, kiểm tra mask; không phải lệnh CSR do Linux thực thi trên DUT |
| 2 | ITCM | HOLD/QUIET, drain, raw RMW/probe riêng replica; chọn lane 32 bit trong word 64 bit |
| 3 | DTCM | HOLD/QUIET, raw RMW/probe; bypass sửa đầu ra và giữ check bits ECC khi mutation |

Hai slot chạy tuần tự, cùng domain trong một ARM. Delay slot hai tính từ ACK slot trước cộng latency FSM, nên khoảng cách thực phải lấy từ timestamp ACK. Với RAM, mask=0 là probe, không được đếm như một upset. Tiêm RAM đang chạy không quiesce và tiêm check bits DTCM trực tiếp từ MSS chưa hiện thực; check-bit coverage hiện đến từ testbench.

Hard U54 nằm ngoài các hook fabric: có công cụ PC/OpenOCD halt–read–XOR–write–forced-read–resume cho GPR/CSR và công cụ Linux yêu cầu MSS L2 ECC injection qua debugfs BSP. Các backend này mới kiểm tra protocol/mock trên server, chưa có kết quả mutation silicon. MSS L2 ECC khác ECC DTCM của soft CPU. [ABI và giới hạn F-7](extended-fault-injection.md).

### Trình tự một campaign

1. Boot HSS/Linux của reference phù hợp, bind UIO và giữ FIC3 hoạt động.
2. Dừng/abort DMA khi cần; HOLD và chờ QUIET. Nạp binary RV32 bắt đầu `0x80000000`, tối đa 64 KiB, rồi đọc lại. Collector hiện không phải ELF loader; chuẩn bị dữ liệu/khởi tạo DTCM phù hợp ECC trước khi chạy.
3. Đặt ENTRY, LAUNCH và chờ boot counter mới cùng READY. Entry/started được giữ ngoài reset DUT để reboot lab vào ITCM đã nạp, thay vì QSPI chưa gắn trong wrapper.
4. Chọn baseline/count=0 hoặc FI/count=1/2; đặt trigger/mask/delay/timeout, ARM và yêu cầu critical IRQ của fixture.
5. Lab phát mutation theo clock DUT, ghi ACK và thay đổi monitor/GPIO/reset. Timestamp 64 bit là thời điểm DUT; thời điểm Linux đọc file không phải thời điểm fault.
6. Collector drain FIFO, lưu `events.bin`, chữ ký `memory.csv`, metadata, verifier result và manifest SHA-256. FIFO mặc định 256 record × 32 byte; overflow/dropped hoặc log không đầy đủ làm acquisition không hợp lệ.
7. Với lỗi đơn, kiểm tra kết quả điều khiển và restoration; với lỗi kép dẫn tới fail-safe, kiểm tra safe/reset/boot rồi kích **job mới**. Kết quả job mới không chứng minh job bị ngắt đã hoàn thành.
8. Kết thúc capture, drain và hoàn tất manifest trước khi PC dùng SCP lấy campaign. Không chép một campaign đang chạy để coi là kết quả hoàn chỉnh.

Mỗi record 32 byte little-endian gồm flags, tick-low/high, monitor, PC, GPIO-B và hai payload. ACK ghi pre/post; record thay đổi chỉ phản ánh quan sát đã lấy mẫu, không chứng minh mọi store actuator hay mức điện tại chân. Verifier tách `acquisition_valid` khỏi `dut_functional_pass`.

PC lấy dữ liệu qua Ethernet/RJ45 của kit; có thể dùng adapter USB–Ethernet ở phía PC. Thiết kế chưa có USB Ethernet gadget trên USB-C. USB-C phục vụ các chức năng nguồn/debug/UART theo board. [Hướng dẫn deploy và SCP](mss-fault-injection.md#chay-va-lay-du-lieu).

## 10. IP vendor, RTL mở và các biến thể top

| Thành phần | Nguồn / vai trò |
|---|---|
| MSS và kết nối DDR/SD/Ethernet | Hard IP và reference Microchip; giữ nền Linux |
| Clock/reset/init | Các component reference như PF_CCC, CORERESET_PF, PFSOC_INIT_MONITOR; cấu hình theo reference/BSP |
| Interconnect/cầu reference | CoreAPB3, AXI/AHB và các IP được reference sử dụng; không đồng nhất với bus của CPU TMR |
| TMR CPU, shadow, voter, supervisor, DTCM ECC | RTL dự án dùng chung từ `RISCV/e203_tmr/e203_tmr/rtl/` |
| UART/SPI/I2C/PWM/GPIO của DUT | RTL E203 mã nguồn mở; không cần thay bằng vendor IP cùng tên |
| DMA điều khiển | `tmro_icb_dma.sv`, IP dự án; không phải COREAXI4DMACONTROLLER của reference |
| Lab/router/CDC và công cụ Linux/host | `RISCV/polarfire_tmr/` |

`filelist/mss_ip_requirements.tsv` liệt kê tập download của reference, không phải danh sách IP tối thiểu đều được instantiate. Các mục MIV_RV32/MIV_ESS trong danh mục vendor không có nghĩa CPU TMR đã bị thay bằng Mi-V. TMR ở đây vẫn dùng lõi điều khiển của dự án.

| Top / flow | Mục đích |
|---|---|
| `MPFS_DISCOVERY_KIT` | Reference MSS Linux + router + lab + DUT; đích hệ thống dị thể |
| `tmro_mss_lab_top/component` | Ranh giới fabric/lab để mô phỏng và tích hợp SmartDesign |
| `polarfire_tmr_top` | SoC fabric-only, không có MSS/Linux |
| `discovery_tmr_top` | Bring-up ROM/UART/LED riêng, không thay thế MSS campaign |
| `e203_cpu_top` | Tổng hợp CPU dưới dạng block nội bộ; không ánh xạ bus ICB/APB thành chân package |

Bản bring-up độc lập có clock CPU chia xuống 12,5 MHz và pinout riêng; không áp pinout hay kết quả đó cho bản MSS lab. [Mapping kit và bring-up](discovery-kit-bringup.md).

## 11. Mã nguồn và cách xây dựng

| Chức năng | File / thư mục chính |
|---|---|
| Reference integration | `RISCV/polarfire_tmr/scripts/prepare_mss.py`, `scripts/integrate_mss.tcl` |
| APB router / CDC | `rtl/tmro_apb_router.sv`, `rtl/tmro_apb_cdc.sv` trong port PolarFire |
| Lab/FIFO/loader | `rtl/tmro_fi_lab.sv`, `rtl/tmro_mss_lab_top.sv`, `rtl/tmro_mss_lab_component.sv` |
| Core/TCM/recovery | Canonical `rtl/core/`, `rtl/redundancy_cell/e203_cpu_triple.sv`, `tcm_voter.sv` |
| ECC RAM | Canonical `rtl/core/e203_dtcm_ram.v`, `rtl/general/sirv_sim_ram.v` |
| Safety | Canonical `rtl/redundancy_cell/safety_supervisor.sv` và reset/pad integration trong subsystem |
| Driver / collection | `RISCV/polarfire_tmr/linux/` |
| Host verification | `RISCV/polarfire_tmr/host/` |
| Inventory / tests | Canonical `filelist/`, `sim/cases.txt`, `tb/`; port `filelist/`, `tb/` |

Chạy từ `RISCV/polarfire_tmr/`, chọn thư mục output mới:

```bash
# Mô phỏng SoC + loader/FI + ECC/voting, không cần board.
python scripts/run_lab_tests.py --top tb_tcm_ecc_lab --work build/design-ecc-lab

# Tổng hợp riêng block CPU TMR có ECC.
python scripts/build_libero.py --top cpu --work build/design-cpu

# Tích hợp toàn reference MSS đã checkout đúng commit; cần vault/IP tương thích.
python scripts/prepare_mss.py --reference /path/to/discovery-reference \
  --work build/design-mss --offline --generate --synthesize
```

Lệnh cuối là flow xây dựng **bản hiện tại**, không tái tạo tự động số liệu F-6 trước ECC. Đường reference/vault/runtime cần thay theo môi trường; hướng dẫn đầy đủ tại [cài đặt IP/mô phỏng](polarfire-install-simulation.md) và [Libero/Questa](polarfire-port.md). Các lệnh này không gọi PROGRAMDEVICE; board implementation cần PDC/SDC đúng bản tích hợp và kiểm chứng timing.

Hai sơ đồ mới được sinh lại bằng:

```bash
python scripts/draw_platform_architecture.py
```

## 12. Trạng thái kiểm chứng

| Snapshot / phạm vi | Bằng chứng | Điều chưa được suy ra |
|---|---|---|
| F-6, toàn Discovery reference + hard MSS + lab/DUT trước ECC | [Synthesis với IP vendor thật](data/mss-lab/linux-mss-system-synthesis.json): 69.293 LUT, 26.668 SLE, 215 RAM1K20, 153 RAM64x12 theo báo cáo snapshot | Không đại diện cho RTL ECC mới; không chứng minh Linux boot hoặc timing board |
| F-7, mở rộng CSR/TCM FI trước ECC | [Validation F-7](data/extended-fi/validation.json): RTL/tool/software theo các phạm vi ghi trong manifest | Không phải chiến dịch hard-MSS injection vật lý |
| Bản DTCM ECC mới | [Validation ECC](data/dtcm-ecc/validation.json): 93.451 kiểm tra codeword, 31 ca tích hợp, synthesis CPU block và audit ba nhóm RAM PASS | Chưa tổng hợp lại toàn MSS system với ECC, chưa board execution |
| Netlist CPU ECC | 252 RAM1K20; mỗi nhóm 64 khối dữ liệu ITCM/DTCM + 20 khối ECC | Không chứng minh cách ly placement hoặc radiation tolerance |
| Timing CPU ECC | Synthesis clock suy diễn yêu cầu 100 MHz: slack −18,917 ns, ước lượng 20,9 MHz | Timing chưa đạt; không xác nhận chạy 50 MHz hoặc tần số trên kit |

Bản tích hợp thực tế vẫn cần hoàn tất: full-MSS synthesis với ECC hiện tại, constraints và P&R/timing, HSS/kernel/DTB/UIO đúng board, kiểm chứng boot/campaign/SCP trên kit, mapping cảm biến/actuator và mức fail-safe điện thực tế. Deadline điều khiển, throughput xử lý ảnh, công suất và độ tin cậy bức xạ là các phép đánh giá riêng.

Các thành phần RTL/firmware hiện có tạo một reference system có thể phát triển ứng dụng; trạng thái này chưa đồng nghĩa một hệ thống flight-ready hoặc một bản programming image hoàn chỉnh đã kiểm chứng trên board.
