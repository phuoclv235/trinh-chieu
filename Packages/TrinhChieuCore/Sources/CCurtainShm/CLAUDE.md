# CCurtainShm: vùng nhớ chung của Màn chắn (C)

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `output` (gọi qua `CurtainSharedMemory` của `CurtainKit`).

## Việc

Ba hàm C bọc `shm_open`, `shm_unlink` (TR.3 PR 2): `shm_open` của macOS nhận số đối số thay đổi nên Swift không gọi thẳng được. Không dùng trực tiếp: đi qua `CurtainSharedMemory`.

## Kiểu chính

Không có (chỉ hàm C `tc_shm_create`, `tc_shm_open_readonly`, `tc_shm_unlink`).

## Tệp nguy hiểm

Không có.

## Test

`Packages/TrinhChieuCore/Tests/CurtainKitTests/CurtainTransportTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `curtain_shm.c` | `tc_shm_create`, `tc_shm_open_readonly`, `tc_shm_unlink`: bọc `shm_open` (quyền 0600, không ghi đè tên có sẵn), trả `-errno` khi lỗi. |
| `include/curtain_shm.h` | Khai báo ba hàm C cho Swift (`import CCurtainShm`). |

<!-- /ban-do:tep -->
