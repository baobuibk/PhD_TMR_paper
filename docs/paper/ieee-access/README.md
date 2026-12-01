# Bản thảo theo định dạng IEEE Access

Bản này trình bày **PolarFire SoC dị thể**, gồm miền hard MSS Linux và miền điều khiển TMR. Đóng góp chính là kiến trúc TMR/PLIC/recovery/fail-safe; đóng góp bổ sung là nền tảng application-ready ở mức RTL/firmware, có ngoại vi và công cụ phần mềm để tích hợp ứng dụng thực tế. Nội dung chính ở [bản Markdown](../draft.md); source LaTeX và PDF được tạo từ cùng nội dung, giữ nguyên số liệu kiểm chứng RTL; tài nguyên FPGA trong paper dùng các kết quả PolarFire đã ghi nhận.

- [PDF hai cột IEEE Access](manuscript.pdf).
- [Gói source LaTeX độc lập](ieee-access-source.zip), gồm class/font chính thức và hình PDF vector.
- [Source LaTeX](manuscript.tex).
- [Thông tin tác giả cần điền](author-info.tex).
- [Manifest bản dựng và hash nguồn/hình/PDF](build-manifest.json).

## Cấu trúc bản thảo

Bản rút gọn theo bố cục của Mach và Kohútka (IEEE Access 2025): I Introduction, II Fault model, III State of the art, IV Proposed protection, V Physical properties, VI Fault tolerance assessment, VII Conclusion. Abstract một đoạn, 247 từ; bảy bảng; sáu hình; Acknowledgment; 33 tài liệu tham khảo theo thứ tự xuất hiện; Author Biographies. Bản đầy đủ trước khi rút gọn được giữ ở `../draft-full.md` (không dùng để dựng PDF).

Template được tải từ [trang chuẩn bị bài IEEE Access](https://ieeeaccess.ieee.org/authors/preparing-your-article/). [Hướng dẫn nộp bài](https://ieeeaccess.ieee.org/authors/submission-guidelines/) yêu cầu template hai cột và cả source lẫn PDF. [Nguồn và hash template](template/SOURCE.md) được ghi riêng; các class/font gốc được giữ nguyên.

## Thông tin còn chờ tác giả

Tên/thứ tự tác giả, cơ quan, email liên hệ và tiểu sử đang có placeholder rõ ràng. Chưa gán DOI, ngày xuất bản hay số volume; PDF được đánh dấu DRAFT. Không tạo thông tin tài trợ khi chưa có dữ liệu. Acknowledgment ghi rõ việc sử dụng OpenAI Codex để hỗ trợ soạn thảo, script và code trong quá trình phát triển, và Anthropic Claude để rút gọn và tổ chức lại bản thảo, theo hướng dẫn của IEEE Access.

## Dựng lại từ repository

Chạy từ thư mục archive chứa `mkdocs.yml`:

```bash
venv/bin/python -m pip install -r docs/paper/ieee-access/requirements.txt
venv/bin/python docs/paper/ieee-access/draw_figures.py
venv/bin/python docs/paper/ieee-access/draw_soc_system.py
venv/bin/python docs/paper/ieee-access/build_manuscript.py
venv/bin/python -m mkdocs build --strict
```

Cần TeX Live có `pdflatex`, `hyperref`, `tabularx`, `booktabs`, `placeins` và các package cơ bản. Các class, font và logo của template đã nằm trong `template/`; script đặt đường dẫn TeX cho chúng. CairoSVG chuyển SVG sang PDF vector. Source `.tex`, PDF và hình PDF là tài liệu xuất bản; log/aux và preview được giữ tại `RISCV/e203_tmr/e203_tmr/build/paper-ieee-access/`.

Sửa nội dung ở `docs/paper/draft.md`, sửa metadata tác giả ở `author-info.tex`, rồi dựng lại. Khi chốt tác giả, cập nhật cả khối tác giả trên Markdown. Template có một số cảnh báo hộp header/footer khi xuất trang; kiểm tra trực quan PDF và các cảnh báo nội dung khi thay đổi bố cục.

## Dựng gói LaTeX độc lập

Giải nén `ieee-access-source.zip`, sửa `author-info.tex` và chạy:

```bash
pdflatex manuscript.tex
pdflatex manuscript.tex
pdflatex manuscript.tex
```

Các hình đã là PDF vector và bibliography nằm trong source, nên gói này không cần Python, CairoSVG hoặc BibTeX để biên dịch. Để đồng bộ lại nội dung với MkDocs, dùng script trong repository.

Revision F-6 bổ sung kiến trúc MSS Linux điều khiển nạp ITCM, tiêm lỗi và verify, cùng sơ đồ reset/domain trong Hình 10. Mười một case RTL và 13 kiểm tra phần mềm được báo riêng, không cộng vào mẫu số V1. Boot Linux và phép đo trên kit vẫn chưa được xác nhận.

Revision F-7 bổ sung Hình 11, CSR/RAM injector và công cụ hard MSS, với evidence riêng. Chỉ protocol/mock/native checks được dùng cho hard MSS; chưa có kết quả silicon.

Bản cập nhật SoC đưa sơ đồ hai miền lên Hình 1, giữ chi tiết TMR làm trọng tâm và thêm bảng về mức độ sẵn sàng ứng dụng (nay là Bảng X). Application-ready mô tả khả năng tái sử dụng/tích hợp RTL và firmware; timing closure toàn board, boot Linux và ứng dụng thực tế trên kit chưa được xác nhận. Các số liệu thực nghiệm giữ nguyên nguồn và phạm vi đo.

Phần FPGA implementation tập trung vào PolarFire SoC MPFS095T-1FCSG325E và flow Libero/Synplify/Questa. Bảng V báo hai phạm vi synthesis F-6/F-7; không suy ra timing closure, Fmax hay overhead từ hai hàng khác revision/phạm vi. Các regression/cycle count được giữ như evidence RTL theo snapshot.

Revision Monte Carlo/Pareto bổ sung Section IV-F và V-E, Bảng VII và Hình 9. Campaign RF/CSR trên cùng TMR+ECC RTL dùng 32 draw ghép cặp cho ba policy (96 trial), sáu golden và khoảng tin cậy phân tầng. Kết quả adverse/latent được công bố; Pareto là tập không bị trội theo mẫu, không phải chứng nhận độ tin cậy nhiệm vụ. Xem [protocol và lệnh tái lập](../../monte-carlo-pareto-testing.md). Figure generator dùng matplotlib trong venv tài liệu.

F-8 bổ sung mailbox ứng dụng hai chiều, epoch/sequence/CRC, firmware RV32 và client RV64 Linux; Hình 12 mô tả đường message và reset. Bằng chứng RTL/software và synthesis riêng IPC được báo riêng; các mẫu số regression/Monte Carlo và tài nguyên F-6/F-7 không đổi. Xem [giao thức và triển khai](../../linux-tmr-ipc.md).

Bản cập nhật IPC đưa giao thức vào Section III-H, phương pháp kiểm chứng vào IV-G và kết quả vào V-F; Abstract, Introduction, contribution về tích hợp và Conclusion được đồng bộ. Hình 12 và phạm vi kiểm chứng được giữ; không đổi mẫu số hay số liệu của các campaign trước.

Bản cập nhật công suất thêm Bảng VI (Section IV-E, V-D): cặp bản một core/TMR standalone sau place-and-route, với tài nguyên và công suất **ước lượng** bằng SmartPower. Các bảng sau đó được đánh số lại. Xem [quy trình ước lượng](../../power-estimation.md).
