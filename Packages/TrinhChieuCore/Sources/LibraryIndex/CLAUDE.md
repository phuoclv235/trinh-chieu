# LibraryIndex: tìm kiếm thư viện

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `lib`.

## Việc

Chỉ mục SQLite FTS5 cho bài hát, bộ trình chiếu, media; tìm không dấu.

## Kiểu chính

`LibraryIndex`, `IndexEntry`, `SearchHit`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/LibraryIndexTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `IndexModels.swift` | `IndexKind`, `IndexEntry`, `SearchHit`: Loại mục trong chỉ mục tìm kiếm. |
| `LibraryIndex.swift` | `LibraryIndex`, `RowIDAllocator`, `Character` (mở rộng): Chỉ mục tìm kiếm toàn văn của thư viện (`.cache/index.sqlite`), dựng trên SQLite FTS5. |
| `RowLenient.swift` | `Row` (mở rộng) |
| `Semantic/LibraryIndex+SearchAny.swift` | `LibraryIndex` (mở rộng): `searchAny` tìm kiểu HOẶC theo từ gốc và từ mở rộng, chấm điểm lại theo trọng số (TA.5). |
| `Semantic/TopicLexicon.swift` | `TopicLexicon`: Bảng chủ đề (`Resources/topics.json`) mở rộng câu hỏi cho Tìm rộng, bỏ từ dừng (TA.5). |

<!-- /ban-do:tep -->
