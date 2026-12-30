# Bộ dữ liệu thử chụp giao diện

Dùng khi chụp ảnh app thật để chấm theo `docs/tieu-chi-kiem-giao-dien.md` (bộ Thường, Khó, Trống). Chỉ chạy trên Mac.

```
scripts/du-lieu-thu.sh nap          # dựng thư viện thử vào ~/TrinhChieuThu/thu-vien, trỏ app sang đó
scripts/du-lieu-thu.sh trang-thai   # app đang mở thư viện nào
scripts/du-lieu-thu.sh go           # trả lại thư viện thật (thêm --xoa để xoá thư mục thử)
```

Thoát app trước khi `nap` hay `go`. Mặc định áp cho mã ứng dụng ở `App/Signing.xcconfig` (bản thử của Claude: `app.trinhchieu.TrinhChieu.thu`), đổi bằng `--bundle`. Kịch bản không đọc, không ghi thư viện thật: chỉ sao lưu khoá cài đặt `app.settings.v1` rồi đổi `libraryPath`, `go` trả đúng khoá đó. Nó từ chối khi thư mục thử trùng thư viện thật hay có tệp lạ.

Nội dung (dựng bằng `Packages/TrinhChieuCore/Tests/LibraryStoreTests/ScreenshotLibraryTests.swift`, nên luôn khớp định dạng tệp hiện tại; CI chạy test này mỗi lần đẩy):

| Bộ | Gồm |
| --- | --- |
| Thường | "Buổi nhóm Chúa Nhật": 9 mục, 5 bài hát 8 trang |
| Khó | Chương trình tên dài, 14 mục, tiêu đề phần và ghi chú dài; bài 9 đoạn với thứ tự hát 12 chip; bài 40 trang; thông báo tên dài; 30 media tên dài chia ba ngăn; danh sách phát tên dài 15 mục |
| Trống | "Chương trình trống", "Danh sách trống" (thư viện trống, chưa cắm màn: dùng `--thu-muc` tới một thư mục rỗng chưa có gì, hoặc chụp trước khi nạp) |

Media trong `media/` do Claude tạo bằng ffmpeg (màu trơn, sọc thử, tiếng sin), không bản quyền. Lời bài hát tự viết.
