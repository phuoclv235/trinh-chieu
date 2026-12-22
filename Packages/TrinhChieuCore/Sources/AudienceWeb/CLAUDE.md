# AudienceWeb: trang hội chúng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `audience`.

## Việc

Phần không đụng mạng của trang hội chúng (TI.1): người dự mở bằng điện thoại để theo dõi lời bài hát, câu Kinh Thánh đang chiếu. Dựng trạng thái công khai từ trang đang lên (không bao giờ có ghi chú trang, chữ Màn hình nhắc, trang kế; tập dượt thì trống), phát qua `SSEFanout` có gộp 150 ms, bảng đường dưới `/live/`, trang ở `Resources/audience`. Giao thức: `docs/giao-thuc-trang-hoi-chung.md`. Hộp lời nhắn hội chúng (`AudienceInbox`, PR 2): chỉ ở bộ nhớ, chặn gửi dồn theo khoá người gửi băm, `POST /live/messages`. Tầng nối trên Mac: `App/TrinhChieu/Web/AudienceBridge.swift` (PR 3) qua `AudienceRouter.reply(to:peerAddress:)` (`AudienceWebService.swift`); khối Lời nhắn hội chúng ở màn Trực tiếp (PR 4, `App/TrinhChieu/Web/AudienceMessagesBlock.swift`); `RemoteConnection.OtherRoutes` mang `RemotePeer` nên khoá người gửi băm từ địa chỉ thật (`AudienceInbox.canonicalAddress` gộp dạng `::ffff:`, `%en0`). Trang theo mẫu M3: ba thẻ Đang chiếu, Chương trình, Lời nhắn ở điện thoại; mã buổi đọc từ `?c=` rồi xoá khỏi thanh địa chỉ.

## Kiểu chính

`AudienceState`, `AudienceSettings`, `AudienceInput`, `AudienceStateBuilder`, `AudienceHub`, `AudienceRouter`, `AudienceInbox`, `AudienceMessage`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/AudienceWebTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AudienceHub.swift` | `AudienceHub`: Phát ``AudienceState`` tới các điện thoại đang mở trang hội chúng (TI.1 mục 3.2) qua `SSEFanout`. |
| `AudienceInbox.swift` | `AudienceMessage`, `AudienceInbox`: Hộp lời nhắn hội chúng (TI.1 mục 4). |
| `AudienceRouter.swift` | `AudienceResponse`, `AudienceRouter`, `AudienceAssets`: Bảng đường cố định dưới `/live/` (TI.1 mục 3.2). |
| `AudienceState.swift` | `AudienceState`, `AudienceSettings`, `AudienceInput`, `AudienceStateBuilder`: Điều người dự được thấy trên trang hội chúng (TI.1 mục 3.1). |
| `AudienceWebService.swift` | `AudienceRouter` (mở rộng): `reply(to:peerAddress:)` trả `LocalWebReply` cho máy chủ web nội bộ (TI.1 PR 3): `/live/events` mở luồng SSE qua `AudienceHub`, đầy chỗ thì `503`. |

<!-- /ban-do:tep -->
