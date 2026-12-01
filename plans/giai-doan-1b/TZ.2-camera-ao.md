# TZ.2 Camera ảo

**Model:** Opus 5.5 · **Phụ thuộc:** TZ.1 đã merge; Xcode trên Mac của Phuoc đã đăng nhập tài khoản Apple Developer · **Ước lượng:** 6 ngày · **Chạy:** Mac · **Chia PR:** PR 1 đầu ra bề mặt trong `RenderEngine` (không cần ký); PR 2 tiện ích hệ thống, cài đặt, ký

## Mục tiêu

Zoom, Meet, Teams thấy hình phát của Hệ thống như một webcam tên "Hệ thống: Camera ảo". Cùng hình với Cửa sổ phát (vai `.broadcast`), nên sau TP.5 có luôn phụ đề.

## Điều phải đọc trước khi viết mã

Các điểm dưới đây tôi nêu theo hiểu biết chung, **chưa đối chiếu tài liệu Apple hiện hành**. Thread code đọc tài liệu và mẫu của Apple ("Creating a camera extension with Core Media I/O", phiên WWDC22 10022), ghi đường dẫn vào mô tả PR, và nếu thực tế khác đặc tả thì dừng, báo coordinator:

1. Tiện ích phải bật App Sandbox, ứng dụng chủ phải nằm trong `/Applications` mới cài được (đã xác minh từ phiên WWDC22 10022).
2. Quyền `com.apple.developer.system-extension.install` là quyền hạn chế: cần hồ sơ cấp phép (provisioning profile) cho cả bản Debug lẫn bản Developer ID.
3. Bản ký Developer ID phải notarize thì máy khác mới nạp tiện ích.
4. Cách đưa khung hình từ ứng dụng sang tiện ích: tiện ích khai một luồng **nhận** (sink) bên cạnh luồng phát; ứng dụng mở thiết bị bằng API C của CoreMediaIO và đẩy `CMSampleBuffer` (đệm IOSurface) vào hàng đợi của luồng nhận. Nếu Apple có cách chính thức gọn hơn ở macOS 15 trở lên thì dùng cách đó.

## Thuật ngữ (sửa `docs/thuat-ngu.md` trong PR 2)

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Đầu ra mà phần mềm họp thấy như webcam | Camera ảo | `VirtualCamera` | Webcam ảo |

## PR 1: đầu ra bề mặt (`RenderEngine`)

- `RenderEngine.attachSurfaceOutput(id: OutputID, role: OutputRole, pixelSize: PixelSize, frameRate: Float, onFrame: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void) throws`.
- Tệp mới `SurfaceLoop.swift`: vòng vẽ không gắn màn hình. `CVPixelBufferPool` (BGRA, đệm IOSurface, tương thích Metal, 3 đệm), mỗi nhịp lấy một đệm, bọc thành texture qua `CVMetalTextureCache`, dùng `LayerCompositor` sẵn có (`audible: false`) vẽ cảnh mới nhất của vai từ hộp thư, chờ lệnh GPU xong rồi gọi `onFrame` kèm mốc giờ theo đồng hồ máy chủ.
- Nhịp: `DispatchSourceTimer` 30 lần mỗi giây trên hàng đợi riêng ưu tiên `userInitiated`. Đây là ngoại lệ có chủ ý của quy tắc "không vẽ ngoài nhịp display link" (quy tắc đó dành cho đầu ra lên màn): ghi một dòng vào `docs/kien-truc.md` mục 4.1.
- `setSurfaceOutputActive(_ id: OutputID, _ active: Bool)`: không ai dùng camera thì dừng hẳn vòng vẽ (CPU và GPU về 0).
- Test (dựng ngoài màn hình, chạy trên CI macOS): khung trả về đúng cỡ, đúng màu ở 4 điểm mẫu của một cảnh thử; đổi cảnh thì khung kế mang cảnh mới; `active = false` thì không còn lần gọi `onFrame` nào sau 100 ms.

## PR 2: tiện ích, cài đặt, ký

### Target mới `TrinhChieuCamera` (`App/project.yml`)

- `type: system-extension`, mã gói `app.trinhchieu.TrinhChieu.Camera`, nhúng vào `Contents/Library/SystemExtensions` của ứng dụng. Mã nguồn ở `Extensions/VirtualCamera/` (đúng bản đồ của kế hoạch gốc).
- Một thiết bị, tên lấy từ một hằng duy nhất: "Hệ thống: Camera ảo". Hãng: "TrinhChieu" (giữ chỗ, cùng chỗ đổi khi có tên thương mại).
- Luồng phát: 1920×1080 và 1280×720, 30 khung mỗi giây, BGRA. Luồng nhận: cùng định dạng.
- Khi ứng dụng chưa mở hoặc chưa gửi khung trong 1 giây: tiện ích phát một khung tĩnh nền than chì (`--bg-window`) với một dòng "Hệ thống chưa phát hình". Không bao giờ phát khung rác hay đen nhấp nháy.
- Tiện ích không đọc tệp, không mạng, không camera thật. Quyền: App Sandbox, nhóm ứng dụng (để nhận kết nối từ ứng dụng chủ).
- Tiện ích báo số phần mềm đang mở camera qua một thuộc tính tuỳ biến; ứng dụng đọc mỗi giây để gọi `setSurfaceOutputActive`.

### Ứng dụng

- `App/TrinhChieu/Outputs/VirtualCameraController.swift` (`@MainActor @Observable`): trạng thái `.notInstalled`, `.needsApproval`, `.installed`, `.inUse(clients: Int)`, `.failed(String)`; `install()`, `uninstall()` bằng `OSSystemExtensionRequest`; nối `attachSurfaceOutput(role: .broadcast)` với luồng nhận của tiện ích.
- Ứng dụng không nằm trong `/Applications`: nút "Cài camera ảo" thay bằng lời giải thích "Hãy chuyển Hệ thống vào thư mục Ứng dụng rồi mở lại" và nút "Mở thư mục Ứng dụng".
- `Settings/OutputsSettingsTab.swift`: dòng "Camera ảo" theo mẫu đã để chỗ ở TZ.1 PR 1 (cập nhật mẫu nếu cần thêm trạng thái): nút "Cài camera ảo", khi chờ duyệt hiện 3 bước có số ("Mở Cài đặt hệ thống", "Vào Chung, Mục đăng nhập và Phần mở rộng", "Bật Hệ thống ở Phần mở rộng camera") kèm nút mở thẳng trang đó; khi đã cài: cỡ hình, đèn trạng thái, "Gỡ camera ảo" (hỏi xác nhận nêu tên, không có Hoàn tác vì là thao tác hệ thống: nói rõ trong hộp xác nhận).
- Đèn "Phát" trên thanh công cụ (TZ.1): chú giải thêm dòng "Camera ảo: Zoom đang dùng" khi `.inUse`.
- Bài trợ giúp `App/Resources/Help/phat-len-zoom.md`: thêm mục "Dùng camera ảo": chọn camera trong Zoom; muốn giữ camera thật thì dùng "Chia sẻ, Nâng cao, Nội dung từ camera thứ hai"; tắt "Phản chiếu video của tôi" trong Zoom nếu thấy chữ ngược (chỉ ngược ở phía bạn).

### Ký

- `App/Signing.xcconfig` (**không** đưa vào repo, có `App/Signing.sample.xcconfig`): `DEVELOPMENT_TEAM`, kiểu ký. `project.yml` nạp tệp này nếu có. Mã nhóm không phải bí mật nhưng để ngoài repo cho người khác dựng được bằng nhóm của họ.
- Bản Debug trên Mac của Phuoc: ký tự động bằng chứng chỉ Apple Development, Xcode tự tạo hồ sơ. Thêm `scripts/run-in-applications.sh`: dựng Debug, chép vào `/Applications/TrinhChieu Dev.app`, mở. SIP **không** tắt, không dùng `systemextensionsctl developer on`.
- CI macOS: dựng với `CODE_SIGNING_ALLOWED=NO` (chỉ kiểm biên dịch); test tiện ích chỉ gồm phần thuần.
- **Bản ký Developer ID và notarize để cài lên Mac mini là "Deploy"** theo `CLAUDE.md` mục 3: task này viết `scripts/release-local.sh` (archive, ký Developer ID, notarize bằng `notarytool` với hồ sơ lưu trong Keychain, staple) nhưng **chỉ chạy khi Phuoc gõ "Deploy"**. Không lưu mật khẩu hay khoá trong repo.

## Tiêu chí nghiệm thu

1. Trên MacBook của Phuoc: bấm "Cài camera ảo", duyệt trong Cài đặt hệ thống, Zoom thấy "Hệ thống: Camera ảo" và hiện đúng hình đầu ra chính; đổi trang thì Zoom đổi theo trong 2 khung của camera (30 khung/giây).
2. Thoát Hệ thống khi Zoom đang dùng camera: Zoom thấy khung "Hệ thống chưa phát hình", không treo; mở lại Hệ thống thì hình trở lại trong 2 giây mà không phải chọn lại camera.
3. Không phần mềm nào mở camera: vòng vẽ bề mặt dừng (CPU của Hệ thống ở cảnh tĩnh không tăng so với trước khi cài).
4. Đo 10 phút dưới tải chuẩn với Zoom dùng camera ảo 1080p: đầu ra chính đạt tiêu chí hai mức; ghi CPU, GPU thêm so với TZ.1.
5. "Gỡ camera ảo": camera biến mất khỏi Zoom sau khi mở lại Zoom; `systemextensionsctl list` không còn tiện ích.
6. Cửa sổ phát và camera ảo bật cùng lúc: cả hai có hình, tiếng media vẫn chỉ phát một lần.
7. `git grep` không thấy mã nhóm, tên chứng chỉ, mật khẩu trong repo. `scripts/check.sh --full` xanh.

## Danh sách thử tay trên Mac

1. Chạy `scripts/run-in-applications.sh`. 2. Cài đặt, Đầu ra, "Cài camera ảo", làm theo 3 bước. 3. Mở Zoom, chọn camera "Hệ thống: Camera ảo". 4. Lên màn một bài hát, bấm `→`. 5. `F1`: camera đen theo. 6. Thoát Hệ thống, nhìn Zoom; mở lại. 7. Mở thêm Cửa sổ phát, phát video có tiếng. 8. Thử "Nội dung từ camera thứ hai" trong Zoom. 9. Gỡ camera ảo.

## Không làm

Tiếng qua camera (camera không mang tiếng), ghép camera thật với chữ (giai đoạn 3), thiết bị âm thanh ảo.
