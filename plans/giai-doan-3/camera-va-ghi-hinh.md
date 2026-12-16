# Giai đoạn 3 (đợt đầu): Camera và ghi hình

> **Đã được thay thế (2026-12-16).** Bản dùng để code là [README.md](README.md) cùng bốn đặc tả TV.1, TV.2, TG.1, TK.1 trong thư mục này. Tệp này chỉ giữ để tham khảo: **không code theo tên kiểu, mã nguồn, thứ tự PR (C1 đến D1) hay mẫu `design/camera-source.html` ghi ở đây.** Các ý đã chuyển sang bản chính và các ý để lại cho task sau liệt kê ở README mục 8. Phần còn dùng làm thiết kế gốc cho TV.3: mục 2.2 (chỉnh hình từng nguồn), 4.3 (đo trễ, trễ tiếng).

**Model:** đặc tả Fable 5.2; code Opus 5.5 · **Nguồn:** Phuoc 2026-12-15 "Đồng ý thứ tự theo đề xuất" (CHECKLIST mục 1 và 4.5, việc số 3); ghi chú sau sự kiện 3/12 "ghép camera FX30 + lời lên Zoom"; ĐC11 ở `docs/doi-chieu-tinh-nang.md` · **Phụ thuộc:** TZ.4 (`InputSource`, `CaptureSupervisor`, `InputFrameHub`, thẻ Nguồn vào, đã merge), TZ.2 (`SurfaceLoop`, đầu ra bề mặt), TZ.14 (hình gửi Zoom), TZ.13b (thu cặp kênh Wing) · **Ước lượng:** lõi 6 ngày, mẫu 2 ngày, Mac 13,5 ngày, đo hội trường 1 ngày · **Trạng thái:** chờ Phuoc trả lời mục 8 và duyệt mẫu (PR M1) trước mọi PR giao diện; C1, G1, C4, C2, G2 không chờ.

Không thêm thư viện ngoài (chỉ AVFoundation, VideoToolbox, Metal, CoreMediaIO của macOS). **Không sửa** `ShowCommand.swift`, `ShowState.swift`, `RenderScene.swift`, `CoreModel/Document/*`. Tệp nguy hiểm duy nhất bị đụng: `docs/thuat-ngu.md` (chỉ thêm dòng, mục 4.5).

## 1. Phạm vi và đối chiếu

**Làm đợt này:**

- (a) **Nguồn camera:** camera USB (UVC), card thu HDMI dạng UVC, camera sẵn của MacBook (để thử khi không có FX30), iPhone qua Continuity Camera, thành một loại Nguồn vào mới trong cùng danh sách TZ.4. Lên được mọi chỗ Nguồn vào đang lên: Lớp Zoom (ghim), nền, một vùng của Cảnh đầu ra, hình gửi Zoom, Màn hình nhắc.
- (b) **Chỉnh hình từng nguồn (ĐC11):** cắt, gương, xoay 180°, sáng, tương phản, bão hoà, cân trắng (ấm lạnh, xanh lá tím). Chỉnh một lần ở nguồn, mọi đầu ra nhận cùng hình đã chỉnh.
- (c) **Độ trễ:** đường khung mới nhất không đệm, số đo trễ hiện ở hộp thiết lập, công cụ "Đo trễ", bù trễ tiếng để khớp môi trên Zoom và trong bản ghi.
- (d) **Rút cắm:** rớt thì giữ khung cuối 5 giây rồi trống, báo nhẹ; cắm lại tự nhận đúng nguồn cũ, không bấm gì.
- (e) **Ghi hình:** ghi "Hình gửi Zoom" hoặc "Đầu ra chính" ra tệp `.mov` (HEVC hoặc H.264, mã hoá phần cứng) kèm tiếng một cặp kênh của Wing; tệp mốc chương theo chương trình buổi nhóm.
- (f) **Cảnh dựng nhanh từ camera:** "Camera và lời" (camera kín khung, lời ở dải dưới), "Camera góc" (ô nhỏ trên trang chiếu), "Camera nửa khung". Việc "ghép FX30 + lời lên Zoom" là: thêm camera, bấm "Camera và lời", chọn Cảnh đó cho hình gửi Zoom.

**Để sau (không thuộc kế hoạch này):** NDI vào và ra, Blackmagic DeckLink và SDI (hai SDK đã duyệt có điều kiện, cắm sau cùng giao thức `InputFrameSource`); khoá màu; lõi âm thanh đầy đủ `AudioEngine` và ĐC7 phần tiếng; tiếng lấy từ camera (UAC); ĐC10 mốc trên video; ghi riêng từng camera (ISO), ghi hai tệp cùng lúc; ghi tiếng nhiều kênh; điều khiển camera quay quét (ĐC14); khử xen kẽ cho nguồn 1080i; ĐC15, ĐC16; ĐC18 phát trực tiếp (ngoài lộ trình, nhưng `RecordingWriter` ở mục 5 là nửa đầu của nó).

| Phần mềm | Cách làm | Rút ra cho Hệ thống |
| --- | --- | --- |
| ProPresenter | Camera, card SDI, NDI là "Video Input" đặt vào lớp riêng dưới chữ; ghi hình đầu ra ra tệp, phải chọn thiết bị tiếng riêng | Camera là một loại nguồn trong danh sách sẵn có, không tạo lớp mới. Tiếng bản ghi chọn theo thiết bị và cặp kênh như Tiếng gửi lên Zoom |
| vMix | Mỗi nguồn có bảng chỉnh màu, cắt, và ô "bù trễ tiếng" tính bằng mili giây; ghi MP4 hoặc AVI, tệp MP4 hỏng nếu máy sập | Chỉnh màu theo nguồn (ĐC11) và bù trễ tiếng là hai thứ phải có. Tệp phải mở được sau khi sập |
| OBS | Nguồn "Video Capture Device" chọn độ phân giải, tốc độ khung; tự bật tắt nguồn khi không hiện; ghi MKV để sập không mất, rồi đổi sang MP4 | Cho chọn chế độ của thiết bị; có lựa chọn giữ camera chạy sẵn; ghi dạng chia mảnh ngay từ đầu, không cần bước đổi tệp |

Hơn cả ba: cắm lại là về đúng nguồn kể cả khi macOS đổi mã thiết bị (mục 4.2); tự đo trễ bằng cách chĩa camera vào màn LED; bản ghi tự có mốc chương theo chương trình buổi nhóm; hết đĩa hay đĩa chậm không bao giờ chạm tới khung LED (mục 6).

**Dữ kiện thiết bị đã kiểm (2026-12-16):**

- FX30 chế độ "USB Streaming" (trang trợ giúp Sony của ILME-FX30): 1080p ở 59,94 / 50 / 29,97 / 25 khung mỗi giây; 4K chỉ 14,99 / 12,5; cáp hoặc cổng USB 2.0 thì chỉ còn 720p. Vậy qua USB dùng 1080p; muốn 4K 30 trở lên hoặc trễ thấp phải đi HDMI qua card thu.
- `AVCaptureDevice.uniqueID` của thiết bị UVC **không bền**: nó là mã cổng USB ghép mã hãng và mã sản phẩm; đổi cổng là đổi mã, có máy đổi sau khi khởi động lại, mã sản phẩm còn đổi theo tốc độ cáp (diễn đàn nhà phát triển Apple, kỹ sư Apple xác nhận, chưa có cách chính thức). Không được nhận lại thiết bị chỉ bằng `uniqueID`.
- macOS 14 trở lên: thiết bị ngoài dùng `AVCaptureDevice.DeviceType.external` (`.externalUnknown` đã bỏ); iPhone là `.continuityCamera`.
- Chưa kiểm được bằng tài liệu số bộ mã hoá hình phần cứng của M4 base và mức tranh chấp với Zoom: phải đo (PR G2 và D1), không giả định.

## 2. Các quyết định lớn

### 2.1 Lấy hình camera bằng gì

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. AVFoundation (`AVCaptureSession`, mỗi thiết bị một phiên) (khuyến nghị)** | Phủ UVC, card HDMI dạng UVC, camera MacBook, iPhone, mọi thiết bị có trình điều khiển CoreMediaIO; không thêm thư viện; thử được ngay trên MacBook | Trễ do thiết bị và macOS quyết định; không có SDI |
| B. Blackmagic DeckLink SDK | Trễ thấp nhất, SDI, đồng bộ khung chuẩn | Chỉ chạy với card Blackmagic; SDK có điều kiện giấy phép; Hội Thánh chưa có card |
| C. NDI | Camera qua mạng, kéo dây xa | Cần camera hoặc bộ chuyển NDI; trễ 2 đến 4 khung; SDK có điều kiện |

Chọn A. B và C thêm sau như một lớp `InputFrameSource` khác, không đổi phần lõi.

### 2.2 Chỉnh hình theo nguồn đặt ở đâu

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Trên `InputSource` (cài đặt máy), áp ở bước đổi khung camera sang BGRA trước khi vào `InputFrameHub` (khuyến nghị)** | Camera giao khung YCbCr nên đằng nào cũng cần một lượt vẽ đổi màu: gộp cân trắng, sáng, gương vào lượt đó là gần như không tốn thêm. Sửa một lần, LED, Zoom, xem trước, bản ghi cùng đúng màu. **Không đổi `RenderScene`** | Không chỉnh khác nhau cho từng đầu ra (đã có bộ lọc vùng của TB.3 cho việc đó) |
| B. Thêm trường vào `InputRef` trong `RenderScene.swift` | Chỉnh được theo từng cảnh | Đổi hợp đồng dựng hình (tệp nguy hiểm), phải sửa bộ trộn, ảnh chuẩn, đồng bộ nhiều máy; trùng bộ lọc vùng |
| C. Chỉ dùng bộ lọc vùng của TB.3 | Không viết gì mới | Phải chỉnh lại ở từng Cảnh; không có cân trắng; camera ghim ở Lớp Zoom không có vùng để chỉnh |

Chọn A. Bộ lọc vùng (bo góc, viền, mờ) vẫn là chỗ trang trí theo Cảnh.

### 2.3 Khi nào camera chạy

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Theo nhu cầu như Nguồn bắt hình (cảnh cần mới mở, thôi cần 2 giây thì dừng) | Nhẹ máy nhất | Camera UVC mở mất 0,5 đến 2 giây: bấm lên màn là thấy trống rồi mới có hình |
| **B. "Luôn sẵn sàng" theo từng nguồn, mặc định bật: camera chạy suốt khi Hệ thống đang mở, tối đa 2 camera (khuyến nghị)** | Bấm là lên ngay khung đầu; ô xem nhỏ trên thẻ luôn sống để người trực thấy camera trước khi đưa lên | Mỗi camera 1080p30 tốn CPU, GPU liên tục (mục tiêu dưới 5% một lõi, đo ở C2) |
| C. Chỉ giữ ấm camera có trong Cảnh đang tick ở dải Cảnh | Cân bằng | Thêm một luật khó đoán; camera ghim tay vẫn lên chậm |

Chọn B. Tắt "Luôn sẵn sàng" thì nguồn đó về cách A. `CaptureSupervisor` nhận danh sách "cần" là hợp của nguồn trong cảnh và nguồn giữ ấm; nguồn trong cảnh được ưu tiên khi vượt giới hạn.

### 2.4 Ghi hình cái gì, lấy khung từ đâu

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một bản ghi một lúc, chọn nguồn "Hình gửi Zoom" (mặc định) hoặc "Đầu ra chính"; lấy khung bằng một đầu ra bề mặt riêng (`attachSurfaceOutput`) ở 1080p30 (khuyến nghị)** | Dùng lại `SurfaceLoop` đã chạy thật cho camera ảo và TZ.14; bộ ghi chậm chỉ làm cạn bể đệm của chính nó (bỏ nhịp), vòng vẽ LED không biết gì; cỡ và nhịp bản ghi độc lập với LED 4K và với cỡ Zoom nhận | Thêm một lượt dựng hình 1080p30 (đo ở G2). Lớp phủ Core Animation (phụ đề hiệu ứng) không vào đầu ra bề mặt: xem giới hạn bên dưới |
| B. Chụp màn LED bằng ScreenCaptureKit (macOS 15 có `SCRecordingOutput` ghi thẳng ra tệp) | Đúng từng điểm ảnh của LED, gồm cả lớp phủ | Đo TZ.1: chụp cửa sổ làm LED rớt 94 đến 127 khung mỗi phút; không ghi được khi chưa cắm LED; không ghi được hình gửi Zoom |
| C. Dùng chung một bề mặt cho Zoom và bản ghi | Bớt một lượt dựng | Bản ghi bị ép 1280×720, 25 khung của Zoom; hai bên phụ thuộc nhau khi một bên dừng |

Chọn A. **Giới hạn đã biết của đợt đầu:** phụ đề hiệu ứng (lớp Core Animation ngoài vòng Metal) chưa có trên hình gửi Zoom nên cũng chưa có trong bản ghi; phụ đề kiểu Dải ngang, Chữ viền, Khối (vẽ trong cảnh) thì có. Sửa đúng gốc là vẽ lớp phủ đó vào đầu ra bề mặt bằng `CARenderer`, lợi cả camera ảo, TZ.14 và bản ghi: ghi vào `docs/de-xuat.md`, làm sau đợt này. Giao diện ghi rõ khi phụ đề hiệu ứng đang bật.

### 2.5 Định dạng tệp ghi

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. `.mov` chia mảnh (`movieFragmentInterval` 10 giây), HEVC 1080p30 khoảng 8 Mbps, tiếng AAC 48 kHz 2 kênh 192 kbps (khuyến nghị)** | Hệ thống sập, mất điện, rút ổ: tệp vẫn mở được, mất tối đa 10 giây cuối; khoảng 3,7 GB mỗi giờ; mở được trên Mac, iPhone, tải lên YouTube được | Máy Windows cũ cần cài thêm bộ giải mã HEVC |
| B. `.mov` chia mảnh, H.264 khoảng 12 Mbps | Mở được ở mọi nơi | Khoảng 5,5 GB mỗi giờ; cùng tải mã hoá |
| C. `.mp4` thường | Quen thuộc | Sập giữa chừng là mất cả tệp (vMix, OBS đều cảnh báo việc này) |

Chọn A, có ô chọn B trong Cài đặt. Không làm C.

### 2.6 Tiếng của bản ghi

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Thu một cặp kênh của Wing, mặc định dùng chung cặp "Tiếng gửi lên Zoom" (đang là USB 25–26, bus B2) (khuyến nghị)** | Bus đó đã là bản trộn cho người nghe từ xa, không cần định tuyến thêm trên Wing; đổi cặp khác được | Bản ghi không có tiếng Zoom về (đúng ý với bản ghi "Hình gửi Zoom"; muốn có thì chọn bus khác) |
| B. Tiếng từ camera (micro FX30) | Khớp môi sẵn | Tiếng phòng vang, không phải bản trộn; phải làm thêm đường UAC |
| C. Ghi nhiều kênh rời để trộn lại sau | Linh hoạt hậu kỳ | Thuộc lõi âm thanh đầy đủ; để sau |

Chọn A. Bộ thu của bản ghi viết riêng (`RecordingAudioCapture`), dùng lại `InputNodeFormat.matchDevice` và cách gắn lại của `ZoomAudioCapture`; **không sửa `ZoomAudioCapture`** trong đợt này (đường đó đã chỉnh qua nhiều buổi nhóm thật).

## 3. Kiến trúc

### 3.1 Module

```
CoreModel/Input/      InputSource.Kind.captureDevice, CaptureDeviceRef, CaptureDeviceMatcher,
                      CaptureFormat, CaptureFormatPicker, SourceAdjust, CameraLookTemplates   (Linux)
CoreModel/Recording/  RecordingSettings, RecordingMachine, RecordingStoragePolicy,
                      RecordingBackpressure, RecordingTimeline, RecordingFileNamer, ChapterLog (Linux, thư mục mới)
CoreModel/Input/      LatencyProbe, AudioDelayLine                                            (Linux)
RenderEngine/         CaptureDeviceSource (AVCaptureSession → khung BGRA đã chỉnh → InputFrameHub),
                      CaptureDeviceSupervisor (chạy theo CaptureSupervisor), SourceNormalizer (Metal)   (Mac)
App/Inputs/           CameraSourcesController, CameraSourceSheet                               (Mac)
App/Recording/        RecordingController, RecordingWriter (AVAssetWriter), RecordingAudioCapture,
                      RecordingSettingsTab, RecordButton                                       (Mac, thư mục mới)
```

Mã nhật ký: camera dùng `input`; ghi hình dùng mã mới `record` (thêm vào `docs/ban-do-ma.md` mục 3 và `LogModule` ở PR G2). Mỗi PR chạy `scripts/ban-do.py --sync` và thêm dòng tra theo triệu chứng ("Camera không lên hình, cắm lại không nhận", "Camera sai màu, ngược", "Bản ghi mất tiếng, lệch tiếng", "Ghi hình tự dừng").

### 3.2 Vì sao không đụng tệp nguy hiểm

- Cảnh tham chiếu nguồn vào bằng `InputSourceID` (`RenderItem.input(InputRef, …)`, `LookComponent`, `pinnedInput`). Camera chỉ là một `InputSource.Kind` mới trong `InputSourceList` (lưu ở `AppSettings`, không ở thư viện), mã `device-<uuid>`. `SceneResolver`, `ShowState`, `ShowCommand`, `RenderScene` không biết nguồn đó là camera hay cửa sổ.
- Lõi dựng hình đã lấy khung qua `InputFrameProvider.latestTexture(for:consumer:)`; `CaptureDeviceSource` là một `InputFrameSource` đăng ký vào `InputFrameHub` như `ScreenCaptureSource` và luồng Zoom.
- Chỉnh hình nằm ở nguồn (2.2), không ở `InputRef`.
- "Đang ghi" là trạng thái của máy như "Gửi lên phòng" của TZ.14, lưu ở `UserDefaults` (`recording.active`), không phải `ShowState`: không thêm `ShowCommand`, không đụng bộ thử lệnh ngẫu nhiên và Sổ trạng thái (ghi rõ trong mô tả PR theo quy tắc độ bền 3). Phím và remote gọi qua `ControlAction.toggleRecording` (thêm vào `CoreModel/Control/`, không phải tệp nguy hiểm; mặc định **không** cho remote).
- `InputSourceList` giải mã khoan dung sẵn: bản cũ gặp loại `captureDevice` thì bỏ riêng nguồn đó. Không đổi định dạng tệp thư viện, không cần migration hay `.bak`. Cảnh tạo từ `CameraLookTemplates` là `OutputLook` thường, tạo qua API soạn sẵn có.
- Trường hợp duy nhất sau này phải đổi `RenderScene`: khoá màu. Không thuộc đợt này.

### 3.3 Xem trước = LED

Khung camera đi qua `InputFrameHub` tới mọi người dùng (đầu ra màn, xem trước, bề mặt), nên bản xem trước hiện đúng như đầu ra và vẫn hiện khi chưa cắm LED. Hình đã chỉnh màu, gương, cắt là hình duy nhất tồn tại sau `SourceNormalizer`, không có đường nào vẽ hình chưa chỉnh. Ô xem nhỏ trên thẻ và trong hộp thiết lập lấy cùng khung đó ở nhịp thấp (cách của `VideoConsumer.isPreview`).

## 4. Nguồn camera

### 4.1 Mô hình (`CoreModel/Input/`, Linux)

```swift
extension InputSource.Kind { case captureDevice(CaptureDeviceRef) }      // "type": "captureDevice"

/// Dấu vết để nhận lại một thiết bị. Không chứa số sê-ri (không ghi ra nhật ký, không xuất .tccfg ngoài tên và mẫu).
public struct CaptureDeviceRef: Sendable, Hashable, Codable {
    public var lastUniqueID: String      // mã AVFoundation lần cuối thấy (không bền với UVC)
    public var modelID: String           // mã hãng + mã sản phẩm
    public var name: String              // "ILME-FX30", "USB Video"
    public var transport: Transport      // usb, builtIn, continuity, virtual, other
}
public struct CaptureDeviceInfo: Sendable, Hashable { uniqueID, modelID, name, transport, isSuspended, formats: [CaptureFormat] }
public enum CaptureDeviceMatcher {       // như WindowMatcher
    static func match(_ ref: CaptureDeviceRef, in present: [CaptureDeviceInfo], taken: Set<String>) -> Match
    // .exact(uniqueID) → .sameModel (duy nhất còn trống cùng modelID, hoặc cùng tên khi mã sản phẩm đổi theo cáp)
    // → .ambiguous([…]) (hai thiết bị giống hệt: ưu tiên cổng cũ, còn lại báo "Chọn lại thiết bị") → .absent
}
public struct CaptureFormat: Sendable, Hashable, Codable { width, height, minFPS, maxFPS, isCompressed }
public enum CaptureFormatPicker {        // chế độ mong muốn (mặc định 1080p30) → định dạng gần nhất thiết bị có
    static func pick(wanted: CaptureMode, from: [CaptureFormat]) -> CaptureFormat?
}
public struct SourceAdjust: Sendable, Hashable, Codable {   // mọi trường tuỳ chọn, giải mã khoan dung, kẹp biên
    var mirror: Bool; var rotate180: Bool
    var brightness, contrast, saturation: Double           // như ColorAdjust
    var temperature, tint: Double                          // -1...1
    var colorMatrix: ColorMatrix3x4 { get }                // thuần: gộp mọi phép chỉnh thành một ma trận cho shader
}
```

`InputSource` thêm ba trường tuỳ chọn: `adjust: SourceAdjust?`, `mode: CaptureMode?` (cỡ và tốc độ mong muốn), `keepWarm: Bool?`. `InputDemand` thêm giới hạn riêng cho camera (`cameraLimit = 2`), không trừ vào giới hạn 2 luồng chụp màn. `CaptureSupervisor.Reason` thêm `.inUse` (ứng dụng khác đang giữ thiết bị độc quyền). `CameraLookTemplates.make(_ kind:, camera:, canvas:, viewingArea:)` trả ba `OutputLook`: bản cho LED dàn trong Vùng xem chính (tránh 1/6 dưới), bản cho hình gửi Zoom dùng cả khung.

### 4.2 Bắt hình (`RenderEngine`, Mac)

- Mỗi thiết bị một `AVCaptureSession` và một hàng đợi riêng. `startRunning`, `stopRunning`, đổi định dạng đều chạy trên hàng đợi đó, có thời hạn 5 giây của `CaptureSupervisor`; quá hạn thì bỏ phiên đó, tạo phiên mới ở lần thử sau. Không lời gọi AVFoundation nào trên luồng chính hay luồng vẽ.
- `AVCaptureVideoDataOutput` xin `420v`, `alwaysDiscardsLateVideoFrames = true`. Mỗi khung: bọc hai mặt phẳng thành `CVMetalTexture`, `SourceNormalizer` vẽ một lượt ra texture BGRA cỡ nguồn (đổi màu theo ma trận của khung, áp `SourceAdjust.colorMatrix`, gương, xoay), cất làm "khung mới nhất" dưới khoá. `latestFrame()` chỉ đọc dưới khoá như các nguồn khác. Vùng cắt vẫn do `InputRef.crop` lo ở bộ trộn.
- Danh sách thiết bị: `AVCaptureDevice.DiscoverySession` (`.external`, `.builtInWideAngleCamera`, `.continuityCamera`), theo dõi thay đổi; **loại camera ảo của chính Hệ thống** (theo `VirtualCameraIdentity`) để không tự quay chính mình; bỏ `.deskViewCamera`.
- Nhận lại: mỗi lần danh sách đổi, hoặc có `wasConnected`, `wasDisconnected`, lỗi phiên (`runtimeError`), chạy `CaptureDeviceMatcher`; khớp `.sameModel` thì cập nhật `lastUniqueID` và lưu. Cảnh, Lớp Zoom, Cảnh đầu ra giữ `InputSourceID` nên "vai cũ" tự đúng.
- Quyền: thêm `NSCameraUsageDescription` và quyền `com.apple.security.device.camera` (bản ký Hardened Runtime). Chưa cho phép: hộp thiết lập hiện nút mở Cài đặt hệ thống, trạng thái `.notPermitted`, không hỏi lại mỗi lần.
- Tần số camera 25 hay 50 trên LED 60 Hz sẽ giật nhẹ: hướng dẫn đặt camera ở 29,97 hoặc 59,94; hộp thiết lập hiện dòng nhắc khi thấy 25, 50.

### 4.3 Độ trễ và khớp tiếng

| Đường | Trễ dự kiến (phải đo ở D1) | Dùng cho |
| --- | --- | --- |
| FX30 qua USB 1080p | 120 đến 200 ms ở camera và USB, cộng 2 đến 3 chu kỳ đầu ra của Hệ thống | Hình gửi Zoom, bản ghi: tốt. Lên LED trong hội trường: thấy lệch môi |
| FX30 qua HDMI và card thu | 50 đến 100 ms, cộng 2 đến 3 chu kỳ | Lên LED chấp nhận được với cảnh rộng; cận mặt vẫn thấy |

- Phần của Hệ thống: từ lúc AVFoundation giao khung tới lúc khung vào `InputFrameHub` dưới 8 ms; không hàng đợi khung nào dài hơn 1.
- **Bù trễ tiếng:** hình camera tới chậm hơn tiếng từ Wing nên trên Zoom và trong bản ghi tiếng đi trước môi. Thêm ô "Trễ tiếng" (0 đến 400 ms) cho Tiếng gửi lên Zoom và cho bản ghi, dùng `AudioDelayLine` (bộ đệm vòng thuần Swift). Ở `ZoomAudioCapture` chỉ chèn một lời gọi qua `AudioDelayLine` giữa bộ đổi định dạng và `sink`; mặc định 0 là đường cũ, không đổi hành vi.
- **Đo trễ:** chĩa camera vào màn LED, bấm "Đo trễ": Hệ thống nháy một ô sáng trên đầu ra 5 lần, `LatencyProbe` tìm bước nhảy độ sáng trong khung camera, báo trung vị và đề xuất số "Trễ tiếng". Chỉ chạy khi không Khoá và không đang chiếu chương trình (ô nháy là một lớp phủ tạm của công cụ, không qua `ShowCommand`).

### 4.4 Giao diện (cần mẫu, PR M1)

- Thẻ Nguồn vào của khung Media: nút "Thêm nguồn" có thêm mục "Camera hoặc card thu hình…"; thẻ camera có ô xem sống, chấm trạng thái (Đang chạy, Đang nối lại, Thiết bị vắng, Chưa cho phép, Đang bị ứng dụng khác dùng), chế độ đang nhận.
- Hộp "Thiết lập nguồn: camera" (cùng khung với hộp cửa sổ của `design/input-sources.html`, dùng lại `CropCanvas`): chọn thiết bị, chế độ, Luôn sẵn sàng, khung cắt, gương, xoay, năm thanh trượt màu kèm "Về mặc định", số đo trễ và nút Đo trễ, ba nút "Tạo Cảnh từ camera này".
- Kiểm tra trước buổi nhóm: camera có trong Cảnh đang dùng mà vắng; chế độ rơi về 720p (cáp USB 2.0).

### 4.5 Thuật ngữ đề xuất (thêm vào `docs/thuat-ngu.md` ở C1 và G1; chỉ thêm dòng)

| Khái niệm | Trên giao diện | Trong code |
| --- | --- | --- |
| Camera hoặc card thu hình cắm vào máy, làm Nguồn vào | Nguồn camera | `InputSource` với `kind` `.captureDevice`, `CaptureDeviceRef` |
| Cỡ hình và tốc độ khung xin thiết bị | Chế độ | `CaptureMode`, `CaptureFormat` |
| Cân trắng, sáng, gương của một nguồn | Chỉnh hình nguồn | `SourceAdjust` |
| Giữ camera chạy khi chưa lên màn | Luôn sẵn sàng | `keepWarm` |
| Lưu hình và tiếng ra tệp | Ghi hình; Bắt đầu ghi, Dừng ghi | `Recording`, `RecordingMachine` |
| Tệp ghi được | Bản ghi | `RecordingFile` |
| Lùi tiếng cho khớp môi | Trễ tiếng | `AudioDelayLine` |

## 5. Ghi hình

### 5.1 Lõi (`CoreModel/Recording/`, Linux)

- `RecordingSettings`: nguồn (`broadcast` | `program`), cỡ (1080p mặc định, 720p), nhịp 30, mã (`hevc` | `h264`), bitrate theo bảng, thư mục, thiết bị và cặp kênh tiếng, trễ tiếng. Giải mã khoan dung, giá trị lạ về mặc định.
- `RecordingMachine` (hàm thuần của sự kiện và thời gian): `idle → starting → recording → stopping → idle`, nhánh `failed(reason)` và `rolling` (đóng tệp, mở tệp mới). Lý do: `diskFull`, `diskGone`, `writerError`, `noPermission`, `tooSlow`. Sau `diskGone` hoặc `writerError`: tự mở tệp mới ở thư mục mặc định trên ổ trong, tối đa 3 lần mỗi 10 phút, rồi dừng hẳn kèm cảnh báo.
- `RecordingStoragePolicy`: trước khi ghi cần đủ chỗ cho 30 phút (không đủ thì không bắt đầu, nói rõ cần bao nhiêu); đang ghi: còn dưới 20 phút thì cảnh báo vàng, dưới 2 GB thì cảnh báo đỏ, dưới 500 MB thì dừng sạch và đóng tệp. Ước lượng "còn ghi được X giờ" từ bitrate thật.
- `RecordingBackpressure`: bộ ghi chưa sẵn sàng thì **bỏ khung đó** và đếm; không hàng đợi nào dài quá 4 khung hình, 2 giây tiếng. Bỏ quá 5% trong 10 giây: cảnh báo "Ổ ghi chậm"; quá 30 giây liền: `tooSlow`, chuyển sang ổ trong.
- `RecordingTimeline`: đổi mốc giờ máy của khung hình và gói tiếng về một trục; tiếng mất (Wing rớt) thì chèn im lặng đúng độ dài để hình và tiếng không lệch khi tiếng về; áp trễ tiếng; phát hiện trôi đồng hồ giữa Wing và máy, chỉnh bằng cách thêm bớt mẫu khi lệch quá 20 ms.
- `RecordingFileNamer`: `2026-12-20 0900 Tên chương trình.mov`; lọc ký tự không hợp lệ; không bao giờ đè tệp có sẵn (thêm ` (2)`).
- `ChapterLog`: mỗi lần mục chương trình đang lên đổi thì thêm mốc; khi dừng ghi viết tệp `<tên>.chapters.txt` cạnh bản ghi (`00:12:30 Thờ phượng`), dán thẳng được vào mô tả YouTube. Đây là nét riêng đã nêu trong đối chiếu ("Nhật ký buổi nhóm đánh dấu chương").

### 5.2 Bộ ghi (`App/Recording/`, Mac)

- `RecordingController` gắn một đầu ra bề mặt `OutputID("recording")` cho vai đã chọn, 1920×1080, 30 khung mỗi giây; chỉ `setSurfaceOutputActive(true)` khi đang ghi (không ghi thì CPU, GPU về 0). Vai `broadcast` vốn dựng riêng và không chứa hình Zoom nên không có vòng lặp.
- `onFrame` chỉ làm một việc: nếu `RecordingBackpressure` cho thì chuyển đệm sang hàng đợi của `RecordingWriter`, không thì bỏ. Bể đệm của `SurfaceLoop` cạn là nó tự bỏ nhịp (đã có sẵn), không lan sang vòng vẽ nào khác.
- `RecordingWriter`: `AVAssetWriter` `.mov`, `movieFragmentInterval` 10 giây, `expectsMediaDataInRealTime`, mã hoá phần cứng qua VideoToolbox (thời gian thực, không sắp lại khung), khung khoá mỗi 2 giây. Mọi lời gọi trên hàng đợi riêng; `finishWriting` có thời hạn 10 giây.
- `RecordingAudioCapture`: `AVAudioEngine` riêng thu cặp kênh đã chọn; thiết bị vắng thì im (không tự nghe micro khác), cắm lại tự thu lại.
- Sau khi Hệ thống sập và Màn chắn mở lại: `recording.active` còn bật thì tự ghi tiếp vào tệp mới (`… phần 2.mov`), báo nhẹ; tệp trước vẫn mở được nhờ chia mảnh.
- Dừng ghi khi thoát: `applicationShouldTerminate` chờ đóng tệp tối đa 10 giây.

### 5.3 Giao diện (cần mẫu, PR M1)

- Nút Ghi trên thanh trạng thái màn Trực tiếp: chấm đỏ, thời lượng, "còn ghi được 5 giờ 20"; bấm là bắt đầu hoặc hỏi xác nhận trước khi dừng. Phím gán được qua bảng phím (ĐC13).
- Cài đặt › Ghi hình: nguồn hình, chất lượng, mã, thư mục (kèm dung lượng trống), tiếng (thiết bị, cặp kênh, trễ tiếng), "Tự ghi khi bắt đầu chương trình" (mặc định tắt), nút "Mở thư mục bản ghi".
- Cảnh báo ở `WarningCenter`: sắp đầy, đã dừng vì đầy, ổ chậm, ổ bị rút và đã chuyển ổ, tiếng vắng. Kiểm tra trước buổi nhóm: "Ổ ghi còn đủ 3 giờ".
- Bản ghi có người thật: không bao giờ vào repo, test, ảnh chụp, nội dung PR (`docs/bao-mat-repo-cong-khai.md`). Mẫu HTML và test dùng hình dựng.

### 5.4 Ngân sách trên Mac mini M4 base

Bối cảnh xấu nhất của buổi nhóm: LED 4K 60 Hz, Màn hình nhắc, Cầu nối Zoom đang nhận 16 luồng và gửi 720p, phiên dịch, một camera 1080p30, đang ghi 1080p30. Mục tiêu (chốt lại bằng số đo D1):

| Việc | Mục tiêu thêm so với không bật |
| --- | --- |
| Một camera 1080p30 chạy sẵn | CPU dưới 5% một lõi, GPU dưới 3% |
| Ghi 1080p30 HEVC | CPU dưới 10% một lõi, GPU dưới 6% (thêm một lượt dựng và bộ mã hoá) |
| Khung rớt của LED | Không tăng quá 2 khung mỗi phút |
| Bộ nhớ sau 30 phút | Camera không tăng quá 20 MB; ghi không tăng quá 30 MB |

Bậc hạ tải khi vượt, theo thứ tự: bản ghi xuống 720p30; bề mặt ghi dùng chung với Zoom (phương án C ở 2.4); H.264 thay HEVC nếu bộ mã hoá HEVC tranh chấp với Zoom. Không ghi 4K, không ghi 60 khung ở đợt này.

## 6. Độ bền (theo `plans/do-ben/README.md` mục 5)

| Sự cố | Hành vi |
| --- | --- |
| Rút camera, tắt camera, camera hết pin | Lớp đó giữ khung cuối 5 giây (`frameHoldSeconds`) rồi trống, lớp dưới lộ ra; mọi lớp và đầu ra khác không đổi; cảnh báo "Camera <tên> mất kết nối"; thử lại 1, 2, 5 giây rồi mỗi 5 giây, không bao giờ bỏ |
| Cắm lại, kể cả cổng khác | Tự nhận qua `CaptureDeviceMatcher`, có hình lại trong 3 giây, không bấm gì, không khởi động lại |
| Hai thiết bị giống hệt đổi cổng cho nhau | Ưu tiên cổng cũ; không phân biệt được thì báo "Chọn lại thiết bị cho <nguồn>" một lần, không đoán bừa |
| `startRunning` treo, thiết bị trả định dạng lạ, khung cỡ 0 | Thời hạn 5 giây, bỏ phiên, thử lại; khung hỏng bị bỏ, giữ khung trước |
| Ứng dụng khác giữ camera | Trạng thái "Đang bị ứng dụng khác dùng", thử lại theo nhịp |
| Hết đĩa | Cảnh báo sớm theo 5.1; dừng sạch, tệp mở được; LED không rớt khung |
| Đĩa chậm | Bỏ khung của bản ghi, không bao giờ chờ; cảnh báo; quá 30 giây thì chuyển ổ trong |
| Rút ổ ngoài khi đang ghi | Bản ghi trên ổ đó giữ tới mảnh cuối đã ghi; tự mở tệp mới ở ổ trong |
| Wing rớt khi đang ghi | Hình ghi tiếp, tiếng là im lặng đúng độ dài; Wing về thì có tiếng lại, không lệch |
| Hệ thống sập khi đang ghi | Mất tối đa 10 giây cuối; mở lại tự ghi tiếp tệp mới |

Không `try!`, `fatalError`, ép mở. Không việc đĩa, mã hoá, AVFoundation nào trên luồng chính hay vòng dựng hình. Test Linux dùng `CorruptCorpus` cho `InputSourceList` có nguồn camera hỏng và `RecordingSettings` rác. CI macOS không có camera và có thể không có bộ mã hoá phần cứng: test Mac dùng thiết bị giả qua giao thức `CaptureDeviceProviding`, và bộ ghi cho phép mã hoá phần mềm trong test (nếu vẫn đỏ thì thêm mục vào `docs/nhat-ky-loi-ci.md`).

## 7. Chia PR (thứ tự; tối đa hai chuỗi song song)

Chuỗi Linux: C1 → M1 → G1 → C4. Chuỗi Mac: C2 → G2 → C3 → G3 → C5 → D1. Mỗi PR có `.changes/<chủ-đề>.md`, cập nhật `plans/CHECKLIST.md` và bản đồ mã, chạy `scripts/check.sh --quick`; PR Mac kèm danh sách thử tay 5 đến 10 bước có ít nhất một bước gây lỗi, và số đo 30 phút (quy tắc 6).

| PR | Nội dung | Chạy | Cần mẫu duyệt | Ngày | Cách kiểm và tiêu chí đo |
| --- | --- | --- | --- | --- | --- |
| **C1** Lõi nguồn camera | Mục 4.1 trọn; `docs/thuat-ngu.md`, `docs/kien-truc.md` (nguồn camera trong mục Nguồn vào) | Linux | Không | 2,5 | Test: bảng 8 chế độ của FX30 chọn đúng 1080p30, cáp USB 2.0 rơi về 720p; đổi cổng (đổi `uniqueID`) vẫn khớp; đổi mã sản phẩm theo cáp vẫn khớp theo tên; hai thiết bị giống hệt ra `.ambiguous`; danh sách cũ không có camera đọc y nguyên; nguồn camera hỏng bị bỏ riêng; `SourceAdjust` mặc định cho ma trận đơn vị; cảnh `broadcast` giữ nguồn camera (chỉ bỏ hình Zoom); ba Cảnh mẫu qua phép kiểm bố cục và nằm trong Vùng xem chính; sạch TSan |
| **M1** Mẫu HTML | `design/camera-source.html` (thẻ camera 5 trạng thái, hộp thiết lập, chỉnh màu, Đo trễ, Tạo Cảnh) và `design/recording.html` (nút Ghi 4 trạng thái, Cài đặt › Ghi hình, 5 cảnh báo); 1280, 1512, 1920, tối; ảnh ở `design/screenshots/`, mục mới trong `design/README.md` | Linux | **Đây là PR xin duyệt** | 2 | `design/tools/screenshots.cjs` và `contrast.cjs` qua; đủ trạng thái vắng, lỗi, chưa cho phép, đầy đĩa; không ảnh người thật |
| **G1** Lõi ghi hình | Mục 5.1 trọn; `ControlAction.toggleRecording`; `docs/thuat-ngu.md` | Linux | Không | 2,5 | Test: máy trạng thái đủ mọi nhánh và giới hạn 3 lần tự mở lại; ngưỡng đĩa; bỏ khung khi nghẽn không vượt hàng đợi 4; im lặng chèn đúng độ dài khi mất tiếng 1 giây, 10 phút; trôi đồng hồ 50 ppm trong 2 giờ lệch dưới 20 ms; tên tệp tiếng Việt có dấu, ký tự cấm, trùng tên; tệp chương đúng định dạng; cài đặt rác về mặc định |
| **C4** Lõi trễ | `AudioDelayLine`, `LatencyProbe` | Linux | Không | 1 | Test: trễ 0 trả đúng từng mẫu; đổi trễ giữa chừng không nổ tiếng (nối mượt 10 ms); dò đúng trễ trên chuỗi độ sáng dựng có nhiễu, sai dưới nửa khung; không thấy nháy thì trả "không đo được" |
| **C2** Bắt camera | Mục 4.2: `CaptureDeviceSource`, `SourceNormalizer`, `CaptureDeviceSupervisor`, quyền Camera; bật bằng tham số `-cameraSource <tên>` (ghim camera vào Lớp Zoom), chưa có giao diện | Mac | Không (chưa có giao diện) | 3 | Camera MacBook và FX30 qua USB lên LED và xem trước giống nhau; rút rồi cắm 10 lần, đổi cổng: có hình lại dưới 3 giây, LED không rớt khung; mở Photo Booth giữ camera: báo đúng; 30 phút: đạt bảng 5.4; `kill -9` rồi mở lại: camera tự chạy |
| **G2** Bộ ghi | Mục 5.2; `LogModule.record`; bật bằng `-record`, chưa có giao diện | Mac | Không (chưa có giao diện) | 3 | Ghi 60 phút khi đang chiếu video nền và gửi Zoom: lệch tiếng hình cuối tệp dưới 40 ms, đạt bảng 5.4; `kill -9` giữa chừng: tệp mở được, mất dưới 10 giây; ghi vào ổ ảo 200 MB (`hdiutil`): dừng sạch, tệp mở được, LED không rớt khung; rút ổ USB đang ghi: tự sang ổ trong; rút Wing 20 giây: tiếng im đúng 20 giây |
| **C3** Giao diện camera | Mục 4.4 theo mẫu; `CameraSourcesController`, `CameraSourceSheet`; Kiểm tra trước buổi nhóm; bỏ `-cameraSource` | Mac | **Có (M1)** | 3 | Ảnh 1280, 1512, 1920 khớp mẫu; thêm FX30, chỉnh cân trắng: LED, xem trước, ô Zoom Gửi đi đổi cùng lúc; "Camera và lời" cho hình gửi Zoom: người ở phòng Zoom thấy camera và lời bài hát; từ chối quyền Camera: hộp hướng dẫn, không sập; rút camera khi đang lên: khung cuối 5 giây, cảnh báo, cắm lại tự về |
| **G3** Giao diện ghi hình | Mục 5.3 theo mẫu; khôi phục ghi sau sập; mục `.tccfg` cho cài đặt ghi (không gồm đường dẫn thư mục) | Mac | **Có (M1)** | 2,5 | Ảnh khớp mẫu; bấm Ghi, đổi 3 mục chương trình, Dừng: tệp và tệp chương đúng; thư mục không ghi được: báo rõ, không bắt đầu; gán `F9` cho Ghi: chạy; Khoá bật: không dừng ghi nhầm (dừng ghi cần xác nhận) |
| **C5** Trễ và khớp tiếng | Ô "Trễ tiếng" cho Tiếng gửi lên Zoom và bản ghi (một lời gọi thêm trong `ZoomAudioCapture`); nút Đo trễ | Mac | **Có (M1)** | 2 | Trễ 0: tiếng lên Zoom y như trước (so nhật ký nhịp tiếng PR 215); đo trễ FX30 USB ba lần lệch nhau dưới 1 khung; đặt theo đề xuất: vỗ tay trên Zoom và trong bản ghi khớp hình trong 1 khung |
| **D1** Buổi đo hội trường | Mac mini M4, LED thật, Wing, FX30 (USB, và HDMI nếu có card), Zoom 12 người: ma trận 5.4; cập nhật `docs/huong-dan-lap-dat.md` (nối FX30, đặt 1080p 59,94, tắt chữ thông tin trên HDMI, cáp USB 3) | Mac, hội trường | Không | 1 | Bảng số đo ghi vào tệp này mục 5.4; mục nào không đạt thì áp bậc hạ tải và mở việc sửa |

Sau đợt này: vẽ lớp phủ phụ đề hiệu ứng vào đầu ra bề mặt (`CARenderer`); NDI; DeckLink; khoá màu; ĐC10; tiếng từ camera; ghi hai tệp; `ZoomAudioCapture` và `RecordingAudioCapture` gộp vào lõi âm thanh chung.

## 8. Câu hỏi cần bạn (Phuoc) trả lời

Chưa trả lời thì làm theo khuyến nghị; C1, G1, C4, C2, G2 không phụ thuộc câu nào.

**Câu 1. Camera dùng vào việc gì trước?** (đổi Cảnh mẫu mặc định và mức đầu tư cho độ trễ)

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Ghép camera và lời lên Zoom, kèm ghi hình (khuyến nghị)** | Đúng việc bạn nêu sau sự kiện 3/12; trễ của USB không thành vấn đề khi đã bù trễ tiếng | Chưa tối ưu cho việc đưa camera lên LED |
| B. Đưa camera lên LED trong hội trường | Người ngồi xa thấy rõ người giảng | Lệch môi thấy rõ nếu đi USB; gần như phải có card thu HDMI |
| C. Cả hai ngay | Đủ | Thêm buổi đo và tinh chỉnh trễ, khoảng 2 ngày |

**Câu 2. FX30 nối vào Mac bằng gì, và có mấy camera?**

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một FX30 qua cáp USB-C (USB 3), 1080p30 (khuyến nghị để bắt đầu)** | Không mua gì thêm; đủ đẹp cho Zoom và bản ghi | Trễ 120 đến 200 ms; 4K chỉ được 15 khung mỗi giây; cáp USB 2.0 thì chỉ còn 720p |
| B. FX30 qua HDMI và một card thu HDMI dạng UVC | Trễ thấp hơn, 4K 30 được, hợp để lên LED | Phải mua card; thêm một thiết bị có thể rớt |
| C. Hai camera trở lên | Đổi góc máy | Mac mini M4 base: cần đo tải; đợt này hỗ trợ tối đa 2 |

Mã hỗ trợ cả A và B như nhau; câu trả lời chỉ đổi thiết bị thử và hướng dẫn lắp đặt.

**Câu 3. Ghi hình cái gì?**

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Hình gửi Zoom (camera kèm lời) (khuyến nghị, mặc định)** | Là thứ đáng xem lại và đăng lại; không có mặt người dự Zoom nên không vướng việc xin phép | Không lưu lại đúng những gì LED đã chiếu |
| B. Đầu ra chính (đúng hình trên LED) | Lưu vết buổi nhóm trên LED | Phần lớn thời gian chỉ là chữ trên nền; có thể có mặt người dự Zoom (Sân khấu Zoom) |
| C. Cả hai tệp cùng lúc | Đủ | Gấp đôi tải mã hoá trên Mac mini; để sau khi có số đo |

Cả A và B đều chọn được trong Cài đặt; câu hỏi là mặc định.

**Câu 4. Bản ghi lưu ở đâu, chất lượng nào?**

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Thư mục Phim của máy (`~/Movies/TrinhChieu`), 1080p30 HEVC khoảng 3,7 GB mỗi giờ; đổi thư mục được (khuyến nghị)** | Chạy ngay, ổ trong nhanh và không rớt | Mac mini bản base ổ nhỏ: phải dọn định kỳ (Hệ thống báo khi còn ít chỗ, không tự xoá) |
| B. Mặc định ổ SSD ngoài | Không chiếm ổ trong, rút mang đi được | Ổ ngoài có thể rớt (đã có tự chuyển về ổ trong); phải mua ổ |
| C. H.264 để máy nào cũng mở | Dễ chia sẻ | Khoảng 5,5 GB mỗi giờ |

**Câu 5. Tiếng của bản ghi lấy từ đâu trên Wing?**

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Dùng chung cặp kênh "Tiếng gửi lên Zoom" (USB 25–26, bus B2) (khuyến nghị)** | Không phải chỉnh gì trên Wing; đúng bản trộn cho người nghe từ xa | Không có tiếng người dự Zoom nói về |
| B. Một bus riêng cho bản ghi (ví dụ có cả tiếng Zoom về, hoặc bản trộn chính) | Bản ghi đầy đủ hơn | Bạn phải dựng thêm bus và cặp USB trên Wing |

## 9. Việc cho coordinator khi nhận tệp này

1. Chép câu Phuoc trả lời (nguyên văn, ngày) vào `plans/CHECKLIST.md` mục 1; thêm mười PR ở mục 7 vào mục 4.5 dưới dòng giai đoạn 3; ghi năm khuyến nghị đang theo vào mục 6.
2. C1 và G1 sửa `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ thêm dòng): không chạy song song với task khác đang sửa tệp đó.
3. C5 chạm `ZoomAudioCapture.swift`: báo thread Cầu nối Zoom; không làm trong tuần có buổi nhóm chưa kịp thử tay.
4. C3 sửa thẻ Nguồn vào của khung Media (`MediaPanel.swift`, `CaptureSourcesController.swift`): mở sau khi T1.25 phần khung Media merge.
5. Thêm vào `docs/de-xuat.md`: vẽ lớp phủ phụ đề hiệu ứng vào đầu ra bề mặt (mục 2.4).
6. D1 cần Phuoc có mặt ở hội trường với FX30; gộp với buổi đo T1.11a, T1.16, TR.7 đang chờ.
