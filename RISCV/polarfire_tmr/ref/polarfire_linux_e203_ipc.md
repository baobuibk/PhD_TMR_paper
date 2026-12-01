# Giao tiếp giữa Linux (U54) và E203 trong fabric trên PolarFire SoC Discovery Kit

Tôi đề xuất dùng **bộ nhớ dùng chung trong LSRAM**, kèm một **khối mailbox có ngắt hai chiều**, và cho phép **Linux điều khiển reset/nạp firmware cho E203**. Hai bên gửi dữ liệu cho nhau qua hai ring buffer trong vùng nhớ chung. Mailbox chỉ làm nhiệm vụ "bấm chuông" báo cho bên kia biết có dữ liệu mới. Đây cũng là mô hình mà OpenAMP/RPMsg dùng, nên sau này bạn có thể nâng cấp lên đó mà không phải sửa phần cứng.

## 1. Kiến trúc tổng thể

```
        ┌──────────────────── MSS (PolarFire SoC) ─────────────────────┐
        │  E51 + 4×U54 (Linux)        PLIC ◄── MSS_INT_F2M[63:0]       │
        │        │                                  ▲                  │
        │   FIC0 (AXI4 master, 0x6000_0000)   FIC3 (APB, 0x4000_0000)  │
        └────────┼──────────────────────────────────┼──────┼───────────┘
                 │ AXI4 64-bit                      │      │ APB
   ══════════════╪══════════ FPGA fabric ═══════════╪══════╪═══════════
                 ▼                                  │      ▼
        ┌─────────────────┐                         │  ┌──────────────────┐
        │ CoreAXI4Interconnect (+ CDC nếu khác clk) │  │ Mailbox / Control│
        └──┬───────────┬──┘                         │  │  - DOORBELL L→E  │──irq──┐
           │           │                            └──│  - DOORBELL E→L  │       │
           ▼           ▼                               │  - E203_RESET    │       │
   ┌─────────────┐  ┌─────────────────┐                │  - STATUS        │       │
   │ Shared LSRAM│  │ AXI→ICB bridge  │                └────────▲─────────┘       │
   │ (dual-port) │  │ → ext2itcm/dtcm │ (nạp firmware)          │ ICB/APB         │
   └──────▲──────┘  └────────┬────────┘                         │                 ▼
          │ port B           ▼                         ┌────────┴─────────────────────┐
          └────────────── ICB ─────────────────────────│   E203 core (ITCM/DTCM)      │
                                                       │   PLIC/ECLIC ext irq ◄───────│
                                                       └──────────────────────────────┘
```

## 2. Phần cứng (Libero)

### a. Đường từ Linux xuống E203

- Dùng **FIC0 (AXI4 master)** để truy cập vùng nhớ chung và nạp firmware vì nó cho băng thông cao. Dải địa chỉ phía MSS là `0x6000_0000–0x7FFF_FFFF`.
- Dùng **FIC3 (APB)** cho các thanh ghi mailbox/control. Truy cập APB đơn giản và dễ làm timing. Dải địa chỉ là `0x4000_0000–0x5FFF_FFFF`.
- Nên cho FIC chạy ở clock riêng và E203 chạy ở clock thấp hơn, ví dụ 50–100 MHz để dễ đạt timing. Khi đó cần bật clock domain crossing (CDC) trong CoreAXI4Interconnect, hoặc chèn FIFO đồng bộ.

### b. Bus của E203

E203 dùng bus **ICB**, không phải AXI. Mã nguồn E203 có sẵn `sirv_gnrl_icb2axi` và các bridge ICB↔AHB/APB, bạn có thể dùng lại.

- Cổng **System Memory ICB** của E203 nối vào cổng B của LSRAM dùng chung.
- Cổng **Peripheral (PPI) ICB** nối vào khối mailbox.
- E203 có cổng slave **`ext2itcm` / `ext2dtcm`**. Nếu nối FIC0 vào cổng này qua một bridge AXI→ICB, Linux có thể ghi firmware thẳng vào ITCM của E203. Hãy kiểm tra cổng này trong phiên bản E203/hbirdv2 bạn dùng.

### c. Vùng nhớ chung

- Dùng **LSRAM dual-port**, ví dụ 64 KB. Port A nối lên AXI phía FIC0, port B nối xuống ICB phía E203.
- Tôi khuyên dùng LSRAM thay vì DDR, vì:
  - Linux coi vùng này là device memory, không bị cache, nên không phải lo cache coherency.
  - Độ trễ thấp và ổn định cho E203.
  - Không phải dựng thêm đường fabric→MSS master (FIC0/FIC1 slave) để E203 truy cập DDR.
- Chỉ nên dùng DDR khi cần buffer lớn, cỡ MB. Khi đó E203 phải làm master qua FIC slave, và Linux cần khai báo `reserved-memory` ở vùng DDR non-cached. Cũng nên đọc kỹ tài liệu MSS về coherency của các master trong fabric.

### d. Khối mailbox (tự viết, khá nhỏ)

| Offset | Thanh ghi      | Mô tả |
|--------|----------------|-------|
| 0x00   | `L2E_DOORBELL` | Linux ghi một giá trị → bật ngắt sang E203. E203 ghi 1 vào bit để xóa (W1C). |
| 0x04   | `L2E_MSG`      | Mã lệnh hoặc chỉ số (tùy chọn) |
| 0x08   | `E2L_DOORBELL` | E203 ghi → nối ra `MSS_INT_F2M[n]` → PLIC → Linux |
| 0x0C   | `E2L_MSG`      | Mã lệnh hoặc chỉ số (tùy chọn) |
| 0x10   | `CTRL`         | bit0: reset E203 (mặc định 1, tức đang giữ reset), bit1: boot select |
| 0x14   | `STATUS`       | heartbeat/ready do E203 cập nhật |

- Khối này có hai cổng: APB phía Linux và ICB/APB phía E203.
- Nên dùng **ngắt mức (level)** và giữ ngắt cho đến khi bên nhận xóa, để không bị mất ngắt.
- Microchip có IP **Mi-V IHC** (Inter-Hart Communication). IP này chủ yếu được thiết kế cho các hart trong MSS. Với E203 nằm ngoài MSS, tự viết mailbox như trên sẽ đơn giản và dễ debug hơn.

## 3. Giao thức dữ liệu

Trong LSRAM, tạo **hai ring buffer một chiều**, mỗi ring có đúng một bên ghi và một bên đọc:

```c
struct ring {
    volatile uint32_t head;   // chỉ producer ghi
    volatile uint32_t tail;   // chỉ consumer ghi
    uint32_t size;
    uint8_t  buf[RING_SZ];
};
// LSRAM: [0x0000] ring L2E  |  [0x8000] ring E2L
```

Thứ tự thao tác khi gửi:

1. Ghi payload vào buffer.
2. Chặn sắp xếp lại lệnh: `fence w,w` trên E203, `wmb()` trên Linux.
3. Cập nhật `head`.
4. Ghi doorbell.

Vì mỗi index chỉ có một bên ghi, cách này **không cần lệnh atomic** giữa hai miền.

## 4. Phần mềm Linux, theo 3 mức

### Mức 1 — UIO (nhanh nhất để chạy thử)

Khai báo mailbox và LSRAM trong device tree với `compatible = "generic-uio"`. Ứng dụng user-space `mmap()` hai vùng này và `read()` trên `/dev/uioX` để chờ ngắt.

```dts
e203_ipc: e203-ipc@40000000 {
    compatible = "generic-uio";
    reg = <0x0 0x40000000 0x0 0x1000>,   /* mailbox */
          <0x0 0x60000000 0x0 0x10000>;  /* LSRAM */
    interrupt-parent = <&plic>;
    interrupts = <N>;   /* tùy MSS_INT_F2M[n] bạn chọn trong Libero */
};
```

Kernel cần bật `uio_pdrv_genirq.of_id=generic-uio`.

### Mức 2 — Driver mailbox của kernel

Viết driver theo framework `mailbox` của Linux, rồi dựng char device hoặc netdev lên trên nếu cần.

### Mức 3 — remoteproc + RPMsg (hướng chuyên nghiệp)

- Driver remoteproc: nạp ELF firmware vào ITCM qua FIC0, rồi nhả reset qua `CTRL`.
- Kick/notify đi qua mailbox ở trên. Các virtio ring nằm trong LSRAM.
- Phía E203 chạy **RPMsg-Lite** hoặc OpenAMP bare-metal.
- Phía Linux dùng `/dev/rpmsg*` hoặc `rpmsg_char`.
- Mô hình này giống cách Microchip làm AMP giữa Linux và hart chạy RTOS trên PolarFire SoC, nên bạn có thể tham khảo mã của họ.

## 5. Phía E203

- Firmware chạy trong ITCM/DTCM. Nó bật ngắt ngoài nối từ `L2E_DOORBELL` trong PLIC/ECLIC (tùy phiên bản E203 hay hbirdv2).
- Trong ISR: đọc ring L2E, xử lý, ghi trả lời vào ring E2L, rồi ghi `E2L_DOORBELL`.
- Nên ghi heartbeat định kỳ vào `STATUS` để Linux biết E203 còn sống, và Linux có thể reset E203 khi treo.

## 6. Lộ trình triển khai

1. Bắt đầu bằng LSRAM trên FIC0 với Linux đọc/ghi qua `/dev/mem`, chưa cần E203.
2. Thêm E203 cùng mailbox, nạp firmware cứng vào ITCM bằng bitstream, rồi thử ping-pong qua UIO.
3. Cho Linux tự nạp firmware và điều khiển reset qua `CTRL`.
4. Nâng cấp lên remoteproc + RPMsg nếu cần giao tiếp kiểu message chuẩn.

---

> **Cần kiểm tra:** địa chỉ FIC, số ngắt `MSS_INT_F2M` và cấu hình FIC/clock ở trên là các giá trị thường gặp. Hãy đối chiếu với MSS Configurator của bạn và với tài liệu *PolarFire SoC MSS Technical Reference Manual*.
