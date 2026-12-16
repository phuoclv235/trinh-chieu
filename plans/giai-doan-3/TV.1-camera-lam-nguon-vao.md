# TV.1 Camera làm Nguồn vào

**Model:** Opus 5.5 · **Nguồn:** giai đoạn 3 của kế hoạch gốc, N1 của `plans/doi-chieu-ke-hoach-goc-2026-12-16.md`, lời Phuoc 2026-12-03 "ghép camera FX30 + lời lên Zoom" · **Phụ thuộc:** TZ.4 (đã xong: `InputSource`, `CaptureSupervisor`, `InputFrameHub`) · **Ước lượng:** PR 1 lõi 1 ngày, PR 2 Mac 2,5 ngày, PR 3 giao diện gộp với TV.2 PR 2 · **Chạy:** PR 1 Linux, PR 2 và PR 3 Mac · Không thêm thư viện (AVFoundation của Apple). Không sửa `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`.

Camera cắm vào Mac (Sony FX30 qua USB, hoặc qua HDMI và card thu hình chuẩn UVC, webcam, iPhone qua Camera Liền mạch) thành một Nguồn vào trong cùng danh sách với Nguồn bắt hình: ghim lên màn LED như mọi nguồn, hoặc đặt vào một vùng của Cảnh đầu ra (TV.2). Lập luận chọn phương án: [README](README.md) mục 2.1 và 3.

## 1. Quyết định thiết kế

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Loại thiết bị nhận | Mọi thiết bị quay phim macOS thấy được: ngoài (USB, card thu), sẵn trong máy, iPhone qua Camera Liền mạch. **Loại trừ** camera ảo của chính Hệ thống | Một đường mã cho cả USB và HDMI; chọn camera ảo của mình là vòng lặp |
| Định dạng xin | Mặc định 1920×1080 ở 30 khung mỗi giây; mỗi camera chọn được định dạng khác trong các định dạng thiết bị khai. Không bao giờ **tự** chọn định dạng dưới 24 khung mỗi giây | FX30 qua USB khai cả 4K 15 khung; tự chọn "lớn nhất" sẽ ra hình giật |
| Số camera chạy cùng lúc | Tối đa 2, ngân sách riêng, không ăn vào 2 Nguồn bắt hình | Mỗi camera 1080p là một luồng giải nén (MJPEG) và một lần chép lên GPU; buổi nhóm cần một, hai là dư |
| Khi nào camera chạy | Chỉ khi có mặt trong một cảnh đang lên (đầu ra chính, hình gửi Zoom, bản ghi, xem trước), dừng sau 2 giây thôi cần: đúng `CaptureSupervisor` hiện có | Đèn camera và tải máy chỉ có khi cần |
| "Luôn sẵn sàng" (bổ sung 2026-12-16, lấy từ bản PR 292) | Tuỳ chọn theo từng camera (`keepWarm`), **mặc định bật**: camera chạy suốt khi Hệ thống mở, vẫn trong ngân sách 2 camera; nguồn đang có trong cảnh được ưu tiên khi vượt ngân sách. Tắt thì về cách "chỉ chạy khi cần" ở dòng trên | Phuoc có thể chiếu camera lên LED: bấm là phải lên ngay khung đầu, không chờ thiết bị khởi động (thường 0,5 đến 1 giây, cần đo ở PR 2). Giá: đèn camera luôn sáng và tốn máy khi chưa lên màn, đo ở PR 2; vượt 3% CPU lúc đứng yên thì đổi mặc định thành tắt |
| Mất camera giữa chừng | Giữ khung cuối 5 giây rồi vùng trống (lộ lớp dưới); thử lại 1, 2, 5 giây rồi mỗi 5 giây; cắm lại là tự chạy, không bấm gì; cảnh báo nhẹ ở màn điều khiển | Quy tắc độ bền và TZ.4; hình người đứng yên để lâu gây hiểu lầm |
| Nhận lại đúng camera | `CameraMatcher`: mã thiết bị khớp thì lấy; không thì lấy ứng viên duy nhất cùng kiểu máy và cùng tên; không duy nhất thì chờ | Mã thiết bị quay phim USB đi theo cổng cắm (README mục 3) |
| Tiếng của camera | Không thu | Tiếng đi qua Wing |
| Lật gương | Tuỳ chọn theo từng camera, mặc định tắt | Camera quay hội chúng đặt phía trước đôi khi cần |
| Quyền | Xin quyền Camera của macOS lần đầu thêm camera; bị từ chối thì nguồn ở trạng thái "chưa được phép" kèm nút mở Cài đặt hệ thống | Như quyền Ghi màn hình ở TZ.4 |

## 2. PR 1 (Linux): lõi

Tệp mới trong `Packages/TrinhChieuCore/Sources/CoreModel/Input/` trừ khi ghi khác. Chạy `scripts/ban-do.py --sync` và điền mô tả.

```swift
// InputSource.swift: thêm một case vào InputSource.Kind và hai trường vào InputSource
//   case camera(CameraIdentity)         // khoá "type": "camera", trường "camera"
public struct CameraIdentity: Sendable, Hashable, Codable {
    public var uniqueID: String          // mã thiết bị lần cuối thấy (đổi khi cắm sang cổng khác)
    public var modelID: String           // kiểu máy do thiết bị khai
    public var name: String              // tên hiển thị lần cuối
}
public struct CameraFormat: Sendable, Hashable, Codable, Comparable {
    public var width: Int, height: Int, frameRate: Int
    public static let preferred = CameraFormat(width: 1920, height: 1080, frameRate: 30)
    public static let minimumAutoFrameRate = 24
}
// InputSource thêm: cameraFormat: CameraFormat? (nil = tự chọn), mirrored: Bool (mặc định false).
// Giải mã khoan dung như các trường khác; nguồn không phải camera bỏ qua hai trường này khi mã hoá.

// Identifiers.swift
extension InputSourceID {
    public static let mainCamera = InputSourceID("camera-main")   // bí danh "Camera chính"
    public var isCamera: Bool { rawValue.hasPrefix("camera-") }
}
// InputSource.newCameraID() -> "camera-<uuid>"

// InputSourceList
public var mainCameraID: InputSourceID?           // camera được đánh dấu là chính; lưu cùng danh sách (khoá "mainCamera")
public var cameras: [InputSource] { get }
public func resolved(_ id: InputSourceID) -> InputSourceID?
// .mainCamera -> mainCameraID nếu còn trong danh sách, không thì camera đầu tiên, không có camera thì nil;
// mã khác trả chính nó nếu có trong danh sách.
// inputRef(for:) đi qua resolved(_:), nhưng InputRef trả về mang mã THẬT của camera (để hub khung tìm được).

// CameraMatcher.swift (tệp mới)
public struct CameraCandidate: Sendable, Hashable { public var uniqueID: String; public var modelID: String; public var name: String }
public enum CameraMatcher {
    /// `taken`: mã thiết bị đã gắn cho camera khác trong danh sách (không gắn một thiết bị cho hai nguồn).
    public static func bestMatch(for identity: CameraIdentity, among: [CameraCandidate], taken: Set<String>) -> CameraCandidate?
}
// Thứ tự: (1) uniqueID khớp; (2) đúng một ứng viên chưa bị lấy có cùng modelID và cùng tên; (3) đúng một ứng viên
// chưa bị lấy có cùng modelID; còn lại nil (hai máy cùng kiểu mà không phân biệt được thì chờ người dùng chọn lại).
// modelID rỗng không bao giờ dùng để khớp.

// CameraFormatPicker.swift (tệp mới)
public enum CameraFormatPicker {
    public static func pick(wanted: CameraFormat?, available: [CameraFormat]) -> CameraFormat?
}
// wanted có trong available: lấy. wanted == nil hoặc không có: trong các định dạng >= minimumAutoFrameRate, ưu tiên
// 1920×1080, rồi gần 1080 nhất về chiều cao (hoà thì lấy nhỏ hơn), tần số gần 30 nhất (hoà thì lấy cao hơn).
// Không còn định dạng nào >= 24 khung: lấy định dạng tần số cao nhất. available rỗng: nil.
```

- **Ngân sách riêng:** `InputDemand.required` thêm tham số `cameraLimit: Int = InputDemand.defaultCameraLimit` (2). Nguồn có `isCamera` xếp vào ngân sách camera, nguồn khác theo `limit` cũ; thứ tự ưu tiên giữa các cảnh không đổi. Kết quả thêm cảnh thứ tư là cảnh của bản ghi (tham số `recording: RenderScene?`, mặc định `nil`, ưu tiên sau `broadcast`). Trước khi tra ngân sách, mã `camera-main` trong cảnh đã được `inputRef` đổi thành mã thật nên không cần xử lý riêng. Luồng Zoom giữ cách tính hiện có.
- **`CaptureSupervisor`:** dùng lại nguyên. `Reason.notPermitted` nay nghĩa là quyền Ghi màn hình hoặc quyền Camera, sửa chú thích.
- **`SceneActivity.isStatic`:** cảnh có mục `.input` của camera không bao giờ đứng yên (kiểm xem nguồn vào hiện đã được tính chưa; có rồi thì chỉ thêm test).
- **Kiểm tra trước buổi nhóm (TD.8):** phép kiểm mới mức "Nên sửa": bố cục đang chọn cho một đầu ra có vùng camera, hoặc camera đang ghim, mà `CameraMatcher` không tìm ra thiết bị (danh sách ứng viên do phần máy đưa vào qua `PreflightMachine`). Chữ: "Camera "<tên>" chưa cắm hoặc chưa bật chế độ phát qua USB."
- **Sự cố:** `DeviceIncidentTracker` nhận loại thiết bị "camera" (mất, có lại), module `input`.
- `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ thêm dòng): "Camera | Nguồn vào loại camera | `InputSource` với `kind` `.camera` | Webcam, máy quay (trên giao diện)"; "Camera chính | `InputSourceID.mainCamera`".
- `.changes/tv1-loi-camera.md` (`minor`).

**Test (Swift Testing, chạy trên Linux):** khứ hồi JSON của nguồn camera; JSON bản cũ không có `cameraFormat`, `mirrored`, `mainCamera` vẫn đọc; phần tử `kind` lạ vẫn bị bỏ từng cái; `resolved(.mainCamera)` với 0, 1, 2 camera và khi camera chính đã bị xoá; `CameraMatcher`: khớp mã, đổi cổng (mã khác, kiểu máy và tên giống), hai máy cùng kiểu (trả `nil`), thiết bị đã bị nguồn khác lấy, `modelID` rỗng, tên 10.000 ký tự và ký tự điều khiển; `CameraFormatPicker`: bảng định dạng thật của FX30 qua USB (4K 15, 4K 12,5 làm tròn 12, 1080p 60, 50, 30, 25, 720p 30, 25) ra 1080p 30, chỉ có 720p (USB 2.0) ra 720p 30, chỉ có 4K 15 ra 4K 15, danh sách rỗng; `InputDemand`: ba camera với giới hạn 2, hai camera cộng hai nguồn bắt hình cùng được, camera chỉ có ở cảnh bản ghi.

## 3. PR 2 (Mac): bắt hình

Tệp mới trong `Packages/TrinhChieuMedia/Sources/RenderEngine/` (cạnh `WindowCaptureSource.swift`) và `App/TrinhChieu/Inputs/`.

- `CameraCaptureSource: InputFrameSource`: một `AVCaptureSession` cho mỗi camera đang cần, một đầu ra khung hình (`AVCaptureVideoDataOutput`, bỏ khung trễ, điểm ảnh BGRA để đi chung đường Metal với nguồn bắt hình; nếu đo thấy đổi màu sang BGRA tốn quá 2% CPU thì xin định dạng YUV hai mặt phẳng và đổi màu trong shader, ghi vào điểm lệch). Khung mới nhất giữ dưới khoá, `latestFrame()` chỉ đọc.
- `CameraSupervisor` (hoặc tổng quát hoá `ScreenCaptureSupervisor` nếu gọn hơn): chạy theo `CaptureSupervisor` và `InputDemand`; liệt kê thiết bị bằng phiên dò của AVFoundation, theo dõi cắm rút (thông báo thiết bị nối, ngắt), gọi `CameraMatcher` mỗi lần danh sách đổi; khớp theo bước (2), (3) thì ghi lại mã thiết bị mới vào cài đặt.
- **Độ bền (bắt buộc):** mọi lời gọi AVFoundation (dò thiết bị, cấu hình, `startRunning`, `stopRunning`) chạy ở hàng đợi riêng, có thời hạn 5 giây theo `CaptureSupervisor.callTimeoutSeconds`; không lời gọi nào trên luồng chính hay luồng vẽ. Phiên báo lỗi lúc chạy, thiết bị bị ứng dụng khác chiếm, máy ngủ rồi thức: coi như mất, thử lại theo nhịp. Không `try!`, không ép mở.
- **Bổ sung 2026-12-16 (lấy từ bản PR 292, làm trong PR 2, không đổi PR 1 đã mở):**
  - `keepWarm` ("Luôn sẵn sàng"): trường tuỳ chọn trên nguồn camera, thiếu trong tệp cũ thì coi là bật; `InputDemand` nhận thêm danh sách nguồn giữ ấm, nguồn trong cảnh thắng khi vượt ngân sách. Phần lõi này kèm test trên Linux.
  - `CaptureSupervisor.Reason.inUse`: thiết bị đang bị ứng dụng khác chiếm thì báo riêng "Camera đang được ứng dụng khác dùng", vẫn thử lại theo nhịp cũ.
  - `CameraDeviceProviding`: giao thức liệt kê thiết bị và định dạng, có bản giả cho test để CI macOS không cần camera thật (cắm, rút, đổi cổng, bị chiếm, hai camera cùng kiểu).
  - Camera khai hệ 25 hoặc 50 khung mà đầu ra đang 30: hiện gợi ý nhẹ "Camera chạy hệ 25. Đặt Ghi hình 25 khung để hình không giật", không tự đổi.
- **Quyền:** thêm `NSCameraUsageDescription` ("Hệ thống dùng camera làm nguồn hình để chiếu, gửi lên Zoom và ghi hình.") và quyền `com.apple.security.device.camera` vào cả hai tệp `.entitlements`. Xin quyền khi người dùng bấm thêm camera, không xin lúc mở app.
- **Loại camera ảo của Hệ thống** khỏi danh sách (theo kiểu máy hoặc tên mà `Extensions/VirtualCamera/` khai).
- **Tạm trước khi có giao diện PR 3:** lệnh ⌘K "Thêm camera…" liệt kê thiết bị bằng danh sách chọn sẵn có của bảng lệnh, để thử được phần bắt hình. Thẻ nguồn hiện trong bộ lọc "Nguồn vào" của khung Media như nguồn bắt hình (dùng lại thẻ đã có, không thêm thành phần mới).
- **Đo, ghi vào mô tả PR:** (a) trễ từ ống kính tới màn LED: quay một đồng hồ bấm giờ đang chạy trên màn điều khiển, chụp cả hai, lấy hiệu, 5 lần, với card thu HDMI (cách nối chính, camera cách Mac 10 m) và với USB nếu tiện; so camera "Luôn sẵn sàng" bật và tắt: thời gian từ lúc bấm tới khung đầu, CPU lúc camera chạy mà chưa lên màn; (b) CPU, GPU của app khi một camera 1080p 30 khung lên LED, có và không có Zoom đang họp; (c) khung rớt của đầu ra chính trong 5 phút.
- Nhật ký dùng `Logger(.input, "Camera")`. `docs/ban-do-ma.md` mục 1 thêm dòng "Camera không lên hình, cắm lại không nhận, sai định dạng".
- `.changes/tv1-bat-hinh-camera.md` (`minor`).

### Danh sách thử tay trên Mac

1. Cắm FX30 (hoặc webcam), ⌘K "Thêm camera…": macOS hỏi quyền một lần; đồng ý thì thẻ camera hiện trong khung Media.
2. Bấm thẻ: hình camera lên màn LED trên nền, dưới chữ bài hát; đổi trang bình thường.
3. Rút cáp: sau 5 giây vùng camera trống, lời vẫn chiếu, có cảnh báo. Cắm lại **cùng cổng**: hình tự về.
4. Rút rồi cắm sang **cổng khác**: hình vẫn tự về.
5. Tắt camera rồi bật lại: như bước 3.
6. Từ chối quyền Camera trong Cài đặt hệ thống rồi mở lại app: thẻ báo "chưa được phép", app không treo.
7. Mở Zoom và để Zoom dùng chính camera đó: Hệ thống báo nhẹ nếu không lấy được hình, không treo; Zoom thả camera thì hình tự về.
8. Cho máy ngủ 1 phút rồi thức: hình camera tự về.
9. Danh sách camera không có "camera ảo" của Hệ thống.
10. Ghi số đo trễ và khung rớt.

## 4. PR 3 (Mac): giao diện, sau khi Phuoc duyệt mẫu TV.0m

Gộp với TV.2 PR 2. Theo mẫu bổ sung của `design/input-sources.html`: mục "Camera" trong hộp thêm nguồn (danh sách thiết bị kèm hình xem trước sống 5 khung mỗi giây chỉ khi hộp đang mở), đặt tên, chọn định dạng (chỉ hiện định dạng từ 24 khung trở lên, kèm dòng "Tự chọn"), lật gương, dấu "Camera chính", trạng thái chưa cắm, chưa được phép, đang bị ứng dụng khác dùng. Bỏ lệnh tạm ⌘K nếu trùng.

## 5. Không làm trong task này

Thu tiếng của camera; chỉnh màu, khoá màu; NDI, DeckLink; điều khiển camera từ xa; hơn 2 camera cùng lúc; khử xen kẽ.
