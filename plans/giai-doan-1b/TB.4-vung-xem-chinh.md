# TB.4 Vùng xem chính của đầu ra

Nguồn: Phuoc 2026-12-09: "Lưu ý, màn hình Led cao 3m, bố cục để không gian xem chính sẽ nằm ở 2,5m ở trên, ở dưới dễ bị khuất". Ràng buộc đã ghi ở `TZ.10-san-khau-zoom.md` mục 3.3c và CHECKLIST (giả định 15).

Màn LED cao 3 m, 0,5 m dưới cùng bị đầu người, bục, nhạc cụ che. Đó là 1/6 chiều cao: 360 điểm ảnh trên màn 3840 × 2160, 180 trên 1920 × 1080. **Vùng xem chính** là 5/6 phía trên (3840 × 1800 trên màn 4K). **Phần khuất** là dải 1/6 dưới cùng: chỉ có nền kéo dài xuống, không có chữ, người, phụ đề, logo.

**Tệp nguy hiểm bị đụng:** `CoreModel/Document/OutputLook.swift` (hai trường tuỳ chọn), `docs/thuat-ngu.md` (hai thuật ngữ). Không đụng `ShowCommand.swift`, `ShowState.swift`, `RenderScene.swift`.

## 1. Phương án

| | Cách làm | Ưu | Khuyết |
| --- | --- | --- | --- |
| **A. Phần khuất là thuộc tính của đầu ra; Cảnh đầu ra dàn trong vùng xem chính (khuyến nghị)** | Cài đặt của từng đầu ra có "Phần khuất phía dưới". Bộ dựng cảnh đặt mọi vùng của Cảnh đầu ra vào vùng xem chính; chỉ nền (và vùng được đánh dấu "Tràn xuống phần khuất") kéo dài tới đáy | Khai một chỗ, mọi thành phần theo (trang chiếu, lời bài hát, Kinh Thánh, phụ đề, Clip, Lớp phủ, Sân khấu Zoom). Mọi cảnh có sẵn và cảnh dựng sẵn tự đúng, không phải sửa tay. Cùng một cảnh dùng cho đầu ra phát lên Zoom (phần khuất 0) thì vẫn phủ kín, không bị co oan. Đổi hội trường chỉ đổi một số. Tệp cũ đọc được, không cần chuyển đổi | Trang chiếu 16:9 đặt vào vùng 3840 × 1800 thì nhỏ đi khoảng 17% (hai bên có viền nền). Vị trí trong trình soạn là vị trí trong vùng xem chính, không phải trong cả khung vẽ |
| B. Phần khuất là thuộc tính của từng Cảnh đầu ra (gợi ý ban đầu của coordinator) | Mỗi `OutputLook` có trường phần khuất; bước chuyển đổi gán 1/6 cho cảnh cũ | Mỗi cảnh tự quyết | Cảnh dùng chung cho LED và cửa sổ phát Zoom (`state.looks[.program]` và `[.broadcast]` chọn từ cùng một danh sách): Zoom cũng bị chừa dải trống. Cảnh dựng sẵn không sửa được nên phải sinh lại theo từng đầu ra. Một sự thật vật lý của hội trường bị chép vào mọi tệp cảnh; đổi hội trường phải sửa từng cảnh. Cần chuyển đổi định dạng thật |
| C. Chỉ vẽ vạch nhắc trong trình soạn | Trình soạn vẽ vạch, kiểm tra bố cục cảnh báo vùng chạm phần khuất | Ít việc nhất | Mọi cảnh cũ và cảnh dựng sẵn vẫn đặt chữ xuống phần khuất cho tới khi sửa tay; phụ đề mặc định, Sân khấu Zoom phải tự biết. Dễ quên ngay buổi nhóm |

Đặc tả dưới đây theo **A** (Phuoc chọn A ngày 2026-12-09). Lệch với gợi ý B của coordinator vì lý do ở cột Khuyết của B; điều tinh thần "khai một chỗ, mọi thành phần theo" vẫn giữ.

## 2. Mô hình

### 2.1 `ViewingArea` (tệp mới `CoreModel/Show/ViewingArea.swift`)

```swift
/// Vùng xem chính của một đầu ra: phần khuất phía dưới, tính theo tỉ lệ chiều cao khung vẽ (0 là không khuất).
public struct ViewingArea: Sendable, Hashable, Codable {
    /// 0...0,5. Ngoài khoảng hoặc không phải số thì kẹp; NaN thành 0.
    public var bottomInset: Double
    public static let full = ViewingArea(bottomInset: 0)
    /// Màn LED hội trường: cao 3 m, khuất 0,5 m.
    public static let hallLED = ViewingArea(bottomInset: 1.0 / 6.0)
    /// Khung điểm ảnh của vùng xem chính trong `canvas`. Làm tròn xuống số nguyên, chiều cao tối thiểu 16.
    public func rect(in canvas: PixelSize) -> PixelRect
}
```

Chỉ có phần khuất **phía dưới**. Không làm bốn cạnh: Phuoc chỉ nêu phía dưới, thêm cạnh sau không đổi định dạng (thêm khoá tuỳ chọn).

### 2.2 Hai trường tuỳ chọn trong tệp cảnh (`OutputLook.swift`)

- `LookRegion.bleed: Bool?` "Tràn xuống phần khuất". Thiếu là theo mặc định của thành phần: `background` là `true`, mọi thành phần khác là `false`. Chỉ ghi ra khi khác mặc định.
- `OutputLook.usesBlindZone: Bool` "Dùng cả phần khuất" cho cảnh đặc biệt (chiếu một video toàn màn mà chấp nhận bị che). Thiếu là `false`. Chỉ ghi ra khi `true`.

Hai khoá đọc bằng `decodeIfPresent`, không tăng `schemaVersion`, không có bước chuyển đổi, không cần `.bak`: tệp cũ đọc rồi ghi lại không đổi một byte (có test). Đây đúng cách đã làm khi thêm `filters`, `clip`, `PlanMediaItem.layer`. Nếu coordinator coi đây là "thay đổi định dạng" theo CLAUDE.md mục 3 thì dừng và hỏi (mục 9).

`docs/dinh-dang-tep.md` mục Cảnh đầu ra: thêm hai khoá. `docs/thuat-ngu.md`: thêm "Vùng xem chính" (`ViewingArea`) và "Phần khuất" (`bottomInset`, `bleed`).

### 2.3 Một chỗ tính vị trí: `OutputLook.placement`

```swift
public struct RegionPlacement: Sendable, Equatable {
    /// Nơi vẽ: vùng tràn thì kéo tới đáy khung vẽ.
    public var frame: PixelRect
    /// Nơi nội dung phải nằm trọn: luôn trong vùng xem chính.
    public var safeFrame: PixelRect
}

extension OutputLook {
    /// Vị trí thật của `region` trên đầu ra có `area`.
    public func placement(of region: LookRegion, area: ViewingArea) -> RegionPlacement
    /// Vị trí của phần "không có vùng thì phủ kín khung" (trang chiếu, Clip, Lớp phủ, nguồn vào khi cảnh không có vùng).
    public func implicitPlacement(for component: LookComponent, area: ViewingArea) -> RegionPlacement
}
```

Quy tắc (A, `usesBlindZone == false` và `area.bottomInset > 0`):

1. `view = area.rect(in: canvasSize)`. Khung đơn vị của vùng được hiểu **theo vùng xem chính**: `safeFrame = region.frame.pixelRect(in: view.size)` dời theo `view.origin`.
2. Vùng tràn (`bleed` hiệu lực `true`) và mép dưới chạm đáy (`y + height >= 0,999`): `frame` = `safeFrame` kéo mép dưới tới đáy khung vẽ. Vùng tràn mà không chạm đáy: `frame == safeFrame`.
3. Vùng không tràn: `frame == safeFrame`.
4. `usesBlindZone` hoặc `bottomInset == 0`: cả hai bằng `region.frame.pixelRect(in: canvasSize)`, **y hệt hôm nay** (có test so từng cảnh).

Cách vẽ theo `fit`: thành phần `.fill` (nền, mảng màu, nguồn vào) phủ `frame`; thành phần `.fit` (trang chiếu, ảnh, Clip, Lớp phủ, phụ đề) nằm trong `safeFrame`. Nguồn vào tràn (Sân khấu Zoom làm nền toàn màn) phủ `frame` nhưng nhận `safeFrame` để dàn khung người (TZ.10 đọc trường này, xem 3.3c của kế hoạch đó).

**Mọi chỗ đang gọi `region.frame.pixelRect(in:)`, `captionFrame(canvas:)`, `inputFrame(for:canvas:)` trong `SceneResolver*`** đổi sang `placement`. `captionFrame` và `inputFrame` nhận thêm `area`. Không chỗ nào khác được tự tính vị trí (có test quét: không còn `pixelRect(in: look.canvasSize)` trong `SceneResolver*`).

### 2.4 Nguồn của `ViewingArea`

- `ShowContentProvider` thêm `func viewingArea(for target: OutputTarget) -> ViewingArea`, có phần mở rộng mặc định trả `.full` để các bên giả trong test không phải sửa.
- App: `AppSettings.viewingAreas: [OutputTarget: ViewingArea]` (cài đặt của máy, như `customCanvas`; không theo thư viện vì là đặc điểm của hội trường nơi máy đặt). Mặc định: `program` = `.hallLED`, `broadcast` = `.full`. Màn hình nhắc không dùng Cảnh đầu ra: không có mục.
- Đổi cài đặt thì dựng lại cảnh như `setOutputCanvas` đang làm. Không có lệnh `ShowCommand` mới; nhật ký buổi nhóm không ghi.

## 3. Những gì tự đúng nhờ quy tắc trên

| Thành phần | Kết quả trên LED 4K, phần khuất 1/6 |
| --- | --- |
| Cảnh "Toàn màn" và mọi cảnh dựng sẵn | Nền kín màn; trang chiếu, nguồn vào, phụ đề trong 3840 × 1800 phía trên |
| Phụ đề dải dưới mặc định (`defaultCaptionFrame`) | Đáy dải cách đáy vùng xem chính 5%, tức nằm trên phần khuất |
| Phụ đề mép trên (`captionsTop`, khối hai chiều TP.5) | Không đổi vị trí (đã ở trên) |
| Lớp hiệu ứng phụ đề ngoài Metal (`CaptionOverlay`) | `InterpretationController` đọc `SceneResolver.captionPlacement(for:state:provider:)`; hàm này dùng `placement` nên theo luôn |
| Clip không có vùng | Nền đen kín màn, video nằm trọn vùng xem chính |
| Mảng màu dải dưới (lower third) chạm đáy | Mặc định không tràn: nằm trên phần khuất. Bật "Tràn xuống phần khuất" thì kéo tới đáy, chữ trên nó vẫn trong vùng xem chính |
| Sân khấu Zoom (TZ.10) | Vùng nguồn vào cho `safeFrame`; khung người, tên, dải nhỏ trong vùng xem chính (bất biến của TZ.10 dùng `safeFrame`) |
| Cửa sổ phát Zoom (`broadcast`) | Phần khuất 0: y hệt hôm nay |

## 4. Trình soạn Cảnh đầu ra (`LookEditing`, cửa sổ ⌥⌘L)

- Khung vẽ trong trình soạn vẽ **cả khung đầu ra**: vùng xem chính như hiện nay, phần khuất là dải kẻ sọc mờ có nhãn "Phần khuất · 0,5 m" (tính lại từ chiều cao màn ở cài đặt). Vùng tràn vẽ phần thân kéo xuống dải sọc.
- Kéo, hút cạnh, vùng an toàn 3% tính **trong vùng xem chính** (`LookEditing` nhận `area`; toạ độ đơn vị vốn đã theo vùng xem chính nên phép tính không đổi, chỉ khung hiển thị và ngưỡng hút đổi).
- Bảng thuộc tính vùng: công tắc "Tràn xuống phần khuất" (chỉ hiện với nền, mảng màu, ảnh, nguồn vào). Bảng thuộc tính cảnh: công tắc "Dùng cả phần khuất".
- Kiểm tra bố cục thêm cảnh báo khi `usesBlindZone` bật mà cảnh có trang chiếu hay phụ đề đang hiện: "Chữ có thể bị che ở phần khuất".
- Đầu ra chưa cắm: trình soạn dùng `area` của đầu ra chính trong cài đặt.

## 5. Xem trước và Cài đặt

- **Xem trước = LED:** bản xem trước dựng từ cùng cảnh nên giống hệt. Thêm một vạch nét đứt mảnh ở mép phần khuất, vẽ **trên lớp giao diện của ô xem trước**, không vào hình đầu ra; bật tắt ở menu chuột phải ô xem trước ("Hiện vạch phần khuất"), mặc định bật. Hình gửi ra màn không bao giờ có vạch.
- Cài đặt > Đầu ra, mỗi đầu ra (trừ Màn hình nhắc): "Chiều cao màn" (m, mặc định 3) và "Phần khuất phía dưới" (m, mặc định 0,5 cho đầu ra chính, 0 cho cửa sổ phát). Lưu `bottomInset = khuất / cao`, kẹp 0...0,5. Dòng phụ ghi số điểm ảnh: "360 điểm ảnh ở 3840 × 2160".

Giao diện chỉ code sau khi mẫu bổ sung trong `design/looks.html` (dải sọc, hai công tắc, hai ô Cài đặt, vạch ở xem trước) được Phuoc duyệt. Mẫu là việc của Sonnet 5.5, nhỏ, làm song song với PR 1.

## 6. Độ bền (`plans/do-ben/README.md` mục 5)

- `ViewingArea` từ cài đặt hỏng (NaN, âm, > 0,5): kẹp khi đọc, không bao giờ ném lỗi; khung vẽ quá thấp thì vùng xem chính tối thiểu 16 điểm ảnh.
- Không `try!`, `fatalError`, ép mở. Đổi cài đặt giữa buổi nhóm: chỉ dựng lại cảnh, không chặn vòng dựng hình.

## 7. Kiểm thử (PR 1, Linux)

1. `bottomInset == 0` và `usesBlindZone == true`: cảnh dựng ra **bằng hệt** hôm nay cho mọi cảnh dựng sẵn × ba khung vẽ (1920 × 1080, 3840 × 2160, 3840 × 1152) × trạng thái mẫu.
2. Bất biến: với mọi cảnh dựng sẵn và 200 cảnh ngẫu nhiên (bộ sinh cảnh mới trong test, hạt giống cố định), mọi `RenderItem` không phải nền và không thuộc vùng tràn nằm trọn trong `area.rect(in:)`. Phụ đề, nguồn vào, ảnh, Clip, Lớp phủ đều kiểm.
3. Nền và vùng tràn chạm đáy: mép dưới bằng đáy khung vẽ.
4. Mã hoá: tệp cảnh cũ đọc rồi ghi lại không đổi byte; `bleed` bằng mặc định không ghi; `usesBlindZone == false` không ghi; khứ hồi giữ nguyên.
5. `ViewingArea` kẹp: NaN, âm, 0,7, vô cực; khung vẽ 16 × 16.
6. `LookEditing`: hút cạnh và vùng an toàn theo vùng xem chính trên khung 3840 × 2160 có phần khuất.
7. Quét mã: `SceneResolver*` không còn `pixelRect(in: look.canvasSize)` hay `pixelRect(in: canvas)` cho vùng.

## 8. Chia việc (Opus 5.5)

| PR | Máy | Nội dung | Ước lượng |
| --- | --- | --- | --- |
| PR 1 | Linux | `ViewingArea`, hai khoá tuỳ chọn, `placement`, `SceneResolver*` dùng `placement`, `ShowContentProvider.viewingArea(for:)`, `LookEditing` nhận `area`, tài liệu định dạng và thuật ngữ, test mục 7 | 1,5 ngày. Chạy nối tiếp với task khác sửa `Document/*` |
| Mẫu | — | Bổ sung `design/looks.html` (Sonnet 5.5), Phuoc duyệt | 0,5 ngày |
| PR 2 | Mac | `AppSettings.viewingAreas`, nối vào provider, Cài đặt > Đầu ra, dải sọc và công tắc trong trình soạn, vạch ở xem trước, kiểm lớp hiệu ứng phụ đề theo `area` | 1 ngày, sau khi mẫu được duyệt |

TZ.10 (Sân khấu Zoom) đọc `safeFrame` từ PR 1; không chờ PR 2.

Thử tay trên Mac (PR 2):
1. Cài đặt > Đầu ra: đầu ra chính hiện 3 m và 0,5 m, dòng phụ "360 điểm ảnh ở 3840 × 2160".
2. Chiếu một bài hát ở cảnh "Toàn màn": nền kín màn, chữ nằm trên dải 1/6 dưới; xem trước giống hệt, có vạch nét đứt.
3. Bật phụ đề dải dưới: dải nằm trên phần khuất.
4. Chiếu clip lớp Clip không có vùng: video trọn vùng xem chính, dưới là đen.
5. Cửa sổ phát Zoom cùng cảnh: kín khung như trước.
6. Trình soạn cảnh: dải sọc "Phần khuất · 0,5 m"; kéo một vùng xuống thì hút vào mép vùng xem chính.
7. Mảng màu dải dưới: bật "Tràn xuống phần khuất" thì kéo tới đáy; chữ vẫn ở trên.
8. Đặt phần khuất 0: mọi thứ như trước khi có TB.4.
9. Bật "Dùng cả phần khuất" cho một cảnh video: video kín màn, kiểm tra bố cục cảnh báo nếu cảnh có chữ.

## 9. Điểm phải dừng và hỏi

- Coordinator hay Phuoc coi hai khoá tuỳ chọn là "thay đổi định dạng" cần chuyển đổi và `.bak`: dừng, hỏi trước khi code PR 1.
- Phuoc muốn trang chiếu **không** nhỏ đi (chấp nhận chữ cuối trang chạm phần khuất): đổi quy tắc 2.3 cho riêng trang chiếu, hỏi trước.
- Cần phần khuất ở cạnh khác (trên, hai bên): ngoài phạm vi, ghi `docs/de-xuat.md`.

## 10. Chỗ tôi tự chọn, đổi được

| Chọn | Lý do | Đổi thế nào |
| --- | --- | --- |
| Phần khuất của đầu ra, không của cảnh | Một sự thật của hội trường; cảnh dùng chung cho LED và Zoom | Mục 1, phương án B |
| Toạ độ vùng theo vùng xem chính (co cảnh lại), không cắt | Cảnh cũ và dựng sẵn tự đúng, không phải sửa tay | Chỉ đổi `placement` |
| Nền mặc định tràn, mọi thứ khác không | Nền là thứ duy nhất nên phủ phần khuất | Công tắc từng vùng |
| Nhập bằng mét ở Cài đặt | Phuoc nghĩ theo mét ("cao 3m", "2,5m ở trên") | Lưu tỉ lệ, đổi nhãn là xong |
| Vạch ở xem trước là lớp giao diện, mặc định bật | Giữ quy tắc xem trước = LED cho hình, vẫn nhắc người trực | Menu chuột phải |
