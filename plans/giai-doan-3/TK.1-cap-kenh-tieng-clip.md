# TK.1 Chọn cặp kênh cho tiếng clip và nhạc trên thiết bị nhiều kênh

**Model:** Opus 5.5 · **Nguồn:** đề xuất 21 (`docs/de-xuat.md`), lời Phuoc 2026-12-11 (đang live, hỏi về cặp kênh của Wing), D13 của `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` · **Phụ thuộc:** không · **Ước lượng:** PR 0 bản thử 0,5 ngày, PR 1 lõi 0,5 ngày, PR 2 Mac 1 ngày (đường A) hoặc 2,5 ngày (đường B) · **Chạy:** PR 1 Linux; PR 0, PR 2 Mac có thiết bị nhiều kênh · Không thêm thư viện.

Hiện tiếng clip, video nền và lớp Âm thanh luôn ra kênh 1–2 của thiết bị đã chọn (`AVPlayer.audioOutputDeviceUniqueID` không có bảng kênh), trong khi tiếng Zoom về và tiếng gửi lên Zoom đã chọn được cặp kênh. Task này cho chọn cặp kênh cho tiếng clip và nhạc, ví dụ Wing USB 3–4, để âm thanh hệ thống của macOS (ra 1–2) không lẫn vào kênh clip trên bàn trộn.

## 1. Cách làm ngay hôm nay, không cần mã (cần thử trên máy)

Ứng dụng "Thiết lập MIDI Âm thanh" của macOS: chọn Wing, "Định cấu hình loa", kiểu Stereo, gán Trái và Phải vào cặp kênh muốn dùng. Đây là "kênh stereo ưa dùng" của thiết bị; phần lớn ứng dụng phát stereo đi theo nó. Chưa thử với Hệ thống. Khuyết: áp cho **mọi** ứng dụng phát ra Wing (kể cả âm báo của macOS nếu Wing là loa mặc định), nên không tách được clip khỏi âm thanh hệ thống; và là thiết lập của máy, cài lại máy phải làm lại.

## 2. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Thiết bị gộp riêng của app** (thiết bị gộp Core Audio đánh dấu riêng tư, chỉ chứa Wing, đặt "kênh stereo ưa dùng" là cặp đã chọn; `AVPlayer` phát ra thiết bị gộp này) | Giữ nguyên `AVPlayer`: đồng bộ hình tiếng, mờ dần, tua, tốc độ không đổi; ít mã; chỉ tiếng của Hệ thống đổi kênh, ứng dụng khác không bị ảnh hưởng | Chưa chắc `AVPlayer` tuân theo kênh ưa dùng của thiết bị gộp; thiết bị gộp phải dựng lại khi Wing rút cắm (từng có lỗi clip "không giải mã được" khi loa vắng, PR 238) |
| B. Lấy tiếng khỏi `AVPlayer` bằng bộ móc xử lý tiếng (`MTAudioProcessingTap`), tắt tiếng gốc, phát lại qua `AVAudioEngine` có bảng kênh (như `ZoomAudioOutput` đang làm) | Chắc chắn chọn được kênh; mở đường cho đo mức tiếng, ghi tiếng clip thẳng vào bản ghi sau này | Mã chạy trong luồng tiếng thời gian thực (vùng đệm vòng, không cấp phát); phải bù trễ để khớp hình; mờ dần, tạm dừng, tua phải làm lại phía `AVAudioEngine`; đắt hơn 1,5 ngày |
| C. Đặt kênh ưa dùng ngay trên Wing bằng mã | Vài dòng | Giống mục 1: đổi cho mọi ứng dụng; app tự ý đổi thiết lập chung của máy |
| D. Thay `AVPlayer` bằng bộ phát tự viết (`AVSampleBufferAudioRenderer`) | Kiểm soát hết | Viết lại `VideoPlayerPool`, rủi ro cao; không làm |

**Chọn: PR 0 thử A trước; đạt thì làm A, không đạt thì làm B.** C chỉ nêu cho người dùng trong bài trợ giúp như cách tạm.

## 3. PR 0 (Mac): bản thử chọn đường

Công cụ dòng lệnh nhỏ trong `Tools/` (không vào sản phẩm): dựng thiết bị gộp riêng tư bọc một thiết bị nhiều kênh, đặt kênh ưa dùng, phát một tệp bằng `AVPlayer` ra thiết bị gộp, đọc mức tín hiệu từng kênh ra (hoặc nhìn đồng hồ trên Wing).

Đạt đường A khi cả năm điều đúng: (1) tiếng ra đúng cặp đã đặt và các kênh khác im; (2) đổi cặp khi đang phát không làm đứng hình; (3) rút thiết bị rồi cắm lại, dựng lại thiết bị gộp, `AVPlayer` phát tiếp trong 3 giây mà không phải tạo lại bộ phát; (4) thiết bị gộp không hiện trong danh sách loa của ứng dụng khác và mất khi app thoát, kể cả thoát bằng `kill -9`; (5) không tăng trễ hình tiếng thấy được. Ghi kết quả vào tệp này (mục 6) và `plans/CHECKLIST.md`. Không có Wing thì thử bằng thiết bị nhiều kênh bất kỳ, hoặc thiết bị gộp của hai loa; điều (3) phải thử lại với Wing trước khi merge PR 2.

## 4. PR 1 (Linux): lõi

`Packages/TrinhChieuCore/Sources/CoreModel/Primitives/ChannelPair.swift` (tệp mới):

```swift
public struct ChannelPair: Sendable, Hashable, Codable {
    public var first: Int                                  // từ 0; cặp là first, first + 1
    public init(first: Int)                                // âm về 0
    /// Cặp dùng được trên thiết bị có `channelCount` kênh: giữ nếu first + 1 < channelCount, không thì về 0.
    /// channelCount < 2: cặp 0 (thiết bị một kênh phát trùng cả hai).
    public func resolved(channelCount: Int) -> ChannelPair
    public func isAvailable(channelCount: Int) -> Bool
    public var title: String { get }                       // "3–4"
    /// Mọi cặp chọn được: (0,1), (2,3)… và cặp lẻ cuối nếu số kênh lẻ thì bỏ.
    public static func all(channelCount: Int) -> [ChannelPair]
    /// Bảng kênh cho thiết bị: phần tử i là kênh nguồn (0 trái, 1 phải) hoặc −1 (im).
    public func channelMap(channelCount: Int) -> [Int]
}
```

- Gom ba chỗ đang tự tính cặp kênh về kiểu này mà không đổi hành vi: `App/TrinhChieu/Zoom/ZoomAudioOutput.swift`, `App/TrinhChieu/Zoom/ZoomAudioCapture.swift`, phần chọn kênh ở Cài đặt › Âm thanh. Phần sửa trong `App/` không build được trên Linux: viết trong PR này, CI macOS kiểm; nếu CI macOS không chạy được thì chuyển phần `App/` sang PR 2.
- Test: mọi nhánh của `resolved`, thiết bị 0, 1, 2, 3, 48 kênh, `first` âm và cực lớn, khứ hồi JSON, `channelMap` của cặp 25–26 trên 48 kênh.
- `.changes/tk1-cap-kenh.md` (`patch`).

## 5. PR 2 (Mac): tiếng clip và nhạc theo cặp kênh

- Cài đặt › Âm thanh thêm dòng "Kênh" dưới mục thiết bị phát tiếng clip và nhạc, cùng kiểu với hai dòng "Tiếng Zoom về" và "Tiếng gửi lên Zoom" đã có (dùng lại thành phần, không thêm kiểu giao diện mới; hình mẫu nằm trong TV.0m để Phuoc xem cùng lúc). Mặc định 1–2: người đang dùng không thấy gì đổi.
- Áp cho cả ba nơi phát: `Packages/TrinhChieuMedia/Sources/RenderEngine/VideoPlayerPool.swift` (clip, video nền, video trong trang), `App/TrinhChieu/Live/AudioLayerPlayer.swift` (lớp Âm thanh).
- **Đường A:** một đối tượng giữ thiết bị gộp (dựng ở hàng đợi riêng, thời hạn 5 giây; huỷ khi thoát; dựng lại khi `DeviceWatcher` báo thiết bị về); thiết bị thật vắng thì bộ phát về "theo hệ thống" đúng như cách xử lý loa vắng hiện có (PR 238), không để clip hỏng.
- **Đường B:** theo mục 2; bắt buộc đo lệch hình tiếng (không quá 40 ms) và thử tua, tạm dừng, mờ dần F4, nối clip.
- Thiết bị có ít kênh hơn cặp đã lưu: phát ra 1–2 và hiện chú thích ở Cài đặt, không báo lỗi khi đang chiếu.
- Test loa vắng hiện có (`AbsentAudioDevicePoolTests`) phải vẫn đạt; thêm trường hợp thiết bị gộp mất thiết bị con.
- `docs/ban-do-ma.md` mục 1: sửa dòng "Không có tiếng clip, tiếng nền, sai loa" để trỏ thêm tệp mới. Bài trợ giúp lắp đặt (`docs/huong-dan-lap-dat.md`) thêm một đoạn về cặp kênh clip.
- `.changes/tk1-tieng-clip-theo-kenh.md` (`minor`).

### Danh sách thử tay trên Mac (với Wing)

1. Cài đặt › Âm thanh, tiếng clip chọn Wing, kênh 3–4: phát clip, đồng hồ USB 3–4 trên Wing nhảy, 1–2 im.
2. Phát nhạc ở lớp Âm thanh: cũng ra 3–4.
3. Âm báo của macOS (Wing là loa mặc định) vẫn ra 1–2.
4. Tiếng Zoom về và tiếng gửi lên Zoom không đổi kênh.
5. Rút cáp USB Wing khi clip đang phát: hình clip vẫn chạy, có cảnh báo; cắm lại: tiếng về đúng 3–4 trong vài giây, không phải phát lại clip.
6. Đổi kênh sang 1–2 khi clip đang phát: tiếng chuyển, hình không khựng.
7. F4 mờ dần, tạm dừng, tua clip: như trước.
8. Chọn loa chỉ có 2 kênh trong khi cặp lưu là 3–4: tiếng ra 1–2, Cài đặt có chú thích.

## 6. Kết quả bản thử

Chạy 2026-12-22 trên Mac mini M4 (máy chiếu buổi nhóm), macOS 27.2.1, bằng `Tools/channel-probe` (commit 7f62189). Không có Wing cắm lúc thử nên dùng thiết bị gộp riêng tư [LCD kênh 1–2 + BlackHole 2ch kênh 3–4], đo tiếng vào BlackHole (không cần nghe). Bản ghi: `ket-qua-3.txt` trong thư mục đo trên máy.

| Điều | Kết quả |
| --- | --- |
| (1) Tiếng ra đúng cặp đã đặt | **Đạt.** Cặp 3–4: BlackHole −20 dBFS (đúng mức tệp thử); cặp 1–2: −120 (im). `kAudioDevicePropertyPreferredChannelsForStereo` đặt được trên thiết bị gộp, `AVPlayer` theo ngay |
| (2) Đổi cặp khi đang phát | **Đạt.** Có tác dụng tức thì, thời gian phát chạy liền (3,52 → 5,96 s trong 2,4 s) |
| (3) Thiết bị gộp mất dưới chân bộ phát | **Không đạt nếu để mất đột ngột:** item hỏng hẳn (−11800 / −12746, status failed), gán lại UID không cứu được |
| (3b) Chuyển bộ phát sang thiết bị khác trước khi huỷ, dựng lại, gán lại | **Đạt.** Item lành suốt, tiếng về sau 1,1 s, thời gian phát chạy tiếp |
| (4a) Không hiện với ứng dụng khác | **Đạt** (`system_profiler` không thấy) |
| (4b) Mất khi `kill -9` | Chưa thử (chờ cho phép chạy lệnh trên máy). Theo tài liệu Apple thiết bị gộp riêng tư gắn với tiến trình tạo ra nó |
| (5) Trễ hình tiếng | Chưa đo; đo ở PR 2 với clip thật |

**Chọn đường A**, kèm hai luật cho PR 2: (a) app chủ động đổi hay dựng lại thiết bị gộp thì chuyển bộ phát sang thiết bị thật (hoặc "theo hệ thống") **trước** khi huỷ; (b) thiết bị con biến mất đột ngột (rút cáp Wing) thì item có thể hỏng như điều (3): đường loa vắng đã có (PR 238, `VideoPlayerPool.outputDevice`, `setAudioOutputDevice`) lo player mới và lúc cắm lại; còn item hỏng giữa chừng thì `VideoPlayerPool` đã tự thử lại từ chỗ hỏng (`midwayFailures`, `resumeAt`) với thiết bị đang đặt. Nên PR 2 chỉ cần: lúc mất thiết bị, `ClipAudioRoute.deviceLost()` đặt bộ phát về "theo hệ thống" (tắt tiếng) **trước** khi huỷ thiết bị gộp, để lần thử lại mở ra thiết bị có mặt; cắm lại thì dựng lại thiết bị gộp và gán như (3b). (Sửa 2026-12-22 khi code PR 2: bản đầu ghi PR 2 phải tự dựng item mới, thực ra đường thử lại đã có.) Điều (3) phải thử lại với Wing thật trước khi merge PR 2.

## 7. Không làm trong task này

Bộ trộn, EQ, đo mức tiếng trong app; cặp kênh riêng cho từng clip; đưa tiếng clip thẳng vào bản ghi không qua bàn trộn.
