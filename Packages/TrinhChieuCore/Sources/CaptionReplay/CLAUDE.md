# CaptionReplay: công cụ caption-replay

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống (in ra stdout, stderr).

## Việc

Phát lại bản chép lời JSONL qua `CaptionSession` với đồng hồ giả để thử phiên dịch không cần micro.

## Kiểu chính

`StabilizerStats`, `ReplayClock`

## Tệp nguy hiểm

Không.

## Test

Chạy tay: `swift run --package-path Packages/TrinhChieuCore caption-replay --help`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `FollowCommand.swift` | `FollowCommand`: `caption-replay --follow <bộ trình chiếu.json> --transcript <bản chép.jsonl> --truth <mốc thật.json> [--sweep]` (TA.7 mục 3.2): chấm bộ dò theo lời hát trên một bản ghi buổi hát. |
| `StabilizerStats.swift` | `StabilizerStats`: Thống kê của bộ chốt sớm khi phát lại (`--stats`, TP.3b): trễ từ lúc một từ xuất hiện lần đầu trong bản nháp tới lúc cụm chứa nó được chốt, số cụm mỗi phút, số lần sửa, số địa chỉ Kinh Thánh bị lỡ so |
| `main.swift` | `Options`, `ReplayClock`, `TableTranslator`, `BibleDirectoryScripture`, `NoScripture`, `PromptMeter`, ...: Đồng hồ giả: chỉ tiến khi công cụ gọi `advance` |

<!-- /ban-do:tep -->
