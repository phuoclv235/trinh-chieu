# SemanticSearch: tìm theo nghĩa

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `lib`.

## Việc

Tầng 2 của tìm theo nghĩa (TA.5 PR 2): giao thức bộ nhúng `TextEmbedding`, bộ nhúng băm tất định `HashingEmbedding` (test và dự phòng), kho vectơ `EmbeddingStore` trong `.cache/embeddings/<modelID>.tcvec` (lượng tử `Int8`, tìm vét cạn), trộn thứ hạng `RankFusion`. Target lá, chỉ `VietText`. `LibraryStore+SemanticSearch.swift` dựng kho (phần chênh, mẻ 64, dừng khi đang nhóm) và trộn với Tìm rộng. Bộ nhúng thật (`NLContextualEmbedding` hoặc API) cắm vào ở ứng dụng (PR 0, PR 3).

## Kiểu chính

`TextEmbedding`, `HashingEmbedding`, `EmbeddingStore`, `EmbeddingRecord`, `RankFusion`

## Tệp nguy hiểm

Không. Tệp `.tcvec` là bộ đệm, xoá đi dựng lại được.

## Test

`Packages/TrinhChieuCore/Tests/SemanticSearchTests/`, `Tests/LibraryStoreTests/SemanticStoreTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `EmbeddingStore.swift` | `EmbeddingRecord`, `EmbeddingStoreError`, `EmbeddingStore`, `ByteReader`: Kho vectơ trong bộ đệm `.cache/embeddings/<modelID>.tcvec` (TA.5 PR 2). |
| `TextEmbedding.swift` | `TextEmbedding`, `HashingEmbedding`, `VectorMath`, `RankFusion`: Bộ nhúng chữ thành vectơ cho tìm theo nghĩa (TA.5 PR 2). |

<!-- /ban-do:tep -->
