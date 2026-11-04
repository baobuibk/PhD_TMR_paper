# E203 TMR: Research Notes

Tài liệu này tập hợp phân tích thiết kế E203 TMR, đối chiếu với các công trình về TMR/lockstep RISC-V, hardening chọn lọc, fault injection và scrubbing, cùng bản thảo mở đầu cho một paper.

## Nội dung

- [Tổng quan tài liệu, điểm mạnh/yếu và lộ trình benchmark](literature-review.md)
- [Bản thảo paper: Introduction, Related Work, Design và khung đánh giá](paper/draft.md)
- [Danh mục tài liệu tham khảo](references.md)

## Phạm vi và quy ước

Đối tượng là thiết kế trong `RISCV/e203_tmr/e203_tmr/`; đặc tả thiết kế chính là `RISCV/e203_tmr/e203_tmr/doc/e203_tmr_spec.md`. Bài báo được soạn bằng tiếng Anh; ghi chú nghiên cứu bằng tiếng Việt. Các mục `[PLACEHOLDER: ...]` là dữ liệu hoặc diễn giải cần bổ sung sau khi hoàn tất benchmark. Chúng không phải kết quả đã đo.

Các kết quả fault injection ở RTL, mô phỏng FPGA và thử nghiệm chiếu xạ là những cấp bằng chứng khác nhau. Không suy rộng từ một cấp sang cấp khác nếu chưa có thí nghiệm tương ứng.
