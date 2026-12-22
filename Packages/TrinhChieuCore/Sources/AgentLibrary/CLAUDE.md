# AgentLibrary: công cụ thư viện của Kết nối Claude

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (ứng dụng ghi `agent`).

## Việc

TY.1 PR 2: chạy các công cụ đọc và soạn trên `LibraryStore`: tìm thư viện, đọc bài hát, đọc Kinh Thánh (`BibleStore`), liệt kê và đọc chương trình, tạo chương trình, thêm, dời, gỡ mục (cả gói hay không gì), tạo bài mới từ lời dán (`LyricsComposer`, `ComposeApply`). Không xoá, không sửa bài đã có. Ứng dụng đặt `savePlan` để chương trình đang mở có `⌘Z` và nghe `onChange` để ghi hoàn tác (PR 3).

## Kiểu chính

`AgentLibraryTools`, `AgentLibraryLimits`

## Tệp nguy hiểm

Không (chỉ gọi `LibraryStore.save`, không đổi định dạng tệp).

## Test

`Packages/TrinhChieuCore/Tests/AgentLibraryTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AgentLibraryTools.swift` | `AgentLibraryTools`, `AgentLibraryLimits`: Phần công cụ của Kết nối Claude chạy trên thư viện (TY.1 PR 2): đọc, soạn chương trình, tạo bài hát, đọc Kinh Thánh. |

<!-- /ban-do:tep -->
