# N3. Chỉnh hình từng nguồn vào (TV.3, ĐC11) và Mốc trên video (ĐC10)

Lập bằng Fable 5.2 ngày 2026-12-17 theo lời Phuoc "Làm hết, nhanh". Thứ tự tổng và câu hỏi gom ở [../giai-doan-2/README-led-nang-cao-dieu-khien-ngoai.md](../giai-doan-2/README-led-nang-cao-dieu-khien-ngoai.md). Thiết kế gốc: `camera-va-ghi-hinh.md` mục 2.2, 4.3; `README.md` dòng TV.3.

Hai phần độc lập, đặt chung tệp vì cùng thuộc giai đoạn 3: **N3a Chỉnh hình nguồn** và **N3b Mốc trên video**.

## 0. Đã có trên main (kiểm 2026-12-17)

- TV.1 PR 1 (#299) và PR 2a: `InputSource.Kind.camera`, `CameraCaptureSource` giao khung **BGRA** thẳng từ AVFoundation, lật gương bằng `connection.isVideoMirrored` (`InputSource.mirrored`), vùng cắt `InputSource.crop`. Không có lượt vẽ đổi màu riêng cho camera.
- Bộ trộn đã chỉnh sáng, tương phản, bão hoà theo lớp (`LayerEffects.colorAdjust`, `LayerCompositor`), đã có `InputFrameHub` và `InputFrame`.
- Video ghim: `ShowState.pinnedPosition(_:at:)`, `LayerTransport` (tạm dừng, tua), dải tua `ClipTransportStrip`, `mediaDidEnd`, `EndAction`, Tự sang trang khi video hết, màn hình nhắc hiện tên clip và thời gian còn lại.
- Chưa có: `SourceAdjust`, `LatencyProbe`, `AudioDelayLine`, mốc trên video.

Thread camera đang làm TV.1 PR 2b và PR 3 (`CameraCapture*`, `App/Inputs`). Đặc tả này **không sửa** các tệp bắt hình camera; phần Mac của N3a chờ TV.1 PR 3 merge để khỏi giẫm nhau ở hộp "Thiết lập nguồn".

---

## Phần A. Chỉnh hình nguồn (N3a = TV.3)

### A1. Việc người trực cần

- Camera lên LED hoặc gửi Zoom bị ám vàng, tối, nhạt: kéo vài thanh trượt là sửa xong, một lần, đúng ở mọi nơi nguồn đó xuất hiện (LED, hình gửi Zoom, xem trước, bản ghi).
- Bấm vào một chỗ trắng trong hình (áo, tờ giấy) để Hệ thống tự cân trắng.
- Camera treo ngược: xoay 180 độ.
- So nhanh trước và sau khi chỉnh, trả về mặc định, chép phép chỉnh sang camera thứ hai.
- Cũng dùng được cho Nguồn bắt hình và Luồng Zoom (hình người dự quá tối).

Không làm: máy đo sóng, bánh xe màu, LUT, khoá màu.

### A2. Thiết kế

**Mô hình (`CoreModel/Input/SourceAdjust.swift`, Linux):**

```swift
public struct SourceAdjust: Sendable, Hashable, Codable {
    public var rotate180: Bool
    public var brightness: Double     // -1...1, 0 là không đổi (cùng biên với LookFilters)
    public var contrast: Double       // 0...2, 1 là không đổi
    public var saturation: Double     // 0...2, 1 là không đổi
    public var temperature: Double    // -1...1, âm là lạnh hơn, dương là ấm hơn
    public var tint: Double           // -1...1, âm là xanh lá, dương là tím
    public static let none: SourceAdjust
    public var isNone: Bool
    public func clamped() -> SourceAdjust
    public var colorMatrix: ColorMatrix3x4          // gộp mọi phép chỉnh màu thành một ma trận cho shader
    public static func whiteBalance(sample: RGBA, keeping: SourceAdjust) -> SourceAdjust   // "Lấy trắng"
}
```

`InputSource` thêm một trường tuỳ chọn `adjust: SourceAdjust?` (không chỉnh thì không ghi; giải mã khoan dung, kẹp biên; tệp cài đặt cũ đọc được, không cần chuyển đổi). Lật gương vẫn là `InputSource.mirrored` của TV.1, không lặp lại trong `SourceAdjust`.

**Áp ở đâu (đổi so với thiết kế gốc, xem bảng A3):** áp lúc bộ trộn vẽ mục `.input`, không thêm lượt vẽ nào. `InputFrame` (kiểu của `RenderEngine`, không phải tệp nguy hiểm) thêm trường `adjust: SourceAdjust?`; `InputFrameHub` giữ bảng `InputSourceID → SourceAdjust` (`setAdjust(_:for:)`, đọc dưới khoá) và gắn vào khung khi `latestTexture` trả về. `LayerCompositor` nhân `colorMatrix` vào bước lấy mẫu của ô nguồn vào và đảo toạ độ khi `rotate180`. Vì mọi đầu ra, ô xem trước, đầu ra bề mặt (camera ảo, gửi Zoom, bản ghi) đều vẽ qua bộ trộn nên quy tắc "xem trước = LED" tự đúng. **Không sửa `RenderScene.swift`.**

**Ứng dụng:** `CaptureSourcesController` đẩy `adjust` vào hub mỗi khi danh sách nguồn đổi hoặc thanh trượt kéo (kéo là thấy ngay, lưu cài đặt sau 0,3 giây ngừng kéo). Ô xem sống trong hộp thiết lập vẽ qua cùng bộ trộn; giữ nút "So với gốc" thì tạm đẩy `nil`.

**Đo trễ và Trễ tiếng (TV.3b, tách ra, xem A5):** `AudioDelayLine` (bộ đệm vòng thuần Swift, 0 đến 400 ms, đổi số trễ không gây tiếng nổ nhờ mờ chéo 10 ms) làm lõi ngay trong PR Linux vì rẻ. Việc nối vào `ZoomAudioCapture` (đường tiếng đã chỉnh qua nhiều buổi nhóm thật) và `LatencyProbe` (nháy ô sáng, tìm bước nhảy độ sáng trong khung camera) chờ có card thu và số đo trễ thật.

### A3. Phương án, ưu và khuyết

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Lưu trên `InputSource`, áp lúc bộ trộn vẽ ô nguồn vào (khuyến nghị)** | Không thêm lượt vẽ, gần như không tốn GPU; dùng cho mọi loại nguồn (camera, cửa sổ, Luồng Zoom); không đụng mã bắt hình camera của thread khác; không sửa hợp đồng dựng hình | Thứ gì đọc khung thô không qua bộ trộn (ví dụ `LatencyProbe`) sẽ thấy hình chưa chỉnh, điều này đúng ý |
| B. Thiết kế gốc: áp ở bước đổi khung camera sang BGRA trước khi vào hub | Mọi nơi đọc khung đều thấy hình đã chỉnh | TV.1 PR 2a đã xin BGRA thẳng từ AVFoundation nên bước đổi màu đó không còn; làm theo B là thêm một lượt vẽ mỗi khung cho mỗi camera, chỉ áp được cho camera, và phải sửa `CameraCaptureSource` đang do thread camera giữ |
| C. Thêm trường vào `InputRef` trong `RenderScene.swift` | Chỉnh khác nhau theo từng cảnh | Sửa tệp nguy hiểm; trùng việc với Bộ lọc của vùng (TB.3) |
| D. Chỉ dùng Bộ lọc của vùng | Không viết gì | Phải chỉnh lại ở từng Cảnh đầu ra; không có cân trắng; nguồn ghim ở Lớp Zoom không có vùng |

Chọn A. Bộ lọc của vùng vẫn là chỗ trang trí theo Cảnh (bo góc, viền, mờ).

### A4. Độ bền

- `adjust` hỏng trong tệp cài đặt (sai kiểu, `NaN`, ngoài biên): đọc thành không chỉnh hoặc kẹp biên, nguồn vẫn chạy.
- Đổi `adjust` không khởi động lại phiên bắt hình, không tạo lại texture: kéo thanh trượt khi camera đang lên LED không nháy hình.
- Rút camera rồi cắm lại (kể cả sang cổng khác): `adjust` đi theo `InputSourceID` nên vẫn đúng.
- `AudioDelayLine`: cấp phát một lần lúc tạo, không cấp phát trên luồng âm thanh; trễ bằng 0 là đường đi thẳng, cho ra đúng từng mẫu như trước.

### A5. Chia PR

| PR | Nội dung | Chạy | Cần mẫu | Phụ thuộc | Ngày |
| --- | --- | --- | --- | --- | --- |
| **N3a.1** Lõi | `SourceAdjust`, `ColorMatrix3x4`, `whiteBalance`, trường `InputSource.adjust`, `AudioDelayLine`; thuật ngữ "Chỉnh hình nguồn", "Trễ tiếng" | Linux | Không | Sửa `InputSource.swift` một dòng trường và phần mã hoá: báo thread camera trước khi mở PR | 1 |
| **N3a.2** Bộ trộn | `InputFrame.adjust`, `InputFrameHub.setAdjust`, `LayerCompositor`; ảnh chuẩn | Mac | Không | N3a.1 | 1 |
| **N3a.3** Giao diện | Mục "Chỉnh hình" trong hộp "Thiết lập nguồn" theo mẫu: 5 thanh trượt, Xoay 180 độ, Lấy trắng, So với gốc, Về mặc định, "Chép sang nguồn khác…" | Mac | **Có** | N3a.2, TV.1 PR 3 đã merge, mẫu duyệt | 1,5 |
| **TV.3b** Đo trễ, Trễ tiếng | `LatencyProbe`, nối `AudioDelayLine` vào tiếng gửi Zoom và tiếng bản ghi | Mac | Có (ô trong cùng hộp, vẽ sẵn ở mẫu N3a) | Có card thu, TG.1 PR 2 xong, có số đo trễ thật | 2 (chưa xếp lịch) |

### A6. Test

- N3a.1: `colorMatrix` của `none` là ma trận đơn vị; từng thanh trượt ở hai đầu biên cho màu đúng với ba màu thử (xám 50%, đỏ, da người); `whiteBalance` với mẫu ám vàng đưa mẫu về xám trung tính sai số dưới 2/255; mẫu đen hoặc cháy trắng thì giữ nguyên `adjust`; mã hoá khứ hồi; giải mã khoan dung; `InputSource` cũ không có `adjust` đọc và ghi lại y nguyên. `AudioDelayLine`: trễ 0 trả đúng mẫu vào; trễ 100 ms ở 48 kHz lùi đúng 4.800 mẫu; đổi trễ giữa chừng không có bước nhảy biên độ lớn hơn 1%; khối vào dài hơn bộ đệm; sạch dưới Thread Sanitizer.
- N3a.2 (macOS): ảnh chuẩn một khung thử qua bộ trộn với `none` (giống hệt trước), ấm, lạnh, xoay 180; hai đầu ra cùng thấy một kết quả.

### A7. Danh sách thử tay (N3a.3)

1. Mở Thiết lập nguồn của camera, kéo Nhiệt màu: ô xem sống, LED và ô xem trước LED đổi cùng lúc, không nháy.
2. Bấm Lấy trắng rồi bấm vào tờ giấy trắng trong hình: hình hết ám màu.
3. Giữ "So với gốc": thấy hình chưa chỉnh; thả ra về hình đã chỉnh.
4. Bật Xoay 180 độ: hình lộn ngược ở mọi đầu ra, vùng cắt vẫn đúng chỗ.
5. Gửi Zoom cảnh "Camera, chữ dải dưới": người xem Zoom thấy màu đã chỉnh.
6. Rút camera, cắm lại sang cổng khác: hình trở lại sau dưới 2 giây, vẫn giữ phép chỉnh.
7. Thoát và mở lại Hệ thống: phép chỉnh còn nguyên.
8. Chỉnh hình một Nguồn bắt hình (cửa sổ trình duyệt): cũng có tác dụng.

---

## Phần B. Mốc trên video (N3b = ĐC10)

### B1. Việc người trực cần

- Đặt mốc tại một thời điểm trong clip (tính từ đầu, hoặc tính lùi từ cuối như "còn 30 giây") để Hệ thống tự: gửi lời nhắn lên màn hình nhắc ("Còn 30 giây, ban hát chuẩn bị"), chạy một Thao tác nhanh (đổi Cảnh đầu ra, bật nhạc, đổi cảnh đèn sau này), hoặc sang mục kế của chương trình.
- Thấy các mốc trên dải tua khi đang chiếu, biết mốc nào đã chạy.
- Mốc đi theo clip: clip dùng lại tuần sau không phải đặt lại.

### B2. Thiết kế

**Mô hình (`CoreModel/Document/MediaCue.swift`, Linux; `MediaAssetInfo` thêm trường tuỳ chọn `cues`):**

```swift
public struct MediaCue: Sendable, Hashable, Codable, Identifiable {
    public enum Anchor: Sendable, Hashable, Codable { case fromStart(Double), fromEnd(Double) }
    public enum Effect: Sendable, Hashable, Codable {
        case stageMessage(String, hold: Double)   // tối đa 200 ký tự; tự xoá sau `hold` giây (3...120, mặc định 10)
        case runMacro(UUID)
        case nextSlide
        case nextItem                             // mục chiếu được kế tiếp của chương trình đang mở
    }
    public var id: UUID
    public var anchor: Anchor
    public var label: String                      // tối đa 60 ký tự, hiện trên dải tua
    public var effect: Effect
    public var enabled: Bool
    public var everyLoop: Bool                    // clip lặp: chạy ở mọi vòng hay chỉ vòng đầu (mặc định chỉ vòng đầu)
}
// MediaAssetInfo.cues: [MediaCue]?   tối đa 32 mốc, sắp theo thời điểm; `nil` thì không ghi ra
public enum MediaCueSchedule {           // thuần
    static func resolved(_ cues: [MediaCue], duration: Double?) -> [ResolvedCue]   // fromEnd cần duration; thiếu thì bỏ mốc đó
    static func due(_ cues: [ResolvedCue], from previous: Double, to current: Double, loopLength: Double?) -> [ResolvedCue]
}
```

Thay đổi định dạng là cộng thêm (như `endAction`, `role`): không tăng `schemaVersion`, không cần chuyển đổi hay `.bak`. `Document/*` là tệp nguy hiểm: chỉ thêm trường tuỳ chọn, giải mã `try?` như các trường mới trước đó.

**Chạy mốc (trong `ShowController`, Linux):**

- Mỗi lần phát đang ghim (`playbackID` ở lớp Nền, Clip, Lớp phủ và video của mục media) có một bộ theo dõi riêng trong `ShowController` (thuộc tính riêng tư, **không vào `ShowState`**). Ở mỗi nhịp `tick()`, lấy vị trí bằng `ShowState.pinnedPosition(_:at:)`, gọi `MediaCueSchedule.due(from:to:)` và thực hiện hiệu ứng bằng lệnh có sẵn: `setStageMessage`, `runMacro`, `next`, đường `goToPlanItem`. Không thêm `ShowCommand` mới.
- Chỉ phát tự nhiên đi qua mốc mới chạy mốc. Tua nhảy qua mốc thì không chạy; tua lùi về trước mốc thì mốc sẵn sàng lại. Đang tạm dừng thì không có mốc nào chạy. "Phát lại từ đầu" (`restartLayerMedia`) là lần phát mới.
- Lời nhắn do mốc gửi tự xoá sau `hold` giây, chỉ khi lời nhắn trên màn hình nhắc vẫn đúng là lời nhắn đó (không xoá lời nhắn người trực vừa gõ).
- Đóng băng, Khoá khi đang nhóm, Tập dượt: theo đúng luật đang áp cho Tự sang trang (`autoAdvance`); công tắc tổng "Chạy hành động" (`ShowSettings.runSlideActions`) tắt thì mốc cũng không chạy.
- Tệp video hỏng (`mediaDidEnd(failed: true)` hoặc nguồn báo hỏng): không chạy mốc nào của lần phát đó.
- Mốc `nextItem` khi không có chương trình hoặc đã ở mục cuối, và mốc `runMacro` trỏ tới Thao tác nhanh đã xoá: bỏ qua, ghi vào `failedActions` để màn điều khiển cảnh báo nhẹ. Phép kiểm trước buổi nhóm thêm `brokenMediaCue`.
- Vì sao không vào Sổ trạng thái: sau khi khôi phục, bộ theo dõi bắt đầu từ vị trí hiện tại, các mốc trước đó coi như đã qua (không gửi lại lời nhắn cũ). Ghi rõ điều này trong mô tả PR theo quy tắc độ bền điểm 3.

**Giao diện (Mac, cần mẫu):** vạch mốc trên `ClipTransportStrip` (đã chạy thì mờ), di chuột hiện nhãn; chuột phải thẻ media "Mốc của clip…" mở bảng danh sách mốc (thời điểm, nhãn, việc làm, bật tắt); khi clip đang chiếu có nút "Thêm mốc tại đây" lấy vị trí hiện tại; chọn "Tính lùi từ cuối".

### B3. Phương án, ưu và khuyết

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Mốc lưu theo clip trong `media/<mã>.json`, chạy trong `ShowController` theo đồng hồ trạng thái (khuyến nghị)** | Đặt một lần dùng mãi; thuần, test được trên Linux với đồng hồ giả; không thêm lệnh, không sửa `ShowState`; đi theo thư viện và Gói mang đi | Cùng clip dùng ở hai mục muốn mốc khác nhau thì phải nhân bản clip; vị trí theo đồng hồ trạng thái có thể lệch vài chục mili giây so với khung đang hiện (đủ tốt cho lời nhắn và chuyển mục) |
| B. Mốc lưu theo mục chương trình | Mỗi lần dùng một bộ mốc riêng | Tuần sau phải đặt lại; clip bấm từ khung Media (ngoài chương trình) không có mốc; đụng `ServicePlan` |
| C. Chạy mốc ở phía ứng dụng theo thời gian thật của `AVPlayer` | Khớp khung hình nhất | Không test được trên Linux; lệch với trạng thái khi tua, tạm dừng; thêm một nguồn sự thật thứ hai |
| D. Dùng mốc chương (chapter) có sẵn trong tệp video | Không cần giao diện đặt mốc | Hầu hết clip không có; không mang được việc cần làm |

Chọn A.

### B4. Chia PR

| PR | Nội dung | Chạy | Cần mẫu | Phụ thuộc | Ngày |
| --- | --- | --- | --- | --- | --- |
| **N3b.1** Lõi | `MediaCue`, `MediaCueSchedule`, `MediaAssetInfo.cues`, chạy mốc trong `ShowController`, `brokenMediaCue`, `docs/dinh-dang-tep.md`, thuật ngữ "Mốc" | Linux | Không | Sửa `Document/*` (cộng thêm): chạy nối tiếp với PR khác đang sửa `MediaAssetInfo.swift` | 1,5 |
| **N3b.2** Giao diện | Vạch mốc trên dải tua, bảng "Mốc của clip", "Thêm mốc tại đây", dòng trong `⌘K` | Mac | **Có** | N3b.1, mẫu duyệt | 1,5 |

### B5. Test

- `MediaCueSchedule`: mốc đúng tại ranh giới (vị trí bằng đúng mốc chạy một lần); bước nhịp lớn nhảy qua hai mốc chạy cả hai theo thứ tự; `fromEnd` với thời lượng thiếu; clip lặp có `everyLoop` bật và tắt; mốc âm hoặc vượt thời lượng bị bỏ.
- `ShowController` với đồng hồ giả: tua qua mốc không chạy; tua lùi rồi phát lại chạy lại; tạm dừng không chạy; lời nhắn tự xoá sau `hold`, không xoá lời nhắn khác; Đóng băng và Khoá theo luật Tự sang trang; `nextItem` ở mục cuối ghi `failedActions`; tệp hỏng không chạy mốc; khôi phục từ Sổ trạng thái giữa clip không chạy lại mốc đã qua.
- Bộ thử lệnh ngẫu nhiên: thư viện giả có clip mang mốc, 10.000 lệnh không vi phạm bất biến.
- Mã hoá: tệp media cũ không có `cues` đọc và ghi lại y nguyên; `cues` có mục lạ thì bỏ mục đó, giữ mục khác; quá 32 mốc thì cắt.

### B6. Danh sách thử tay (N3b.2)

1. Chuột phải một clip, "Mốc của clip…", thêm mốc "còn 30 giây" gửi lời nhắn "Ban hát chuẩn bị".
2. Chiếu clip ở lớp Clip: dải tua có vạch mốc; tới mốc, màn hình nhắc hiện lời nhắn, 10 giây sau tự mất; LED không hiện lời nhắn.
3. Tua nhảy qua mốc: lời nhắn không hiện. Tua lùi về trước mốc rồi để chạy: hiện lại.
4. Thêm mốc chạy Thao tác nhanh đổi Cảnh đầu ra tại 0:10: tới mốc, LED đổi cảnh.
5. Thêm mốc "Sang mục kế" trước khi hết 5 giây, clip nằm trong chương trình: tới mốc, mục kế lên màn.
6. Bật Khoá khi đang nhóm rồi chiếu lại: hành vi đúng như Tự sang trang khi Khoá.
7. Xoá Thao tác nhanh mà mốc đang trỏ tới: Kiểm tra trước buổi nhóm báo; khi chiếu, mốc bị bỏ qua kèm cảnh báo nhẹ.
8. Giết tiến trình sau khi qua mốc đầu, mở lại và khôi phục: mốc đã qua không chạy lại, mốc sau vẫn chạy.

---

## 7. Mẫu giao diện cần duyệt

- `design/input-sources.html` (bổ sung, 1280, 1512, 1920; tối): mục "Chỉnh hình" trong hộp Thiết lập nguồn; trạng thái đang Lấy trắng (con trỏ ống hút), đang giữ So với gốc, hộp "Chép sang nguồn khác"; vẽ sẵn ô "Trễ tiếng" và nút "Đo trễ" ở trạng thái chưa dùng được cho TV.3b.
- `design/clip-seek.html` (bổ sung): dải tua có vạch mốc (chưa tới, đã chạy, đang di chuột), bảng "Mốc của clip" (rỗng, có 3 mốc, mốc hỏng), nút "Thêm mốc tại đây".

## 8. Câu cần hỏi Phuoc

1. Đo trễ và Trễ tiếng (TV.3b) cần card thu và số đo thật. Mặc định: làm lõi `AudioDelayLine` ngay, phần còn lại chờ khi bạn có card thu.
2. Mốc lưu theo clip (đặt một lần, dùng lại mọi tuần) hay theo mục chương trình? Mặc định: theo clip.
3. Lời nhắn của mốc chỉ lên màn hình nhắc, không lên LED. Có cần thêm kiểu mốc hiện chữ lên LED không? Mặc định: không (muốn hiện lên LED thì cho mốc chạy một Thao tác nhanh).
