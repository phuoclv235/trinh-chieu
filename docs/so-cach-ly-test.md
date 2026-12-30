# Sổ cách ly test

Test chập chờn (lúc xanh lúc đỏ) **không được** tắt hay bỏ qua lặng lẽ để CI xanh. Mỗi test bị cách ly phải ghi vào bảng dưới đây cùng lý do, người xử lý và hạn sửa. Test nằm trong sổ vẫn phải chạy, chỉ được đánh dấu không chặn (ví dụ `.disabled("Xem docs/so-cach-ly-test.md #n")` kèm mục tương ứng).

| # | Test | Từ ngày | Triệu chứng | Nguyên nhân nghi ngờ | Người xử lý | Hạn |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `MediaCleanupTests` ("2 000 bộ trình chiếu, 3 000 media: quét dưới ngưỡng", `MediaCleanupTests.swift:466`) | 30/12 (CI macOS trên 4dc4e1b, PR 643) | 1,55 giây, vượt ngưỡng 1,5 giây | Máy CI macOS của GitHub bận; Mac Studio `--full` cùng mã đạt. Chưa cách ly (vẫn chặn), không sửa ngưỡng; gặp lại thì chạy lặp và xét đo nhiều vòng lấy vòng tốt nhất như `replayOneHour` | Thread không viền | 06/01/2027 |

Quy tắc:

1. Chỉ cách ly khi đã chạy lặp (`swift test --repeat 3`) và thấy kết quả không ổn định.
2. Quá hạn mà chưa sửa thì nêu trong PR kế tiếp để Phuoc quyết định.
3. Khi test được sửa, xoá hàng khỏi bảng trong cùng PR.

## Đã sửa (không cách ly)

| Test | Ngày | Triệu chứng | Nguyên nhân | Sửa |
| --- | --- | --- | --- | --- |
| `AudienceInboxTests.senderKeys` ("senderKey không chứa địa chỉ thô…", `AudienceInboxTests.swift`) | 26/12 (PR 538, core Ubuntu) | `!key.contains("192")` sai, khoá `sc192b24e00536ebe` | Khoá hex băm có muối ngẫu nhiên, ~0,3% lần chạy tình cờ chứa "192" | Kiểm khoá không có dấu chấm và không chứa phần địa chỉ (CI-54) |
| `SystemShowClockTests.ticksAndStops` ("Đếm nhịp mỗi giây và dừng được", `ShowControllerTests.swift`) | 26/12 (PR 530, Mac Studio `--full`) | `counter.count >= 1` sai sau 1,5 giây; chạy riêng 3 lần đều đạt | Ngủ cố định 1,5 giây chờ nhịp 1 giây: MainActor bận khi cả bộ test chạy song song thì nhịp đầu tới muộn | Chờ tới khi có nhịp đầu, hạn 90 giây (CI-52) |
| `InputNodeFormatTests` ("Khớp số kênh và tần số với thiết bị vào…", `App/TrinhChieuTests/InputNodeFormatTests.swift`) | 17/12 | Lúc 2 đến 3 giây, lúc 230 đến 720 giây trên MacBook; log có `HALC_ShellObject::HasProperty: call to the proxy failed` mỗi 30 giây | Test hỏi thiết bị âm thanh thật (`AVAudioEngine().inputNode`); coreaudiod hay thiết bị ảo không trả lời thì mỗi lần hỏi chờ 30 giây | Tách quyết định thành hàm thuần `InputNodeFormat.needsMatch` (test không chạm phần cứng); test thiết bị thật chỉ chạy khi `TRINHCHIEU_AUDIO_HW=1`, giới hạn 1 phút |
| `ZoomCaptionTests.randomized` ("20 hạt giống khung ngẫu nhiên xen lỗi mạng…", `ZoomCaptionTests.swift`) | 11/12 (PR 225), 15/12 (PR 251) | Số thứ tự lùi, ví dụ `[42,42,42,43,44,45,45,42,…]` | Lỗi mã thật: khi một lần gửi quá hạn, `DeadlineRequest` trả kết quả cho bộ gửi rồi mới huỷ việc gửi cũ; yêu cầu cũ chưa kịp đi có thể đi sau lần gửi lại và các dòng mới (Zoom thấy `seq` lùi). Máy CI bận làm lộ ra | Huỷ việc gửi và đồng hồ trước khi trả kết quả, gắn continuation sau cùng; `FakeZoom` kiểm huỷ trong khoá như URLSession |
| `CaptionSessionPerformanceTests.replayOneHour` | 15/12 (PR 251) | 3,88 giây, vượt 3 giây (Linux) | Không phải thoái lui: cùng mã, CI đo 2,1 đến 4,6 giây trong ngày 15/12. Bước hiệu năng vốn chỉ cảnh báo | Đo tối đa 3 vòng, lấy vòng tốt nhất (như các test hiệu năng khác) |
| `AgentRelayClientTests.busyAnswersFast` ("Quá trần kết nối…", `Packages/TrinhChieuCore/Tests/AgentLinkTests/AgentRelayClientTests.swift`) | 26/12 (PR 534) | 4,9 giây, vượt ngưỡng 1 giây (CI macOS) | Test đo đồng hồ; máy CI bận xếp lịch luồng chậm (CI-53), mã không chậm | Bỏ phép đo giờ; kiểm lời đáp mang chữ `busy` và số kết nối giữ ở trần |
