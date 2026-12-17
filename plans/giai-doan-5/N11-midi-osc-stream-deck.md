# N11. MIDI, OSC, Stream Deck, và phát sự kiện, gửi lệnh ra thiết bị (ĐC14)

Lập bằng Fable 5.2 ngày 2026-12-17 theo lời Phuoc "Làm hết, nhanh". Thứ tự tổng và câu hỏi gom ở [../giai-doan-2/README-led-nang-cao-dieu-khien-ngoai.md](../giai-doan-2/README-led-nang-cao-dieu-khien-ngoai.md). Nối tiếp [remote-web-va-phim-gan.md](remote-web-va-phim-gan.md) (K1 đến X5 đã merge): bảng Hành động điều khiển, bảng gán phím, `LocalWeb`, `ControlWeb` đã có.

## 0. Đã có trên main và điểm nối

- `ControlAction` (36 hành động, `Codable`), `ControlTrigger` (hiện chỉ có `.key(KeyChord)`, mã hoá có khoá `type` nên thêm loại mới là cộng thêm), `ControlBinding`, `KeyBindingSet` (lưu theo máy trong `AppSettings.keyBindings`, mang đi bằng `.tccfg`), `KeyBindingConflicts`.
- Một cửa vào duy nhất ở ứng dụng: `AppEnvironment.perform(_ action: ControlAction, origin: ControlOrigin) -> ControlOutcome`; `ControlOrigin` hiện có `.keyboard`, `.remote(deviceID:)`.
- `ControlWebRouter`, `PairingRegistry`, `RemoteRole`, `RemoteHub` (đẩy trạng thái qua SSE), `LocalWebServer` (`NWListener`), `ConnectionPolicy` và `PeerPolicy` (chỉ nhận máy trong mạng nội bộ).
- `SlideAction` (Hành động theo trang, theo mục, bước của Thao tác nhanh), `failedActions`, `WarningCenter`.
- Mảng đèn có sẵn `LightingIO/UDPSocket.swift` (POSIX). Đặc tả này **không dùng và không sửa** tệp đó (thread đèn giữ); tầng mạng của N11 nằm ở ứng dụng bằng Network.framework, giống `LocalWebServer`.
- Kế hoạch đèn có TL.11 "Bàn gạt MIDI và OSC, bảng gán chung" đang hoãn: N11 làm phần nền (nhận MIDI, OSC, bảng gán), TL.11 về sau chỉ thêm cần gạt liên tục cho đèn.

**Thiết bị bạn đã có dùng được ngay với N11:** bàn trộn Behringer Wing 48 đang cắm USB vào Mac. Theo tài liệu của hãng, Wing hiện ra như một thiết bị MIDI qua USB, các nút tự gán của Wing gửi được nốt hoặc CC, và Wing nhận lệnh OSC qua mạng. Nghĩa là người đứng bàn âm thanh có thể bấm một nút trên Wing để sang trang, và một Thao tác nhanh của Hệ thống có thể bảo Wing tắt tiếng một nhóm kênh. Phải thử trên bàn thật mới chắc (ghi ở danh sách thử tay).

## 1. Việc người trực cần

- Gán một nút cứng (bàn MIDI rẻ, nút trên Wing, Stream Deck) cho bất kỳ Hành động điều khiển nào, trong cùng tab Phím tắt, bằng cách bấm "Gán nút" rồi nhấn nút đó.
- Rút bàn MIDI rồi cắm lại: nút chạy tiếp ngay, không phải gán lại.
- Phần mềm khác trong mạng nội bộ (QLab, Companion, TouchOSC, bàn đèn) điều khiển Hệ thống bằng OSC theo một bảng địa chỉ cố định, có tài liệu.
- Hệ thống báo ra ngoài khi trang đổi, mục đổi, xoá lớp, để phần mềm khác chạy theo.
- Một lần bấm "Bắt đầu buổi nhóm" (Thao tác nhanh) vừa đổi cảnh vừa gửi lệnh ra thiết bị: bật máy chiếu (PJLink), gửi OSC cho Wing hay bàn đèn. Thiết bị tắt hay mất mạng thì buổi nhóm vẫn chạy bình thường, chỉ có một cảnh báo nhẹ.

## 2. Thiết kế

### 2.1 Module

| Nơi | Nội dung | Chạy |
| --- | --- | --- |
| `CoreModel/Control/` (bổ sung) | `ControlTrigger.midi`, `.osc`; `MIDITrigger`; `TriggerSlot` thay `ChordSlot`; kiểm trùng cho nút | Linux |
| Target mới `ControlLink` (phụ thuộc `CoreModel`) | `MIDIParser`, `OSCCodec`, `OSCAddressMap`, `OSCInboundPolicy`, `ShowEvent`, `ShowEventDeriver`, `ExternalDevice`, `DeviceCommand`, `DeviceCommandPlanner`, `PJLinkCodec` | Linux |
| `App/TrinhChieu/Control/` (thư mục mới) | `MIDIInputService` (CoreMIDI), `OSCServer` và `OSCSender` (`NWListener`, `NWConnection` UDP), `DeviceCommandDispatcher`, `PJLinkClient` (TCP), `ShowEventBroadcaster` | Mac |
| `ControlWeb` (bổ sung) | Đường `/api/v1/*` cho bộ điều khiển (Companion, kịch bản) | Linux |

Không thêm thư viện ngoài: CoreMIDI, Network, CryptoKit đều là khung của hệ điều hành.

### 2.2 Nút MIDI vào

```swift
public struct MIDITrigger: Sendable, Hashable, Codable {
    public enum Kind: String, Codable { case note, controlChange, programChange }
    public var kind: Kind
    public var channel: UInt8?        // 0...15; nil là kênh nào cũng nhận
    public var number: UInt8          // số nốt, số CC hoặc số chương trình, 0...127
    public var device: String?        // tên hiển thị của thiết bị lúc gán; nil là thiết bị nào cũng nhận
}
public enum ControlTrigger { case key(KeyChord), midi(MIDITrigger), osc(String) }   // "type": "key" | "midi" | "osc"
public enum MIDIParser {              // thuần: gói MIDI 1.0 (kể cả dạng UMP 32 bit của CoreMIDI) thành sự kiện
    static func events(fromUMP words: [UInt32]) -> [MIDIEvent]
    static func events(fromBytes bytes: [UInt8], runningStatus: inout UInt8?) -> [MIDIEvent]
}
public struct MIDIPressDetector { mutating func press(for event: MIDIEvent) -> MIDITrigger? }
```

- Một lần "nhấn" là: nốt bật có lực lớn hơn 0; CC đi từ dưới 64 lên từ 64 trở lên; đổi chương trình. Nốt tắt, CC về 0, cảm ứng sau nhấn, đồng hồ MIDI đều bỏ qua. `MIDIPressDetector` nhớ giá trị CC cuối theo (thiết bị, kênh, số) để một cần gạt kéo qua 64 chỉ tính một lần.
- `ControlTrigger.chord` hiện trả `KeyChord` không tuỳ chọn: đổi thành `KeyChord?` và đổi `ChordSlot` thành `TriggerSlot` (khoá theo cả trigger và ngữ cảnh). Có 9 chỗ dùng trong lõi và ứng dụng; PR lõi sửa hết các chỗ ở lõi, chỗ ở ứng dụng sửa trong PR Mac đầu.
- `KeyBindingSet` giữ nguyên `schemaVersion` 1 (thêm loại trigger là cộng thêm). Bản Hệ thống cũ đọc tệp `.tccfg` mới: mục có `type` lạ bị bỏ nhờ giải mã khoan dung sẵn có; phải có test cho đúng điều này.
- Kiểm trùng: một nút MIDI cùng ngữ cảnh chỉ một việc (hỏi chuyển như phím). Nút MIDI không có loại `typesText`, `reservedSystem`.
- `MIDIInputService` (Mac): một `MIDIClient`, một cổng vào giao thức MIDI 1.0, nối mọi nguồn đang có; nghe thông báo thêm, bớt thiết bị và nối lại theo tên hiển thị kèm `kMIDIPropertyUniqueID`. Hàm gọi lại của CoreMIDI chỉ chép dữ liệu vào hàng đợi rồi chuyển sang luồng chính để gọi `perform(action, origin: .midi(device:))`. Nút MIDI được tin như bàn phím (thiết bị cắm vào máy), gán được mọi hành động gán được cho phím.
- "Gán nút": ô ghi ở tab Phím tắt vào chế độ nghe, lần nhấn MIDI kế tiếp trong 10 giây thành trigger; trong lúc nghe, lần nhấn đó không chạy hành động nào.

### 2.3 OSC vào

- `OSCCodec` (thuần): giải mã và mã hoá thông điệp OSC 1.0 (địa chỉ, kiểu `i f s T F N`, đệm 4 byte), giải mã gói (bundle) lồng tối đa 4 tầng thành danh sách phẳng. Gói hỏng, cụt, quá 4 KB: bỏ, không ném lỗi ra ngoài.
- `OSCAddressMap`: bảng địa chỉ **cố định** thành `ControlAction` (tài liệu ở `docs/giao-thuc-osc.md`):

| Địa chỉ | Tham số | Hành động |
| --- | --- | --- |
| `/trinhchieu/next`, `/trinhchieu/previous`, `/trinhchieu/first` | | `next`, `previous`, `firstSlide` |
| `/trinhchieu/slide` | `i` (từ 1) | `goToSlide` |
| `/trinhchieu/clear/all`, `/trinhchieu/clear/<lớp>` | lớp: `background`, `slide`, `zoom`, `clip`, `overlay` | `clearAll`, `clearLayer` |
| `/trinhchieu/look`, `/trinhchieu/quick` | `i` (từ 1) | `look`, `quickSlot` |
| `/trinhchieu/macro` | `s` tên hoặc mã | `runMacro` (tên không phân biệt hoa thường, dấu; trùng tên thì lấy mục đầu và cảnh báo) |
| `/trinhchieu/timer/<1 đến 4>/toggle` | | `toggleTimer` |
| `/trinhchieu/message` | `s` (rỗng là xoá) | `setStageMessage` |
| `/trinhchieu/freeze`, `/trinhchieu/audio/pause`, `/trinhchieu/record` | | `toggleFreeze`, `toggleAudioPause`, `toggleRecording` |

  Tham số số `0` với nút kiểu nhấn, nhả (TouchOSC gửi 1 khi nhấn, 0 khi nhả) thì bỏ qua lần nhả. Địa chỉ ngoài bảng: xét `ControlTrigger.osc(địa chỉ)` trong bảng gán (cho thiết bị chỉ gửi được địa chỉ cố định của nó); không có thì bỏ và đếm.
- `OSCInboundPolicy` (thuần): mặc định **tắt**; chỉ nhận từ địa chỉ mạng nội bộ (dùng lại `PeerPolicy`); tuỳ chọn danh sách máy được phép; chỉ chạy hành động `isRemoteSafe`; trần 30 thông điệp mỗi giây cho mỗi máy gửi, vượt thì bỏ; đang Khoá khi đang nhóm thì theo đúng luật của remote web.
- `OSCServer` (Mac): `NWListener` UDP, cổng mặc định 9300 (đổi được); cổng bận thì báo ở Cài đặt và `WarningCenter`, thử lại theo lịch 1, 2, 5 giây; đổi mạng Wi-Fi thì tự nghe lại. Nguồn gốc `ControlOrigin.osc(host:)` vào nhật ký `remote.OSC`.

OSC không có xác thực và không mã hoá: ai trong cùng mạng cũng gửi được. Vì vậy mặc định tắt, chỉ nhận hành động an toàn cho remote, và trang Cài đặt nói rõ điều này. Giả định mạng theo câu 2 của kế hoạch remote web (Wi-Fi riêng của ban kỹ thuật).

### 2.4 Stream Deck

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Bitfocus Companion nói chuyện với Hệ thống qua HTTP hoặc OSC (khuyến nghị)** | Gần như không phải viết mã riêng cho thiết bị: Companion lo mọi đời Stream Deck và nhiều bàn nút khác; miễn phí, mã mở, ban kỹ thuật nhiều Hội Thánh đã quen; dùng đúng API và OSC mà N11 đằng nào cũng làm; một trang nút xuất sẵn nhập vào là dùng | Phải cài và chạy thêm Companion trên Mac (một ứng dụng nền, nặng khoảng vài trăm MB bộ nhớ); thiết lập lần đầu hơi kỹ thuật; nút chưa tự đổi chữ, đổi màu theo trạng thái cho tới khi có mô đun Companion riêng |
| B. Plugin Stream Deck của Elgato (viết bằng JavaScript, chạy trong phần mềm Elgato, gọi API của Hệ thống) | Trải nghiệm gốc của Elgato; nút hiện được tên trang, đèn trạng thái; cài bằng một tệp | Thêm một khối mã JavaScript và đóng gói riêng phải bảo trì; chỉ dùng cho thiết bị Elgato; cần phần mềm Elgato chạy; 2 đến 3 ngày và phải có thiết bị để thử |
| C. Đọc HID trực tiếp (IOKit), tự vẽ ảnh lên phím | Không cần phần mềm nào khác; phím hiện được ảnh thu nhỏ trang chiếu | Giao thức không công bố, khác nhau theo từng đời máy, phải dò ngược; giành thiết bị với phần mềm Elgato; mỗi đời máy mới là một lần sửa; 5 ngày trở lên và rủi ro cao |

Chọn A. Việc cụ thể: đường `/api/v1/do` (mục 2.5), tài liệu `docs/huong-dan-stream-deck.md` từng bước, một tệp trang nút Companion xuất sẵn (12 nút: Trang kế, Trang trước, Xoá hết, Xoá chữ, Đóng băng, Cảnh 1 đến 4, Bảng bấm nhanh 1 đến 3) đặt ở `docs/companion/`. Phương án B để ngỏ: nếu bạn mua Stream Deck và muốn phím tự đổi chữ theo trạng thái thì làm sau, dùng luồng sự kiện ở mục 2.6.

### 2.5 API cho bộ điều khiển (bổ sung `ControlWeb`)

Remote web bắt `seq` tăng dần để chống bấm đúp, Companion không làm được việc đó. Thêm loại thiết bị ghép "Bộ điều khiển":

- Cài đặt › Điều khiển từ xa có nút "Tạo mã cho bộ điều khiển": sinh mã thiết bị 32 byte (dùng `PairingRegistry` sẵn có, tính vào trần 8 thiết bị, gỡ được từng cái), hiện một lần để chép vào Companion. Quyền mặc định Điều khiển đầy đủ.
- `POST /api/v1/do` thân `{"action":{…}}` (cùng dạng JSON của `ControlAction`), `Authorization: Bearer <mã>`; không cần `seq`; chống dội: cùng hành động từ cùng thiết bị trong 150 ms thì bỏ lần sau. Trả như `/remote/do`.
- `GET /api/v1/state` và `GET /api/v1/events` (SSE): trạng thái của `RemoteHub` cộng sự kiện mục 2.6.
- Mọi luật mạng nội bộ, giới hạn tốc độ, Khoá của remote web giữ nguyên.

### 2.6 Phát sự kiện ra (ĐC14)

```swift
public enum ShowEvent: Sendable, Hashable, Codable {
    case slideChanged(index: Int, count: Int, itemTitle: String?)
    case itemChanged(id: UUID?, title: String?)
    case layerCleared(LayerKind), layerSet(LayerKind)
    case lookChanged(OutputTarget, name: String)
    case freezeChanged(Bool), lockChanged(Bool), recordingChanged(Bool)
    case timerChanged(slot: Int, running: Bool, remaining: Double?)
    case mediaEnded(LayerKind)
}
public enum ShowEventDeriver { static func events(from old: ShowState, to new: ShowState, …) -> [ShowEvent] }
```

- `ShowEventDeriver` thuần: so hai trạng thái liền nhau, không sửa `ShowState`, không thêm lệnh. Chữ của trang **không** nằm trong sự kiện (tránh lộ nội dung ra mạng); chỉ số trang và tên mục.
- Kênh ra: SSE `/api/v1/events` (sự kiện tên `show`), và OSC tới các thiết bị ngoài có bật "Nhận sự kiện" (`/trinhchieu/event/slide i i s`, `/trinhchieu/event/item s`, `/trinhchieu/event/clear s`, …).

| Phương án kênh sự kiện | Ưu | Khuyết |
| --- | --- | --- |
| **A. SSE (đã có) và OSC (khuyến nghị)** | `SSEFanout` đã chạy thật và có test (người chậm, nối lại); mọi trình duyệt và Node đọc được; không thêm mã băm | Không đúng chữ "WebSocket" trong ĐC14 |
| B. Thêm WebSocket | Hai chiều trên một kết nối; vài công cụ chỉ nói WebSocket | Phải viết bắt tay (SHA-1 thuần cho Linux), đóng khung, ping, phân mảnh; thêm 2 ngày và một mặt tấn công mới; chưa có ứng dụng nào của bạn cần |

Chọn A; làm B khi có phần mềm cụ thể chỉ nhận WebSocket.

### 2.7 Gửi lệnh ra thiết bị (ĐC14)

```swift
public struct ExternalDevice: Sendable, Hashable, Codable, Identifiable {
    public enum Link: Sendable, Hashable, Codable {
        case osc(host: String, port: UInt16)
        case pjlink(host: String, port: UInt16)        // mặc định 4352; mật khẩu nằm trong Keychain, không trong tệp
        case midi(device: String)
    }
    public var id: UUID; public var name: String; public var link: Link
    public var receivesEvents: Bool                    // chỉ có nghĩa với OSC
}
public enum DeviceCommand: Sendable, Hashable, Codable {
    case osc(address: String, arguments: [OSCArgument])
    case pjlink(PJLinkCommand)                         // powerOn, powerOff, shutter(Bool), input(Int)
    case midi(MIDIOutMessage)                          // note, controlChange, programChange
}
// SlideAction thêm một case:  .sendDeviceCommand(device: UUID, DeviceCommand)
```

- Thêm một case vào `SlideAction` (tệp nguy hiểm `Document/SlideAction.swift`, **cộng thêm**, không tăng `schemaVersion`): từ đó dùng được ở Hành động theo trang, theo mục, bước của Thao tác nhanh, và Mốc trên video (N3b, qua Thao tác nhanh). Bản Hệ thống cũ bỏ qua bước lạ nhờ giải mã khoan dung sẵn có của danh sách hành động (thêm test).
- Lõi không gửi gì: khi chạy hành động, `ShowController` phát yêu cầu qua một giao thức `DeviceCommandSink` (như `AudioSink`); bản mặc định không làm gì. Lệnh ra thiết bị **không đổi `ShowState`**, nên không vào Sổ trạng thái và khi khôi phục sau crash không gửi lại (không bật lại máy chiếu ngoài ý muốn). Ghi rõ lý do này theo quy tắc độ bền điểm 3.
- Danh sách thiết bị lưu theo máy (`AppSettings.externalDevices`, đi theo `.tccfg`, không kèm mật khẩu). Hành động trỏ tới thiết bị không có trên máy này: bỏ qua, ghi `failedActions`, phép kiểm trước buổi nhóm `deviceCommandTargetMissing` (Nên sửa).
- `DeviceCommandDispatcher` (Mac): mỗi thiết bị một hàng đợi nối tiếp ngoài luồng chính; mỗi lệnh có thời hạn 2 giây; hàng đợi tối đa 16 lệnh, đầy thì bỏ lệnh cũ nhất; lỗi vào `WarningCenter` thành một dòng nhẹ "Không gửi được lệnh tới <tên thiết bị>", gộp lỗi lặp trong 30 giây. Nút "Gửi thử" ở Cài đặt.
- `PJLinkCodec` (thuần): dựng lệnh lớp 1 (`%1POWR 1`, `%1AVMT 31`, `%1INPT n`), đọc lời đáp (`OK`, `ERR1` đến `ERR4`, `PJLINK 0`, `PJLINK 1 <số ngẫu nhiên>`); phần băm MD5 cho mật khẩu nhận hàm băm truyền vào, bản Mac đưa `Insecure.MD5` của CryptoKit, test Linux dùng vector có sẵn. `PJLinkClient` (Mac): `NWConnection` TCP, mở, xác thực, gửi, đóng trong 2 giây.
- Không làm trong đợt này: VISCA cho camera PTZ (TV.4, chờ bạn mua camera; thêm sau như một `Link` nữa), ánh xạ sẵn cho Wing (dùng OSC thô), MIDI ra để bật đèn nút.

### 2.8 Thuật ngữ đề xuất (thêm vào `docs/thuat-ngu.md`, chỉ thêm dòng)

| Khái niệm | Trên giao diện | Trong code |
| --- | --- | --- |
| Nút trên bàn MIDI, nút cứng gán cho một hành động | Nút MIDI | `MIDITrigger` |
| Phần mềm hoặc thiết bị gọi API của Hệ thống (Companion, kịch bản) | Bộ điều khiển | `RemoteDevice` loại `controller` |
| Thiết bị nhận lệnh từ Hệ thống (máy chiếu, bàn trộn, bàn đèn) | Thiết bị ngoài | `ExternalDevice` |
| Một lệnh gửi tới thiết bị ngoài | Lệnh ra thiết bị | `DeviceCommand`, `SlideAction.sendDeviceCommand` |
| Tin Hệ thống phát ra khi trang, mục, lớp đổi | Sự kiện phát ra | `ShowEvent` |

## 3. Độ bền (theo `plans/do-ben/README.md` mục 5)

- Bàn MIDI rớt: chỉ nút của nó ngừng; cắm lại tự nhận trong 2 giây theo tên và mã thiết bị, gán cũ chạy tiếp, không khởi động lại. Màn điều khiển báo "Mất bàn MIDI <tên>". Không tự chuyển nút sang thiết bị khác.
- Gói OSC, lời đáp PJLink, dữ liệu MIDI hỏng hoặc cụt: bỏ, đếm, không ném lỗi, không `try!`. Bộ thử ngẫu nhiên (fuzz) cho `OSCCodec`, `MIDIParser`, `PJLinkCodec` với 100.000 gói ngẫu nhiên không được sập hay treo.
- Thiết bị ngoài tắt, sai địa chỉ, mạng rớt: lệnh hết hạn sau 2 giây ở hàng đợi riêng; trang vẫn lên màn đúng lúc (lệnh ra thiết bị không bao giờ nằm trên đường đổi trang).
- Lũ thông điệp (CC cần gạt, OSC dội): trần tốc độ ở `OSCInboundPolicy` và `MIDIPressDetector`; luồng chính không nhận quá 30 hành động mỗi giây từ một nguồn.
- Mọi việc mạng và CoreMIDI ngoài luồng chính; chuyển sang luồng chính chỉ để gọi `perform`.
- Test sạch dưới Thread Sanitizer; số đo sau 30 phút nhận 10 thông điệp OSC mỗi giây: bộ nhớ không tăng dần, không rớt khung.

## 4. Chia PR

| PR | Nội dung | Chạy | Cần mẫu | Phụ thuộc | Ngày |
| --- | --- | --- | --- | --- | --- |
| **N11.1** Lõi nút vào | `ControlTrigger.midi`, `.osc`, `TriggerSlot`, kiểm trùng; target `ControlLink` với `MIDIParser`, `MIDIPressDetector`, `OSCCodec`, `OSCAddressMap`, `OSCInboundPolicy`; `docs/giao-thuc-osc.md`; bản đồ mã, thuật ngữ | Linux | Không | Không | 2 |
| **N11.2** Lõi ra | `ShowEvent`, `ShowEventDeriver`, `ExternalDevice`, `DeviceCommand`, `SlideAction.sendDeviceCommand`, `DeviceCommandSink`, `PJLinkCodec`, đường `/api/v1/*`, thiết bị loại Bộ điều khiển, `brokenItemAction` và `deviceCommandTargetMissing` | Linux | Không | N11.1; sửa `SlideAction.swift` (nối tiếp với PR khác sửa `Document/*`, ví dụ N3b.1) | 2 |
| **N11.3** Dịch vụ vào | `MIDIInputService`, `OSCServer`, `ControlOrigin.midi`, `.osc`; sửa các chỗ dùng `chord` ở ứng dụng; bật bằng tham số `-controlLink` và gán nút bằng sửa tay cài đặt gỡ lỗi (chưa có giao diện, như X3 đã làm) | Mac | Không | N11.1 | 2 |
| **N11.4** Giao diện gán nút và Cài đặt | Tab Phím tắt: cột nút, "Gán nút" (nghe MIDI), báo trùng; Cài đặt › Thiết bị điều khiển: danh sách bàn MIDI đang cắm, công tắc OSC, cổng, máy được phép, "Tạo mã cho bộ điều khiển"; bỏ tham số `-controlLink` | Mac | **Có** | N11.3, mẫu duyệt | 2 |
| **N11.5** Ra thiết bị | `DeviceCommandDispatcher`, `OSCSender`, `PJLinkClient`, `ShowEventBroadcaster`; Cài đặt › Thiết bị ngoài (thêm, sửa, Gửi thử); mục "Gửi lệnh ra thiết bị" trong menu thêm hành động của trang, mục, Thao tác nhanh | Mac | **Có** | N11.2, N11.4, mẫu duyệt | 2 |
| **N11.6** Stream Deck qua Companion | `docs/huong-dan-stream-deck.md`, tệp trang nút ở `docs/companion/`, thử với Companion thật (không cần Stream Deck: Companion có bàn nút giả lập trên trình duyệt) | Sonnet 5.5, Mac để thử | Không | N11.5 | 0,5 |

Tổng: Linux 4 ngày, Mac 6,5 ngày.

## 5. Mẫu giao diện cần duyệt

- `design/settings-shortcuts.html` (bổ sung; 1280, 1512, 1920; tối): mỗi dòng hành động có thêm ô nút bên cạnh ô phím; trạng thái "Đang chờ bạn nhấn một nút…", gán xong ("Nốt 36 · APC mini"), trùng nút, thiết bị của nút đang vắng (nhãn mờ kèm chấm vàng).
- `design/settings-control-devices.html` (mới): hai nhóm. **Thiết bị điều khiển** (vào): bàn MIDI đang cắm kèm đèn hoạt động nháy khi có tín hiệu, công tắc OSC kèm cổng, địa chỉ để chép, dòng cảnh báo "OSC không có mật khẩu, chỉ bật trên mạng của ban kỹ thuật", nút "Tạo mã cho bộ điều khiển" và hộp hiện mã một lần. **Thiết bị ngoài** (ra): danh sách có trạng thái lần gửi gần nhất, hộp thêm thiết bị (OSC, Máy chiếu PJLink, MIDI), nút Gửi thử, công tắc "Nhận sự kiện".
- `design/service-flow.html` (bổ sung trạng thái): menu thêm hành động có "Gửi lệnh ra thiết bị", hộp chọn thiết bị và lệnh (máy chiếu: Bật, Tắt, Che hình, Bỏ che; OSC: địa chỉ và tham số), dòng hành động hỏng khi thiết bị không có trên máy này.

## 6. Test

- N11.1: `MIDIParser` với nốt bật, nốt bật lực 0, CC, đổi chương trình, trạng thái chạy tiếp, SysEx xen giữa, dữ liệu cụt, UMP nhiều từ; `MIDIPressDetector` với cần gạt kéo lên xuống quanh 64; `OSCCodec` khứ hồi mọi kiểu, đệm, gói lồng, gói hỏng trong `CorruptCorpus`, fuzz; `OSCAddressMap` đủ mọi dòng của bảng, tham số sai kiểu, lần nhả bằng 0; `OSCInboundPolicy`: tắt, ngoài mạng nội bộ, ngoài danh sách, vượt tốc độ, hành động không an toàn; `KeyBindingSet` khứ hồi với ba loại trigger, bản giả lập "bản cũ" bỏ mục lạ mà giữ mục phím; kiểm trùng nút.
- N11.2: `ShowEventDeriver` trên các cặp trạng thái (đổi trang, đổi mục, xoá lớp, đóng băng, đồng hồ) và trên chuỗi 10.000 lệnh ngẫu nhiên (không sập, không phát sự kiện khi trạng thái không đổi); `SlideAction` khứ hồi với case mới, bản cũ bỏ qua; chạy Thao tác nhanh có bước gửi lệnh gọi `DeviceCommandSink` đúng thứ tự, thiết bị thiếu ghi `failedActions`; khôi phục từ Sổ trạng thái không gọi sink; `PJLinkCodec` với lời đáp chuẩn, có và không xác thực, lời đáp lỗi, cụt; đường `/api/v1/do` (mã sai, quyền, chống dội 150 ms, Khoá) qua `remote-replay`.
- N11.3 và N11.5 (macOS): OSC vòng lặp nội bộ (gửi vào cổng của chính mình, hành động chạy); máy chủ PJLink giả trên cổng nội bộ (bật, xác thực sai, treo không đáp thì hết hạn 2 giây); nguồn MIDI ảo (`MIDISourceCreateWithProtocol`) nhấn nút, gỡ rồi tạo lại nguồn.

## 7. Danh sách thử tay

N11.3 và N11.4:

1. Cắm một bàn MIDI (hoặc dùng nút tự gán của Wing qua USB), mở tab Phím tắt, "Gán nút" cho Trang kế, nhấn nút: dòng hiện tên nút; nhấn lại khi đang chiếu: sang trang.
2. Gán cùng nút đó cho việc khác: Hệ thống hỏi chuyển, không để một nút hai việc.
3. Rút bàn MIDI khi đang chiếu: cảnh báo nhẹ, mọi thứ khác chạy; cắm lại: trong 2 giây nút chạy tiếp, không phải gán lại.
4. Bật OSC, từ máy khác trong mạng gửi `/trinhchieu/next`: sang trang. Gửi 200 thông điệp trong một giây: Hệ thống không khựng, phần vượt bị bỏ.
5. Tắt OSC: thông điệp không còn tác dụng. Bật Khoá khi đang nhóm: hành vi giống remote web.
6. Giết tiến trình khi bàn MIDI đang cắm, mở lại: nút chạy ngay sau khi app lên.

N11.5 và N11.6:

7. Thêm thiết bị ngoài kiểu OSC trỏ tới một máy đang chạy công cụ xem OSC, bấm Gửi thử: bên kia nhận.
8. Tạo Thao tác nhanh "Bắt đầu buổi nhóm" gồm đổi Cảnh và gửi lệnh; chạy: cả hai xảy ra. Tắt máy nhận rồi chạy lại: trang và cảnh vẫn đổi ngay, 2 giây sau có một cảnh báo nhẹ.
9. Bật "Nhận sự kiện" cho thiết bị OSC, đổi trang: bên kia nhận `/trinhchieu/event/slide`.
10. Nếu có máy chiếu hỗ trợ PJLink: Bật, Che hình, Tắt. Nếu chưa có: ghi "chưa thử trên máy chiếu thật" vào PR.
11. Cài Companion, nhập trang nút mẫu, dán mã bộ điều khiển: bấm nút trên bàn nút giả lập của Companion, Hệ thống sang trang.
12. Nếu thử được với Wing: gán một nút tự gán của Wing gửi nốt MIDI rồi gán cho Trang kế; và gửi một lệnh OSC từ Thao tác nhanh tới Wing. Ghi kết quả vào PR.

## 8. Câu cần hỏi Phuoc

1. Bạn đang có, hoặc định mua, thiết bị nào: Stream Deck, bàn MIDI (Akai APC mini, nanoKONTROL…), máy chiếu có cổng mạng hỗ trợ PJLink? Mặc định: làm khung chung, MIDI, OSC, thử bằng Wing và công cụ giả lập; PJLink có mã và test với máy chủ giả, ghi rõ chưa thử máy thật.
2. Stream Deck đi qua Companion (phương án A), được không? Mặc định: có.
3. Có phần mềm nào của bạn cần WebSocket không? Mặc định: không, dùng SSE và OSC.
4. Danh sách thiết bị ngoài lưu theo máy (như bảng phím) hay theo thư viện (như Giàn đèn)? Mặc định: theo máy, mang đi bằng `.tccfg`.
5. Nút MIDI có cho gán mọi hành động như bàn phím (kể cả hành động không cho remote, ví dụ Khoá) không? Mặc định: có, vì bàn MIDI cắm trực tiếp vào máy.
