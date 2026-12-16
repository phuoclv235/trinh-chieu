# CurtainKit: lõi Màn chắn

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `output`.

## Việc

Phần thuần của Màn chắn (TR.3, đặc tả `plans/do-ben/TR.3-man-chan-va-tu-mo-lai.md`): tiến trình riêng giữ khung cuối trên đầu ra khi Hệ thống sập hay khởi động lại. Giao thức tin JSON qua ổ cắm Unix, hai ngăn khung mỗi đầu ra trong vùng nhớ chung, nhịp chụp khung, chính sách mở lại Hệ thống.

## Kiểu chính

`CurtainMessage`, `CurtainLineDecoder`, `CurtainSlots`, `CurtainCapturePacer`, `CurtainRelaunchPolicy`, `CurtainNames`, `CurtainSharedMemory`, `CurtainSocket`, `CurtainOutputBuffer`

## Tệp nguy hiểm

`CurtainMessage.swift` (giao thức giữa hai tiến trình: đổi thì giữ đọc được tin của bản cũ).

## Test

`Packages/TrinhChieuCore/Tests/CurtainKitTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CurtainCapturePacer.swift` | `CurtainCapturePacer`: Nhịp chụp khung cho Màn chắn (TR.3 mục 1.3), gọi ở mỗi nhịp vẽ của một đầu ra. |
| `CurtainLineDecoder.swift` | `CurtainLineDecoder`: Tách luồng byte từ ổ cắm thành các tin. |
| `CurtainMessage.swift` | `CurtainProtocol`, `CurtainOutput`, `CurtainMessage`, `CurtainText`: Tin trao đổi qua ổ cắm Unix, mỗi tin một dòng JSON. |
| `CurtainNames.swift` | `CurtainNames`: Tên ổ cắm Unix và vùng nhớ chung của Màn chắn. |
| `CurtainOutputBuffer.swift` | `CurtainOutputBuffer`: Phía Hệ thống của một đầu ra: vùng nhớ chung hai ngăn và bộ chọn ngăn (TR.3 PR 2). |
| `CurtainRelaunchPolicy.swift` | `CurtainRelaunchPolicy`: Màn chắn quyết khi nào mở lại Hệ thống (TR.3 mục 1.5). |
| `CurtainSharedMemory.swift` | `CurtainSharedMemory`: Một vùng nhớ chung POSIX đã ánh xạ (TR.3 mục 1.2). |
| `CurtainSlots.swift` | `CurtainSlots`: Chọn ngăn để ghi khung (bên Hệ thống), hai ngăn cho mỗi đầu ra, không khoá, không đầu mục trong vùng nhớ. |
| `CurtainSocket.swift` | `CurtainSocket`: Ổ cắm Unix của Màn chắn (TR.3 mục 1.2) |

<!-- /ban-do:tep -->
