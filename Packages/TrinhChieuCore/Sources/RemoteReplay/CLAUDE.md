# RemoteReplay: công cụ `remote-replay`

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không.

## Việc

Phát lại một kịch bản lệnh JSONL qua `ControlWebRouter` với đồng hồ và nguồn ngẫu nhiên giả, in mỗi yêu cầu và sự kiện SSE (giai đoạn 5, X2). `scripts/check.sh` so với tệp mẫu; cách viết kịch bản ở đầu `main.swift` và `docs/giao-thuc-remote-web.md`.

## Kiểu chính

Không.

## Tệp nguy hiểm

Không.

## Test

Bước "Kịch bản remote web (remote-replay)" của `scripts/check.sh`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `main.swift` | `Clock`, `Counter`, `Performer`, `Step`: đọc kịch bản JSONL, gửi yêu cầu qua `ControlWebRouter`, in trả lời và sự kiện SSE, che mã thiết bị |

<!-- /ban-do:tep -->
