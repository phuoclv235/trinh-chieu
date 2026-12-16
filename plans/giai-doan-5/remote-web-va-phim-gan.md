# Giai đoạn 5 (đợt đầu): Remote web và phím tắt gán được (ĐC13)

**Model:** đặc tả Fable 5.2; code Opus 5.5 · **Nguồn:** Phuoc 2026-12-15 "Đồng ý thứ tự theo đề xuất" (CHECKLIST mục 1 và 4.5, việc số 2); ĐC13 ở `docs/doi-chieu-tinh-nang.md` · **Phụ thuộc:** TP.7 PR 1 (`CaptionWeb`, đã merge), TD.7 PR 1 (`QuickBoard`), TD.4 PR 1b (`runMacro`), TD.2 (Khoá) · **Ước lượng:** lõi 8 ngày, Mac 7 ngày, mẫu 2 ngày · **Trạng thái:** chờ Phuoc trả lời mục 5 và duyệt mẫu (PR M1) trước mọi PR giao diện.

Không thêm thư viện ngoài. Không sửa `ShowCommand.swift`, `ShowState.swift`, `RenderScene.swift`, `CoreModel/Document/*`. Tệp nguy hiểm duy nhất bị đụng: `docs/thuat-ngu.md` (thêm dòng, mục 2.7).

## 1. Phạm vi và đối chiếu

**Làm:** (a) trang web điều khiển mở trên điện thoại, máy tính bảng trong Wi-Fi của Hội Thánh: sang trang, chọn mục chương trình, xoá lớp, Bảng bấm nhanh, đổi Cảnh, xem trang đang chiếu và trang kế; (b) bảng phím tắt sửa được cho các phím của chế độ Trực tiếp, gán phím cho Thao tác nhanh, ô Bảng bấm nhanh, Cảnh; (c) một lớp "hành động điều khiển" chung (`ControlAction`) để phím, remote web, và sau này MIDI, Stream Deck, OSC cùng gọi.

**Không làm đợt này:** MIDI, OSC, Stream Deck (TL.11 và phần còn lại của giai đoạn 5, nhưng mô hình ở mục 3 đã chừa chỗ); ĐC14 gửi lệnh ra thiết bị; API công khai cho bên thứ ba; truy cập từ ngoài mạng nội bộ; ảnh thu nhỏ trang chiếu trên remote (đợt sau, cần Metal); soạn nội dung từ remote; đổi phím của menu chuẩn macOS (`⌘Q`, `⌘,`, `⌘Z` trong ô chữ).

| Phần mềm | Cách làm | Rút ra cho Hệ thống |
| --- | --- | --- |
| ProPresenter | Ứng dụng remote riêng + API mạng, mật khẩu chung, hai quyền "Điều khiển" và "Quan sát"; phím gán được cho từng trang, từng macro | Hai quyền là đủ; ghép từng thiết bị (thu hồi được từng máy) tốt hơn một mật khẩu chung |
| vMix | Web Controller trong mạng nội bộ, không cần cài; "Shortcuts" một bảng chung cho phím, MIDI, X-Keys | Trang web không cài đặt; một bảng gán chung cho mọi loại nút (đúng ĐC13) |
| OBS | obs-websocket có mật khẩu; Hotkeys gán mọi hành động, cho nhiều phím một hành động, báo trùng | Báo trùng ngay lúc gán; nhiều phím cho một hành động (Hệ thống đã có: `→`, `Space`, `↓`, `PageDown`) |

Hơn cả ba: ghép bằng mã QR hoặc mã PIN một lần, thu hồi từng thiết bị, quyền "Chỉ sang trang" cho điện thoại của Mục sư, chống bấm đúp khi Wi-Fi chập chờn (mục 2.4).

## 2. Kiến trúc remote web

### 2.1 Module

```
CoreModel/Control/        ControlAction, KeyChord, ControlBinding...   (mới, Linux)
LocalWeb   (target mới)   HTTPRequest, HTTPRequestParser, WebResponse, ConnectionPolicy, JoinInfo, SSEFanout
CaptionWeb ──dùng──► LocalWeb      (chỉ còn hub phụ đề, bảng đường, trang phone)
ControlWeb (target mới) ──dùng──► LocalWeb, CoreModel
App/TrinhChieu/Web/       LocalWebServer (NWListener), RemoteBridge, RemoteDeviceStore (Keychain)
App/TrinhChieu/Environment/AppEnvironment+ControlActions.swift   perform(_: ControlAction, origin:)
```

- **Dùng lại `CaptionWeb`:** bộ đọc HTTP, hằng tầng mạng, chọn địa chỉ cho mã QR và cơ chế phát SSE (bộ đệm 256 sự kiện, hàng đợi riêng 64, đầy thì `resync`, nối lại bằng `Last-Event-ID`) chuyển sang target `LocalWeb`. Phần phát chung tách khỏi `CaptionBroadcastHub` thành `SSEFanout<Channel>` (actor); `CaptionBroadcastHub` giữ nguyên API công khai, bên trong gọi `SSEFanout`. Tệp mẫu `Tests/CaptionWebTests/Fixtures/sse-vi.txt` phải giữ nguyên từng byte.
- **Bộ đọc HTTP nhận thân có giới hạn:** `HTTPRequestParser(bodyLimit: Int = 0)`. Mặc định 0 giữ hành vi TP.7 (có thân là `400`). Remote dùng 4.096 byte, chỉ nhận `Content-Length` (không `Transfer-Encoding`), quá thì `413`. `HTTPRequest` thêm `body: Data` (mặc định rỗng).
- **Một máy chủ, một cổng (8717 đến 8726), hai bảng đường:** `/…` là trang phụ đề (công khai, chỉ đọc, như TP.7); `/remote/…` là điều khiển (phải ghép). `LocalWebServer` là tầng mạng mà TP.7 PR 2 đang thiếu: làm một lần ở PR X3, TP.7 PR 2 chỉ còn mã QR và ghép vào phiên dịch. Hai phần bật tắt độc lập; **remote mặc định tắt**.
- **Vì sao SSE + POST, không WebSocket:** dùng lại nguyên phần đã test trên Linux; qua được mọi trình duyệt điện thoại; lệnh là yêu cầu ngắn có trả lời rõ (đã chạy, bị bỏ qua vì sao). `NWProtocolWebSocket` chỉ test được trên Mac. WebSocket để dành cho ĐC14 (phát sự kiện cho phần mềm khác).

### 2.2 Đường (hợp đồng, ghi vào `docs/giao-thuc-remote-web.md`)

| Đường | Cần mã thiết bị | Trả |
| --- | --- | --- |
| `GET /remote/`, `/remote/app.js`, `/remote/app.css` | Không | Trang (tĩnh, `ETag`), không chứa dữ liệu buổi nhóm |
| `POST /remote/pair` thân `{"code":"482913","name":"iPhone"}` | Không | `200 {"token":"…","deviceID":"…","role":"advance"}`; sai mã `403`; bị chặn `429` kèm `Retry-After` |
| `GET /remote/events?t=<token>` | Có | SSE: `resync`, `state`, `content`, `revoked` |
| `GET /remote/state` | Có (`Authorization: Bearer`) | Thân của `resync` (dự phòng khi SSE bị chặn) |
| `POST /remote/do` thân `{"seq":41,"action":{"type":"next"}}` | Có | `200 {"result":"applied"}` hoặc `{"result":"ignored","reason":"locked"}`; quyền không đủ `403`; dồn ứ `429` |
| `POST /remote/unpair` | Có | Thiết bị tự gỡ |

`EventSource` không đặt được tiêu đề nên luồng nhận mã qua `?t=`; máy chủ không ghi đường dẫn vào nhật ký, mọi trả lời `Cache-Control: no-store`. Tiêu đề an toàn như TP.7 (`Content-Security-Policy: default-src 'self'`, `nosniff`, `no-referrer`), không cookie, không tiêu đề CORS.

### 2.3 Xác thực và giữ trong mạng nội bộ

Phần thuần ở `ControlWeb`: `PairingRegistry` (actor), `PeerPolicy`, `RemoteRole`.

1. **Ghép:** ở Cài đặt > Điều khiển từ xa bấm "Ghép thiết bị": hiện mã QR (`http://<ip>:<cổng>/remote/#c=<mã>`, mã nằm sau `#` nên không đi qua mạng khi tải trang) và mã PIN 6 chữ số để gõ tay. Mã dùng một lần, sống 2 phút, chỉ hiện trên màn điều khiển, không bao giờ lên LED hay màn hình nhắc. Ghép xong: máy chủ cấp **mã thiết bị** 32 byte ngẫu nhiên (`SystemRandomNumberGenerator`, hex), trang lưu ở `localStorage`; màn điều khiển báo nhẹ "Đã ghép <tên>".
2. **Chống dò mã:** 5 lần sai từ một địa chỉ thì chặn địa chỉ đó 5 phút; 20 lần sai toàn cục thì huỷ mã đang mở. So mã bằng phép so thời gian hằng (`ConstantTime.equal`). Tối đa 8 thiết bị đã ghép.
3. **Quyền (`RemoteRole`):** `advance` (chỉ `next`, `previous`; mặc định khi ghép), `operator` (toàn bộ bảng 2.4). Đổi quyền, đổi tên, gỡ từng thiết bị, "Gỡ mọi thiết bị" ở Cài đặt; gỡ là luồng của máy đó nhận `revoked` và đóng ngay.
4. **Lưu:** danh sách thiết bị (mã, tên, quyền, ngày ghép, lần cuối thấy) trong Keychain, mục `remote.devices`; không nằm trong `AppSettings`, không xuất ra `.tccfg`, không ghi nhật ký. Test dùng mã giả có chữ `GIA`.
5. **Không lộ ra Internet:** `PeerPolicy.isLocal(_:)` chỉ nhận máy gọi thuộc 10/8, 172.16/12, 192.168/16, 169.254/16, loopback và fe80::/10, fc00::/7; địa chỉ khác đóng kết nối ngay khi nhận. Tiêu đề `Host` phải là một địa chỉ của chính máy hoặc `<tên máy>.local` (chống DNS rebinding), sai thì `421`. `POST` phải có `Origin` trùng `Host`, sai thì `403`. Không UPnP, không NAT-PMP, không dịch vụ trung chuyển.
6. **Giới hạn đã biết (ghi rõ ở Cài đặt và tài liệu):** HTTP không mã hoá như TP.7 (chứng chỉ tự ký làm trình duyệt báo động; trang HTTP cũng không có `crypto.subtle` để ký yêu cầu). Ai nghe lén được Wi-Fi có thể lấy mã thiết bị. Giảm rủi ro: remote không xoá, không sửa được dữ liệu; Khoá (TD.2) áp như bấm tay; gỡ thiết bị là mã chết; nên dùng Wi-Fi của ban kỹ thuật (câu hỏi 2).

### 2.4 Lệnh remote được gửi

Remote **không gửi `ShowCommand` thô**. Nó gửi `ControlAction` (mục 3.1) và máy chủ lọc theo quyền (`RemoteRole.allows(_:)`); `RemoteBridge` chuyển sang `AppEnvironment.perform(_:origin: .remote(deviceID))`, cùng đường với phím bấm, nên Khoá, Đóng băng, Tập dượt áp y như bấm tay.

| Nhóm | `ControlAction` | Quyền |
| --- | --- | --- |
| Sang trang | `next`, `previous` | `advance`, `operator` |
| Tới trang, tới mục | `goToSlide(index:)` (của nguồn đang lên), `goToPlanItem(id:)`, `firstSlide` | `operator` |
| Xoá lớp | `clearAll`, `clearLayer(LayerKind)` (mờ dần theo Cài đặt) | `operator` |
| Bảng bấm nhanh, Thao tác nhanh, Cảnh | `quickSlot(Int)`, `runMacro(UUID)`, `look(Int)` | `operator` |
| Âm thanh, video ghim | `toggleAudioPause`, `toggleLayerMediaPause(LayerKind)` | `operator` |
| Đồng hồ, tự chạy, thông báo | `toggleTimer(slot:)`, `toggleAutoAdvancePause`, `setStageMessage(String?)` (tối đa 200 ký tự) | `operator` |
| Đóng băng | `toggleFreeze` | `operator` |

Cấm hẳn với remote, dù quyền nào: Khoá và mở Khoá, Tập dượt, đổi đầu ra, cắt ngay không mờ, tua, mọi việc sửa thư viện, chương trình, cài đặt, phiên dịch. `ControlAction.isRemoteSafe` là danh sách cho phép; hành động mới mặc định **không** cho remote.

**Chống bấm đúp:** mỗi lệnh mang `seq` tăng dần theo thiết bị; máy chủ nhớ 64 `seq` cuối của từng thiết bị và trả lại kết quả cũ khi gặp lại (trang gửi lại khi mất mạng không làm nhảy hai trang). Giới hạn 20 lệnh mỗi giây mỗi thiết bị; hộp thư lệnh sang luồng chính tối đa 32, đầy thì `429`.

### 2.5 Trạng thái đẩy về

`RemoteStateBuilder` (thuần, `ControlWeb`) dựng từ `ShowState` và nội dung đang nạp:

- `state` (nhỏ, tối đa 10 lần mỗi giây, gộp thay đổi): số bản `rev`; mục và trang đang lên (`itemID`, `slideIndex`, `slideCount`); chữ trang đang lên và trang kế (tối đa 300 ký tự mỗi trang); lớp nào đang có gì (`LayerKind` → tên ngắn); `frozen`, `locked`, `rehearsal`; âm thanh (tên, đang dừng); đồng hồ (`dueAt` tuyệt đối + giờ máy chủ, trang tự đếm, không đẩy mỗi giây); tự chạy; ô Bảng bấm nhanh đang sáng; Cảnh đang dùng; số cảnh báo.
- `content` (khi đổi, có `contentRev`): tên chương trình, danh sách mục (id, tên, loại), nhãn và 80 ký tự đầu của từng trang thuộc mục đang lên, 9 ô Bảng bấm nhanh (tên, loại, còn đích hay không), tên các Cảnh, tên Thao tác nhanh.
- `resync`: gộp cả hai; gửi cho người mới vào và khi hàng đợi tràn. `revoked`: thiết bị bị gỡ.
- Quyền `advance` chỉ nhận phần trang đang lên, trang kế và ba cờ trạng thái. Không gửi đường dẫn tệp, tên người dự Zoom, chữ phiên dịch, khoá.
- JSON một dòng, khoá xếp theo chữ cái (dùng lại `WebJSON`, chuyển sang `LocalWeb` ở X1); tên trường là hợp đồng với `app.js`.

### 2.6 Độ bền (theo `plans/do-ben/README.md` mục 5)

- `LocalWebServer` chạy trên hàng đợi riêng; luồng chính chỉ làm hai việc: chép một giá trị `RemoteStateInput` khi `ShowState` đổi (gộp 100 ms) và chạy `perform(_:)`. Mã hoá JSON, phát SSE ở actor nền. Không việc nào chờ mạng trên luồng chính hay vòng dựng hình.
- Cổng bận, máy chủ lỗi, trang thiếu trong gói (`503`): chỉ một cảnh báo ở `WarningCenter`, đầu ra không đổi.
- Rớt Wi-Fi rồi có lại, đổi mạng (quy tắc 0b): tự nghe lại trong 2 giây; thiết bị đã ghép nối lại bằng mã cũ, không ghép lại; trang mất kết nối thì các nút mờ đi (không xếp hàng lệnh để bắn dồn khi có mạng lại), hiện "Mất kết nối", tự thử lại.
- Không `try!`, `fatalError`, ép mở. Yêu cầu sai, JSON hỏng, hành động lạ: trả mã lỗi, không ném ra ngoài. Test dùng `CorruptCorpus` cho thân yêu cầu và tệp Keychain hỏng (danh sách thiết bị hỏng thì coi như chưa ghép máy nào, báo nhẹ).
- Không thêm `ShowCommand` hay trường `ShowState` nên không đụng bộ thử lệnh ngẫu nhiên và Sổ trạng thái (ghi rõ trong mô tả PR theo quy tắc 3). Danh sách thiết bị bền qua khởi động lại; mã PIN đang mở thì không.
- Số đo (quy tắc 6, PR X3): 4 remote nối liên tục 30 phút, bấm `next` mỗi 2 giây: bộ nhớ không tăng quá 5 MB, khung rớt không đổi so với không bật remote.

### 2.7 Thuật ngữ đề xuất (thêm vào `docs/thuat-ngu.md` ở PR K1 và X2; tệp nguy hiểm, chỉ thêm dòng)

| Khái niệm | Trên giao diện | Trong code |
| --- | --- | --- |
| Trang web điều khiển trên điện thoại | Điều khiển từ xa | `ControlWeb`, `RemoteRole`, `RemoteState` |
| Điện thoại đã được cho điều khiển | Thiết bị đã ghép | `RemoteDevice` |
| Mã 6 số để ghép | Mã ghép | `PairingCode` |
| Một việc gán được vào phím, nút, remote | Hành động | `ControlAction` |
| Tổ hợp phím | Phím tắt | `KeyChord`, `ControlBinding` |

## 3. Phím tắt gán được (ĐC13)

### 3.1 Mô hình dữ liệu (`Packages/TrinhChieuCore/Sources/CoreModel/Control/`, Linux)

```swift
/// Một việc gán được vào phím, nút cứng hay remote. Tên `type` trong JSON là hợp đồng (như ShowCommand).
public enum ControlAction: Sendable, Hashable, Codable {
    case next, previous, firstSlide
    case goToSlide(index: Int), goToPlanItem(id: UUID)
    case clearAll, clearLayer(LayerKind), cutLayer(LayerKind), unpinBackground
    case clearAudio, cutAudio, toggleAudioPause
    case toggleZoomSource, toggleLayerMediaPause(LayerKind)
    case nudgeTransport(seconds: Double), toggleTransportPause
    case quickSlot(Int), look(Int), runMacro(UUID), runQuickItem(UUID)
    case toggleFreeze, toggleLock, toggleRehearsal
    case toggleTimer(slot: Int), toggleAutoAdvancePause, setStageMessage(String?)
    case palette(String)        // mã PaletteCommandID, cho lệnh chỉ có ở Bảng lệnh (mở Cài đặt, Kiểm tra...)
    var isRemoteSafe: Bool      // danh sách cho phép ở 2.4
    var isSafeWhileTyping: Bool // xoá lớp, đổi Cảnh (giữ đúng LiveKey.worksWhileTyping hiện nay)
}

public struct KeyChord: Sendable, Hashable, Codable {   // mã phím vật lý (kVK_*) + ⌘ ⌥ ⌃ ⇧; bỏ fn, bàn phím số
    public var keyCode: UInt16
    public var modifiers: KeyModifiers                   // OptionSet, mã hoá thành ["command","shift"]
    public var displayText: String                       // "⇧F7", "⌃⌥3"; bảng tên phím thuần, không cần AppKit
}

public enum ControlTrigger: Sendable, Hashable, Codable { case key(KeyChord) }   // sau này: .midi, .streamDeck, .osc
public enum ControlContext: String, Sendable, Codable { case live, stageBoard }
public struct ControlBinding: Sendable, Hashable, Codable { var trigger: ControlTrigger; var action: ControlAction; var context: ControlContext }

/// Chỉ lưu phần khác mặc định.
public struct KeyBindingSet: Sendable, Equatable, Codable {
    public var schemaVersion: Int
    public var added: [ControlBinding]       // phím bạn gán thêm
    public var removed: [ControlBinding]     // phím mặc định bạn gỡ
    public func effective(defaults: [ControlBinding] = KeyBindingDefaults.table) -> [ControlBinding]
}
public enum KeyBindingResolver { static func action(for: KeyChord, context: ControlContext, in: [ControlBinding]) -> ControlAction? }
public enum KeyBindingConflicts { static func check(_ candidate: ControlBinding, in: [ControlBinding]) -> [KeyBindingIssue] }
```

Mã phím vật lý (không phải ký tự) nên bộ gõ tiếng Việt Telex, VNI không ảnh hưởng, đúng cách `LiveKeyMap` đang làm. Giải mã khoan dung như `QuickBoard`: mục có `type` lạ (bản mới hơn, loại nút chưa hỗ trợ) bị bỏ riêng mục đó.

### 3.2 Phím mặc định giữ nguyên

- `KeyBindingDefaults.table` chép **đúng** bảng của `App/TrinhChieu/Live/LiveKeyMonitor.swift` (`LiveKeyMap.key`): `→ Space ↓ PageDown`, `← ↑ PageUp`, `Home`, `F1` đến `F7`, `⇧F2` đến `⇧F7`, `⌥Space`, `⌃1…9`, `⌃⌥1…9`, `J K L`, `⇧J ⇧L`, và nhóm Bảng Sân khấu (`1…4`, `⌥S`, `⌥L`, `⌥1…9`, `⌥← ⌥→`, ngữ cảnh `stageBoard`).
- Người không mở tab Phím tắt thì không thấy gì đổi. Vì chỉ lưu phần khác mặc định, bản sau thêm phím mặc định mới thì máy đã tuỳ biến vẫn nhận (trừ khi tổ hợp đó bạn đã gán cho việc khác: phím của bạn thắng, tab Phím tắt hiện một dòng báo).
- Test khoá hành vi: bảng (khoảng 60 dòng) "mã phím + bổ trợ → hành động" chụp từ `LiveKeyMap` hiện tại thành tệp mẫu; `KeyBindingResolver` với `KeyBindingSet` rỗng phải trả đúng từng dòng.
- Phím thuần giao diện giữ cố định, không vào bảng gán đợt này: `⌘Z`, `⇧⌘Z`, `⌫`, `/`, `⌥⌘M`, `⌘K` và các `.keyboardShortcut` của menu (`⌘L`, `⌘R`, `⇧⌘F`, `⌘B`, `⌘.`…). Chúng nằm trong `ReservedChords.menu` để báo trùng. Muốn gán **thêm** một phím cho các lệnh đó thì dùng `ControlAction.palette(…)`, `toggleLock`, `toggleFreeze` (câu hỏi 3).

### 3.3 Xung đột phím (`KeyBindingIssue`)

| Loại | Xử lý ở tab Phím tắt |
| --- | --- |
| `duplicate(with:)`: tổ hợp đã gán cho hành động khác cùng ngữ cảnh | Hỏi "Chuyển phím này từ <việc cũ> sang <việc mới>?"; không bao giờ để một phím hai việc |
| `shadowsStageBoard`: trùng một phím của Bảng Sân khấu | Báo: khi Bảng Sân khấu mở thì phím chạy việc của Bảng (giữ quy tắc hiện nay) |
| `reservedSystem`: `⌘Q ⌘W ⌘H ⌘M ⌘Tab ⌘Space ⌘,` và phím macOS giữ | Từ chối, nói rõ lý do |
| `reservedMenu(title:)`: trùng phím menu của Hệ thống | Từ chối, nêu tên lệnh đang giữ |
| `typesText`: phím chữ, số, dấu không kèm `⌘` hay `⌃` | Cho gán, kèm dòng "Không chạy khi con trỏ đang ở ô chữ" |
| `clickerKey`: gỡ hết `→`, `PageDown` khỏi "Trang kế" | Cảnh báo: bấm chuyển trang không dây gửi các phím này |

Quy tắc khi đang gõ chữ giữ nguyên và thành luật chung: một phím chạy trong ô chữ chỉ khi `action.isSafeWhileTyping` **và** tổ hợp không sinh ký tự (phím F, hoặc có `⌘`/`⌃`). Ghi phím ở tab Phím tắt bằng một ô bắt phím riêng (`KeyRecorderField`, AppKit): lúc đang ghi thì mọi phím tắt Trực tiếp tạm ngưng, `Esc` huỷ, `⌫` gỡ phím.

### 3.4 Lưu cài đặt

- Trường mới `AppSettings.keyBindings: KeyBindingSet?` trong khoá `app.settings.v1` (tuỳ chọn: bản cũ đọc như không có, bản cũ hơn bỏ qua trường lạ; **không đổi định dạng tệp thư viện, không cần migration**). Theo máy vì bàn phím gắn với máy.
- Mang sang Mac mini bằng tệp `.tccfg` có sẵn: thêm mục `app.keyBindings` vào `SettingsBundle` (thêm mục mới không cần tăng `version`, `docs/dinh-dang-tep.md` mục 18).
- Phím gán cho Thao tác nhanh, ô Bảng bấm nhanh trỏ theo UUID trong thư viện: đích không còn thì dòng đó mờ kèm cảnh báo, bấm không làm gì, không tự xoá (như ô mất đích của TD.7).
- "Trả về mặc định" từng dòng và cả bảng; trước khi trả cả bảng giữ bản cũ trong `app.settings.keyBindings.bak` (UserDefaults) để hoàn tác một lần.
- Nơi hiện phím (Bảng lệnh `⌘K`, chú thích nút, ô Bảng bấm nhanh) đọc `KeyChord.displayText` từ bảng hiệu lực thay cho chuỗi viết cứng trong `PaletteActions.swift`.

### 3.5 Nối vào ứng dụng

`LiveKey` và `LiveKeyMap.key` thay bằng `KeyBindingResolver` + `ControlAction`; `LiveCommands.perform(_: LiveKey)` thành `AppEnvironment.perform(_: ControlAction, origin: ControlOrigin)` (`.keyboard`, `.remote(UUID)`, sau này `.midi`, `.streamDeck`) trả `ControlOutcome` (`applied`, `ignored(reason)`). `KeyMonitorView` giữ nguyên luật cửa sổ (cửa sổ khác chỉ nhận phím xoá lớp). Phím thuần giao diện (`undo`, `delete`, `focusLibrarySearch`, `toggleMediaPanel`) ở lại một enum nhỏ `LiveUIKey` trong App.

## 4. Chia PR (thứ tự; tối đa hai chuỗi song song)

Chuỗi Linux: K1 → M1 → X1 → X2 → X4. Chuỗi Mac: K2 → X3 → K3 → X5. Mỗi PR có `.changes/<chủ-đề>.md`, cập nhật `plans/CHECKLIST.md`, chạy `scripts/check.sh --quick`; PR Mac kèm danh sách thử tay 5 đến 10 bước có ít nhất một bước gây lỗi.

| PR | Nội dung | Chạy | Cần mẫu duyệt | Ngày | Tiêu chí nghiệm thu |
| --- | --- | --- | --- | --- | --- |
| **K1** Lõi hành động và phím | `CoreModel/Control/*` (mục 3.1), `KeyBindingDefaults`, bộ giải, bộ kiểm trùng; `docs/thuat-ngu.md`, `docs/kien-truc.md` (hợp đồng `ControlAction`) | Linux | Không | 2 | Bảng mẫu (khoảng 60 dòng) khớp `LiveKeyMap` hiện tại; mã hoá khứ hồi mọi `ControlAction`; giải mã khoan dung (mục lạ, tệp hỏng qua `CorruptCorpus`); đủ 6 loại `KeyBindingIssue`; sạch TSan |
| **K2** Ứng dụng dùng bảng phím | Mục 3.5; `AppSettings.keyBindings`; Bảng lệnh đọc phím từ bảng. Không đổi giao diện | Mac | Không (không có giao diện mới) | 2 | Mọi phím hiện có chạy y như trước (thử tay: F1 đến F7, `⇧`F, `⌃1…9`, `⌃⌥1…9`, J K L, mũi tên trong và ngoài ô chữ, Bảng Sân khấu, cửa sổ Soạn thảo chỉ nhận phím xoá lớp); sửa tay `keyBindings` trong UserDefaults thành rác thì Hệ thống mở bình thường với phím mặc định và một cảnh báo |
| **M1** Mẫu HTML | `design/remote-web.html` (390, 820, 1280; tối): ghép, sang trang, chương trình, Bảng bấm nhanh, lớp, mất kết nối, đang Khoá, bị gỡ, quyền "Chỉ sang trang". `design/settings-remote.html` và `design/settings-shortcuts.html` (1280, 1512, 1920; tối): bật tắt, hộp Ghép (QR + mã), danh sách thiết bị; bảng phím, ô ghi phím, sáu kiểu báo trùng. Ảnh ở `design/screenshots/`, mục mới trong `design/README.md` | Linux | **Đây là PR xin duyệt** | 2 | `design/tools/screenshots.cjs` và `contrast.cjs` qua; đủ trạng thái rỗng, lỗi, mất mạng; vùng chạm trên điện thoại từ 48 px, nút Trang kế chiếm nửa dưới màn; chữ theo `docs/thuat-ngu.md`; **Phuoc duyệt** rồi mới mở X4, X5, K3 |
| **X1** `LocalWeb` | Tách target; `SSEFanout`; bộ đọc nhận thân có giới hạn; `CaptionWeb` dùng lại | Linux | Không | 1,5 | `sse-vi.txt` và mọi test `CaptionWebTests` không đổi; test thân: đủ, cụt, quá 4 KB (`413`), `Transfer-Encoding` (`400`), nạp từng byte; test `SSEFanout`: người chậm bị `resync`, nối lại không lặp không sót |
| **X2** Lõi `ControlWeb` | `PairingRegistry`, `PeerPolicy`, `RemoteRole`, `RemoteStateBuilder`, `ControlWebRouter`, chống bấm đúp, giới hạn tốc độ; `docs/giao-thuc-remote-web.md`; công cụ `remote-replay` (phát lại kịch bản lệnh, in luồng SSE) so với tệp mẫu | Linux | Không | 3 | Test: ghép đúng, sai 5 lần bị chặn, mã hết hạn, mã dùng lại; `advance` gửi `clearAll` nhận `403`; `seq` lặp không chạy hai lần; `Host` lạ `421`, `Origin` lạ `403`, địa chỉ công cộng bị từ chối; hành động ngoài `isRemoteSafe` bị từ chối; thân rác không ném lỗi; trạng thái không chứa đường dẫn tệp; đồng hồ giả, sạch TSan |
| **X3** Tầng mạng | `App/TrinhChieu/Web/LocalWebServer.swift` (`NWListener`, áp `ConnectionPolicy`, phục vụ cả bảng đường phụ đề), `RemoteBridge`, `RemoteDeviceStore` (Keychain). Bật bằng tham số `-remoteWeb` và mã ghép in ra nhật ký gỡ lỗi, chưa có giao diện | Mac | Không (chưa có giao diện) | 3 | `curl` trong mạng: ghép, `next`, luồng `state`; tắt bật Wi-Fi: nghe lại trong 2 giây, đầu ra không đổi; chiếm cổng 8717 trước: lên 8718 kèm cảnh báo; 4 remote 30 phút đạt số đo 2.6; giết tiến trình rồi mở lại: thiết bị vẫn ghép. TP.7 PR 2 dùng lại máy chủ này |
| **X4** Trang remote | `ControlWeb/Resources/remote/{index.html, app.js, app.css}` chuyển từ mẫu đã duyệt; JavaScript thuần, không tải gì từ ngoài, không mã nội tuyến, chữ đặt bằng `textContent` | Linux | **Có (M1)** | 2,5 | Ảnh 390, 820, 1280 khớp mẫu; chạy với `remote-replay` làm máy chủ giả: ghép, bấm, mất kết nối thì nút mờ và không dồn lệnh, bị gỡ thì về màn ghép; không lỗi console; không cuộn ngang ở 390 |
| **K3** Tab Phím tắt | Cài đặt > Phím tắt theo mẫu: bảng theo nhóm, tìm, `KeyRecorderField`, báo trùng, trả mặc định; gán phím cho Thao tác nhanh, ô Bảng bấm nhanh, Cảnh từ menu chuột phải của chúng; mục `app.keyBindings` trong `.tccfg` | Mac | **Có (M1)** | 3 | Ảnh 1280, 1512, 1920 khớp mẫu; gán `F9` cho một Thao tác nhanh rồi bấm: chạy; gán trùng: hỏi chuyển; `⌘Q`: từ chối; xoá Thao tác nhanh: dòng mờ, bấm phím không sập; xuất, nhập `.tccfg` giữ bảng phím; trả mặc định rồi hoàn tác |
| **X5** Cài đặt Điều khiển từ xa | Tab theo mẫu: bật tắt, địa chỉ, hộp Ghép (QR Core Image + mã), danh sách thiết bị, quyền, gỡ; chấm trạng thái ở thanh công cụ khi có remote đang nối; cảnh báo ở `WarningCenter`; bỏ tham số `-remoteWeb` | Mac | **Có (M1)** | 2,5 | Thử tay bằng iPhone và một máy Android: quét QR ghép dưới 10 giây; `next` từ điện thoại lên LED dưới 150 ms cảm nhận; bật Khoá: remote báo "Đang khoá" đúng việc bị chặn; gỡ thiết bị: trang về màn ghép trong 2 giây; rút Wi-Fi của Mac giữa buổi: Hệ thống không khựng, cắm lại tự nối; mã ghép không hiện trên LED, màn hình nhắc, cửa sổ Zoom |

Sau đợt này (không thuộc kế hoạch này): ảnh thu nhỏ trang trên remote; `ControlTrigger.midi`, `.streamDeck`, OSC (gộp TL.11); ĐC14 phát sự kiện ra WebSocket, OSC.

## 5. Câu hỏi cần bạn (Phuoc) trả lời

Chưa trả lời thì làm theo khuyến nghị; K1, K2, X1 không phụ thuộc câu nào.

**Câu 1. Ai cầm remote web trong buổi nhóm?** (đổi bố cục mẫu M1 và quyền mặc định)

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Chỉ người trực kỹ thuật (đi lại trong hội trường, đứng ở bàn âm thanh) | Một bố cục đầy đủ; ít việc nhất | Mục sư, người dẫn vẫn phải ra hiệu hoặc dùng bấm chuyển trang rời |
| **B. Hai quyền: "Chỉ sang trang" cho Mục sư, người dẫn (màn chỉ có Trang kế, Trang trước, chữ trang đang chiếu và trang kế) và "Điều khiển đầy đủ" cho người trực (khuyến nghị)** | Điện thoại của Mục sư không thể bấm nhầm xoá màn; thay được bấm chuyển trang; thêm khoảng 1 ngày | Hai bố cục phải duyệt và thử |
| C. Như B, thêm quyền "Chỉ xem" (màn hình nhắc thu nhỏ trên điện thoại) | Ban hát xem lời và trang kế trên máy mình | Trùng một phần màn hình nhắc tuỳ biến (đề xuất 15); thêm 2 ngày; nên để đợt sau |

**Câu 2. Remote dùng mạng Wi-Fi nào?** (đổi mức bảo vệ cần làm)

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Wi-Fi riêng của ban kỹ thuật hoặc mạng dây, hội chúng không vào được (khuyến nghị)** | Mã ghép + mã thiết bị là đủ; làm đúng như mục 2.3 | Trang phụ đề cho hội chúng (TP.7) cần Mac nối cả mạng hội chúng, hoặc bộ phát cho phép hai mạng thấy nhau một chiều |
| B. Chung Wi-Fi với hội chúng | Không phải đổi gì ở bộ phát | Người cùng mạng có kỹ năng có thể nghe lén mã thiết bị (HTTP không mã hoá). Cần thêm: ký từng lệnh bằng mã băm kèm số đếm (viết SHA-256 thuần ở lõi và trong trang, thêm 2 ngày), và mặc định mọi thiết bị là "Chỉ sang trang" |
| C. HTTPS bằng chứng chỉ tự ký | Mã hoá thật | Mỗi điện thoại phải bấm qua cảnh báo "Kết nối không riêng tư" hoặc cài chứng chỉ; iOS khó; không khuyến nghị |

**Câu 3. Phím tắt gán được tới đâu ở đợt đầu?** (đổi cỡ K2, K3)

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Chỉ thêm phím cho Thao tác nhanh, ô Bảng bấm nhanh, Cảnh; phím có sẵn giữ cố định | Nhanh nhất (bớt 2 ngày), không thể làm hỏng phím quen tay | Chưa đúng ĐC13; bàn phím phụ không đổi được F1 đến F7 |
| **B. Mọi phím của chế độ Trực tiếp sửa được + gán thêm cho Thao tác nhanh, ô, Cảnh, lệnh Bảng lệnh; phím menu (`⌘L`, `⌘R`, `⌘B`…) cố định nhưng gán thêm phím phụ được (khuyến nghị)** | Đủ để bàn phím phụ rẻ thành bàn điều khiển; phím mặc định không đổi; nền cho MIDI, Stream Deck | Thêm kiểm trùng với menu; tab Phím tắt dài (có ô tìm) |
| C. Sửa được cả phím menu | Đầy đủ như OBS | Phải viết lại 78 chỗ `.keyboardShortcut` thành động, dễ lệch giữa menu và thực tế; thêm 3 đến 4 ngày; lợi ít |

**Câu 4. Bảng phím tắt lưu theo đâu?**

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Theo máy (`AppSettings`), mang sang máy khác bằng tệp `.tccfg` (khuyến nghị)** | Bàn phím gắn với máy: MacBook và Mac mini có thể dùng bàn phím khác nhau; không đổi định dạng thư viện | Đổi phím trên MacBook thì phải xuất, nhập sang Mac mini |
| B. Theo thư viện (tệp `key-bindings.json` cạnh `quick-board.json`) | Đi theo thư viện, hai máy tự giống nhau | Thêm định dạng tệp (migration, `.bak`, `docs/dinh-dang-tep.md` mục 21); bàn phím khác nhau giữa hai máy thì vướng |
| C. Mặc định theo máy, có nút "Lưu thành bộ phím của thư viện" | Linh hoạt | Hai nguồn sự thật, khó giải thích; để sau nếu cần |

## 6. Việc cho coordinator khi nhận tệp này

1. Chép câu Phuoc trả lời (nguyên văn, ngày) vào `plans/CHECKLIST.md` mục 1; thêm chín PR ở mục 4 vào mục 4.5 dưới dòng giai đoạn 5.
2. Báo thread TP.7: tầng mạng `NWListener` làm ở X3 và dùng chung; TP.7 PR 2 chờ X3 hoặc nhận luôn X3 (không làm hai máy chủ).
3. K1 sửa `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ thêm dòng): không chạy song song với task khác đang sửa tệp đó.
4. `LiveKeyMonitor.swift` đang được T1.25 và TD.3 PR 2 sửa: K2 mở sau khi hai PR đó merge, và chụp lại bảng mẫu của K1 theo `main` lúc đó.
