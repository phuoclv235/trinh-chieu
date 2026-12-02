# trinh-chieu
Phần mềm trình chiếu cho buổi nhóm Hội Thánh trên macOS (tên mã TrinhChieu). Quy chuẩn làm việc: `CLAUDE.md`, `docs/huong-dan-chung.md`.

## Cài và cập nhật app trên Mac

- Bấm đúp **`Cập nhật TrinhChieu.command`** ở thư mục này (hoặc chạy `scripts/cai-app.sh`): lấy nhánh `main` mới nhất, dựng bản Release và cài vào `/Applications/TrinhChieu.app`. App đang mở sẽ tự đóng; thư viện và cài đặt giữ nguyên.
- Mở app bằng Spotlight (⌘Space, gõ TrinhChieu) hoặc Launchpad.
- Bản cài chỉ có những gì đã merge vào `main`. Việc đang làm dở trong repo không ảnh hưởng (bản dựng nằm riêng ở `~/TrinhChieuDo/ban-dung`).
