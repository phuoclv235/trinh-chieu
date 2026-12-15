# CorruptCorpus: kho tệp hỏng cho test

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký.

## Việc

Sinh tệp hỏng, cụt, sai định dạng có hạt giống cố định để test độ bền (TR.1).

## Kiểu chính

`CorruptCorpus`, `CorruptVariant`, `SyntheticHeaders`, `SeededRandom`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/CorruptCorpusTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CorpusBudget.swift` | `CorpusBudget`: Thời hạn và trần bộ nhớ khi chạy một biến thể qua bên được thử (TR.6 mục 2). |
| `CorruptCorpus.swift` | `CorruptVariant`, `CorruptCorpus`: Bộ tệp hỏng chuẩn (TR.6 PR 1, `plans/do-ben/TR.6-chiu-loi-tep-va-thiet-bi.md` mục 2). |
| `FileSystemOddities.swift` | `FileSystemOddity`, `CorruptCorpus` (mở rộng): Một đường dẫn "khó" trên hệ thống tệp: tên lạ, tên dài tối đa, liên kết vòng, thư mục mang tên tệp, tệp thiếu. |
| `SeededRandom.swift` | `SeededRandom`: SplitMix64: bộ sinh số có hạt giống, cho cùng dãy số trên mọi máy và mọi hệ điều hành. |
| `SyntheticHeaders.swift` | `SyntheticHeaders`, `Data` (mở rộng): Phần đầu tệp tự dựng cho các định dạng media và lưu trữ, để thử bộ đọc mà không phải commit tệp mẫu lớn. |

<!-- /ban-do:tep -->
