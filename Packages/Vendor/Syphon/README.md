# Syphon (mã nguồn chép, TX.1 PR 3)

Phần máy chủ Metal của [Syphon-Framework](https://github.com/Syphon/Syphon-Framework), giấy phép BSD-3 (`License.txt`).
Phuoc duyệt đưa vào danh sách thư viện ngày 23/12/2026 (phương án A ở `plans/giai-doan-3/TX.1-chia-se-hinh-syphon-va-nen-trong-suot.md`).

- Commit ghim: `COMMIT`. Cập nhật: `scripts/cap-nhat-syphon.sh [commit]`, đọc `git diff`, dựng và test trên Mac.
- Chỉ lấy các tệp phần máy chủ Metal và phụ thuộc của nó (không có OpenGL, không có máy khách Metal). Không sửa tay
  tệp trong `Sources/Syphon/Syphon/`: mọi chỗ sửa nằm trong kịch bản.
- Hai chỗ sửa so với mã gốc:
  1. Mỗi tệp `.m`, `.c` nạp `Syphon_Prefix.h` ở dòng đầu (bản sao của `Syphon_Prefix.pch`, SwiftPM không có `.pch`).
  2. `SyphonMetalServer` dựng bộ vẽ Metal khi cần, không dựng ở `init`. Thư viện shader của Syphon không đi kèm khi
     liên kết tĩnh nên bản gốc trả `nil` ở `init`; TrinhChieu luôn gửi BGRA không lật nên đi đường chép (blit).
- Ứng dụng chỉ dùng `TCSyphonPublisherShim` (`Sources/Syphon/include/`): bắt mọi ngoại lệ Objective-C.
- Test: `swift test --package-path Packages/Vendor/Syphon` (chỉ Mac).
