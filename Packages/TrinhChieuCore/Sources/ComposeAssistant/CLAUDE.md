# ComposeAssistant: Trợ lý soạn, phần luật

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `compose`.

## Việc

Làm sạch văn bản dán, chia trang lời bài hát (kể cả song ngữ), dựng chương trình buổi nhóm từ văn bản; lớp "Sắp song ngữ bằng AI" gọi Claude Sonnet. Kết quả luôn là bản nháp.

## Kiểu chính

`LyricsComposer`, `LyricsDraft`, `PlanComposer`, `PlanDraft`, `TextCleaner`, `BilingualArranger`, `BilingualAssembler`, `SongCatalog`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/ComposeAssistantTests/`; chạy tay bằng `compose-draft`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `BilingualArranger.swift` | `BilingualArrangerConfiguration`, `ComposeAIUsage`, `BilingualArrangerError`, `BilingualArrangement`, `BilingualArranger`, `MessagesUsage`, ...: "Sắp song ngữ bằng AI" (TA.2 mục 8): gửi lời đã đánh số từng từ tới API Messages của Anthropic, nhận lại vị trí từ theo lược đồ JSON, kiểm bằng `BilingualAssembler` rồi dựng bản nháp mới từ chính các |
| `BilingualAssembler.swift` | `BilingualPlan`, `BilingualPlanProblem`, `BilingualAssembler`, `WordCursor`: Kiểm trả lời của AI và dựng bản nháp từ chính các từ gốc. |
| `BilingualPrompt.swift` | `BilingualPrompt`, `JSONValue`: Lời nhắc và thân yêu cầu của "Sắp song ngữ bằng AI" (TA.2 mục 8.2). |
| `BilingualSource.swift` | `BilingualSource`: Lời gửi cho lớp AI "Sắp song ngữ bằng AI" (TA.2 mục 8): các dòng lời đã làm sạch theo luật, mỗi dòng tách thành từ theo dấu cách. |
| `ComposeIssue.swift` | `ComposeLimits`, `ComposeIssue`: Một điều trợ lý soạn báo cho bạn: chỗ đã bỏ, đã ngắt, chưa chắc, chưa khớp. |
| `ComposeReport.swift` | `ComposeReport`: Bản nháp viết thành chữ ổn định, cho công cụ `compose-draft` và tệp mong đợi của test (TA.2 mục 4.6). |
| `ComposeWorkbench.swift` | `LyricsDraftPage`, `LyricsDraftPageGroup`, `LyricsDraft` (mở rộng), `ComposeSourceText`, `ComposeApply`, `ComposeDeadline`, ...: Một trang của bản nháp, sẵn để vẽ như màn LED: lời chính (Việt) trên, lời dịch (Anh) dưới. |
| `ContentComposer.swift` | `ContentComposeOptions`, `ContentDraft`, `ContentComposer`, `ContentPrompt`, `ContentPlan`, `ContentAssembler`, ...: Chia chữ thô (thông báo, dàn ý bài giảng) thành trang theo luật, tức thì, không gọi mạng (T1.26 mục 4.2b); "Trình bày bằng AI" qua `BilingualArranger.arrangeContent`, bộ kiểm giữ nguyên mọi con số. |
| `FoldedLine.swift` | `FoldedLine`: Một dòng chữ kèm bản viết thường và bản gộp dấu cùng độ dài (mỗi ký tự ứng một ký tự), để tìm từ khoá không dấu mà vẫn cắt được đúng chữ gốc. |
| `LyricsComposer.swift` | `LyricsComposer`, `PageUnit`, `PageCounter`, `Paginator`: Chia trang lời bài hát dán vào (TA.2 mục 4.4). |
| `LyricsDraft.swift` | `LyricsComposeOptions`, `LyricsDraft`: Bản nháp lời bài hát: các trang đã chia, chưa ghi vào thư viện. |
| `LyricsDraftBuilder.swift` | `LyricsDraftBuilder`, `RepeatedRun`: Các bước của `LyricsComposer.compose` (TA.2 mục 4.4). |
| `LyricsRules.swift` | `ChordRules`, `RepeatMarks`, `LabelReader`, `LineBreaker`: Hợp âm trong lời chép từ trang web (TA.2 mục 4.4 bước 2). |
| `PastedText+Clean.swift` | `CleanedText`, `PastedText` (mở rộng), `ComposeFormat`, `TextCleaner`: Văn bản dán đã làm sạch, từng dòng, kèm số dòng gốc. |
| `PlanComposer.swift` | `PlanComposer`, `PlanDraftBuilder`: Dựng chương trình buổi nhóm từ văn bản dán vào (TA.2 mục 4.5). |
| `PlanDraft.swift` | `PlanComposeOptions`, `PlanDraft`: Bản nháp chương trình: các dòng đã đọc, đã nối với thư viện và địa chỉ câu, chưa ghi vào đâu. |
| `PlanLineReader.swift` | `PlanLineReader`: Đọc một dòng của chương trình dán vào (TA.2 mục 4.5, các bước 1 đến 9). |
| `SongCatalog.swift` | `SongCatalog`: Danh mục bài hát trong bộ nhớ để nối chương trình (TA.2 mục 4.5). |

<!-- /ban-do:tep -->
