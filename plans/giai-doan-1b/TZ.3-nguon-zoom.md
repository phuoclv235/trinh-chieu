# TZ.3 Nguồn Zoom: đưa người trên Zoom lên màn hội trường

**Model:** Opus 5.5 · **Phụ thuộc:** TZ.1 đã merge; **không chạy cùng lúc với TP.1 PR 2** (cùng sửa `ShowCommand.swift`, `ShowState.swift`) · **Ước lượng:** 6 ngày · **Chạy:** Mac, lõi trên Linux · **Chia PR:** PR 1 lõi (hợp đồng, lệnh, trạng thái, Linux); PR 2 chụp cửa sổ, dựng hình, giao diện (Mac)

## Mục tiêu

Một phím đưa hình người đang nói trên Zoom lên đầu ra chính, làm lớp nền; chữ và phụ đề vẫn đè lên trên được. Đây là lát đầu của hạ tầng "Nguồn vào" (giai đoạn 3): hợp đồng làm một lần để camera và NDI sau này dùng lại.

Lệch so với bảng ở `README.md` mục 5.2: bản này **chưa** cho thêm nguồn Zoom vào chương trình như một mục, vì việc đó đổi định dạng tệp `ServicePlan` (cần migration). Ghi thành đề xuất 22 ở `docs/de-xuat.md`, làm cùng hạ tầng nguồn vào giai đoạn 3.

## PR 1: lõi (`CoreModel`, tệp nguy hiểm)

### `RenderScene.swift`

```swift
/// Mã một nguồn vào trực tiếp (cửa sổ chụp, sau này camera, NDI). Chỉ có nghĩa trên máy đang có nguồn đó.
public struct InputSourceID: RawRepresentable, Sendable, Hashable, Codable { public var rawValue: String }
public struct InputRef: Sendable, Hashable, Codable {
    public var id: InputSourceID
    /// Vùng cắt trên hình nguồn, toạ độ chuẩn hoá 0...1. Mặc định toàn hình.
    public var crop: UnitRect
}
// trong RenderItem:
case input(InputRef, frame: PixelRect, fit: ContentFit)   // "type": "input"
```

- Thêm `UnitRect` (`x`, `y`, `width`, `height` kiểu `Double`, kẹp trong 0...1) nếu `CoreModel` chưa có kiểu tương đương.
- Giải mã cảnh cũ không đổi; bộ giải mã cũ gặp `"type": "input"` sẽ lỗi, nên đây là **thay đổi hợp đồng có thêm case**: ghi trong mô tả PR và trong `docs/kien-truc.md` mục 5 (chép khối mã mới) và mục 7 (nút trình chiếu không có nguồn thì giữ khung cuối của lớp đó; truyền hình sang nút là việc của 2b).

### `ShowCommand.swift`, `ShowState.swift`, `ShowController`

```swift
case setInputLive(InputSourceID, Bool)   // bật: ghim nguồn làm lớp nền; tắt: trả nền về theo trang đang chiếu
```

- `LayerState` thêm `case input(InputRef)`; chỉ dùng ở khoá `.background`.
- `ShowState` thêm `public var pinnedInput: InputRef?`. Khi khác `nil`: `layers[.background] = .input(...)` và các lệnh `goLive`, `next`, `previous` **không** thay lớp nền (chữ vẫn đổi). `clearLayer(.background)`, `clearAll` và `setInputLive(_, false)` bỏ ghim; sau khi bỏ ghim bằng `setInputLive(_, false)`, nền dựng lại theo trang đang chiếu (như lúc `goLive`), còn `clearLayer` thì để trống như hiện nay.
- Vùng cắt của nguồn do tầng ứng dụng giữ (cài đặt); `ShowController` nhận qua `ShowContentProvider.inputRef(for: InputSourceID) -> InputRef?` (thêm vào giao thức, mặc định trả `nil`; nguồn không tồn tại thì lệnh trả `.ignored(.notFound)`).
- `SceneResolver`: `.input(ref)` thành `RenderLayer(kind: .background, contentID: <UUID băm ổn định từ ref.id>, items: [.input(ref, frame: toàn khung, fit: .fill)])`. Khung của mục lấy qua **một hàm duy nhất** `inputFrame(for id: InputSourceID, canvas: PixelSize) -> PixelRect`, hiện trả toàn khung: khi có Cảnh đầu ra có vùng (`README.md` mục 10, task TB.1) hàm này đọc vùng `input` của bố cục, và khi vùng không phủ kín thì lớp nền của trang vẫn được vẽ bên dưới. Màn hình nhắc không vẽ nguồn (chỉ thêm dòng "Đang chiếu: Nguồn Zoom" ở vùng tiêu đề).
- `ServiceLog`: ghi bật, tắt nguồn (loại sự kiện mới).
- Test: mã hoá ổn định của case mới; JSON các lệnh và cảnh cũ không đổi một byte; 12 test `ShowController` cho ghim và bỏ ghim (kể cả khi Đóng băng, Tập dượt); ảnh chụp cảnh của `SceneResolver` cho "nguồn làm nền, có chữ đè".

## PR 2: chụp cửa sổ, dựng hình, giao diện

### Thuật ngữ (sửa `docs/thuat-ngu.md`)

Dòng "Nguồn vào" đã có. Thêm: "Nguồn Zoom" là một Nguồn vào loại chụp cửa sổ, tên trong code `InputSource` với `kind == .windowCapture`. Không dùng "Zoom feed".

### `RenderEngine`

- Giao thức `InputFrameProvider: Sendable { func latestTexture(for id: InputSourceID, consumer: OutputRole) -> InputFrame? }` (`InputFrame`: texture, kích thước, mốc giờ). `RenderEngine.init` nhận thêm tham số này (mặc định bộ rỗng).
- `LayerCompositor.resolve`: thêm nhánh `.input`. Có khung: vẽ texture với `crop` và `fit`. Chưa có khung hoặc nguồn mất: **giữ khung cuối** của nguồn đó; chưa từng có khung thì bỏ qua mục (lớp dưới lộ ra), không tô đen. Báo `SourceHealth` như video hỏng.
- Lớp có `.input` là nội dung động: `FramePacer` phải coi như video (vẽ mỗi nhịp khi nguồn đang có khung mới), cảnh tĩnh không có `.input` vẫn giữ ấm như cũ.
- Tệp mới `WindowCaptureSource.swift` (ScreenCaptureKit, khung của Apple, không thêm thư viện): `SCStream` với `SCContentFilter(desktopIndependentWindow:)`, `pixelFormat` BGRA, 30 khung mỗi giây, `queueDepth` 3, không lấy con trỏ, cỡ ra bằng cỡ cửa sổ nhưng không quá 1920×1080. Khung tới là đệm IOSurface: bọc thành texture qua `CVMetalTextureCache`, giữ khung mới nhất sau `OSAllocatedUnfairLock`. Không sao chép điểm ảnh trên CPU.
- Cửa sổ nguồn đóng, thu nhỏ hoặc luồng lỗi: báo `onStateChange(.lost)`, giữ khung cuối, thử nối lại mỗi 2 giây khi tìm lại được cửa sổ cùng ứng dụng.

### `App`

- `App/TrinhChieu/Inputs/ZoomSourceController.swift` (`@MainActor @Observable`):
  - Tìm cửa sổ bằng `SCShareableContent`: ứng dụng có mã gói của Zoom (`us.zoom.xos`; kiểm lại trên máy thật và ghi vào mã như một hằng), liệt kê cửa sổ đang hiện có kích thước từ 320×180 trở lên, kèm tiêu đề và ảnh thu nhỏ.
  - Trạng thái: `.noPermission`, `.zoomNotRunning`, `.choosing([WindowCandidate])`, `.ready(window)`, `.live`, `.lost`.
  - Quyền "Ghi màn hình và âm thanh hệ thống": lần đầu giải thích bằng một câu trước khi macOS hỏi ("Hệ thống cần quyền này để lấy hình cửa sổ Zoom. Hệ thống không ghi lại màn hình của bạn."). Bị từ chối: nút mở đúng trang Cài đặt hệ thống.
  - Mã nguồn cố định `InputSourceID("zoom-window")`. Lưu trong `AppSettings.zoomSource`: `crop: UnitRect`, tiêu đề cửa sổ đã chọn lần trước (để tự chọn lại lần sau khi chỉ có một cửa sổ khớp).
- Giao diện (mẫu `design/live.html` và `design/settings-outputs.html` đã làm ở TZ.1 PR 1; thiếu trạng thái nào thì bổ sung mẫu trước):
  - Cột phải chế độ Trực tiếp, khối Luồng tín hiệu: thêm nút lớp "Nguồn Zoom" bên cạnh Chữ, Nền, Âm thanh. Bấm hoặc phím `F5` (kiểm xung đột với `LiveKeyMonitor` trước khi chốt): bật, tắt. Đang bật: đèn thở như các lớp khác. Rê chuột: ảnh xem trước nhỏ của nguồn kể cả khi chưa lên màn, để người trực nhìn trước ai đang nói.
  - Lần đầu, hoặc khi có nhiều cửa sổ Zoom: bảng chọn cửa sổ (ảnh thu nhỏ, tiêu đề), rồi **khung cắt**: ảnh nguồn với bốn cạnh kéo được, nút "Bỏ thanh trên và dưới của Zoom" (đặt sẵn `crop` cắt 8% trên, 10% dưới; chỉnh lại con số theo đo thật), tỉ lệ 16:9 khoá mặc định.
  - Bảng lệnh ⌘K: lệnh "Bật hoặc tắt Nguồn Zoom".
  - `WarningCenter`: "Mất hình từ Zoom, đang giữ hình cuối" khi `.lost` lúc đang lên màn.
- `AppEnvironment`: tạo `ZoomSourceController`, đưa vào `RenderEngine` làm `InputFrameProvider`, cấp `inputRef(for:)` cho `ShowController`.
- `Info.plist`: không cần khoá mô tả riêng cho ScreenCaptureKit (kiểm lại theo tài liệu Apple hiện hành; nếu cần thì thêm chuỗi tiếng Việt).

### Bài trợ giúp `App/Resources/Help/zoom-hai-chieu.md`

Viết sau khi **đọc sách hướng dẫn của Behringer Wing** về giao tiếp USB và định tuyến (ghi đường dẫn nguồn vào mô tả PR; nếu Wing khác với mô tả ở `README.md` mục 3.3 thì sửa cả README). Nội dung, mỗi bước một câu:

1. Trong Zoom: để chế độ hiện người nói, hoặc ghim người sẽ phát biểu; bật "Dùng hai màn hình" nếu muốn cửa sổ hình tách riêng.
2. Trong Hệ thống: bật Nguồn Zoom, chọn cửa sổ, chỉnh khung cắt một lần.
3. Tiếng người trên Zoom ra hội trường: Zoom chọn loa là cổng tai nghe của Mac mini, nối vào Aux của Wing.
4. Tiếng hội trường lên Zoom: trên Wing tạo bus "Gửi Zoom" gồm mọi kênh **trừ** kênh Aux nhận tiếng Zoom, đưa ra USB 1 và 2; Zoom chọn micro là Wing.
5. Tắt "Tự chỉnh âm lượng micro" và đặt "Khử tiếng ồn" mức thấp trong Zoom khi có nhạc.
6. Cách thử không vọng: một người trên Zoom nói, người đó không được nghe lại tiếng mình.

## Tiêu chí nghiệm thu

1. Bấm `F5` (hoặc phím đã chốt): hình người nói trên Zoom lên đầu ra chính trong 3 khung, phủ kín, không viền hay nút của Zoom sau khi cắt.
2. Đang ghim nguồn, chiếu một câu Kinh Thánh: chữ đè lên hình Zoom, nền không bị thay. Tắt nguồn: nền trở về theo mẫu của trang đang chiếu.
3. Đóng cửa sổ Zoom khi đang lên màn: đầu ra giữ khung cuối, thanh cảnh báo hiện; mở lại Zoom thì hình tự trở lại trong 5 giây.
4. `F1` vẫn đen màn tức thì; `F3` (xoá nền) bỏ nguồn Zoom.
5. Đo trễ hình: quay chậm 240 khung/giây một đồng hồ bấm giờ hiện trong Zoom (máy thứ hai chia sẻ) và trên đầu ra; ghi số khung trễ thêm do Hệ thống (mục tiêu không quá 5 khung ở 60 Hz). Ghi vào PR để người phụ trách âm thanh đặt trễ tiếng trên Wing nếu cần.
6. Đo 10 phút dưới tải chuẩn, Nguồn Zoom lên màn kèm chữ đổi mỗi giây: đầu ra chính đạt tiêu chí hai mức; ghi CPU, GPU thêm.
7. Cửa sổ phát và camera ảo **không** mang hình Nguồn Zoom về lại Zoom (tránh hình lồng hình vô tận): `SceneResolver` bỏ mục `.input` khỏi `ScenePublication.broadcast`, thay bằng nền của trang. Có test. (`ScenePublication.broadcast` do TP.1 PR 2 thêm. Nếu TZ.3 tới trước TP.1 PR 2 thì TZ.3 PR 1 thêm trường này theo đúng mô tả ở `TP.1-loi-phu-de.md`, và TP.1 dùng lại.)
8. Hai máy thật thử theo bài trợ giúp: người trên Zoom không nghe vọng tiếng mình.
9. Từ chối quyền Ghi màn hình: giao diện hướng dẫn được, không treo, không hỏi lặp.
10. `scripts/check.sh --full` xanh; test lặp 3 lần.

## Danh sách thử tay trên Mac

1. Mở một cuộc họp Zoom với máy thứ hai. 2. Bật Nguồn Zoom, cấp quyền, chọn cửa sổ, cắt khung. 3. `F5` bật, tắt vài lần. 4. Bật nguồn rồi chiếu Giăng 3:16. 5. Thu nhỏ cửa sổ Zoom xuống Dock; nhìn đầu ra và thanh cảnh báo. 6. Bật Cửa sổ phát và chia sẻ nó trong Zoom: máy thứ hai không thấy hình lồng hình. 7. `F3`, `F1`. 8. Thoát và mở lại Hệ thống: bật nguồn không phải chọn lại cửa sổ. 9. Thử tiếng theo bài trợ giúp.

## Điểm phải đo và báo lại

- Zoom đổi bố cục cửa sổ giữa các bản: con số cắt đặt sẵn có còn đúng không.
- macOS nhắc lại quyền Ghi màn hình bao lâu một lần trên bản macOS Phuoc đang dùng; nếu gây phiền giữa buổi nhóm, đề xuất chuyển sang bảng chọn của hệ thống (`SCContentSharingPicker`).
