# App/ComposeAssistant: cửa sổ Trợ lý soạn

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `compose`.

## Việc

Cửa sổ Trợ lý soạn (TA.2): tab Lời bài hát và Chương trình, nối với lõi `ComposeAssistant`.

## Kiểu chính

`ComposeAssistantModel`, `PlanAssistantModel`, `ComposeAssistantWindow`

## Tệp nguy hiểm

Không.

## Test

Lõi ở `Packages/TrinhChieuCore/Tests/ComposeAssistantTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ComposeAssistantCommands.swift` | `ComposeAssistantCommands`, `ComposeAssistantOpenButton`, `ComposePlanOpenButton`: Mục menu "Bài hát mới từ văn bản…" (⌥⌘N): mở Trợ lý soạn cho một bài hát mới (TA.2). |
| `ComposeAssistantModel.swift` | `ComposeAssistantModel`, `AppEnvironment` (mở rộng): Trạng thái cửa sổ Trợ lý soạn (TA.2 PR 3, mẫu `design/compose-assistant.html`): chữ đang dán, tuỳ chọn, bản nháp theo luật, bản nháp đang hiện (theo luật, của AI, hoặc đã sửa tay) và lớp AI "Sắp song |
| `ComposeAssistantWindow.swift` | `ComposeAssistantWindow`, `ComposeTopBar`, `ComposeSourceColumn`, `SourceBox`, `ComposeDraftColumn`, `Notice`, ...: Cửa sổ Trợ lý soạn (TA.2 PR 3, mẫu đã duyệt `design/compose-assistant.html`): trái là lời gốc (hai ô Việt, Anh hoặc một ô lẫn), phải là bản nháp các trang vẽ như màn LED. |
| `ContentAssistantModel.swift` | `ContentAssistantModel`, `AppEnvironment` (mở rộng): Tab "Nội dung" của Trợ lý soạn (T1.26 mục 4.2b, nút "Trình bày bằng AI…" của ô Soạn nhanh): dán chữ thô (thông báo, dàn ý bài giảng), Hệ thống chia trang theo luật ngay |
| `PlanAssistantModel.swift` | `PlanAssistantModel`, `AppEnvironment` (mở rộng): Tab "Chương trình" của Trợ lý soạn (TA.2 mục 6 điểm 5): dán tin nhắn chương trình, Hệ thống dựng các mục và nối với thư viện, địa chỉ câu. |

<!-- /ban-do:tep -->
