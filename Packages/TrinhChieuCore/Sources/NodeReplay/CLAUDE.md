# NodeReplay: công cụ `node-replay`

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không.

## Việc

Chạy một kịch bản máy con JSONL qua `NodeSimulation` (giai đoạn 2b, TM.4): một máy chủ thật trong bộ nhớ và nhiều `NodeClient`, đồng hồ, mạng và nguồn ngẫu nhiên giả. In mỗi sự kiện quan sát được kèm mốc giờ giả ra stdout, thống kê và bất biến bị vi phạm ra stderr; mã thoát 1 khi kịch bản hỏng (báo số dòng), 2 khi có bất biến bị vi phạm. Phần lõi nằm ở `NodeSync` để test gọi được; module này chỉ đọc tham số (`--seed`), đọc tệp và in. Cách viết kịch bản ở `NodeScript` (`Packages/TrinhChieuCore/Sources/NodeSync/NodeSimulationScript.swift`).

## Kiểu chính

Không.

## Tệp nguy hiểm

Không.

## Test

Bước "Kịch bản máy con (node-replay)" của `scripts/check.sh` so với `Packages/TrinhChieuCore/Tests/NodeSyncTests/Fixtures/kich-ban-mau.txt`; lõi được test ở `Packages/TrinhChieuCore/Tests/NodeSyncTests/NodeSimulationTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `main.swift` | đọc `--seed` và tệp kịch bản (hay stdin), chạy `NodeSimulation`, in dòng quan sát ra stdout, thống kê ra stderr |

<!-- /ban-do:tep -->
