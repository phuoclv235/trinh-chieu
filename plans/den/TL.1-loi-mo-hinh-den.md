# TL.1 Lõi mô hình đèn: loại đèn, Giàn đèn, nhóm, định dạng tệp

**Model:** Opus 5.5 · **Phụ thuộc:** kế hoạch [mảng TL](README.md) được duyệt (thuật ngữ mục 8) · **Ước lượng:** 3 ngày · **Chạy:** Linux · **Chia PR:** một PR. Là nền của mọi task TL sau.

Dựng target `Lighting` với phần dữ liệu thuần: mô tả được một giàn đèn thật, kiểm được nó có hợp lệ không, đọc ghi ra tệp. Chưa có gì chạy theo thời gian (TL.2), chưa có cảnh (TL.3).

## 1. Phạm vi

- Target `Lighting` trong `Packages/TrinhChieuCore` (chỉ Foundation; **không** phụ thuộc `CoreModel`), `LightingTests` (dùng `CorruptCorpus`).
- `docs/thuat-ngu.md`: thêm bảng ở README mục 8 (tệp nguy hiểm; chép đúng, không đổi dòng cũ).
- `docs/kien-truc.md`: mục mới "9. Điều khiển đèn" gồm sơ đồ, năm quy tắc và bảng module của README mục 4.1, 4.2; thêm ba target vào sơ đồ phụ thuộc.
- `docs/dinh-dang-tep.md`: mục mới "20. Đèn (`lighting/`)".
- `docs/doi-chieu-tinh-nang.md`: hai dòng "Đèn DMX…" đã được sửa ở PR kế hoạch; không đụng nữa.
- Không sửa `CoreModel`, `LibraryStore`, ứng dụng. (`LibraryStore` đọc ghi `lighting/` ở TL.3, cùng lúc với cảnh.)

## 2. Kiểu dữ liệu

```swift
/// Thứ chỉnh được. Chuỗi ổn định trong tệp; khoá lạ (bản mới hơn ghi) giữ nguyên dạng `.other(String)`, không vứt.
public struct LightAttribute: RawRepresentable, Sendable, Hashable, Codable { public var rawValue: String }
// Hằng dựng sẵn: dimmer, red, green, blue, white, amber, lime, uv, cyan, magenta, yellow, warmWhite, coolWhite,
// colorTemperature, colorWheel, colorMacro, pan, tilt, panTiltSpeed, zoom, focus, iris, frost, prism, prismRotation,
// gobo, goboRotation, shutter, strobe, effectMacro, effectSpeed, control (reset, bật tắt bóng), other
public enum AttributeFamily: String, Sendable, Codable, CaseIterable { case intensity, color, position, beam, control }
extension LightAttribute { public var family: AttributeFamily { … } }

public struct ChannelRange: Sendable, Hashable, Codable {       // một khoảng có tên của kênh
    public var from: UInt8, to: UInt8                            // 0...255, from <= to
    public var name: String                                      // "Mở", "Chớp chậm → nhanh", "Gobo 3"
    public var kind: RangeKind                                   // .fixed (một giá trị), .continuous (trượt trong khoảng)
}

public struct ChannelDefinition: Sendable, Hashable, Codable {
    public var attribute: LightAttribute
    public var head: Int?                 // nil: của cả đèn; 0...: của đầu thứ mấy
    public var offset: Int                // vị trí trong chế độ, 0 là kênh đầu
    public var fineOffset: Int?           // kênh mịn (16 bit); nil là 8 bit
    public var defaultValue: Double       // 0...1; gửi khi không ai điều khiển
    public var highlightValue: Double?    // giá trị khi "làm nổi"; nil là không đổi
    public var snaps: Bool                // true: nhảy, không mờ (gobo, bánh màu, điều khiển)
    public var inverted: Bool
    public var ranges: [ChannelRange]     // rỗng: cả kênh là một dải liên tục
}

public struct FixtureMode: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String               // "7 kênh", "Extended 14ch"
    public var channelCount: Int          // 1...512
    public var headCount: Int             // 1 trở lên
    public var channels: [ChannelDefinition]
}

public struct FixtureProfile: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int         // 1
    public var id: UUID
    public var manufacturer: String, name: String
    public var modes: [FixtureMode]       // ít nhất một
    public var source: ProfileSource      // .builtIn, .user, .openFixtureLibrary(key), .gdtf(fixtureTypeID)
    public var notes: String
}

public struct DMXAddress: Sendable, Hashable, Codable { public var universe: Int /* 1...63999 */; public var channel: Int /* 1...512 */ }

public struct Fixture: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var number: Int                // số người dùng thấy và gõ, duy nhất trong giàn
    public var name: String
    public var profileID: UUID, modeID: UUID
    public var address: DMXAddress?       // nil: chưa gán địa chỉ (soạn được, không ra đèn)
    public var invertPan: Bool, invertTilt: Bool, swapPanTilt: Bool
    public var keepsOnBlackout: Bool      // đèn hội trường: Tắt đèn không đụng tới
    public var plot: PlotPosition?        // x, y 0...1 và góc trên Sơ đồ sân khấu
}

public struct FixtureGroup: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID; public var name: String
    public var members: [HeadRef]         // có thứ tự; HeadRef = (fixtureID, head: Int?)
}

public struct OutputRoute: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var universe: Int              // đường DMX của Hệ thống
    public var destination: OutputDestination
    public var isEnabled: Bool
}
public enum OutputDestination: Sendable, Hashable, Codable {
    case sacn(universe: Int, unicastHost: String?, priority: Int)   // priority 0...200, mặc định 100
    case artNet(host: String, portAddress: Int)                      // portAddress 0...32767
    case enttecPro(serial: String, port: Int)                        // port 1 hoặc 2 (Mk2)
}

public struct LightRig: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int         // 1
    public var id: UUID; public var name: String
    public var fixtures: [Fixture]
    public var groups: [FixtureGroup]
    public var routes: [OutputRoute]
}
```

Giải mã khoan dung như `SlideAction`: phần tử mảng hỏng bị bỏ riêng phần tử đó kèm một `LightingDecodeNote`, không làm hỏng cả tệp; trường thiếu lấy mặc định; số ngoài khoảng bị kẹp. Khoá lạ ở cấp tệp giữ lại khi ghi (để bản cũ không xoá dữ liệu của bản mới).

## 3. Phép toán thuần

- `RigValidator.issues(rig:profiles:) -> [RigIssue]`: hai đèn chồng địa chỉ (nêu cả hai tên và khoảng kênh); đèn tràn quá kênh 512; đèn trỏ tới loại hoặc chế độ không còn; trùng `number`; đường DMX có đèn mà không có đường xuất nào bật; hai đường xuất trùng đích. Mỗi `RigIssue` có mức (Chặn, Nên sửa) và lời tiếng Việt đầy đủ, theo mẫu `LookIssue`.
- `RigEditing` (hàm thuần trả giàn mới, cho Hoàn tác về sau): `addFixtures(profile:mode:count:startingAt:)` tự xếp địa chỉ liền nhau từ chỗ trống đầu tiên đủ rộng và đánh số tiếp; `readdress`, `renumber`, `remove` (gỡ luôn khỏi nhóm), `duplicate`, `firstFreeAddress(universe:width:)`, `universeMap(universe:) -> [SlotOwner?]` (512 ô, cho lưới địa chỉ).
- `ProfileValidator.issues(profile:)`: `offset`, `fineOffset` ngoài `channelCount`; hai kênh trùng vị trí; khoảng chồng nhau; chế độ không có kênh nào; `head` ngoài `headCount`.
- `BuiltInProfiles.all`: khoảng 20 loại chung dựng bằng mã (không phải tệp): Dimmer 1 kênh; RGB 3; RGBW 4; RGBA 4; RGBAW 5; RGBAW+UV 6; mỗi loại màu thêm bản có kênh độ sáng đứng đầu và bản có độ sáng cộng chớp; Trắng ấm lạnh 2; Đầu quay Spot 8 bit (pan, tilt, tốc độ, độ sáng, chớp, bánh màu, gobo) và 16 bit; Đầu quay Wash RGBW 16 bit; Thanh LED 8 đoạn RGB (8 đầu, 24 kênh). `id` cố định (UUID hằng) để tệp giàn trỏ tới ổn định qua các bản.
- `ProfileBuilder`: dựng `FixtureProfile` từ danh sách tên kênh theo thứ tự ("Dimmer, Red, Green, Blue, Strobe"), đoán thuộc tính theo tên tiếng Anh và tiếng Việt thường gặp (bảng tra trong mã; không đoán được thì `.other`). Đây là lõi của Trình tạo loại đèn (TL.6).

## 4. Tệp

```
<thư viện>/lighting/rig.json                    LightRig
<thư viện>/lighting/profiles/<uuid>.json        FixtureProfile do người dùng tạo hoặc nhập (loại dựng sẵn không ghi ra tệp)
```

JSON khoá sắp xếp, thụt 2, như các tài liệu khác. `LightingCodec.encode`, `decode(_:) -> (value, notes)`. Phiên bản định dạng riêng `schemaVersion` cho từng loại tệp, bắt đầu từ 1; khung migration theo mẫu `DocumentMigration` nhưng đặt trong `Lighting` (chưa có bước nào). Đọc tệp có `schemaVersion` lớn hơn bản hiểu được: trả lỗi "tệp của bản Hệ thống mới hơn", không ghi đè.

## 5. Test

1. Vòng mã hoá cho mọi kiểu; ảnh chụp JSON của một giàn mẫu (12 đèn, 3 loại, 2 đường DMX) trong `Tests/LightingTests/Fixtures/`.
2. `RigValidator`: mỗi loại lỗi một ca dương và một ca âm; đèn 16 kênh ở địa chỉ 500 tràn; hai đèn chồng đúng 1 kênh.
3. `addFixtures` 10 đèn 7 kênh vào đường DMX đã có lỗ hổng: điền đúng lỗ đầu tiên đủ rộng; hết chỗ thì trả lỗi, không xếp nửa chừng.
4. Mọi loại trong `BuiltInProfiles` qua `ProfileValidator` không lỗi; `id` không trùng; ảnh chụp danh sách `id` để ai đổi nhầm thì test đỏ.
5. `ProfileBuilder`: 30 dòng tên kênh thật chép từ sách hướng dẫn đèn phổ thông (đặt trong test) ra đúng thuộc tính.
6. Tệp hỏng: `CorruptCorpus` sinh 500 biến thể của `rig.json` và một tệp loại đèn; giải mã không sập, không treo, tệp cụt trả lỗi hoặc giá trị kèm ghi chú.
7. Khoá lạ ở cấp tệp và `LightAttribute` lạ sống sót qua đọc rồi ghi.

## 6. Tiêu chí xong

- CI `core` xanh; lint độ bền sạch; độ phủ `Lighting` từ 90%.
- `Lighting` không import gì ngoài Foundation; `swift build` trên Linux không cảnh báo strict concurrency.
- Ba tệp tài liệu ở mục 1 đã cập nhật trong cùng PR; `.changes/TL.1-loi-mo-hinh-den.md` (`patch`: chưa có gì người dùng thấy); `plans/CHECKLIST.md`.
- Ghi vào mô tả PR mọi chỗ lệch đặc tả và lý do.
