# TL.2 Máy đèn: trộn, mờ, khung DMX, mã hoá và đường gửi

**Model:** Opus 5.5 · **Phụ thuộc:** TL.0 (phần mã), TL.1 · **Ước lượng:** 4 ngày · **Chạy:** Linux · **Chia PR:** hai PR: PR 1 máy đèn thuần (2,5 ngày), PR 2 vòng gửi và đường gửi hoàn chỉnh (1,5 ngày).

Biến "những gì cần sáng" thành byte đi ra dây, 40 lần mỗi giây, không phụ thuộc luồng chính. Sau task này, một chương trình thử nhỏ chạy được một quãng mờ thật ra đèn; chưa có cảnh lưu, chưa có giao diện.

## 1. PR 1: máy đèn thuần (target `Lighting`)

### 1.1 Đầu vào: `LightingSnapshot`

Giá trị thuần, `Sendable`, do `LightingController` (TL.3) dựng mỗi khi có lệnh và giao cho máy qua hộp thư. TL.2 định nghĩa kiểu và dựng tay trong test.

```swift
public struct AttributeKey: Sendable, Hashable { public var fixtureID: UUID; public var head: Int?; public var attribute: LightAttribute }

public enum LightValue: Sendable, Hashable, Codable {
    case level(Double)                         // 0...1
    case color(LightColor)                     // đặt cho cả họ màu của một đầu; máy tự đổi ra kênh thật
}
public struct LightColor: Sendable, Hashable, Codable { public var red, green, blue: Double; public var white: Double? }

/// Một nguồn giá trị đang hoạt động: một Cảnh đèn đang chạy, hoặc Bàn chỉnh đèn.
public struct ActiveSource: Sendable, Identifiable {
    public var id: UUID
    public var priority: Int                   // cao thắng; Bàn chỉnh đèn dùng Int.max
    public var activatedAt: Double             // giây theo đồng hồ máy; dùng cho "sau thắng"
    public var values: [AttributeKey: LightValue]
    public var fadeIn: Double                  // giây, 0 là cắt
    public var delay: Double
    public var level: Double                   // cần của nguồn, 0...1, nhân vào độ sáng
    public var releasingSince: Double?         // khác nil: đang mờ ra trong fadeOut giây rồi biến mất
    public var fadeOut: Double
}

public struct LightingSnapshot: Sendable {
    public var revision: UInt64
    public var rig: LightRig
    public var profiles: [UUID: FixtureProfile]
    public var sources: [ActiveSource]
    public var grandMaster: Double             // 0...1
    public var blackout: Bool
    public var highlighted: Set<HeadRef>
}
```

### 1.2 `LightingEngine.render(at now: Double) -> [Int: UniverseFrame]`

`UniverseFrame` là 512 byte cố định (bộ đệm cấp sẵn, dùng lại mỗi nhịp). Thứ tự đúng như README mục 4.4:

1. Mọi kênh của mọi đèn có địa chỉ: `defaultValue`.
2. Với từng `AttributeKey`, duyệt `sources` theo `(priority, activatedAt)` tăng dần:
   - Thuộc tính thường (LTP): nguồn sau ghi đè nguồn trước. Trong lúc `now < activatedAt + delay + fadeIn`, giá trị là nội suy tuyến tính từ **giá trị đang ra ngay trước khi nguồn bật** tới giá trị đích. Máy giữ "giá trị đang ra" của nhịp trước cho từng khoá để làm mốc bắt đầu (đây là trạng thái duy nhất của máy ngoài ảnh chụp).
   - Kênh `snaps`: đổi ngay tại `activatedAt + delay`, không nội suy.
   - Độ sáng (`dimmer`): trong cùng mức ưu tiên lấy **lớn nhất** của `giá trị × level × hệ số mờ` (HTP); mức ưu tiên cao hơn mà có đặt độ sáng cho khoá đó thì thay hẳn mức thấp.
   - Nguồn đang nhả: hệ số mờ đi từ 1 về 0 trong `fadeOut`; với thuộc tính LTP, giá trị trôi về nguồn kế dưới (hoặc mặc định). Hết `fadeOut` thì máy báo `finishedReleases` để bộ điều phối gỡ.
3. `highlighted`: các kênh có `highlightValue` nhận giá trị đó; độ sáng lên 1.
4. Độ sáng nhân `grandMaster`; `blackout` đưa độ sáng về 0 trừ đèn `keepsOnBlackout`.
5. Đổi ra kênh thật:
   - `LightValue.color` sang bộ phát mà chế độ có: RGB chép thẳng; RGBW: nếu `white == nil` thì tách phần trắng `w = min(r, g, b)` rồi trừ khỏi ba màu; RGBA: hổ phách lấy từ phần chung của đỏ và lục; CMY: `1 − rgb`; chỉ có bánh màu: bỏ qua (TL.9 trở đi mới tìm ô gần nhất).
   - Đèn không có kênh `dimmer` mà có màu: **độ sáng ảo**, nhân độ sáng vào các kênh màu.
   - `inverted`, `invertPan`, `invertTilt`, `swapPanTilt`.
   - 16 bit: `v × 65535` làm tròn, byte cao vào `offset`, byte thấp vào `fineOffset`. 8 bit: `v × 255` làm tròn.
6. Ghi vào khung của `address.universe`. Đèn chưa có địa chỉ, hoặc tràn quá 512, bị bỏ qua (đã có `RigIssue`).

Bắt buộc: không cấp phát trong `render` sau lần đầu với một `revision` (bảng tra từ `AttributeKey` ra vị trí byte dựng lại khi `revision` đổi, ngoài đường nóng); mọi phép chia có chặn; `NaN` và số ngoài 0…1 trong ảnh chụp bị kẹp.

`render` cũng điền `LightingMeter` (giá trị đang ra của từng đầu: độ sáng, màu đã trộn, pan, tilt) cho Sơ đồ sân khấu.

### 1.3 Test PR 1 (đồng hồ giả, không ngủ)

1. Một nguồn, một đèn RGB có kênh độ sáng tại địa chỉ 1: byte đúng.
2. Mờ 2 giây từ 0 lên 1: tại 0; 0,5; 1; 2; 3 giây ra 0; 64; 128; 255; 255 (sai số 1). Kênh 16 bit đơn điệu, không giật bậc 8 bit.
3. Mờ chéo: nguồn B bật khi A đang ở giữa quãng mờ, mốc bắt đầu là giá trị đang ra, không nhảy.
4. HTP: hai nguồn cùng mức đặt độ sáng 0,3 và 0,8 ra 0,8; nhả nguồn 0,8 thì mờ xuống 0,3, không rơi về 0.
5. LTP: nguồn sau thắng màu; nhả nó thì màu trôi về nguồn trước.
6. Ưu tiên: Bàn chỉnh đèn thắng mọi cảnh; bỏ thì trả về cảnh.
7. Kênh nhảy không nội suy. Trễ được tôn trọng.
8. Cần tổng 0,5 chia đôi độ sáng, không đụng màu của đèn có kênh độ sáng; với đèn độ sáng ảo thì màu giảm theo. Tắt đèn: 0 trừ đèn `keepsOnBlackout`.
9. RGB sang RGBW, RGBA, CMY: bảng giá trị viết tay (trắng thuần, đỏ thuần, hổ phách, xám 50%).
10. Đảo, đổi pan và tilt.
11. Đèn nhiều đầu: giá trị đặt cho cả đèn áp cho mọi đầu; đặt cho một đầu thắng giá trị cả đèn.
12. Thuộc tính đèn không có (đặt zoom cho đèn par): bỏ qua, không lỗi.
13. Thử ngẫu nhiên có hạt giống: 10.000 ảnh chụp ngẫu nhiên (kể cả `NaN`, thời gian âm, đèn chồng địa chỉ) không sập, mọi byte trong 0…255.
14. Đo: 100 đèn 16 kênh, 3 nguồn, 4 đường DMX: `render` dưới 0,5 ms trung bình trên máy CI (test hiệu năng chỉ cảnh báo, theo quy ước CI).

## 2. PR 2: vòng gửi và đường gửi

### 2.1 `LightingIO`: hoàn chỉnh ba đường gửi

```swift
public protocol DMXTransport: Sendable {
    func send(frame: UniverseFrame, sequence: UInt8)     // không chặn, không ném; lỗi ghi vào health
    var health: TransportHealth { get }                   // .ok, .degraded(lý do, từ lúc), .down(lý do, từ lúc)
    func close(sendFinal: Bool)
}
```

- `SACNTransport`: CID cố định theo máy (UUID lưu ở thiết lập, truyền vào), tên nguồn "Hệ thống", ưu tiên theo `OutputRoute`; multicast `239.255.<hi>.<lo>` hoặc unicast; chọn giao diện mạng theo IP. `close(sendFinal: true)` gửi ba gói có cờ kết thúc luồng (chỉ dùng khi người dùng chọn "trả quyền cho bàn khác").
- `ArtNetTransport`: unicast tới `host`, cổng 6454. `ArtNetDiscovery`: gửi ArtPoll mỗi 3 giây trên giao diện đã chọn, giữ bảng bộ chuyển (IP, tên ngắn, tên dài, các `portAddress` ra, lần cuối thấy); quá 10 giây không trả lời thì đánh dấu vắng.
- `EnttecProTransport`: tìm cổng theo số sê-ri (ứng dụng truyền vào hàm liệt kê cổng; trên Linux test bằng cặp cổng giả `openpty`); ghi không chờ; bộ đệm đầy thì bỏ khung cũ, không dồn; mất thiết bị (`ENXIO`, `EIO`) chuyển `.down`, thử mở lại mỗi 1 giây.
- `SourceConflictDetector`: nghe trên cùng đường DMX; thấy gói ArtDmx hoặc sACN từ IP khác (hoặc CID khác) trong 3 giây qua thì báo nguồn đó.
- Lỗi gửi do chưa có quyền Mạng cục bộ (macOS trả `EHOSTUNREACH` hoặc `EPERM` cho đích trong mạng cục bộ): `health = .down(.localNetworkDenied)`; phân biệt với mất cáp (`ENETDOWN`, `ENETUNREACH`).

### 2.2 `LightingRunner`

- Giữ `LightingEngine`, các `DMXTransport` theo `OutputRoute`, hộp thư ảnh chụp (`Mutex` hoặc khoá nhẹ tương đương chạy được trên Linux).
- Một luồng riêng (không phải `@MainActor`, không phải hàng đợi dùng chung): nhịp 25 ms theo đồng hồ đơn điệu, hẹn theo mốc tuyệt đối (không cộng dồn sai số). Mỗi nhịp: lấy ảnh chụp mới nhất, `render`, gửi mọi đường. Nhịp trễ quá 100 ms thì bỏ các nhịp lỡ, không gửi bù dồn.
- `start()`, `stop(mode:)` với `mode` là `.hold` (ngừng gửi, không gửi gì thêm) hoặc `.fadeTo(snapshot, seconds)`.
- **Không gửi gì cho tới khi nhận ảnh chụp đầu tiên có ít nhất một nguồn** (quy tắc an toàn 2 của README mục 7).
- Đổi `routes` khi đang chạy: đường gửi mới nhận ngay khung hiện tại; đường bị gỡ đóng theo `.hold`.
- `meter()`, `healthSummary()`: đọc được từ luồng khác không chặn vòng gửi.

### 2.3 Test PR 2

1. Vòng lặp sACN và Art-Net qua `127.0.0.1`: chạy 2 giây, bên nhận đếm 70 đến 90 khung mỗi đường, số thứ tự liên tục, nội dung đúng quãng mờ.
2. Luồng chính bị chặn 3 giây (test tự chặn): bên nhận vẫn nhận đều; quãng mờ đang chạy hoàn tất đúng giờ.
3. Chưa có ảnh chụp: 1 giây không gói nào đi ra.
4. `stop(.hold)`: không có gói nào sau đó, gói cuối không phải toàn 0.
5. ENTTEC qua `openpty`: khung đúng byte; đóng đầu kia giữa chừng, đường gửi chuyển `.down` trong 2 giây, mở lại đầu kia thì `.ok` trong 2 giây, không cần gọi gì.
6. Đường gửi tới địa chỉ không tới được: `send` trở về dưới 1 ms, vòng gửi các đường khác không trễ.
7. `ArtNetDiscovery` với bộ trả lời giả: thấy, rồi vắng sau 10 giây im lặng; gói trả lời hỏng không làm sập.
8. `SourceConflictDetector`: bộ phát giả thứ hai trên cùng đường DMX được báo; chính mình không tự báo mình.
9. Thread Sanitizer sạch (chạy theo quy ước CI hiện có).
10. 30 phút chạy liên tục bằng công cụ thử (bấm tay trên Mac, ghi vào mô tả PR): bộ nhớ không tăng, độ lệch nhịp phân vị 99 dưới 5 ms.

## 3. Tiêu chí xong

- Hai PR đều: CI `core` xanh, lint độ bền sạch, độ phủ `Lighting` từ 90% và `LightingIO` từ 85%, `.changes/` (`patch`), `plans/CHECKLIST.md`.
- `dmx-probe` thêm lệnh `fade --via … --fixture-profile <tên loại dựng sẵn> --address A --color r,g,b --seconds S` chạy qua `LightingRunner` thật: Phuoc nhìn được một quãng mờ màu trên đèn thật trước khi có giao diện.
- Ghi vào mô tả PR mọi chỗ lệch đặc tả và lý do; chỗ đặc tả thiếu hoặc mâu thuẫn thì dừng và hỏi, không tự suy luận lại kiến trúc.
