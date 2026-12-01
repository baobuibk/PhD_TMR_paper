# Ước lượng công suất TMR và một core trên PolarFire SoC

Đây là **ước lượng SmartPower từ mô phỏng**, không phải số đo trên kit. Phép so sánh chỉ trả lời: nhân bản TMR tốn thêm bao nhiêu công suất so với bản một core trong cùng cấu hình bring-up. Nó không so kiến trúc dị thể với đồng nhất và không gồm MSS/Linux.

## Cấu hình

- Thiết bị MPFS095T-1FCSG325E, Libero 2026.1, cấu hình standalone `discovery_tmr_top`, clock hệ thống 12,5 MHz (chia từ 50 MHz). Cả hai bản đạt timing sau place-and-route.
- Bản một core dùng `TRIPLE_CASE`: một `e203_cpu`, không có bộ điều khiển phục hồi/HMR, một bộ TCM.
- Firmware `sw/discovery/boot_power.S`: tự kiểm tra, chép vòng lặp kiểu điều khiển PI (load/store DTCM, `mul`, ghi GPIO) vào ITCM rồi chạy liên tục. Cùng compiler (GCC 13.4.0).
- Hoạt động: netlist sau layout, mô phỏng Questa **không trễ** (không SDF), ghi VCD 400 µs sau khi workload chạy 50 µs. Cả hai bản PASS với cùng 49 lần LED2 đổi trạng thái.
- SmartPower: typical, 25 °C, `VDD` 1,0 V; 100% chân được gán hoạt động ở cả hai bản.

## Kết quả

| Công suất (mW) | Một core | TMR | Chênh | Tỷ lệ |
|---|---:|---:|---:|---:|
| Tổng | 98,51 | 130,31 | +31,80 | 1,32× |
| Tĩnh | 83,18 | 84,97 | +1,79 | 1,02× |
| Động | 15,33 | 45,34 | +30,01 | 2,96× |
| – Bộ nhớ | 13,15 | 39,45 | +26,30 | 3,00× |
| – Net | 1,10 | 3,74 | +2,64 | 3,39× |
| – Gate | 0,99 | 2,07 | +1,07 | 2,08× |
| – I/O | 0,08 | 0,08 | 0 | 1,00× |

| Tài nguyên sau P&R | Một core | TMR | Tỷ lệ |
|---|---:|---:|---:|
| 4LUT | 21.736 | 52.097 | 2,40× |
| DFF | 12.231 | 26.656 | 2,18× |
| uSRAM | 12 | 12 | 1,00× |
| LSRAM | 84 | 252 | 3,00× |

Đọc kết quả:

- Phần tăng công suất động chủ yếu đến từ bộ nhớ (26,3 trên 30,0 mW, khoảng 88%) vì có ba bản TCM.
- Tổng chỉ tăng 32% vì công suất tĩnh của thiết bị chiếm phần lớn ở tần số 12,5 MHz. Không nên dùng riêng con số 1,32× hoặc 2,96× mà không nêu phần còn lại.
- Báo cáo vectorless (tỷ lệ chuyển mạch mặc định) cho động 87,85 mW (một core) và 239,20 mW (TMR), cao hơn nhiều so với hoạt động mô phỏng. Không dùng làm kết quả.

## Giới hạn

- Mô phỏng không trễ nên không có công suất glitch do trễ thật.
- Một workload, một cửa sổ 400 µs, một điểm hoạt động; không có worst-case, nhiệt độ cao hay fault/recovery.
- Mô hình RAM của hãng phát cảnh báo `Illegal address` rất nhiều trong lúc boot. Bản một core: toàn bộ xảy ra trước khi workload chạy. Bản TMR: cảnh báo được đếm nhưng không lưu, nên chưa kiểm tra thời điểm.
- SmartPower chỉ ước lượng phần FPGA của thiết kế này; không gồm MSS, DDR hay phần còn lại của board.

## Chạy lại

Từ `RISCV/polarfire_tmr/`, với `LIBERO_HOME` đã đặt và `<prefix>` là tiền tố compiler RISC-V:

```bash
for s in prepare simulate implement; do
  python3 scripts/build_discovery.py --work build/power-tmr --stage $s --firmware boot_power.S --prefix <prefix>
  python3 scripts/build_discovery.py --work build/power-single --stage $s --firmware boot_power.S --single --prefix <prefix>
done
for v in tmr single; do
  python3 scripts/estimate_power.py netlist --variant $v
  python3 scripts/estimate_power.py sim --variant $v      # vài giờ
  python3 scripts/estimate_power.py power --variant $v
done
python3 scripts/estimate_power.py report
```

Chạy tuần tự: license Synplify và Questa chỉ cho một phiên. Trên máy này mô phỏng netlist mất khoảng 1,4 giờ (một core) và 3,3 giờ (TMR).

Số liệu lần này được tạo bằng cùng các lệnh công cụ trên; bước `power` (cho cả hai) và `report` chạy qua `estimate_power.py`, còn xuất netlist và mô phỏng chạy bằng script tạm tương đương trước khi script này được viết.

Dữ liệu: [smartpower.json](data/power/smartpower.json).
