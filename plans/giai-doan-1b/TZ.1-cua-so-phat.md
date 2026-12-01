# TZ.1 Cửa sổ phát

**Model:** Opus 5.5 · **Phụ thuộc:** T1.12 · **Ước lượng:** 3 ngày · **Chạy:** Mac · **Chia PR:** PR 1 mẫu giao diện (Linux), PR 2 code

## Mục tiêu

Một đầu ra dạng cửa sổ 16:9 mang hình của đầu ra chính, để Zoom (hoặc phần mềm họp khác) chia sẻ bằng "Chia sẻ, Cửa sổ". Chữ nét, không cần tiện ích hệ thống. Là bước nền cho camera ảo (TZ.2) và phụ đề cho Zoom (TP.5).

## Thuật ngữ (sửa `docs/thuat-ngu.md` trong PR 2)

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Đầu ra dạng cửa sổ để phần mềm họp chia sẻ | Cửa sổ phát | `BroadcastWindow` | Cửa sổ Zoom |

## PR 1: mẫu giao diện

Sửa `design/settings-outputs.html` và `design/live.html`, chụp lại ảnh 1280, 1512, 1920 px (chỉ tối) bằng `design/tools/screenshots.cjs`, chạy `design/tools/contrast.cjs`.

- **Cài đặt, Đầu ra:** dưới danh sách màn, thêm nhóm "Phát cho Zoom và phần mềm họp" gồm một dòng "Cửa sổ phát": công tắc, mô tả một câu ("Mở một cửa sổ mang hình đầu ra chính để bạn chia sẻ trong Zoom."), cỡ hình (1920×1080 mặc định, 1280×720), nút "Xem cách chia sẻ trong Zoom". Để sẵn chỗ cho dòng "Camera ảo" (TZ.2) ở trạng thái "Chưa cài".
- **Thanh công cụ chế độ Trực tiếp:** một đèn trạng thái 7 px kèm nhãn "Phát" cạnh chỉ báo khung hình. Ba trạng thái: tắt (không hiện), đang mở (đèn `--ok`, thở), có vấn đề (đèn `--late`, chú giải nêu lý do: "Cửa sổ phát đang bị thu nhỏ", "Cửa sổ phát nhỏ hơn 1280×720").
- Tuân `docs/ui-rules.md`: một màu một nghĩa, không dùng cam đất cho đèn này.

PR 1 gửi Phuoc xem. Theo lời Phuoc ngày 2026-11-27 ("xong thì tự duyệt làm tiếp"), PR 2 không chờ, nhưng góp ý của Phuoc về mẫu được sửa trước khi PR 2 chuyển Ready.

## PR 2: code

### `RenderEngine` (`Packages/TrinhChieuMedia`)

- `RenderSupport.swift`: thêm `case broadcast` vào `OutputRole` ("Hình phát cho phần mềm họp"). `RenderEngine.init` tạo hộp thư cho vai mới như hai vai cũ.
- Tệp mới `BroadcastWindow.swift`, `@MainActor public final class BroadcastWindow`:
  - `NSWindow` có thanh tiêu đề, `styleMask: [.titled, .resizable]` (**không** `.miniaturizable`, **không** `.closable`), `level = .normal`, `collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]`, `isExcludedFromWindowsMenu = true`, `hidesOnDeactivate = false`, `canHide = false`.
  - Tiêu đề: "Hệ thống: Cửa sổ phát" (lấy từ bảng chuỗi; đây là tên hiện trong bảng chọn cửa sổ của Zoom).
  - `contentAspectRatio = 16:9`. `CAMetalLayer` như `OutputWindow` nhưng `drawableSize` **cố định** theo cỡ hình đã chọn (1920×1080 hoặc 1280×720), không theo cỡ cửa sổ; lớp co giãn bằng `contentsGravity = .resizeAspect`.
  - Cỡ cửa sổ mặc định: đúng `pixelSize / backingScaleFactor` điểm của màn đang chứa nó (màn 2x: 960×540 điểm), vì Zoom chụp cửa sổ theo điểm ảnh thật của nó. Cho phép kéo nhỏ; nhỏ hơn 1280×720 điểm ảnh thật thì báo qua `onHealthChange`.
  - Không ẩn con trỏ, không nhận phím.
- `RenderEngine.attachWindowOutput(id: OutputID, role: OutputRole, pixelSize: PixelSize, frame: CGRect?) throws -> BroadcastWindow`: tạo `RenderLoop` giống `attachDisplayOutput` với **`audible: false`** (tiếng media chỉ phát một lần, từ đầu ra thật), `frameRate: 30`, `onDemand: true`. `detachOutput` đóng được cả hai loại (đổi `DisplayOutput.window` thành một giao thức nhỏ `OutputSurface { metalLayer, show(), close() }`).
- Vòng vẽ của cửa sổ phát dùng chung `MTLDevice`, có `MTLCommandQueue` riêng (quy tắc mục 4.1 của `docs/kien-truc.md`).

### `App`

- `AppSettings`: thêm `broadcastWindow: BroadcastWindowSettings { var enabled = false; var pixelHeight = 1080; var frame: CGRect? }`. Đọc khoan dung như các trường khác (trường thiếu về mặc định).
- `OutputRouter`: thêm `private(set) var broadcast: BroadcastStatus` (`.off`, `.live`, `.tooSmall`, `.failed(String)`) và gắn, gỡ cửa sổ phát theo cài đặt trong `refresh()`. Mã đầu ra cố định `OutputID("window-broadcast")`. Lưu `frame` khi cửa sổ dời hoặc đổi cỡ (gộp 0,5 giây). Lần mở đầu: đặt trên màn điều khiển, góc dưới phải, sau cửa sổ chính (`order(.below, relativeTo:)`).
- `AppSceneSink.publishToOutputs`: gửi `publication.program` cho cả `.program` và `.broadcast`. (TP.1 sẽ thêm `ScenePublication.broadcast` riêng; task này chưa đổi `CoreModel`.) Đóng băng và Tập dượt vì vậy tác động lên cửa sổ phát y như đầu ra chính.
- `Settings/OutputsSettingsTab.swift` và thanh công cụ: theo mẫu PR 1. Nút "Xem cách chia sẻ trong Zoom" mở bài trợ giúp.
- `App/Resources/Help/phat-len-zoom.md`: 6 bước. Bật Cửa sổ phát; trong Zoom bấm Chia sẻ; chọn thẻ Cửa sổ; chọn "Hệ thống: Cửa sổ phát"; đánh dấu "Chia sẻ âm thanh" **không** cần (tiếng đi qua bàn trộn); khi có video thì đánh dấu "Tối ưu cho video". Kèm một dòng: đừng ẩn Hệ thống bằng ⌘H khi đang chia sẻ.
- Khi ứng dụng bị ẩn (`NSApplication.didHideNotification`) lúc cửa sổ phát đang mở: `WarningCenter` báo "Hệ thống đang bị ẩn, Zoom có thể mất hình. Bấm để hiện lại."

### Không làm trong task này

Phụ đề trên cửa sổ phát (TP.5), cảnh riêng cho Zoom, camera ảo (TZ.2), tiếng.

## Tiêu chí nghiệm thu

1. Bật công tắc: cửa sổ phát mở trong 1 giây, hiện đúng hình đầu ra chính, đổi trang thì đổi theo trong cùng khung hoặc khung kế (30 khung/giây).
2. Zoom, Chia sẻ, Cửa sổ: thấy "Hệ thống: Cửa sổ phát"; người dự họp ở máy khác thấy chữ 1080p đọc rõ (chụp ảnh phía người dự).
3. Che cửa sổ phát bằng cửa sổ chính của Hệ thống và bằng cửa sổ Zoom: phía người dự vẫn thấy hình đúng.
4. Video nền có tiếng: tiếng chỉ phát **một** lần ở thiết bị âm thanh đã chọn (không vọng, không lệch pha).
5. Đo 10 phút nền video, đổi trang mỗi giây, Zoom đang chia sẻ cửa sổ phát có bật "Tối ưu cho video", Chrome mở: đầu ra chính đạt tiêu chí hai mức (`docs/kien-truc.md` mục 4.1). Ghi CPU của Zoom và của Hệ thống, GPU mỗi khung, so với khi tắt cửa sổ phát.
6. Tắt công tắc hoặc thoát ứng dụng: cửa sổ đóng, vòng vẽ dừng (kiểm bằng chỉ báo khung hình), mở lại ứng dụng thì cửa sổ về đúng chỗ cũ.
7. Kéo cửa sổ nhỏ hơn 1280×720 điểm ảnh thật: đèn "Phát" chuyển `--late` kèm chú giải.
8. Test đơn vị: `OutputPlanner` hoặc kiểu thuần mới tính `BroadcastStatus` và cỡ cửa sổ theo `backingScaleFactor` (ít nhất 8 test); `AppSettings` đọc được cài đặt cũ không có trường mới.

## Danh sách thử tay trên Mac

1. Mở Cài đặt, Đầu ra, bật Cửa sổ phát.
2. Lên màn một bài hát, bấm `→` vài lần, nhìn cửa sổ phát đổi theo.
3. Vào một cuộc họp Zoom thử bằng hai máy, chia sẻ cửa sổ phát.
4. Kéo cửa sổ chính đè lên cửa sổ phát; nhìn máy thứ hai.
5. Lên màn video có tiếng; nghe tiếng chỉ một lần.
6. Bấm `F1`: cửa sổ phát đen theo đầu ra chính.
7. Bật Đóng băng, bấm `→`: cửa sổ phát đứng yên.
8. ⌘H ẩn Hệ thống: thanh cảnh báo hiện khi mở lại; ghi lại Zoom có mất hình không.
9. Thoát và mở lại: cửa sổ phát về chỗ cũ.

## Điểm phải đo và báo lại (chưa biết trước)

- Zoom chụp cửa sổ ở Space khác có được không; nếu không, ghi vào bài trợ giúp.
- "Tối ưu cho video" của Zoom tốn bao nhiêu CPU trên M1 Pro; số trên Mac mini M4 đo ở T1.11a.
