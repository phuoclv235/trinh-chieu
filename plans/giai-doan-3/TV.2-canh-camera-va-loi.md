# TV.2 Cảnh "camera + lời" cho hình gửi Zoom và bản ghi

**Model:** Opus 5.5 · **Nguồn:** lời Phuoc 2026-12-03 "ghép camera FX30 + lời lên Zoom"; 2026-12-10 "hình gửi đi trên Zoom là riêng" · **Phụ thuộc:** TV.1 PR 1; TB.1, TB.3 (Cảnh đầu ra có vùng, đã xong) · **Ước lượng:** PR 1 lõi 1,5 ngày, PR 2 Mac 2 ngày (gộp TV.1 PR 3) · **Chạy:** PR 1 Linux, PR 2 Mac sau khi Phuoc duyệt mẫu TV.0m · **Tệp nguy hiểm:** `Packages/TrinhChieuCore/Sources/CoreModel/Document/OutputLook.swift` (thêm một trường tuỳ chọn, mục 2.2). Không sửa `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`.

Người dự Zoom và bản ghi thấy **hình camera phủ kín, lời bài hát hoặc câu Kinh Thánh ở dải dưới**, trong khi màn LED trong hội trường vẫn chiếu thứ khác (lời toàn màn, Sân khấu Zoom). Người điều khiển không phải làm thêm thao tác nào mỗi lần đổi trang.

## 1. Ba chỗ lõi phải đổi và phương án

### 1.1 Camera hiện theo vùng của bố cục, không cần ghim

Hiện nay vùng `.input(id)` chỉ vẽ khi nguồn đó đang ghim ở `state.layers[.zoom]`, và cảnh gửi đi bỏ hết nguồn (`showsInputs: false`).

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Vùng camera "luôn bật": bố cục có vùng `.input` của một camera thì vùng đó luôn vẽ ở mọi đầu ra dùng bố cục ấy; cảnh gửi đi chỉ bỏ nguồn Zoom (`id.isZoom`), giữ camera** | LED và hình gửi đi độc lập; không thêm lệnh, không đụng `ShowState`; người điều khiển chỉ chọn bố cục gửi đi một lần | Hai cách hiện nguồn (ghim, vùng luôn bật) phải giải thích rõ trên giao diện |
| B. Cho ghim riêng theo từng đầu ra (`pinnedInput` thành bảng theo `OutputTarget`) | Một khái niệm duy nhất | Sửa `ShowState`, `ShowCommand` (tệp nguy hiểm), sổ khôi phục, remote; nhiều việc cho cùng kết quả |
| C. Bật `showsInputs` cho cảnh gửi đi | Một dòng | Camera lên Zoom chỉ khi cũng ghim lên LED; Zoom ghim lên LED thì quay vòng lên Zoom |

**Chọn A.** Ghim vẫn còn cho màn LED và màn nhắc (bấm thẻ camera trong khung Media), không đổi.

Quy tắc đầy đủ:

- Vùng `.input(id)` với `id.isCamera` (kể cả `camera-main`), `visible`, vẽ khi `provider.inputRef(for: id)` trả được tham chiếu; không trả được (máy không có camera) thì bỏ vùng, lớp dưới lộ ra.
- Áp cho cả hai nhánh `outputScene` (bố cục một lớp và `layeredLayers`), cả ba vai `program`, `broadcast`, `stage`, và cảnh xem trước của trình soạn.
- Camera vừa ghim vừa có vùng trong bố cục: vẽ theo vùng, không vẽ hai lần.
- Cảnh gửi đi (`showsInputs == false`): nguồn ghim vẫn bị bỏ như cũ (kể cả camera ghim); chỉ vùng camera của chính bố cục gửi đi được vẽ. Hình gửi Zoom vì thế chỉ có camera khi người dùng chọn bố cục có camera.
- Camera đục: phủ kín khung vẽ thì khỏi vẽ nền bên dưới **chỉ khi** tham chiếu trả được (mất camera thì nền trang lộ ra thay vì đen).

### 1.2 Chữ dàn theo vùng

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Trường tuỳ chọn trên vùng trang chiếu: `textLayout: .band`** | Một bài, một giao diện mẫu; LED chiếu chữ to giữa màn, Zoom nhận cùng chữ ấy ở dải dưới; dùng `AutoFit` sẵn có của bộ dựng chữ | Thêm một trường vào định dạng `looks/<uuid>.json` |
| B. Giao diện mẫu (theme) riêng cho từng đầu ra | Tuỳ biến sâu (phông, màu riêng cho Zoom) | Người dùng phải soạn và giữ đồng bộ hai giao diện mẫu; đổi lớn ở `SceneResolver`; quá tay cho nhu cầu này |
| C. Giữ co cả trang | Không làm gì | Chữ nhỏ không đọc được (README mục 1) |

**Chọn A.** B ghi vào `docs/de-xuat.md` nếu sau này cần phông riêng cho Zoom.

Cách dựng khi vùng trang chiếu có `textLayout == .band`:

- Chỉ lấy phần tử chữ của trang, theo thứ tự; bỏ ảnh, video, mảng màu của trang.
- Mọi khối chữ gộp thành một khối, cách nhau một dòng trống; lời song ngữ (`BilingualLyrics`) giữ hai khối, lời chính trên, lời dịch dưới, chia khung theo tỉ lệ hiện dùng ở trang thường.
- Khung khối chữ = khung của vùng trừ lề trong 4% chiều rộng vùng và 8% chiều cao vùng.
- Kiểu chữ: lấy kiểu đã giải của khối chữ (phông, màu, viền, bóng), ép căn giữa ngang, căn giữa dọc; `autoFit` = co cho vừa khung; cỡ chữ gốc đặt bằng `chiều cao vùng × 0,26` (điểm ảnh của khung vẽ) trước khi co; không cắt bớt dòng (`maxLines` = `nil`).
- Hộp nền: nếu kiểu chữ chưa có hộp (`box`), thêm hộp đen độ đục 55%, bo góc 2% chiều cao vùng, ôm sát chữ. Không có chữ (trang trống, chưa lên trang) thì không vẽ gì, kể cả hộp.
- Chữ động (đồng hồ, đếm ngược) đi qua như chữ thường.

### 1.3 Bố cục dựng sẵn

Thêm **vào cuối** `OutputLook.BuiltIn` (thứ tự cũ không đổi):

| Mã | Tên | Vùng, theo thứ tự vẽ |
| --- | --- | --- |
| `camera-lower-third` | Camera, chữ dải dưới | nền (kín); camera chính (kín, `.fill`); phụ đề (x 0,05, y 0,04, rộng 0,90, cao 0,15); trang chiếu (x 0,05, y 0,68, rộng 0,90, cao 0,27, `.band`) |
| `camera-only` | Chỉ camera | nền (kín); camera chính (kín, `.fill`); phụ đề (`OutputLook.defaultCaptionFrame`) |

Vùng nền nằm dưới để khi chưa có camera thì nền trang hiện thay vì khung đen. Phụ đề đặt trên cùng ở bố cục đầu để không tranh chỗ với dải lời.

## 2. PR 1 (Linux): lõi

### 2.1 `SceneResolver`

- `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver.swift`, `SceneResolver+Layers.swift`: quy tắc mục 1.1 và cách dựng mục 1.2. Lớp chứa vùng camera luôn bật có `kind: .zoom` (cùng tầng với nguồn ghim, để phím bật tắt lớp Zoom và thứ tự lớp T1.25 không đổi nghĩa); `contentID` theo mã thật của camera để đổi camera chính có chuyển cảnh, đổi trang thì không nháy.
- `InputDemand.inputs(in:)` đã đọc mục `.input` trong cảnh nên camera theo vùng tự được tính là "đang cần"; thêm test.
- `ZoomLook`, "Cảnh khi bật Zoom" (PR 276): không đổi; thêm test bật, tắt Zoom không làm mất vùng camera của bố cục gửi đi.

### 2.2 `OutputLook` (tệp nguy hiểm)

```swift
public enum SlideTextLayout: String, Sendable, Hashable, Codable {
    case band                       // "Chữ dàn theo vùng"
}
// LookRegion thêm: public var textLayout: SlideTextLayout?   // nil: co cả trang như cũ. Chỉ có nghĩa với .slide
```

- Mã hoá: chỉ ghi khoá `textLayout` khi khác `nil`; giải mã giá trị lạ thành `nil`. Tệp cũ không đổi một byte khi mở rồi lưu lại. Không tăng số phiên bản định dạng (cùng cách với `bleed`, `displayNames`); bản app cũ mở bố cục mới sẽ co cả trang như trước.
- `docs/dinh-dang-tep.md` mục 10: thêm trường, ghi rõ hành vi của bản cũ.
- Hai bố cục dựng sẵn mục 1.3; `LookComponent.input(.mainCamera)`.
- Kiểm tra hợp lệ của bố cục (`validated` hay tên tương đương đang có): `textLayout` trên vùng không phải `.slide` bị bỏ kèm một dòng sửa.

### 2.3 Khác

- `docs/thuat-ngu.md` (chỉ thêm dòng): "Chữ dàn theo vùng | `SlideTextLayout.band` | Lower third (trên giao diện)".
- `docs/ban-do-ma.md` mục 1: dòng "Hình gửi Zoom không có camera, dải chữ sai cỡ" trỏ tới hai tệp `SceneResolver` và `OutputLook.swift`.
- `.changes/tv2-canh-camera-va-loi.md` (`minor`).

**Test:** ảnh chụp cảnh (quy trình T1.5) cho hai bố cục mới ở ba trạng thái: có camera và có trang, có camera chưa lên trang (không có hộp nền), không có camera (nền trang lộ ra); cảnh `program` ghim Sân khấu Zoom trong khi cảnh `broadcast` có camera và không có mục Zoom nào; camera vừa ghim vừa có vùng chỉ ra một mục; `camera-main` đổi sang camera khác thì `contentID` đổi; `.band` với trang 1 dòng, 4 dòng, 12 dòng, song ngữ, trang chỉ có ảnh, chữ chỉ có khoảng trắng, chữ 10.000 ký tự; khứ hồi JSON của vùng có và không có `textLayout`; JSON có `textLayout: "la"` đọc thành `nil`; tệp bố cục cũ mở rồi lưu giữ nguyên nội dung.

## 3. PR 2 (Mac): giao diện, sau khi Phuoc duyệt mẫu TV.0m

- **Ô Zoom, tab Gửi đi** (`App/TrinhChieu/Live/MonitorBand.swift`): danh sách bố cục thêm "Camera, chữ dải dưới" và "Chỉ camera"; khi máy chưa có camera nào thì hai dòng này mờ kèm chú thích "Chưa có camera. Thêm ở khung Media › Nguồn vào".
- **Trình soạn Cảnh đầu ra** (`App/TrinhChieu/Outputs/OutputLookEditorWindow.swift`), theo mẫu bổ sung của `design/looks.html`: "Thêm vùng › Nguồn vào" có "Camera chính" và từng camera của máy; bảng thuộc tính của vùng Trang chiếu có công tắc "Chữ dàn theo vùng"; bản xem trước trong trình soạn hiện hình camera sống (quy tắc Xem trước = LED).
- **Bản xem trước của hình gửi đi và mọi ô xem trước** phải có camera như đầu ra thật.
- Bài trợ giúp ngắn `App/Resources/Help/camera-va-loi-len-zoom.md`: nối FX30 (USB hoặc HDMI qua card thu, tắt "HDMI Info. Display"), thêm camera, chọn bố cục gửi đi.
- `.changes/tv2-giao-dien-camera.md` (`minor`).

### Danh sách thử tay trên Mac

1. Thêm FX30, đánh dấu Camera chính. Ô Zoom › Gửi đi chọn "Camera, chữ dải dưới": bản xem trước gửi đi là hình camera.
2. Lên một trang bài hát 4 dòng: LED chiếu chữ to như thường; hình gửi đi có 4 dòng ấy ở dải dưới, đọc được ở cửa sổ Zoom cỡ nhỏ trên máy khác.
3. Xoá chữ (F2 hoặc phím đang gán): dải dưới và hộp nền mất cùng lúc, camera còn nguyên.
4. Lên câu Kinh Thánh dài: chữ tự co, không tràn khỏi dải.
5. Bật Sân khấu Zoom lên LED: LED có khung người dự; hình gửi đi vẫn là camera, không có khung Zoom nào.
6. Rút camera: sau 5 giây hình gửi đi còn nền trang và dải chữ; cắm lại thì camera tự về.
7. Bài song ngữ: dải dưới có hai khối, lời chính trên.
8. Trong trình soạn Cảnh đầu ra, tạo bố cục riêng có camera nhỏ ở góc phải và chữ toàn màn; dùng cho màn LED: camera hiện ở góc mà không cần ghim.
9. Chọn "Chỉ camera" rồi bật phiên dịch: phụ đề hiện trên hình camera.

## 4. Không làm trong task này

Giao diện mẫu riêng cho từng đầu ra; tự đổi bố cục gửi đi theo loại mục (bài hát, bài giảng), việc này làm được bằng Hành động của mục (TD.9) sau khi có lệnh đổi bố cục cho vai `broadcast`, ghi vào `docs/de-xuat.md`; hiệu ứng vào ra riêng cho dải chữ; nhiều camera chuyển qua lại bằng nút (bàn trộn hình).
