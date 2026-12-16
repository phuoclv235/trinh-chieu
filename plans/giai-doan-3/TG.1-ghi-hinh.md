# TG.1 Ghi hình một đầu ra kèm tiếng

**Model:** Opus 5.5 · **Nguồn:** giai đoạn 3 của kế hoạch gốc, N2 của `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` · **Phụ thuộc:** đầu ra bề mặt (`SurfaceLoop`, đã có từ TZ.2), bộ thu tiếng gửi Zoom (TZ.13b, đã có); TV.2 để bản ghi có camera (không chặn: chưa có camera thì ghi nền và chữ) · **Ước lượng:** PR 1 lõi 1,5 ngày, PR 2 Mac 3 ngày, PR 3 giao diện 1,5 ngày · **Chạy:** PR 1 Linux, PR 2 và PR 3 Mac · Không thêm thư viện (AVFoundation, VideoToolbox của Apple). Không sửa `ShowCommand.swift`, `ShowState.swift`, `RenderScene.swift`.

Bấm một nút là Hệ thống ghi "hình gửi Zoom" (camera kèm lời, phụ đề) cùng tiếng hội trường thành một tệp phim, để lưu bài giảng và đăng lại. Ghi không được làm hỏng buổi nhóm: đầu ra chính luôn được ưu tiên, và app sập thì tệp vẫn xem được. Lập luận chọn phương án: [README](README.md) mục 2.2, 2.3, 3.

## 1. Quyết định thiết kế

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Ghi cái gì | Một vai đầu ra, chọn ở Cài đặt: "Hình gửi Zoom" (`broadcast`, mặc định) hoặc "Màn LED" (`program`). Một luồng một lúc | README 2.2 |
| Lấy hình từ đâu | Một đầu ra bề mặt riêng của bộ ghi (`RenderEngine.attachSurfaceOutput`, mã `recording`), chỉ gắn khi đang ghi | Cùng đường với camera ảo và `zoom-send`; gỡ là hết tốn máy |
| Cỡ và tần số | 1920×1080; 30 khung mỗi giây mặc định, chọn được 25 (khi camera để hệ 25, 50) | 720p của `zoom-send` quá thấp để lưu trữ; 25 tránh giật khi camera chạy 25 |
| Mã hoá hình | H.264 High bằng bộ mã hoá phần cứng, 12 Mbps, khung khoá mỗi 2 giây (mặc định); chọn được HEVC 8 Mbps | H.264 mở và dựng được ở mọi máy; HEVC nhỏ hơn cho ai cần |
| Tiếng | AAC 48 kHz stereo 192 kbps. Nguồn: "Giống tiếng gửi lên Zoom" (mặc định) hoặc thiết bị và cặp kênh riêng. Chưa cấu hình thiết bị nào: vẫn ghi hình không tiếng kèm cảnh báo trước khi ghi | Wing đã trộn; người dùng không phải cấu hình hai lần. Bộ ghi mở **bộ thu riêng** trên cùng thiết bị, không sửa `ZoomAudioCapture` (sửa 2026-12-16 theo bản PR 292): tiếng gửi Zoom đang dùng trong buổi nhóm thật, không đáng mạo hiểm |
| Bù trễ tiếng | Ô số −500 đến +500 ms, mặc định 0; tiếng dịch đi chừng đó so với hình khi ghi | Hình camera qua USB hay card thu trễ hơn tiếng qua Wing; số mặc định chốt theo số đo TV.1 |
| Tệp | `.mov` ghi phân mảnh: đoạn đầu 1 giây, sau đó mỗi 2 giây | Sập, mất điện thì tệp vẫn phát được tới đoạn cuối đã ghi |
| Tên tệp | `yyyy-MM-dd HH.mm <tên chương trình>.mov`; phần sau khi đổi ổ: thêm ` (phần 2)`; trùng tên thì thêm ` 2`, ` 3` | Xếp theo ngày trong Finder; không bao giờ ghi đè |
| Nơi ghi | Thư mục người dùng chọn, mặc định `~/Movies/TrinhChieu/`. Thư mục dự phòng luôn là mặc định trên ổ trong | README 2.3 |
| Lỗi ghi (ổ rút, ổ lỗi, thư mục mất) | Đóng phần đang ghi nếu còn đóng được, mở phần kế ở thư mục dự phòng trong vòng 2 giây, cảnh báo ở màn điều khiển. Thư mục dự phòng cũng lỗi: dừng ghi, báo lỗi, buổi chiếu không bị ảnh hưởng | Cô lập lỗi; không mất phần đã ghi |
| Ổ sắp đầy | Còn dưới 15 phút: cảnh báo vàng. Còn dưới 2 GB: dừng ghi sạch và báo đỏ | Dừng sạch tốt hơn tệp hỏng và ổ hệ thống đầy |
| Bộ mã hoá không kịp | Bỏ khung của bản ghi (đếm lại), không bao giờ chờ trong vòng dựng hình | Đầu ra chính ưu tiên |
| Cảnh đứng yên | Không dựng lại: nối lại khung trước với mốc giờ mới | Không phá tối ưu CPU lúc đứng yên (T1.16) |
| Bắt đầu, dừng | Nút Ghi trên thanh công cụ; hành động "Bắt đầu / Dừng ghi hình" trong bảng hành động chung (gán phím, remote web, ⌘K). Mặc định không gán phím. Dừng ghi và thoát app khi đang ghi đều hỏi lại một lần | Tránh bấm nhầm làm đứt bản ghi |
| Sau khi sập | Lần mở kế có dải báo: "Lần ghi trước chưa kết thúc đúng cách. Tệp vẫn xem được." kèm nút Hiện trong Finder. Không tự ghi tiếp | Ghi tiếp tự động sau sập có thể ghi thứ không mong muốn; người dùng bấm lại là xong |
| Trạng thái ghi nằm đâu | Bộ điều khiển phía app, ngoài `ShowState` | Không đụng tệp nguy hiểm; ghi là việc của máy, không phải của buổi chiếu |

Ước lượng dung lượng, chưa đo: H.264 khoảng 5,5 GB mỗi giờ, HEVC khoảng 3,7 GB mỗi giờ.

## 2. PR 1 (Linux): lõi

Thư mục mới `Packages/TrinhChieuCore/Sources/CoreModel/Recording/` (cùng target `CoreModel`; cập nhật `CLAUDE.md` của module và chạy `scripts/ban-do.py --sync`). Tất cả là kiểu giá trị và hàm thuần, không đọc đĩa, không đồng hồ thật.

```swift
public struct RecordingSettings: Sendable, Hashable, Codable {       // lưu trong cài đặt ứng dụng, giải mã khoan dung
    public var target: OutputTarget            // .broadcast mặc định; .stage không hợp lệ, về .broadcast
    public var frameRate: Int                  // 25 hoặc 30; khác về 30
    public var codec: Codec                    // .h264 (mặc định), .hevc
    public var folderPath: String?             // nil: thư mục mặc định
    public var audio: AudioSource              // .sameAsZoomSend (mặc định) | .device(uid: String, firstChannel: Int) | .none
    public var audioOffsetMilliseconds: Int    // kẹp −500...500
    public static let pixelSize = PixelSize(width: 1920, height: 1080)
    public var videoBitsPerSecond: Int { get } // 12_000_000 hoặc 8_000_000
    public static let audioBitsPerSecond = 192_000
    public var bytesPerSecond: Double { get }  // (hình + tiếng) / 8 × 1,05 phần chứa
}

public enum RecordingFileNamer {
    /// Tên tệp không có thư mục. `existing`: tên đã có trong thư mục đích (so không phân biệt hoa thường).
    public static func name(start: Date, timeZone: TimeZone, planTitle: String?, part: Int, existing: Set<String>) -> String
}
// Tên chương trình: bỏ ký tự điều khiển và / : \ ? * " < > |, gộp khoảng trắng, cắt 60 ký tự; rỗng thì "Buổi nhóm".

public enum RecordingSpaceGuard {
    public enum Level: Sendable, Hashable { case ok, low(minutesLeft: Int), full }
    public static let warnMinutes = 15
    public static let floorBytes: Int64 = 2_000_000_000
    public static func level(freeBytes: Int64, settings: RecordingSettings) -> Level
    public static func minutesLeft(freeBytes: Int64, settings: RecordingSettings) -> Int
}

public struct RecordingSession: Sendable, Hashable, Codable {        // sổ ghi dở: `recording-session.json`
    public var id: UUID
    public var startedAt: Date
    public var parts: [String]                 // đường dẫn các phần, theo thứ tự
    public var appVersion: String
}
public enum RecordingRecovery {
    /// Lúc mở app: có sổ ghi dở thì trả các tệp còn tồn tại để báo người dùng; sổ hỏng coi như không có.
    public static func unfinished(journal: Data?, fileExists: (String) -> Bool) -> [String]
}

public struct RecordingMachine: Sendable, Equatable {                // máy trạng thái thuần, lớp ghi trên Mac làm theo Action
    public enum Phase: Sendable, Hashable {
        case idle
        case starting(since: Double)
        case recording(part: Int, startedAt: Double)
        case switching(toPart: Int, since: Double)                   // đang đổi sang thư mục dự phòng
        case stopping(since: Double)
        case failed(Failure)
    }
    public enum Failure: Sendable, Hashable { case noFolder, diskFull, writerFailed, startTimedOut }
    public enum Event: Sendable, Hashable {
        case userStart, userStop
        case writerStarted, writerFinished
        case writerFailed                      // lỗi ghi của phần đang chạy
        case space(RecordingSpaceGuard.Level)
        case tick                              // gọi theo nextDeadline
    }
    public enum Action: Sendable, Hashable {
        case openPart(Int, useFallbackFolder: Bool), closePart, writeJournal, clearJournal
        case warn(Warning), clearWarning
    }
    public enum Warning: Sendable, Hashable { case lowSpace(minutesLeft: Int), switchedToFallback, noAudio }
    public static let startTimeoutSeconds = 5.0
    public static let switchTimeoutSeconds = 2.0
    public static let stopTimeoutSeconds = 10.0
    public mutating func handle(_ event: Event, now: Double) -> [Action]
    public var nextDeadline: Double? { get }
}
// Quy tắc: lỗi ghi khi đang ở thư mục người dùng chọn -> switching sang dự phòng (một lần mỗi phiên ghi); lỗi ghi khi
// đã ở dự phòng -> failed(.writerFailed). space(.full) -> closePart rồi failed(.diskFull). Quá hạn starting ->
// failed(.startTimedOut). Quá hạn stopping -> về idle và giữ sổ ghi dở (lần mở sau sẽ báo). userStart khi đang
// failed -> thử lại từ đầu. Mọi sự kiện lạc pha bị bỏ qua, không sập.

public struct RecordingStats: Sendable, Hashable {                   // đếm cho đèn trạng thái và nhật ký
    public var framesWritten: Int, framesDropped: Int, bytesWritten: Int64
    public var dropRatio: Double { get }
    public static let dropWarnRatio = 0.001                          // 0,1%: ngưỡng đề xuất, chốt lại sau lần đo đầu
}
```

- **Bảng hành động:** thêm `ControlAction` "Bắt đầu / Dừng ghi hình" (một hành động bật tắt) vào `Packages/TrinhChieuCore/Sources/CoreModel/Control/ControlAction.swift` và danh mục phím (`KeyBindingCatalog`), mặc định không gán phím; remote web: thuộc nhóm quyền cao nhất đang có (không cho thiết bị chỉ được sang trang). Kiểm cách các hành động của máy khác (camera ảo, gửi Zoom) đang đi để làm cùng kiểu.
- **Kiểm tra trước buổi nhóm (TD.8):** hai phép kiểm mức "Nên sửa" khi người dùng đã từng ghi hoặc đã chọn thư mục ghi: (a) thư mục ghi không tồn tại hoặc không ghi được; (b) chỗ trống không đủ 3 giờ ghi. Số liệu đĩa do phần máy đưa vào qua `PreflightMachine`.
- **`RecordingChapterLog` (bổ sung 2026-12-16, lấy từ bản PR 292):** kiểu thuần, mỗi lần mục chương trình đang lên đổi thì thêm một mốc (giây kể từ đầu bản ghi, tên mục); `render()` cho văn bản mỗi dòng `00:12:30 Thờ phượng`, dán thẳng được vào mô tả YouTube. Quy tắc: mốc đầu luôn `00:00:00`; hai mốc cách nhau dưới 10 giây thì giữ mốc sau; tên rỗng thành "Mục N"; bản ghi nhiều phần thì mỗi phần một tệp, giờ tính lại từ đầu phần. Test: không mốc nào, một mốc, đổi mục liên tục, tên có xuống dòng, bản ghi dài hơn 10 giờ.
- **Mã nhật ký mới `rec`** ("Ghi hình") trong `LogModule` và `docs/ban-do-ma.md` mục 3; mục 1 thêm dòng "Ghi hình không bắt đầu, tệp hỏng, rớt khung, hết chỗ".
- `docs/thuat-ngu.md` (chỉ thêm dòng): "Ghi hình | `Recording…` | Record, thu hình"; "Phần (của một bản ghi) | `part` | Segment".
- `.changes/tg1-loi-ghi-hinh.md` (`minor`).

**Test:** cài đặt khứ hồi JSON, giá trị lạ về mặc định, JSON rỗng; tên tệp: tên chương trình có dấu tiếng Việt giữ nguyên, ký tự cấm, tên 10.000 ký tự, rỗng, trùng tên ba lần, phần 2, múi giờ +07; canh dung lượng tại đúng các ngưỡng, số âm, số cực lớn; máy trạng thái: đường thẳng, đổi ổ rồi ghi tiếp, lỗi lần hai, đầy ổ, quá hạn mở, quá hạn đóng, bấm dừng khi đang đổi ổ, 10.000 sự kiện ngẫu nhiên không sập và `nextDeadline` không lùi; sổ ghi dở hỏng, rỗng, tệp đã bị xoá.

## 3. PR 2 (Mac): bộ ghi

Target mới `Recording` trong `Packages/TrinhChieuMedia` (thư mục `Sources/Recording/`, phụ thuộc `CoreModel` và `RenderEngine`; cập nhật `docs/kien-truc.md` mục 3 và bản đồ mã). Phía app: `App/TrinhChieu/Outputs/RecordingController.swift`.

- `MovieRecorder`: bọc `AVAssetWriter` (tệp `.mov`, phân mảnh theo mục 1), một đầu vào hình (đệm điểm ảnh BGRA từ `SurfaceLoop`), một đầu vào tiếng. Mốc giờ hình và tiếng đều theo đồng hồ máy (host time) để không trôi; bù trễ tiếng cộng vào mốc tiếng. Mọi việc ghi chạy ở một hàng đợi riêng của bộ ghi.
- **Không bao giờ chặn:** `onFrame` của `SurfaceLoop` chỉ đẩy đệm vào hàng đợi có trần 4 khung; đầy, hoặc đầu vào chưa sẵn sàng, thì bỏ khung và tăng `framesDropped`. Cảnh đứng yên: nối lại đệm trước với mốc giờ mới.
- `RecordingController` chạy `RecordingMachine`: gắn, gỡ đầu ra bề mặt `recording`; mở, đóng phần; ghi và xoá sổ `recording-session.json` (trong thư mục Application Support của app); đọc chỗ trống mỗi 10 giây; đưa cảnh của bản ghi vào `InputDemand` (tham số `recording` thêm ở TV.1) để camera chạy khi chỉ có bản ghi cần.
- **Tiếng (sửa 2026-12-16):** `RecordingAudioCapture` là bộ thu **riêng** của bản ghi (một `AVAudioEngine` thứ hai trên cùng thiết bị và cặp kênh với tiếng gửi Zoom, lấy stereo). **Không sửa `ZoomAudioCapture`.** Việc đầu tiên của PR: thử hai bộ thu cùng mở một thiết bị (Wing, và micro sẵn của máy) trong 10 phút, cả hai đều có tiếng và không rè; không đạt thì mới quay về cách tách bộ thu dùng chung và báo coordinator. Thiết bị tiếng rút giữa chừng: bản ghi tiếp tục, **chèn tiếng im đúng độ dài** để hình và tiếng không lệch khi tiếng có lại, cảnh báo, cắm lại tự có tiếng (theo `DeviceWatcher` hiện có). Theo dõi lệch giữa đồng hồ thiết bị tiếng và đồng hồ máy; lệch quá 40 ms thì bù bằng cách chèn hoặc bỏ mẫu ở chỗ im, ghi nhật ký.
- **Tệp mốc chương:** khi dừng ghi, viết `<tên bản ghi>.chapters.txt` cạnh tệp `.mov` từ `RecordingChapterLog` (PR 1); lỗi viết tệp này chỉ ghi nhật ký, không ảnh hưởng bản ghi.
- **Thoát app khi đang ghi:** hỏi lại; đồng ý thì đóng tệp trong thời hạn `stopTimeoutSeconds`, quá hạn vẫn thoát (tệp phân mảnh vẫn xem được).
- **Độ bền:** lỗi của bộ ghi không được chạm tới `RenderLoop` của đầu ra chính; không `try!`, không ép mở; mọi lời gọi AVFoundation có thời hạn theo máy trạng thái.
- **Đo, ghi vào mô tả PR** (MacBook M1 Pro, và Mac mini M4 khi có dịp): ghi 60 phút với nền video và đổi trang đều; bốn cấu hình: không Zoom, Zoom đang họp có gửi hình, thêm một camera, thêm Sân khấu 9 người. Mỗi cấu hình ghi: CPU và GPU của app có và không ghi, khung rớt đầu ra chính, `dropRatio` của bản ghi, độ lệch hình tiếng ở phút 1 và phút 60 (quay cảnh vỗ tay). Ngưỡng đề xuất: đầu ra chính không rớt thêm quá 5 khung mỗi phút so với không ghi; `dropRatio` không quá 0,1%; lệch hình tiếng không đổi quá 40 ms giữa phút 1 và phút 60. Vượt: hạ mặc định xuống 1280×720 dùng chung bề mặt `zoom-send` và báo coordinator.
- **Thử sập:** đang ghi phút thứ 3 thì `kill -9`: tệp mở được bằng QuickTime Player, dài ít nhất 2 phút 50 giây; mở lại app có dải báo.
- Tạm trước khi có giao diện PR 3: lệnh ⌘K "Bắt đầu ghi hình", "Dừng ghi hình" và một chấm đỏ kèm đồng hồ trên thanh trạng thái (dùng thành phần chỉ báo đã có).
- `.changes/tg1-bo-ghi.md` (`minor`).

### Danh sách thử tay trên Mac

1. ⌘K "Bắt đầu ghi hình": chấm đỏ và đồng hồ chạy; đổi vài trang, phát một clip có tiếng; dừng. Tệp nằm ở `~/Movies/TrinhChieu/`, tên có ngày giờ và tên chương trình, xem được, có tiếng, hình tiếng khớp.
2. Ghi khi Zoom đang họp và đang gửi hình: người ở máy khác thấy hình bình thường; LED không giật hơn lúc không ghi.
3. Đang ghi vào ổ ngoài thì rút ổ: có cảnh báo, bản ghi tiếp tục; sau khi dừng có phần 2 ở `~/Movies/TrinhChieu/`; cắm lại ổ, phần 1 xem được.
4. Đang ghi thì `kill -9` app: tệp xem được gần hết; mở lại app có dải báo và nút Hiện trong Finder.
5. Chọn thư mục ghi trên ổ gần đầy (còn dưới 2 GB): không cho bắt đầu, báo rõ lý do.
6. Rút Wing khi đang ghi: bản ghi tiếp tục, có cảnh báo; cắm lại, tiếng có lại trong tệp.
7. Thoát app khi đang ghi: có hỏi lại; đồng ý thì tệp đóng sạch.
8. Đứng yên một trang 5 phút khi đang ghi: CPU của app không cao hơn rõ so với lúc không ghi (ghi số).
9. Gán một phím cho "Bắt đầu / Dừng ghi hình" ở Cài đặt › Phím tắt và bấm thử; bấm thử trên remote web.

## 4. PR 3 (Mac): giao diện, sau khi Phuoc duyệt mẫu TV.0m

Theo mẫu mới `design/recording.html`:

- **Nút Ghi trên thanh công cụ**, bốn trạng thái: sẵn sàng; đang ghi (chấm đỏ, thời lượng, dung lượng còn lại tính ra giờ phút); cảnh báo (sắp đầy, đã chuyển ổ dự phòng, không có tiếng, rớt khung trên 0,1%); lỗi (đã dừng, kèm lý do và nút Hiện trong Finder). Trạng thái hiện cả khi cửa sổ hẹp 1280.
- **Cài đặt › Ghi hình:** Ghi (Hình gửi Zoom, Màn LED), thư mục (kèm chỗ trống tính ra giờ ghi, nhãn cảnh báo nếu là ổ mạng), chất lượng (H.264, HEVC), tần số (30, 25), tiếng (Giống tiếng gửi lên Zoom, thiết bị và cặp kênh riêng, Không ghi tiếng), bù trễ tiếng, nút Mở thư mục ghi.
- Dải báo sau khi sập; hộp hỏi lại khi dừng và khi thoát.
- Xuất nhập `.tccfg` (TC.1) mang theo `RecordingSettings` trừ đường dẫn thư mục (đường dẫn là của từng máy).
- Bài trợ giúp `App/Resources/Help/ghi-hinh-buoi-nhom.md`.
- `.changes/tg1-giao-dien-ghi-hinh.md` (`minor`).

## 5. Không làm trong task này

**Giới hạn đã biết:** lớp phủ vẽ bằng Core Animation ngoài vòng Metal (phụ đề hiệu ứng của phiên dịch) không có trong đầu ra bề mặt, nên không vào bản ghi, cũng như hiện không vào hình gửi Zoom. PR 2 ghi rõ điều này trong mô tả và bài trợ giúp; đưa lớp đó vào đầu ra bề mặt là việc riêng, ghi vào `docs/de-xuat.md`.

Ghi nhiều luồng cùng lúc; ghi camera sạch (camera tự quay vào thẻ); phát trực tiếp; tự chép sang NAS, xuất MP4, cắt đoạn, mốc theo từng trang (mốc theo mục đã có ở tệp mốc chương); tự bắt đầu ghi theo giờ nhóm (làm được sau bằng Hành động của mục, TD.9).
