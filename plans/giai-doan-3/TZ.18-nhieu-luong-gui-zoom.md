# TZ.18 Nhiều luồng hình gửi Zoom ("Cầu nối gửi")

**Model:** Opus 5.5 · **Nguồn:** lời Phuoc 2026-12-16 (19:40 giờ VN) "App có thể đẩy lên 3 luồng video (3 user) zoom không, 1 để chiếu, 2 cho camera"; (19:45) "3 luồng có thể cho người xem tự chọn hoặc đc ghim", "Thêm tên phụ trong phòng"; 2026-12-17 "Ok. Làm hết, nhanh" · **Phụ thuộc:** TZ.14 (gửi hình qua Cầu nối Chính, đã xong), TV.1 (camera, đã xong), TZ.6 (lõi luồng Zoom) · **Ước lượng:** PR 1 lõi 1,5 ngày; PR 2 Mac 3 đến 4 ngày; PR 3 tuỳ kết quả thử · **Chạy:** PR 1 Linux ngay, **không chờ PR 0**; PR 0 và PR 2 trên Mac · **Tệp nguy hiểm:** không. Không sửa `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`, `OutputLook.swift`, và PR 1 không sửa `Extensions/ZoomBridge/` (không phải đóng gói lại Kit).

Lập bằng Fable 5.2 ngày 2026-12-17. Đánh giá khả thi và ba phương án A, B, C nằm ở [nhieu-luong-gui-zoom-va-tach-nguoi.md](nhieu-luong-gui-zoom-va-tach-nguoi.md) mục 2; Phuoc chốt hướng A (ba người dự riêng, chấp nhận thêm tên trong phòng). Tệp này là đặc tả code của lõi.

Trong phòng Zoom có tới ba người dự của Hệ thống, mỗi người gửi một hình: ví dụ "Oneway Studio" (trang chiếu), "Oneway Studio Camera 1", "Oneway Studio Camera 2". Người xem tự ghim người mình muốn; chủ phòng làm tiêu điểm được. Buổi nhóm thường vẫn chạy một luồng như hôm nay; chỉ buổi cần mới bật thêm.

## 1. Dữ kiện đã đo và chưa đo

Đã đo ở bản thử Zoom SDK 2026-12-09 và 2026-12-10 (`docs/ket-qua-ban-thu-zoom-sdk.md`):

- Nhiều tiến trình SDK chạy cùng một máy: đã chạy cùng lúc 26 người dự ảo cùng gửi hình trên một MacBook.
- Mỗi người gửi 720p tốn 12 đến 15% một nhân; bên nhận thấy 1280×720 ở 27 đến 28 khung mỗi giây.
- `setExternalVideoSource` phải gọi sau khi vào phòng; 720p chỉ có khi tài khoản bật HD.
- 26 người dự ảo đó do `Tools/zoom-probe/nhieu-nguoi-gui.sh` mở, mỗi người một tên, và đều gửi được hình. Bản thử chạy trước khi có đường ZAK (TZ.17, 2026-12-11) nên suy ra họ vào **như khách** bằng JWT của ứng dụng; biên bản không ghi rõ câu này, PR 0 xác nhận lại khi thử (b).

Chưa thử, cần Phuoc làm chủ phòng (PR 0). Đặc tả có nhánh cho từng kết quả ở mục 5:

| Mã | Câu hỏi |
| --- | --- |
| (b) | Tiến trình thứ hai vào phòng bằng ZAK **cùng tài khoản** với Cầu nối Chính có được không. Diễn đàn Zoom ghi nhận: vào hai lần cùng thông tin thì chỉ bên đầu có hình |
| (c) | Gửi chia sẻ thô (`ZoomSDKRawDataShareSourceController`) cùng lúc với hình camera từ một tiến trình |
| (d) | Màn LED có rớt khung không khi ba tiến trình gửi chạy cùng app thật (LED 4K, Sân khấu Zoom đang nhận, ghi hình) trên Mac mini M4 |

Vì đường "khách" đã chạy thật với 26 người, **PR 1 lấy "khách" làm cách vào mặc định của Cầu nối gửi** và không phụ thuộc kết quả (b).

## 2. Quyết định thiết kế

### 2.1 Mô hình: "đội hình gửi" tối đa ba dòng

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một danh sách có thứ tự `ZoomSendLineup`, dòng đầu luôn là Cầu nối Chính, hai dòng sau là Cầu nối gửi 1 và 2; mỗi dòng có tên trong phòng, nguồn hình, công tắc** | Buổi thường (một dòng) giống hệt hôm nay; một chỗ duy nhất quyết định ai gửi gì; dễ lên giao diện thành ba hàng ở ô Zoom tab Gửi đi | Dòng đầu gắn với Cầu nối Chính nên không tắt riêng được hình của nó ở đây (đã có công tắc "Gửi hình" sẵn) |
| B. Ba Cầu nối gửi ngang hàng, tách khỏi Cầu nối Chính | Cầu nối Chính chỉ còn nhận | Bốn người dự trong phòng thay vì ba; đổi đường gửi đang chạy thật trong buổi nhóm |
| C. Mỗi camera tự có công tắc "gửi lên Zoom" | Ít khái niệm | Không đặt được luồng trang chiếu; tên trong phòng và thứ tự không có chỗ chỉnh |

**Chọn A.**

### 2.2 Nguồn hình của một dòng

```swift
public enum ZoomSendSource: Sendable, Hashable, Codable {
    case output(OutputTarget)      // .broadcast: "Hình gửi Zoom" (bố cục chọn ở tab Gửi đi); .program: "Màn LED"
    case camera(InputSourceID)     // một camera của máy, kể cả bí danh camera-main; hình sạch, phủ kín khung
}
```

- `.output(.stage)` không hợp lệ (màn nhắc không gửi ra ngoài): `repaired()` đổi về `.output(.broadcast)`.
- Luồng đã ghép "camera + lời" (phương án C của bản đánh giá) vẫn chọn được: đặt dòng đó là `.output(.broadcast)` và chọn bố cục "Camera, chữ dải dưới" như hôm nay.
- **Vì sao chưa có "một bố cục riêng cho từng dòng":** cảnh của một bố cục bất kỳ phải dựng từ `ShowState`, tức thêm vai đầu ra hoặc đụng tệp nguy hiểm. Hai giá trị trên dựng được từ cảnh đã xuất bản sẵn nên lõi nhỏ và an toàn. Ghi `docs/de-xuat.md`: "bố cục riêng cho từng luồng gửi Zoom".

Mặc định khi người dùng thêm dòng: dòng 2 là `.camera(.mainCamera)`, dòng 3 là camera kế tiếp trong danh sách (không có thì `.output(.program)`).

### 2.3 Tên trong phòng

- Dòng đầu: tên gốc như hôm nay ("Oneway Studio"), không đổi, vì chủ phòng và các quy tắc sẵn có nhận ra Hệ thống qua tên này.
- Dòng 2, 3: `tên gốc + " " + nhãn`. Nhãn mặc định theo nguồn: camera thì lấy tên camera trong danh sách Nguồn vào (ví dụ "Camera 1", "FX30"), `.output(.program)` là "Màn LED", `.output(.broadcast)` là "Trang chiếu". Người dùng sửa nhãn được.
- Cùng tiền tố nên ba người dự nằm cạnh nhau trong danh sách người dự của Zoom, dễ tìm để ghim.
- Nhãn: bỏ khoảng trắng đầu cuối, tối đa 24 ký tự (đếm ký tự, không đếm byte), rỗng thì về mặc định; trùng nhau thì dòng sau thêm " 2". Tên Cầu nối lưới hiện là "Oneway Studio 2, 3…": hàm đặt tên phải tránh trùng cả với các tên đó.

### 2.4 Số luồng chốt lúc nối phòng

Như quy tắc sẵn có của TZ.10: số Cầu nối không đổi giữa buổi (thêm Cầu nối là thêm người vào phòng). Giữa buổi được đổi **nguồn hình** của một dòng (đổi cảnh, không rời phòng) và **bật tắt hình** của dòng đó (người dự còn trong phòng, hình tắt). Thêm, bớt dòng hoặc đổi nhãn có hiệu lực ở lần vào phòng sau; giao diện phải nói rõ điều này.

### 2.5 Cầu nối gửi không nghe, không nói, không nhận hình

Cầu nối gửi vào phòng **không nối tiếng** (không loa, không micro) và không đăng ký nhận luồng nào. Thiếu điều này thì tiếng phòng phát ra hai, ba lần và vọng lại. Tiếng gửi lên phòng vẫn chỉ đi qua Cầu nối Chính như hôm nay.

### 2.6 Hệ thống không được nhìn thấy chính mình

Ba người dự của Hệ thống hiện trong danh sách người dự mà Cầu nối Chính nhận về. Nếu không loại ra, Sân khấu Zoom sẽ đưa camera của chính hội trường lên LED, bộ theo dõi người nói có thể chọn chúng, và dòng "Đang hiện N trên M người bật camera" đếm sai. Lõi đã có sẵn chỗ loại (`ZoomDemandInputs.ownIDs`, tham số `excluded` của `ActiveSpeakerTracker` và `StageState`); PR 1 thêm hàm tính tập mã này (mục 3.4).

### 2.7 Nhường LED khi máy bận

Thứ tự ưu tiên đã hứa với Phuoc: màn LED, hình gửi chính, bản ghi, luồng gửi phụ, tách nền. Luồng phụ hạ tần số khung trước, rồi tạm tắt hình; dòng đầu không bao giờ bị bộ điều tiết này đụng tới (mục 3.5).

## 3. PR 1 (Linux): lõi

Tất cả trong `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/`, hàm thuần, không đồng hồ riêng, không I/O.

### 3.1 `ZoomBridgeRole` (`ZoomStreamBudget.swift`)

```swift
case send(Int)      // "Cầu nối gửi N", N từ 1. Thêm SAU case grid để thứ tự so sánh cũ không đổi
```

- `displayName`: "Cầu nối gửi N". `participantName(base:)`: `"\(base) Camera \(N)"` (chỉ là mặc định khi không có đội hình; tên thật lấy từ `ZoomSendLineup`).
- `ZoomReceiveConfig.bridges` **không** chứa vai `send`; `ZoomSubscriptionPlanner` gặp ngân sách của vai `send` thì coi là 0 luồng. Thêm test: kế hoạch nhận không bao giờ giao luồng cho vai `send`.
- Mã hoá tự sinh của enum giữ nguyên dạng cũ cho `main`, `grid`; thêm test khứ hồi và test JSON cũ.
- Thêm case vào enum có thể làm vỡ `switch` vét cạn ở mã chỉ dựng trên Mac (`App/`, `Extensions/`), CI Linux không bắt được. Trước khi đẩy: `grep -rn "ZoomBridgeRole\|\.grid(" App Extensions` và thêm nhánh cho mọi `switch` tìm thấy (lúc viết đặc tả, `App/` chỉ truyền vai qua, không `switch`). Ghi việc này vào mô tả PR để thread Mac chạy `scripts/check.sh --full` xác nhận.

### 3.2 `ZoomSendLineup.swift` (tệp mới)

```swift
public struct ZoomSendLine: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var source: ZoomSendSource
    public var label: String?          // nil: nhãn mặc định theo nguồn. Dòng đầu bỏ qua
    public var isEnabled: Bool         // tắt: dòng 2, 3 không vào phòng; dòng đầu luôn coi là bật
}
public struct ZoomSendLineup: Sendable, Hashable, Codable {
    public static let maxLines = 3
    public static let standard: ZoomSendLineup     // một dòng: .output(.broadcast), đúng hành vi hôm nay
    public var lines: [ZoomSendLine]               // dòng đầu là Cầu nối Chính
    public func repaired() -> ZoomSendLineup
    public func role(of line: ZoomSendLine.ID) -> ZoomBridgeRole?          // .main, .send(1), .send(2)
    public var activeRoles: [ZoomBridgeRole] { get }                       // các dòng đang bật, Chính đứng đầu
    public func participantName(for role: ZoomBridgeRole, base: String,
                                cameraNames: [InputSourceID: String], reserved: Set<String>) -> String
}
```

- `repaired()`: rỗng thì về `standard`; cắt còn 3 dòng; `id` trùng thì cấp mới; nguồn `.output(.stage)` về `.output(.broadcast)`; hai dòng cùng một nguồn thì **vẫn cho** (người dùng có thể cố ý) nhưng `ZoomSendLineup.warnings` trả một cảnh báo "Hai luồng đang gửi cùng một hình"; nhãn chuẩn hoá theo mục 2.3.
- Vai của dòng tính theo **vị trí trong các dòng 2, 3**, không theo dòng đang bật: tắt dòng 2 thì dòng 3 vẫn là `send(2)` (tên và tiến trình không nhảy).
- Giải mã khoan dung: thiếu hay hỏng trường nào về mặc định; phần tử có `source` loại lạ bị bỏ; cả tệp hỏng về `standard`. Bản app cũ không biết khoá này nên không ảnh hưởng. Chừa chỗ cho PR 3: thêm trường tuỳ chọn về sau (ví dụ "gửi bằng đường chia sẻ") không làm vỡ tệp đã lưu.
- Lưu ở cài đặt của **máy** (khoá `zoom.send.lineup`, cùng chỗ với `zoom.rooms`), không vào thư viện: camera là của từng máy. Việc đọc ghi `UserDefaults` thuộc PR 2.

### 3.3 `ZoomSendScene.swift` (tệp mới)

```swift
public enum ZoomSendScene {
    /// Cảnh mà một dòng gửi lên phòng, dựng từ cảnh đã xuất bản. Không bao giờ chứa hình nhận về từ Zoom.
    public static func scene(for line: ZoomSendLine, name: String, publication: ScenePublication,
                             canvas: PixelSize, provider: any ShowContentProvider) -> RenderScene
}
```

| Nguồn | Cảnh |
| --- | --- |
| `.output(.broadcast)` | `publication.broadcast` nguyên vẹn (vốn đã bỏ nguồn Zoom) |
| `.output(.program)` | `publication.program` sau khi **bỏ mọi lớp `kind == .zoom` không phải lớp camera** (`SceneResolver.isCameraLayer`), để Sân khấu Zoom trên LED không quay vòng lên phòng. Bỏ xong mà không còn lớp nào thì thêm nền đen |
| `.camera(id)` | Khung vẽ `canvas` (mặc định 1280×720): nền đen, một mục `.input` phủ kín, `.fill`, lấy từ `provider.inputRef(for: id)`; không có `cutout`. Lớp `kind: .zoom`, `contentID` theo mã thật của camera |
| `.camera(id)` khi máy không có camera đó | Nền đen và một dòng chữ nhỏ giữa khung: tên người dự của dòng (`name`). Người xem thấy thẻ tên thay vì khung đen vô danh; camera cắm lại thì cảnh tự có hình (cảnh dựng lại mỗi lần xuất bản) |

- Hàm chỉ đọc cảnh và `provider`, không đọc `ShowState`. `revision` lấy theo `publication` để bộ trộn nhận ra thay đổi.
- Lưu ý cho PR 2 (không thuộc PR 1): `publication.program` dựng trên khung vẽ của màn LED, có thể không phải 16:9 và có "phần khuất dưới" (TB.4). Khi vẽ vào bề mặt 1280×720 phải giữ tỉ lệ, viền đen. Vì vậy **mặc định của luồng trang chiếu là `.output(.broadcast)`**, không phải Màn LED.

### 3.4 `ZoomOwnParticipants` (trong `ZoomSendLineup.swift` hoặc tệp riêng)

```swift
public enum ZoomOwnParticipants {
    /// Mã người dự là các Cầu nối khác của Hệ thống: lấy theo mã mỗi Cầu nối tự báo; Cầu nối nào chưa báo thì khớp
    /// đúng tên (so sau khi chuẩn hoá NFC, bỏ khoảng trắng đầu cuối).
    public static func ids(in roster: ZoomRoster, reported: [ZoomBridgeRole: UInt32], names: Set<String>) -> Set<UInt32>
}
```

- Kết quả đưa vào `ZoomDemandInputs.ownIDs`, `excluded` của `ActiveSpeakerTracker` và của `StageState`, và phép đếm "N trên M người bật camera" (`ZoomReceiveFeedback`). PR 1 thêm test ở cả bốn chỗ với một danh sách người dự có ba người dự của Hệ thống: không ai trong số đó lên Sân khấu, được chọn làm người nói, được xin luồng, hay được đếm.
- Khớp tên chỉ là đường lùi trong vài giây đầu: người dự thật trùng đúng tên "Oneway Studio Camera 1" sẽ bị loại nhầm cho tới khi Cầu nối gửi báo mã. Chấp nhận, ghi chú trong mã.

### 3.5 Bộ điều tiết `ZoomSendGovernor.swift` (tệp mới)

```swift
public enum ZoomSendTier: Int, Sendable, Comparable, Codable {
    case paused = 0     // tạm tắt hình của dòng (người dự còn trong phòng)
    case low = 10       // 8 khung mỗi giây
    case reduced = 20   // 15 khung mỗi giây
    case full = 30      // 25 khung mỗi giây. Số cách quãng để chèn bậc mới (mục 5) không đổi giá trị đã lưu
}
public struct ZoomSendGovernor: Sendable {
    public init(roles: [ZoomBridgeRole], tuning: ZoomSendTuning = .standard)   // tuning có startTier, maxLines (mục 5)
    public mutating func observe(pressure: OutputPressure, backlog: [ZoomBridgeRole: Int], now: Duration)
    public mutating func reset(now: Duration)
    public func tier(of role: ZoomBridgeRole) -> ZoomSendTier      // .main luôn .full
    public func frameRate(of role: ZoomBridgeRole) -> Double
    public var notice: ZoomSendNotice? { get }
}
```

- `OutputPressure` là kiểu dùng chung, định nghĩa ở [TV.5](TV.5-tach-nen-nguoi.md) mục 3.6 (`CoreModel/Render/OutputPressure.swift`). PR nào merge trước thì thêm tệp đó đúng theo mục ấy; PR sau dùng lại.
- `backlog`: số khung của dòng đó bị bỏ vì Cầu nối chưa kịp nhận, trong 1 giây gần nhất (PR 2 cấp).

| Việc | Điều kiện | Kết quả |
| --- | --- | --- |
| Hạ | `pressure` từ `strained` trở lên suốt 5 giây (tách nền của TV.5 nhường trước ở giây thứ 2), hoặc `backlog` của một dòng phụ trên 5 khung mỗi giây suốt 5 giây | Hạ **một bậc cho dòng phụ cuối cùng còn trên `paused`** tính từ dưới danh sách lên (dòng 3 trước, rồi dòng 2). Áp lực do `backlog` thì chỉ hạ đúng dòng đó |
| Hạ gấp | `pressure == .overloaded` suốt 2 giây | Mọi dòng phụ xuống `low`; còn `overloaded` thêm 3 giây thì `paused` |
| Nâng | `pressure == .normal` và không `backlog` suốt 30 giây | Nâng một bậc cho dòng phụ **đầu tiên** chưa `full` (dòng 2 trước) |
| Nâng hụt | Phải hạ lại trong 15 giây sau khi nâng | Thời gian chờ lần nâng sau gấp đôi (30, 60, 120 giây, tối đa 10 phút) |
| Dòng đầu | Luôn `full` | Bộ điều tiết này không bao giờ đụng hình gửi chính |

- Mỗi lần gọi `observe` chỉ đổi tối đa một bậc của một dòng (trừ "hạ gấp"), và hai lần đổi cách nhau ít nhất 2 giây: không dao động.
- `ZoomSendNotice`: `.reduced(role)` ("Luồng … đang gửi ít khung hơn vì máy bận"), `.paused(role)` ("Luồng … tạm tắt hình vì máy bận. Hệ thống tự bật lại khi máy rảnh").
- Chỉ hạ tần số khung, **không hạ cỡ hình**: bản thử cho thấy Zoom chỉ nhận một danh sách cỡ nhất định (320×180, 640×480, và 1280×720 khi bật HD), gửi cỡ khác bị từ chối. Bậc "640×480" chỉ thêm nếu PR 0 cho thấy đổi cỡ giữa chừng an toàn (mục 5).

### 3.6 Kế hoạch vào phòng và trạng thái

```swift
public enum ZoomJoinIdentity: String, Sendable, Codable { case account, guest }   // account: ZAK như TZ.17
public struct ZoomSendJoinStep: Sendable, Hashable {
    public var role: ZoomBridgeRole
    public var name: String
    public var identity: ZoomJoinIdentity
    public var delay: Duration          // kể từ lúc Cầu nối Chính vào phòng xong
    public var connectsAudio: Bool      // chỉ .main
    public var receivesVideo: Bool      // chỉ .main
}
public enum ZoomSendJoinPlan {
    public static func steps(lineup: ZoomSendLineup, base: String, cameraNames: [InputSourceID: String],
                             mainIdentity: ZoomJoinIdentity, sendIdentity: ZoomJoinIdentity = .guest,
                             reserved: Set<String>) -> [ZoomSendJoinStep]
}
```

- Cầu nối Chính vào trước; Cầu nối gửi chỉ bắt đầu vào **sau khi Chính đã ở trong phòng**, cách nhau 2 giây (`delay` 0 giây, 2 giây). Chính không vào được thì không Cầu nối gửi nào vào.
- `sendIdentity` mặc định `.guest` (đường đã đo). `.account` chỉ được dùng sau khi nhánh (b) cho phép (mục 5); tham số có sẵn để PR 2 không phải sửa lõi.
- Mỗi Cầu nối gửi có `ZoomBridgeRestartPolicy` riêng (đã có: 1, 2, 5 giây; quá 3 lần trong 60 giây thì dừng). Một Cầu nối sập hay bị mời ra không ảnh hưởng hai Cầu nối kia và không ảnh hưởng đầu ra nào.

```swift
public enum ZoomSendLineStatus: Sendable, Hashable {
    case off                                // dòng tắt, hoặc chưa vào phòng
    case joining
    case waitingRoom                        // đang ở phòng chờ, cần chủ phòng cho vào
    case waitingToSend                      // đã vào, chờ Zoom cho gửi
    case sending(width: Int, height: Int, tier: ZoomSendTier)
    case sourceMissing                      // đang gửi thẻ tên vì camera chưa sẵn sàng
    case rejected(ZoomSendRejection)        // .signInRequired, .removedByHost, .roomLocked, .other
    case failed                             // hết lượt thử lại
}
public struct ZoomSendSummary: Sendable, Hashable {
    public init(lineup: ZoomSendLineup, statuses: [ZoomBridgeRole: ZoomSendLineStatus])
    public var sendingCount: Int { get }
    public var title: String { get }        // "Đang gửi 3 luồng", "Đang gửi 2 trên 3 luồng", "Không gửi"
    public var needsAttention: Bool { get } // có dòng waitingRoom, rejected, failed
}
```

Câu hướng dẫn theo trạng thái (lên giao diện ở PR 2, chữ nằm ở lõi để test được): `waitingRoom`: "Đang ở phòng chờ. Nhờ chủ phòng cho "…" vào"; `signInRequired`: "Phòng chỉ cho người đã đăng nhập. Tắt mục đó trong cài đặt phòng Zoom, hoặc chỉ gửi một luồng"; `removedByHost`: "Chủ phòng đã mời "…" ra. Hệ thống không tự vào lại"; `roomLocked`: "Phòng đã khoá".

Bị chủ phòng mời ra thì **không tự vào lại** (khác với sập): tôn trọng chủ phòng và tránh vòng lặp vào ra.

### 3.7 Tài liệu và ghi chú đi kèm PR 1

- `docs/thuat-ngu.md` (chỉ thêm dòng): "Cầu nối gửi | `ZoomBridgeRole.send` | Người dự phụ gửi hình"; "Đội hình gửi | `ZoomSendLineup` | Danh sách luồng gửi Zoom".
- `docs/ban-do-ma.md` mục 1, thêm dòng tra: "Camera của hội trường hiện trên Sân khấu Zoom", "Luồng gửi thứ hai, thứ ba không vào phòng", "Luồng gửi phụ giật hoặc tự tắt hình" trỏ tới ba tệp mới. Chạy `scripts/ban-do.py --sync`.
- `Packages/TrinhChieuCore/Sources/CoreModel/CLAUDE.md`: thêm các tệp mới và kiểu chính vào mục Zoom.
- `docs/de-xuat.md`: "Bố cục riêng cho từng luồng gửi Zoom".
- `.changes/tz18-cau-noi-gui-loi.md` (`minor`).
- `plans/CHECKLIST.md` mục 4.5.

### 3.8 Test của PR 1

- **Vai:** thứ tự so sánh `main < grid(1) < grid(4) < send(1) < send(2)`; khứ hồi JSON; JSON cũ của `main`, `grid` đọc như trước; bộ chia luồng nhận không giao gì cho `send`.
- **Đội hình:** `standard` cho đúng một bước vào phòng giống hôm nay; 0, 1, 3, 7 dòng; `id` trùng; nguồn `.stage`; nhãn rỗng, toàn khoảng trắng, 200 ký tự, có dấu tiếng Việt tổ hợp (chuẩn hoá NFC), hai nhãn trùng, nhãn trùng tên Cầu nối lưới; tắt dòng 2 thì dòng 3 vẫn `send(2)`; JSON hỏng, phần tử có loại nguồn lạ, tệp rỗng.
- **Cảnh:** `.output(.broadcast)` trả đúng cảnh gửi đi; `.output(.program)` khi LED đang ghim Sân khấu Zoom: không còn mục `.input` nào có mã Zoom, lớp camera theo vùng còn nguyên; `.program` chỉ có lớp Zoom: còn nền đen; `.camera` có và không có camera; bí danh `camera-main`; khung vẽ 1280×720 và 640×480.
- **Chính mình:** bốn chỗ ở mục 3.4; mã tự báo thắng khớp tên; người dự thật trùng tên chỉ bị loại khi Cầu nối chưa báo mã.
- **Bộ điều tiết:** `normal` suốt 10 phút: mọi dòng `full`; `strained` liên tục: dòng 3 xuống từng bậc tới `paused` rồi mới tới dòng 2; dòng đầu không bao giờ đổi; `overloaded`: hạ gấp; hồi phục theo thứ tự ngược, có gấp đôi thời gian chờ khi nâng hụt; `backlog` riêng dòng 2 chỉ hạ dòng 2; đội hình một dòng: không làm gì; thời điểm đi lùi, số âm không làm sập. Test tính chất với hạt giống cố định: không hai lần đổi bậc trong 2 giây (trừ hạ gấp). Không đặt `#expect` trong vòng lặp lớn.
- **Kế hoạch vào phòng và tóm tắt:** thứ tự, độ trễ, chỉ Chính nối tiếng và nhận hình; chuỗi `title` cho từng tổ hợp trạng thái.

### 3.9 Tiêu chí nghiệm thu PR 1

| # | Tiêu chí | Kiểm bằng |
| --- | --- | --- |
| 1 | Đội hình mặc định cho hành vi y như bản đang chạy | Test `standard` |
| 2 | Không cảnh gửi nào chứa hình nhận về từ Zoom | Test cảnh |
| 3 | Người dự của Hệ thống không lên Sân khấu, không được xin luồng, không được đếm | Test mục 3.4 |
| 4 | Hình gửi chính không bao giờ bị bộ điều tiết hạ | Test tính chất |
| 5 | Một Cầu nối gửi hỏng không đổi trạng thái của Cầu nối khác | Test tóm tắt và chính sách thử lại theo từng vai |
| 6 | `scripts/check.sh --quick` và `scripts/ban-do.py --check` xanh; `App/` vẫn biên dịch | CI `core.yml`; thread Mac chạy `scripts/check.sh --full` |

## 4. PR 0 và PR 2 (Mac)

**PR 0, bản thử bằng `Tools/zoom-probe`, cần Phuoc làm chủ phòng khoảng 20 phút.** Kịch bản: (a) app thật đang chiếu LED và nhận Sân khấu Zoom, mở thêm hai người dự ảo gửi 720p, đo số khung LED rớt trong 5 phút có và không có hai người đó, trên MacBook rồi Mac mini; (b) người dự thứ hai vào bằng ZAK cùng tài khoản: có vào được không, bên nào có hình, bên đầu có bị đẩy ra không; (c) một tiến trình gửi hình camera và chia sẻ thô cùng lúc, ghi cỡ và tần số khung bên nhận; (e) phòng bật phòng chờ và bật "chỉ người đã đăng nhập": khách thấy gì, SDK trả mã gì; (g) đổi cỡ gửi giữa chừng từ 1280×720 xuống 640×480 rồi lên lại. Kết quả ghi vào `docs/ket-qua-ban-thu-zoom-sdk.md`.

**PR 2** (phác, chi tiết chốt sau PR 0):

- `ZoomSendController` thành bộ điều khiển đội hình: mỗi dòng một đầu ra bề mặt riêng (`zoom-send`, `zoom-send-2`, `zoom-send-3`), mỗi dòng một `ZoomBridgeClient` với vai của nó. `RenderEngine` cần nhận cảnh cho đầu ra bề mặt không thuộc ba vai sẵn có (hộp thư cảnh theo mã đầu ra); cảnh lấy từ `ZoomSendScene.scene`.
- Cần kiểm đầu tiên: dịch vụ XPC của Cầu nối hiện mở theo tên dịch vụ; phải chắc mỗi Cầu nối gửi là **một tiến trình riêng** (crash không kéo nhau), nếu cần thì bật chế độ nhiều bản của dịch vụ XPC hoặc mở tiến trình chủ theo vai.
- Lệnh `configure` cần thêm cờ "không nối tiếng, không nhận hình" và Cầu nối báo mã người dự của chính nó: đổi `Extensions/ZoomBridge/`, **phải đóng gói lại Kit trước khi phát hành**.
- Tần số khung theo `ZoomSendGovernor.frameRate(of:)`; `paused` thì gỡ đầu ra bề mặt và báo Cầu nối tắt hình.
- Giao diện ba hàng ở ô Zoom tab Gửi đi: cần mẫu `design/` và Phuoc duyệt trước khi code.
- Lưu đội hình ở `UserDefaults`, đưa vào Xuất / Nhập cấu hình (TC.1) nếu bộ xuất liệt kê khoá.

## 5. Nhánh theo kết quả PR 0

| Phép thử | Kết quả | Việc làm |
| --- | --- | --- |
| (b) ZAK cùng tài khoản cho người dự thứ hai | Vào được, cả hai có hình, không ai bị đẩy | PR 2 thêm lựa chọn "Vào bằng tài khoản Zoom" cho Cầu nối gửi (`sendIdentity = .account`): đi thẳng qua phòng chờ. Lõi không đổi |
| | Bên sau không có hình, hoặc bên đầu bị đẩy ra | Giữ mặc định `.guest`, ẩn lựa chọn. Phòng có phòng chờ: dòng hiện `waitingRoom`; PR 2 cho Cầu nối Chính (đang là chủ hoặc đồng chủ phòng nhờ ZAK) **tự cho vào** đúng các tên trong đội hình nếu SDK cho phép, không thì chủ phòng bấm cho vào một lần mỗi buổi. Lõi không đổi |
| (e) Phòng chỉ cho người đã đăng nhập | Khách bị từ chối | Dòng hiện `rejected(.signInRequired)` kèm câu hướng dẫn ở mục 3.6; hình gửi chính không ảnh hưởng. Lõi không đổi |
| (c) Chia sẻ thô cùng lúc với hình camera | Chạy được và nét hơn rõ | Mở PR 3: dòng có thêm lựa chọn "Gửi bằng đường chia sẻ" (một trường tuỳ chọn mới trong `ZoomSendLine`, đã chừa chỗ ở mục 3.2). Khi đó luồng trang chiếu và camera 1 có thể đi chung Cầu nối Chính, chỉ còn hai người dự. Vẫn không làm mặc định vì chiếm chỗ chia sẻ của diễn giả từ xa |
| | Không chạy, hoặc không hơn | Không làm PR 3; ghi kết luận vào `docs/de-xuat.md` |
| (d) LED khi ba luồng cùng gửi | Không rớt thêm khung | Trần 3 dòng như đặc tả |
| | Rớt khung nhưng hết khi dòng phụ xuống 15 khung mỗi giây | Đặt bậc xuất phát của dòng phụ là `reduced` trên máy đó (tham số `ZoomSendTuning.startTier`, PR 1 khai báo sẵn, mặc định `full`) |
| | Vẫn rớt khung khi dòng phụ ở `low` | Trần trên máy đó là 2 dòng (`ZoomSendTuning.maxLines`, PR 1 khai báo sẵn, mặc định 3); giao diện ghi rõ lý do. Buổi cần ba góc thì dùng luồng đã ghép và đổi bố cục bằng nút |
| (g) Đổi cỡ gửi giữa chừng | An toàn | Thêm bậc 640×480 vào giữa `reduced` và `low` (giá trị số của `ZoomSendTier` đã cách quãng để chèn) |
| | Không an toàn | Giữ nguyên: chỉ hạ tần số khung |

Ghi chú cho người code PR 1: vì nhánh (d), `ZoomSendTuning` phải có `startTier` (mặc định `full`) và `maxLines` (mặc định 3) ngay từ PR 1, kèm test cho `startTier == .reduced` và `maxLines == 2` (dòng thứ ba không có bước vào phòng).

## 6. Không làm trong task này

Bố cục riêng cho từng luồng; hơn ba luồng gửi; gửi tiếng riêng theo từng luồng; đổi tên người dự giữa buổi; tự ghim hay tự làm tiêu điểm trong phòng thay chủ phòng (cần quyền chủ phòng, để sau khi (b) có kết quả); gửi luồng lên nền tảng khác ngoài Zoom.
