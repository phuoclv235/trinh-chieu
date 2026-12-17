# TI.1 Trang tương tác hội chúng ("Trang hội chúng")

**Model:** Opus 5.5 · **Nguồn:** giai đoạn 4 của kế hoạch gốc ("trang tương tác hội chúng"); N10 ở `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` ("Dùng chung `LocalWeb`; cần mẫu `design/` cỡ 390 / 820 / 1280"); Phuoc 2026-12-17 · **Phụ thuộc:** `LocalWeb` (X1), `LocalWebServer` (X3) đã merge; phối hợp với TP.7 PR 2 · **Ước lượng:** PR 1 Linux 2,5 ngày; PR 2 Linux 1,5 ngày; mẫu M3 một ngày; PR 3 Mac 2 ngày; PR 4 Mac 1 ngày.

## 1. Phạm vi (kế hoạch gốc chỉ có tên; đây là đề xuất)

Một trang web người dự mở bằng điện thoại sau khi quét mã QR trên LED hoặc tờ chương trình, **cùng mạng Wi-Fi với máy chiếu**:

- **Bước 1, Theo dõi (PR 1, PR 3):** lời bài hát hoặc câu Kinh Thánh đang chiếu, cỡ chữ tự chỉnh; tên mục đang diễn ra; (tuỳ chọn) thứ tự chương trình; đường dẫn sang trang phụ đề dịch của TP.7 khi trang đó bật.
- **Bước 2, Lời nhắn hội chúng (PR 2, PR 4):** người dự gửi câu hỏi, điều cảm tạ, nan đề cầu nguyện. Lời nhắn vào hộp chờ trên màn điều khiển. **Không lời nhắn nào tự lên LED**; người trực (hoặc người được Mục sư phân công) đọc, rồi chép hoặc bỏ.
- **Hoãn:** bình chọn, dâng hiến, điểm danh, trò chuyện giữa người dự.

Giới hạn nói thẳng với Phuoc:

1. Khách dùng 4G, hoặc Wi-Fi khách bị bộ phát tách khỏi mạng của máy chiếu, sẽ không mở được trang. Đây là giới hạn chung với remote web; vượt qua cần máy chủ ngoài Internet, nằm ngoài kế hoạch.
2. Trang là HTTP không mã hoá trong mạng nội bộ (như remote web). Vì vậy không thu gì nhạy cảm ngoài chính lời nhắn, và mặc định không lưu lời nhắn ra đĩa.
3. Vài trăm điện thoại cùng nối là tải mới với máy đang chiếu; có trần và có đường lùi (mục 5).

## 2. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Bộ đọc HTTP có trần, thân yêu cầu có trần | `LocalWeb/HTTPRequestParser.swift` |
| Luồng SSE nhiều người nghe, nối lại bằng `Last-Event-ID`, người nghe chậm nhận `resync` | `LocalWeb/SSEFanout.swift` (`Limits.maxSubscribers` mặc định 16) |
| Hằng số tầng mạng, địa chỉ cho mã QR | `ConnectionPolicy`, `JoinInfo`, `LocalAddresses` |
| Lọc máy ngoài mạng nội bộ, kiểm `Host` và `Origin` | `ControlWeb/PeerPolicy.swift` |
| Máy chủ thật trên Mac, cổng 8717 đến 8726 | `App/TrinhChieu/Web/LocalWebServer.swift`, `RemoteConnection.serve(_:peer:router:policy:other:)` |
| Trang phụ đề (mẫu cho trang một chiều) | target `CaptionWeb`, `Resources/phone/`, `docs/giao-thuc-phu-de-web.md` |
| Lấy chữ thuần của trang đang chiếu | `RemoteStateMapper` (hàm `plainText(of:)`) |

**Chỗ lệch cần biết:** `RemoteConnection.OtherRoutes` hiện chỉ trả một câu trả lời trọn (`status`, `headers`, `body`), **chưa giữ được luồng SSE** cho tuyến khác ngoài remote. TP.7 PR 2 (thread khác) cũng cần điều này. PR 1 của task này không phụ thuộc: lõi trả kiểu `AudienceResponse` có trường hợp luồng; PR 3 (hoặc TP.7 PR 2, ai tới trước) mở rộng `RemoteConnection`.

## 3. PR 1 (Linux): lõi trang Theo dõi

Target mới `AudienceWeb`, phụ thuộc `CoreModel`, `LocalWeb`; tài nguyên `Resources/audience/` (`index.html`, `app.js`, `app.css`). Có `CLAUDE.md` của module; thêm vào `docs/ban-do-ma.md`, `docs/kien-truc.md` mục 3. Mã nhật ký mới `audience` (thêm vào `LogModule`). Giao thức ghi ở tệp mới `docs/giao-thuc-trang-hoi-chung.md`.

Nếu `plainText(of:)` đang nằm trong `ControlWeb`: chuyển xuống `CoreModel` (ví dụ mở rộng `Slide`) để cả hai target dùng, không sao chép; `ControlWeb` gọi hàm mới, hành vi không đổi.

### 3.1 Trạng thái công khai

```swift
/// Điều người dự được thấy. Chỉ gồm thứ đang hiện trên Màn LED (đầu ra `program`), không ghi chú, không trang kế.
public struct AudienceState: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable { case song, scripture, text, blank }
    public var revision: Int
    public var kind: Kind
    public var title: String?            // tên bài hát hoặc địa chỉ Kinh Thánh ("Giăng 3:16-17")
    public var lines: [String]           // chữ của trang đang chiếu; rỗng khi `blank`
    public var secondary: [String]       // dòng song ngữ nếu có
    public var itemTitle: String?        // mục chương trình đang diễn ra
    public var program: [String]?        // tên các mục, khi cài đặt cho hiện
    public var programIndex: Int?
    public var captionsPath: String?     // đường dẫn trang phụ đề TP.7 khi bật
    public var messagesOpen: Bool        // PR 2
}

public struct AudienceSettings: Sendable, Hashable, Codable {
    public var enabled = false
    public var showSongs = true
    public var showScripture = true
    public var showOtherSlides = false   // trang thường (thông báo…) mặc định không phát
    public var showProgram = false
    public var messagesEnabled = false   // PR 2
    public var maxViewers = 300
    // giải mã khoan dung
}

public enum AudienceStateBuilder {
    /// Thuần. `frozen` (Đóng băng), lớp Trang chiếu trống, tập dượt: `blank`. Chữ quá 1 200 ký tự bị cắt.
    public static func build(_ input: AudienceInput, settings: AudienceSettings, previous: AudienceState?) -> AudienceState
}
```

`AudienceInput` là bản chép gọn do app điền (giống `RemoteStateInput`): loại mục, tên, chữ trang đang lên, tên các mục, cờ `frozen`, `rehearsal`, `slideLayerEmpty`. `revision` chỉ tăng khi nội dung khác `previous`.

Quy tắc riêng tư: **tập dượt thì không phát gì** (`blank`); ghi chú trang, Màn hình nhắc, lớp phủ, phụ đề không bao giờ vào trạng thái này.

### 3.2 Bộ phát và bảng đường

```swift
public actor AudienceHub {
    public init(limits: SSEFanout.Limits = .init(maxSubscribers: 300, maxQueue: 8, replay: 4, keepAlive: 20))
    public func publish(_ state: AudienceState)          // bỏ qua khi `revision` không đổi
    public var current: AudienceState { get }
    public var viewerCount: Int { get }
    public func closeAll()                                // khi tắt trang: gửi sự kiện cuối "closed"
}

public enum AudienceResponse: Sendable {
    case full(status: Int, headers: [String: String], body: Data)
    case eventStream(headers: [String: String], lastEventID: Int?)
}

public struct AudienceRouter: Sendable {
    public static let prefix = "/live/"
    public init(hub: AudienceHub, inbox: AudienceInbox?, assets: AudienceAssets = .bundled, settings: @escaping @Sendable () -> AudienceSettings)
    public static func handles(_ path: String) -> Bool
    public func respond(to request: HTTPRequest, peerAddress: String) async -> AudienceResponse
}
```

| Đường | Trả |
| --- | --- |
| `GET /live/` | `index.html` |
| `GET /live/app.js`, `/live/app.css` | Tài nguyên, có `ETag`, `Cache-Control: no-cache` |
| `GET /live/state` | JSON `AudienceState`; có `If-None-Match` trùng `revision` thì 304 |
| `GET /live/events` | Luồng SSE: sự kiện `state` (JSON), `closed`; đầy chỗ thì 503 kèm `Retry-After: 5` và trang tự chuyển sang hỏi `/live/state` mỗi 4 giây |
| `HEAD /live/events` | 200 không mở luồng (như TP.7) |
| `POST /live/messages` | PR 2 |
| Khác | 404; phương thức khác 405 |

- Trang tắt (`enabled == false`): mọi đường dưới `/live/` trả 404.
- Tiêu đề bảo mật như `CaptionWebRouter.securityHeaders` (CSP chỉ `self`, `nosniff`, `no-referrer`, cấm nhúng khung).
- Bảng đường không phụ thuộc ghép thiết bị: trang công khai trong mạng nội bộ. Việc lọc máy ngoài mạng nội bộ và kiểm `Host` do tầng nối (PR 3) làm bằng `PeerPolicy` như remote.

### 3.3 Trang

`index.html` + `app.js` + `app.css` thuần, không thư viện, không tải gì ngoài máy chủ này. PR 1 làm bản tạm theo kiểu `design/captions-phone.html` (chữ lớn giữa màn, tên bài ở trên, hai nút cỡ chữ, tự nối lại, dòng "Đang chờ nội dung" khi `blank`); PR 3 chỉnh theo mẫu M3 đã duyệt. Chữ trên trang tiếng Việt, xưng "Hệ thống" và "bạn". Mọi chữ từ máy chủ đưa vào trang bằng `textContent`, không bao giờ `innerHTML`.

## 4. PR 2 (Linux): Lời nhắn hội chúng

```swift
public struct AudienceMessage: Sendable, Hashable, Codable, Identifiable {
    public enum Kind: String, Sendable, Codable, CaseIterable { case question, thanks, prayer }
    public enum Status: String, Sendable, Codable { case waiting, read, hidden }
    public var id: UUID
    public var kind: Kind
    public var text: String              // đã làm sạch, tối đa 500 ký tự
    public var name: String?             // tối đa 40 ký tự, không bắt buộc
    public var receivedAt: Date
    public var status: Status
    public var senderKey: String         // băm địa chỉ + mã buổi; không lưu địa chỉ thô
}

public actor AudienceInbox {
    public struct Limits: Sendable, Hashable { public var maxWaiting = 200; public var perSenderPer5Minutes = 3; public var perSenderPerSession = 15; public var minSecondsBetween = 10.0 }
    public enum SubmitResult: Sendable, Hashable { case accepted(UUID); case closed; case tooSoon(retryAfter: Int); case tooMany; case full; case invalid(String) }
    public init(limits: Limits = .init(), now: @escaping @Sendable () -> Date = { Date() })
    public func open(sessionCode: String)                 // mã 6 ký tự, đổi mỗi lần mở; nằm trong mã QR
    public func close()
    public func submit(kind: String, text: String, name: String?, code: String?, peerAddress: String) -> SubmitResult
    public func messages() -> [AudienceMessage]
    public func setStatus(_ status: AudienceMessage.Status, id: UUID)
    public func muteSender(of id: UUID)                   // bỏ mọi lời nhắn chờ của người gửi đó và chặn tới hết buổi
    public func clear()
    public var updates: AsyncStream<Int> { get }          // số lời nhắn đang chờ, cho màn điều khiển
}
```

`POST /live/messages`: thân JSON `{"kind":"prayer","text":"…","name":"…","code":"ABC123"}`, `Content-Type: application/json`, trần thân 4 KB (bộ đọc trả 413 khi vượt). Trả 202 khi nhận; 403 khi sai mã hoặc đang đóng; 429 kèm `Retry-After` khi quá nhịp; 400 khi sai dạng. Kiểm `Origin` cùng máy chủ (dùng `PeerPolicy.isAllowedOrigin`).

Làm sạch: chuẩn hoá NFC; bỏ ký tự điều khiển và ký tự ẩn hướng chữ; gộp khoảng trắng; tối đa 6 dòng; rỗng sau khi làm sạch thì `invalid`. Lời nhắn giống hệt lời nhắn đang chờ của cùng người gửi: coi như đã nhận, không thêm dòng. Hộp đầy (`maxWaiting`): `full`, trang báo "Hộp lời nhắn đang đầy, bạn thử lại sau".

**Không lọc nội dung tự động** (không chặn từ ngữ): người đọc là người duyệt. **Không ghi đĩa:** lời nhắn chỉ ở bộ nhớ, mất khi đóng app; không vào Nhật ký buổi nhóm, không vào `os.Logger`.

## 5. Tải và độ bền

- Trần người xem `maxViewers` (mặc định 300). Người thứ 301 dùng đường hỏi định kỳ, không bị từ chối nội dung.
- Mỗi lần đổi trang là một sự kiện nhỏ (dưới 2 KB) tới mọi người nghe; `AudienceHub` gộp các lần đổi cách nhau dưới 150 ms.
- Người nghe chậm: hàng chờ 8, tràn thì nhận `resync` và trang gọi `/live/state` (cơ chế sẵn của `SSEFanout`).
- Lỗi của trang hội chúng (cổng bận, quá tải, bảng đường lỗi) chỉ làm trang đó ngưng; đầu ra, remote web, phụ đề không ảnh hưởng. Tầng mạng chạy ở nền; luồng chính chỉ chép `AudienceInput` khi trang chiếu đổi.
- PR 3 phải đo: 300 kết nối SSE giả lập từ một máy khác trong 30 phút, kèm đổi trang mỗi 5 giây; CPU của app tăng không quá 3 điểm phần trăm, khung rớt không tăng. Không đạt thì hạ `maxViewers` mặc định và ghi số đo.
- `ConnectionPolicy` hiện giới hạn số kết nối mỗi địa chỉ: giữ nguyên cho `/live/` (một điện thoại không cần quá 2 kết nối).

## 6. Test bắt buộc

PR 1 (`AudienceWebTests`):

1. `AudienceStateBuilder`: bài hát, Kinh Thánh, trang thường (bị ẩn khi `showOtherSlides` tắt), Đóng băng, tập dượt, lớp trống ra đúng `kind`; `revision` chỉ tăng khi đổi.
2. Không rò: đầu vào có ghi chú trang, chữ Màn hình nhắc: không chuỗi nào xuất hiện trong JSON trạng thái.
3. Bảng đường: từng dòng của bảng ở mục 3.2, kể cả 304, 404 khi tắt, 405, `HEAD /live/events`.
4. Tiêu đề bảo mật có đủ trên mọi trả lời.
5. `AudienceHub`: người vào sau nhận ngay trạng thái hiện tại; nối lại bằng `Last-Event-ID`; người thứ `maxSubscribers + 1` nhận 503; `closeAll` gửi `closed`.
6. Gộp: 10 lần `publish` trong 100 ms ra không quá 2 sự kiện, sự kiện cuối là trạng thái cuối.
7. Yêu cầu hỏng (dùng bộ mẫu của `LocalWebTests`): đường dẫn dài, ký tự lạ, `..`: 400 hoặc 404, không sập.
8. Tài nguyên trang: `app.js` không chứa `innerHTML`, `eval`, địa chỉ ngoài (test quét chuỗi).
9. Hiệu năng (chỉ cảnh báo): `publish` tới 300 người nghe giả dưới 20 ms.

PR 2:

10. `submit`: nhận; sai mã; đang đóng; quá nhịp (lần 2 trong 10 giây, lần 4 trong 5 phút, lần 16 của buổi); hộp đầy; rỗng; 5 000 ký tự (cắt 500); ký tự điều khiển, ký tự đổi hướng chữ bị bỏ.
11. Trùng lời nhắn không thêm dòng; `muteSender` bỏ lời nhắn chờ và chặn tiếp.
12. `POST` thân 5 KB trả 413; sai `Content-Type` 400; `Origin` lạ 403.
13. `senderKey` không chứa địa chỉ thô; mở buổi mới thì khoá của cùng địa chỉ khác đi.
14. Lời nhắn chứa `<script>`: lưu nguyên chữ (không diễn giải), JSON trả cho màn điều khiển thoát đúng.
15. 1 000 lần gửi ngẫu nhiên có hạt giống từ 50 địa chỉ: số lời nhắn chờ không vượt trần, không sập.

Mọi lời nhắn mẫu trong test là câu bịa, không lấy nan đề thật.

## 7. PR 3, PR 4 (Mac), gọn

Sau mẫu M3 (`design/audience-web.html` ở 390, 820, 1280; ô "Lời nhắn hội chúng" trong `design/live.html`; Cài đặt › Tương tác).

**PR 3:** `AudienceBridge` (cạnh `RemoteBridge`): tạo `AudienceHub`, `AudienceRouter`; gắn vào `LocalWebServer` qua tuyến khác của `RemoteConnection` (mở rộng để giữ được luồng SSE nếu TP.7 PR 2 chưa làm; nếu đã làm thì dùng lại); chép `AudienceInput` khi trạng thái chiếu đổi (gộp 100 ms, như remote); Cài đặt › Tương tác: công tắc, các lựa chọn hiện gì, mã QR và địa chỉ (dùng `JoinInfo`), số người đang xem; nút "Chiếu mã QR" đưa mã lên lớp phủ của LED (dùng đường lớp phủ sẵn có; xem trước phải giống LED). Trang chỉnh theo mẫu.

**PR 4:** `AudienceInbox` nối vào; ô "Lời nhắn hội chúng" ở màn Trực tiếp theo mẫu: số đang chờ, danh sách (loại, giờ, tên, chữ), nút Chép, Đã đọc, Ẩn, "Chặn người gửi này", "Xoá hết"; công tắc mở, đóng nhận lời nhắn; tự đóng khi tắt trang. Không có nút "đưa lên LED" ở bản đầu: muốn chiếu thì người trực chép vào một trang (giữ nguyên tắc người quyết định, và tránh chiếu nhầm nan đề riêng tư).

### Danh sách thử tay

1. Bật trang, quét mã QR bằng điện thoại cùng Wi-Fi: trang mở, hiện "Đang chờ nội dung".
2. Chiếu một bài hát: điện thoại hiện đúng trang lời trong dưới 1 giây; sang trang thì đổi theo.
3. Chiếu một câu Kinh Thánh: có địa chỉ và nguyên văn. Chiếu một trang thông báo: điện thoại không hiện (mặc định).
4. Đóng băng, Xoá tất cả, bật tập dượt: điện thoại về "Đang chờ nội dung".
5. Tắt Wi-Fi điện thoại 20 giây rồi bật: tự nối lại, hiện đúng trang hiện tại.
6. Kiểm ba cỡ 390, 820, 1280: không tràn ngang, nút bấm đủ lớn.
7. Mở nhận lời nhắn, gửi một nan đề từ điện thoại: ô Lời nhắn hội chúng hiện trong 2 giây; LED không đổi gì.
8. Gửi liên tục 5 lần: lần sau bị báo chờ. Bấm "Chặn người gửi này": lời nhắn của máy đó biến mất.
9. Tắt trang ở Cài đặt: điện thoại báo trang đã đóng; remote web vẫn chạy.
10. Dùng công cụ giả lập 300 kết nối: số khung rớt ở màn điều khiển không tăng.

## 8. Tiêu chí xong

PR 1, PR 2: `scripts/check.sh --quick` xanh, test đạt, `docs/giao-thuc-trang-hoi-chung.md`, bản đồ mã, `.changes/`. PR 3, PR 4: mười bước thử tay, số đo tải ghi trong PR.

## 9. Câu hỏi còn mở (đã có mặc định ở README giai đoạn 7 mục 6, câu 4 và 5)

- Người dự có chung Wi-Fi không; cần phần nào.
- Có lưu lời nhắn sau buổi nhóm không (mặc định không).
- Trang có cần nền sáng cho người dùng ngoài trời không (mặc định theo trang phụ đề TP.7).
