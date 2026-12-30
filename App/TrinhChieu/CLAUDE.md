# App/TrinhChieu: ứng dụng macOS

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Gốc ứng dụng SwiftUI: cửa sổ chính, menu, hỏi trước khi thoát khi đang chiếu. Mỗi thư mục con có `CLAUDE.md` riêng; tra triệu chứng ở `docs/ban-do-ma.md`.

## Kiểu chính

`TrinhChieuApp`, `AppDelegate`, `AppLaunch`

## Tệp nguy hiểm

Không.

## Chữ giao diện hai thứ tiếng (TQ.1)

- Câu cố định: `Text("…")`, `Button("…")` tự đổi tiếng; chữ kiểu `String` bọc `String(localized: "…")`.
- Câu có chỗ điền: `UIText.s("Còn %@ phút", "\(minutes)")` (khoá là mẫu tiếng Việt, mọi chỗ điền là `%@`, bản dịch đổi thứ tự bằng `%1$@`). Không viết `"Còn \(minutes) phút"` thẳng: Xcode không rút được câu kiểu `String`.
- Giữ tiếng Việt có chủ ý (Phuoc chọn 2026-12-24): chữ lên LED, màn nhắc và trang hội chúng (`CoreModel/Show`, tên đoạn `GroupLabel`, nhãn đếm ngược, Trang chờ phòng phụ), thư mục, chữ so khớp với dữ liệu, mã băm từ tên (mẫu chương trình dựng sẵn băm từ tên Việt). Tên mặc định của dữ liệu mới thì theo ngôn ngữ giao diện.
- Target không phụ thuộc `CoreModel` có bộ tra riêng (`LightingUIText`, `AgentLinkUIText`, `SettingsTransferUIText`), App gắn ở `InterfaceLanguage.installCoreLookup`.
- Trang điều khiển từ xa: `RemoteAssets.localized` đặt `<html lang="en">`, `app.js` tra bảng `EN` của nó (`t("câu Việt")`).
- Thêm khoá: `scripts/ngon-ngu.py --import tệp.json` (`{"mẫu Việt": "English"}`).
- **Bắt buộc từ 28/12:** `check.sh` chạy `scripts/ngon-ngu.py --check --strict`, CI đỏ khi có câu tiếng Việt mới chưa có bản Anh, hay tệp có thêm câu `"…\(x)…"` tiếng Việt quá mốc (`scripts/ngon-ngu-moc-cho-dien.json`; dịch bớt thì `--update-baseline` hạ mốc). Chữ cố ý giữ tiếng Việt: thêm đường dẫn vào `scripts/ngon-ngu-giu-tieng-viet.txt` hay ghi `// giữ tiếng Việt: <lý do>` ngay trên dòng. Chữ có sẵn hai bản trong mã (bảng mã sự kiện) chọn theo `UIText.isEnglish`. Bài Hướng dẫn thiếu `<mã bài>.en.md` cũng đỏ.

## Test

`App/TrinhChieuTests/` (chỉ Mac).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AboutCommands.swift` | `AboutCommands`, `AboutPanel`: Mục "Giới thiệu TrinhChieu" trong menu ứng dụng: bảng Giới thiệu chuẩn của macOS, thêm logo và dòng "Sản phẩm của Mục vụ truyền thông Cơ Đốc Oneway" ở phần ghi công. |
| `TrinhChieuApp.swift` | `TrinhChieuApp`, `AppLaunch`, `AppDelegate`: tách chế độ lúc mở (màn chọn, chế độ đầy đủ, Chế độ máy con, TM.6); hỏi trước khi thoát khi đang chiếu, ghi thư viện và nhật ký buổi nhóm rồi mới thoát. |
| `UndoMenuCommands.swift` | `UndoMenuTarget`, `FocusedValues` (mở rộng), `UndoMenuCommands`, `UndoMenuTitle`, `UndoMenuAction`: Thay hai mục Hoàn tác, Làm lại mặc định của menu Sửa. |

<!-- /ban-do:tep -->
