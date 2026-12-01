# Discovery Kit: bản chạy thử UART/LED

Kit trong [liên kết DigiKey đã cung cấp](https://www.digikey.vn/en/products/detail/microchip-technology/MPFS-DISCO-KIT/22194301)
là **MPFS-DISCO-KIT**, dùng MPFS095T-1FCSG325E, đúng part đang xây dựng. Liên kết
bán hàng không xác nhận revision PCB của một kit cụ thể. Profile này dựa trên
[schematic Rev2 do Microchip công bố](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/BoardDesignFiles/PolarFire_SoC_Discovery_Kit_Schematics.zip)
và [User Guide DS50003630E](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.pdf).

Đây là bản bring-up độc lập cho CPU TMR và SoC F-5: chạy firmware từ ROM logic,
kiểm tra CSR/RAM/DMA/PLIC rồi báo kết quả qua UART USB và LED. Không cần MSS,
Linux, DDR, external QSPI hoặc loader nạp ITCM để bắt đầu chạy. Nó không thay
thế bản MSS Linux dùng cho campaign tiêm lỗi và thu thập dữ liệu.

```mermaid
flowchart LR
  OSC[Clock kit 50 MHz, R18] --> DIV[Chia clock trong board wrapper]
  DIV -->|12,5 MHz| SOC[CPU TMR / DTCM / DMA / PLIC]
  DIV -->|50 MHz chia 1526| AON[AON / PMU / RTC]
  ROM[ROM firmware tại 0x1000] --> SOC
  INIT[INIT monitor và đồng bộ reset] --> SOC
  SW[SW2] --> INIT
  SOC -->|UART0| USB[FTDI channel D / USB-C]
  SOC --> LED[LED1–LED7]
```

Profile chỉ dùng **Bank 0, 1,8 V**, không phụ thuộc lựa chọn điện áp Bank 1/J45.
Mã nguồn tại `RISCV/polarfire_tmr/rtl/discovery_tmr_top.sv`; bản đồ chân,
constraints và hash schematic tại `boards/discovery/`. Chỉ bản ROM trong
thư mục staging bị thay bằng firmware đã compile; RTL canonical và các kết quả
F-5 trước đó không bị sửa.

| Chức năng | Chân FPGA |
|---|---|
| Reference 50 MHz | R18 |
| SW2 reset active-low | U18 |
| RX của FPGA, nhận TXD của FTDI | W21 |
| TX của FPGA, gửi RXD của FTDI | Y21 |
| LED1–LED7 | T18, V17, U20, U21, AA18, V16, U15 |

LED8 nằm ở MSS Bank 2 nên không dùng trong profile này. Các ngoại vi SPI/I2C/PWM
và UART còn lại vẫn có trong SoC RTL nhưng không được đưa ra connector ở bản
chạy thử đầu tiên. Xem [SoC mã nguồn mở](tmr-open-soc.md) cho toàn bộ ABI.

## Chuẩn bị và chạy flow

Chạy từ `RISCV/polarfire_tmr/` với thư mục mới:

```bash
python3 scripts/build_discovery.py --work build/discovery-new \
  --prefix /home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
python3 scripts/build_discovery.py --work build/discovery-new --stage simulate
python3 scripts/build_discovery.py --work build/discovery-new --stage implement
```

Stage prepare tạo ROM từ `sw/discovery/boot.S`, linker bắt buộc firmware nằm
trong 4 KiB bắt đầu ở `0x1000`. Stage simulate chạy đúng firmware và clock
chậm thực tế, dùng model INIT của Libero; testbench giải mã chân TX UART và
kiểm tra LED sau power-up lẫn sau nút reset. Không preload RAM hoặc force bus
CPU. Heartbeat dài 0,5 giây không được chờ đủ trong test mô phỏng này.

`board.sdc` dùng chân clock ở biên RTL cho synthesis; `board_impl.sdc` dùng Q của divider đã map cho physical/timing. Cả hai giữ cùng waveform.

Stage implement yêu cầu mô phỏng PASS và source hash còn nguyên, rồi chạy
synthesis, place-and-route và timing. Script chỉ gọi helper export `.job` khi
tool báo timing đạt; không gọi PROGRAMDEVICE. Cần xem cả pin report, clock
report và timing coverage để xác nhận đầy đủ implementation. LF clock khoảng
32.765,4 Hz là clock chia dùng cho bring-up, không phải nguồn RTC chính xác.

**Build ngày 25-11-2026** (`build/discovery-k31-02/`, RTL hiện tại): mô phỏng boot PASS, timing multi-corner đạt, độ phủ constraint 100%; `.job` nằm ở `export2/programming/` ([hash](data/rtl-k31/kit-builds.json)), chưa nạp lên kit. Để đạt timing:

- `soc_reset_n` được chốt qua một flip-flop trong wrapper board.
- `board_impl.sdc` thêm hai false path: reset ngoài này tới chân clear bất đồng bộ của các synchronizer reset trong SoC, và chân D tầng đầu của synchronizer lấy mẫu LF clock trong timer PWM.
- Libero 2026.1 trả trạng thái `Tool successfully run` khi timing đạt; script giờ kiểm tra thêm file đánh dấu multi-corner (`met`) và độ phủ 100%.
- Trình sinh bitstream 32-bit cần `--legacy-runtime` (runtime i386) khi export trên server Debian này.

## Quan sát trên kit

Sau khi có file `.job` được xuất thành công, chuyển file sang PC nối kit,
dùng FlashPro Express với onboard FlashPro5 qua USB-C J4 theo Appendix A của
User Guide. Kiểm tra pinout/profile phù hợp trước khi thực hiện PROGRAM.

Mở UART **channel D**, cấu hình **115200, 8N1, không flow control**; không mặc
định một số COM hoặc `/dev/ttyUSB` cố định. Nếu mở terminal sau khi boot, nhấn
SW2 để in lại banner. Baud thực từ divider là khoảng 114.679, sai lệch −0,45%.

Firmware mong đợi:

- `TMR-DISCO PASS` rồi CR/LF khi CSR/RAM, 16 word DMA và PLIC16 đúng.
- LED1/LED2 sáng; LED3 đổi trạng thái theo heartbeat khoảng 0,5 giây.
- Lỗi self-test: `TMR-DISCO FAIL` và LED7 sáng nếu UART còn hoạt động.
- Fail-safe của supervisor là đường khác: giữ LED ở mức an toàn và TX idle.

Server hiện không thấy kit/FlashPro qua USB. Mô phỏng hoặc xuất được programming
job không phải bằng chứng đã nạp/chạy trên board. Số đo UART/LED, điện áp, công
suất và thử nghiệm lỗi vật lý cần ghi lại sau khi chạy trên kit thật.

## CPU nào chạy Linux trong hệ thống thử nghiệm?

Ba core TMR trong fabric thực thi cùng một chương trình bare-metal RV32IMC,
tạo thành một logical hart cho tác vụ điều khiển. Linux của platform thí nghiệm
chạy trên U54 hard IP thuộc MSS, dùng DDR và các ngoại vi của reference Linux.
U54 điều khiển lab qua FIC3/APB, đọc log và lưu filesystem để PC lấy qua SCP;
DUT vẫn chạy firmware điều khiển. Linux không được cài vào ba core TMR.

File bring-up UART/LED ở trang này là bước kiểm tra độc lập, không có platform
MSS Linux. Để thử toàn bộ campaign Linux + fault injection cần build và
implementation riêng của [bản tích hợp MSS](mss-fault-injection.md), với đúng
HSS/BSP/DTB cho cấu hình đó. Không dùng kết quả boot ROM/UART này để kết luận
Linux/MSS hoặc campaign trên board đã PASS.
