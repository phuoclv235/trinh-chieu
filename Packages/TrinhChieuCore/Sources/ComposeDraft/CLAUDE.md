# ComposeDraft: công cụ compose-draft

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống.

## Việc

Chạy Trợ lý soạn trên một tệp văn bản từ dòng lệnh.

## Kiểu chính

`FixtureTransport`

## Tệp nguy hiểm

Không.

## Test

Chạy tay: `swift run --package-path Packages/TrinhChieuCore compose-draft lyrics <tệp.txt>`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `main.swift` | `FixtureTransport`: Trả lời ghi sẵn cho `--ai-fixture`: mọi yêu cầu nhận cùng một thân, mã 200. |

<!-- /ban-do:tep -->
