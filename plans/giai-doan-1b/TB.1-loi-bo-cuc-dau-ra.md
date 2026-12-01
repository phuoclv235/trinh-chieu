# TB.1 Lõi bố cục đầu ra (Cảnh đầu ra có vùng)

**Trạng thái đặc tả:** Phuoc chọn phương án A ngày 2026-12-01 (`README.md` mục 10), task được phép code theo thứ tự ở bảng Trạng thái.

**Màn LED thật:** 4K (3840×2160), 16:9. Trang soạn ở 1920×1080 co đúng hệ số 2 vào vùng toàn màn, chữ phải dựng lại ở cỡ điểm ảnh đích (không phóng ảnh chữ 1080p).

**Model:** Opus 5.5 · **Phụ thuộc:** TP.1 PR 1 đã merge (để không cùng lúc đụng `Package.swift`); **làm trước TP.1 PR 2 và TZ.3 PR 1**; không chạy song song với task nào sửa `ShowCommand.swift`, `ShowState.swift` · **Ước lượng:** 5 ngày · **Chạy:** Linux (lõi), một phần nhỏ trên Mac (nối ứng dụng)

## Mục tiêu

Mỗi đầu ra có một **Cảnh đầu ra** (`OutputLook`) quy định từng thành phần nằm ở đâu, lớn bao nhiêu, trên dưới thế nào. Task này làm phần lõi và bốn bố cục dựng sẵn, đổi được bằng lệnh và từ một menu đơn giản. Trình soạn kéo thả là TB.2.

`RenderEngine` và `RenderScene.swift` **không đổi**: `SceneResolver` tính toạ độ mọi mục theo vùng.

## Thuật ngữ (sửa `docs/thuat-ngu.md`)

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Bộ thiết lập thành phần nào hiện ở đâu trên một đầu ra (sửa định nghĩa dòng đã có) | Cảnh đầu ra | `OutputLook` | Look, scene, layout |
| Một ô trong Cảnh đầu ra dành cho một thành phần | Vùng | `LookRegion` | Source, khung |
| Thứ được đặt vào một vùng (Trang chiếu, Nền, Phụ đề, Nguồn vào) | Thành phần | `LookComponent` | Nguồn (dễ lẫn Nguồn vào) |

## Mô hình (`CoreModel/Document/OutputLook.swift`, định dạng tệp)

```swift
public enum LookComponent: Sendable, Hashable, Codable {
    case background            // nền của trang đang chiếu (màu, ảnh, video)
    case slide                 // chữ và phần tử của trang đang chiếu
    case captions              // phụ đề (TP.1 PR 2 dùng)
    case input(InputSourceID)  // nguồn vào trực tiếp (TZ.3 dùng). Nếu `InputSourceID` chưa có, khai báo ở đây theo TZ.3
}

public struct LookRegion: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var component: LookComponent
    public var frame: UnitRect      // 0...1 theo khung vẽ của Cảnh đầu ra
    public var visible: Bool        // mặc định true
    public var locked: Bool         // chỉ có nghĩa với trình soạn
    public var fit: ContentFit      // slide: .fit mặc định; background, input: .fill mặc định
    public var opacity: Double      // 0...1, mặc định 1. Bản này chỉ lưu, chưa vẽ (đề xuất 14 về độ mờ)
}

public struct OutputLook: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int   // 1
    public var id: UUID
    public var name: String
    public var canvasSize: PixelSize     // điểm ảnh thật của đầu ra, ví dụ 1920x1080, 3840x2160 (màn LED của hội trường) hay 3840x1152
    public var regions: [LookRegion]     // thứ tự mảng là thứ tự vẽ, dưới lên trên
    public var builtIn: Bool             // bố cục dựng sẵn: không sửa, không xoá, chỉ nhân bản
}
```

- `UnitRect` dùng chung với TZ.3 (ai tới trước thì thêm vào `Primitives/`).
- Lưu `looks/<uuid>.json` trong thư viện; bố cục dựng sẵn nằm trong mã (`OutputLook.builtIns(canvas:)`), không ghi ra đĩa. Thêm mục "10. Cảnh đầu ra" vào `docs/dinh-dang-tep.md` (mục 9 đã dành cho `glossary.json` của TP.1 PR 1), thêm `looks/` vào sơ đồ thư mục và vào gói mang đi. Tệp mới nên không cần migration; đăng ký `schemaVersion` với `DocumentMigration` theo cách các tệp khác đang làm.
- `LibraryStore`: đọc, ghi, xoá (vào thùng rác), theo dõi thay đổi cho `looks/` như `themes/`. `ShowContentProvider` thêm `look(_ id: UUID) -> OutputLook?`.
- Ràng buộc khi nạp: mỗi `component` xuất hiện tối đa một lần trong một bố cục (trừ `input` với mã khác nhau); `frame` kẹp trong 0...1, rộng và cao tối thiểu 0,02. Vi phạm: sửa khi đọc và ghi log, không từ chối tệp.

### Bốn bố cục dựng sẵn (mã cố định, sinh theo `canvas`)

| Tên | Vùng |
| --- | --- |
| Toàn màn | `background` và `slide` phủ kín; `captions` dải dưới (x 5%, rộng 90%, cao 18%, đáy cách mép 5%); `input` phủ kín, nằm giữa `background` và `slide` |
| Nguồn bên trái, chữ bên phải | `background` phủ kín; `input` chiếm 62% bên trái có lề 3%; `slide` cột phải 32%; `captions` dải dưới của vùng nguồn |
| Nguồn toàn màn, chữ dải dưới | `input` phủ kín; `slide` dải dưới cao 28%; `captions` ngay trên dải chữ |
| Chữ toàn màn, phụ đề dải dưới | `background` phủ kín; `slide` phần trên 78%; `captions` phần dưới 18% (phụ đề không bao giờ đè chữ bài) |

"Toàn màn" phải cho ra cảnh **giống hệt từng byte** với cảnh hiện nay khi không có phụ đề và nguồn (tiêu chí 1).

## Trạng thái và lệnh (tệp nguy hiểm)

```swift
// ShowCommand
case setLook(OutputTarget, lookID: UUID)

// ShowState
public var looks: [OutputTarget: UUID]   // thiếu khoá = bố cục "Toàn màn"
```

- `OutputTarget` (`program`, `broadcast`, `stage`): tên chung cho "đầu ra đích" trong `CoreModel`. TP.1 PR 2 dùng kiểu này thay cho `CaptionTarget` (sửa `TP.1-loi-phu-de.md` trong PR của task này cho khớp). `stage` chưa dùng bố cục ở bản này (`StageLayout` giữ nguyên); lệnh `setLook(.stage, ...)` trả `.ignored(.notLiveable)`.
- `lookID` không tồn tại: `.ignored(.notFound)`. Áp bố cục khi đang Đóng băng: trạng thái đổi, đầu ra giữ hình cho tới khi bỏ Đóng băng (hành vi sẵn có).
- `ServiceLog` ghi sự kiện đổi bố cục (mã bố cục và tên).
- Lựa chọn bố cục của từng đầu ra lưu trong `AppSettings` và nạp lại khi mở ứng dụng.

## `SceneResolver`

1. Khung vẽ của cảnh là `look.canvasSize` (trước đây là `theme.canvasSize`).
2. **Phép biến đổi vùng:** với vùng có khung `R` (điểm ảnh) và nội dung soạn trên khung `C` (của mẫu trình bày): hệ số `k = min(R.width / C.width, R.height / C.height)` cho `.fit` (hoặc `max` cho `.fill`), dời để căn giữa trong `R`. Áp cho mọi `RenderItem` của lớp trang: `frame` nhân `k` rồi dời; `TextBlock`: cỡ chữ, giãn chữ, độ dày viền, độ lệch và độ nhoè bóng, lề nền chữ đều nhân `k`. Viết thành một hàm thuần `RenderItem.transformed(scale:offset:)` có test riêng. Với `.fill`, phần tràn khỏi `R` chấp nhận tràn (hợp đồng chưa có cắt theo vùng): vì vậy `slide` mặc định `.fit`, và trình soạn (TB.2) không cho chọn `.fill` cho `slide`.
3. Lớp nền: mục nền nhận khung của vùng `background`; `ContentFit` theo quy tắc hiện có (media đơn thì `.fit`).
4. Thứ tự lớp trong cảnh theo thứ tự `regions`. Mỗi vùng thành một `RenderLayer` với `kind` tương ứng (`background`, `slide`, `message` cho phụ đề; vùng `input` dùng `kind: .overlay` khi nằm trên `background`). `contentID` của lớp trang và lớp nền **băm thêm mã bố cục**, để đổi bố cục thì hoà tan theo `theme.transition`, còn đổi trang trong cùng bố cục giữ nguyên cách chuyển cảnh hiện nay.
5. Vùng `visible == false` hoặc thành phần không có nội dung: không sinh lớp.
6. Hai hàm nối đã ghi ở TP.1 và TZ.3: `captionFrame(for:canvas:)` và `inputFrame(for:canvas:)` đọc vùng tương ứng của bố cục đang áp; bố cục không có vùng đó thì trả giá trị mặc định của hai đặc tả kia.
7. `ScenePublication.broadcast` (nếu đã có từ TP.1 PR 2 hoặc TZ.3) dựng bằng bố cục của `.broadcast`; chưa có trường này thì bỏ qua bước này và ghi chú trong PR.
8. Ô xem trước trên màn điều khiển: `publishToPreview` dùng cùng bố cục, nên người trực thấy đúng thứ sẽ lên màn.

## `App` (phần nhỏ, Mac)

- `LibraryContentProvider` trả `look(_:)`. `AppEnvironment` gửi `setLook` theo `AppSettings` lúc khởi động.
- Cài đặt, Đầu ra: mỗi đầu ra thêm một menu "Cảnh đầu ra" liệt kê bốn bố cục dựng sẵn (và bố cục tự tạo nếu có tệp), kèm ô nhập "Khung vẽ" rộng × cao điểm ảnh (mặc định theo màn đang gắn). Đây là điều khiển tạm, không cần mẫu mới: dùng đúng kiểu menu và ô số đã có trong `design/settings-outputs.html`. Trình soạn đầy đủ là TB.2.
- Bảng lệnh ⌘K: lệnh "Đổi cảnh đầu ra: <tên>" cho từng bố cục.

## Tiêu chí nghiệm thu

1. Với bố cục "Toàn màn" và khung vẽ bằng khung của mẫu: mọi test ảnh chụp cảnh hiện có của `SceneResolver` (T1.5) xanh mà **không sửa ảnh chụp**; `ScenePublication.program` giống hệt trước.
2. `RenderItem.transformed`: ít nhất 20 test (co, dời, chữ, viền, bóng; làm tròn điểm ảnh ổn định; `k = 1` là đồng nhất).
3. Bốn bố cục dựng sẵn có test ảnh chụp cảnh ở ba khung vẽ: 1920×1080, 3840×2160 (màn LED thật) và 3840×1152 (dải LED dài); không vùng nào ra ngoài khung; vùng `captions` không giao vùng `slide` ở bố cục thứ tư.
4. Đổi bố cục khi đang chiếu: `contentID` của lớp trang đổi (có hoà tan); đổi trang trong cùng bố cục: hành vi chuyển cảnh như cũ (test).
5. Đọc, ghi `looks/<uuid>.json` khứ hồi; tệp sai ràng buộc được sửa khi đọc; gói mang đi chứa `looks/`.
6. `ShowCommand.setLook` mã hoá ổn định; JSON các lệnh cũ không đổi một byte.
7. `SceneResolverPerformanceTests` không chậm đi quá 15%.
8. `scripts/check.sh --quick` xanh, test lặp 3 lần.

## Danh sách thử tay trên Mac

1. Mở ứng dụng sau khi nâng cấp: hình chiếu không đổi so với trước. 2. Cài đặt, Đầu ra, chọn "Chữ toàn màn, phụ đề dải dưới": chữ bài hát co vào phần trên, hoà tan mượt. 3. Bấm `→` vài trang: chuyển cảnh như cũ. 4. Đặt khung vẽ 3840×1152 trên một màn thử: hình không méo, chữ nằm giữa. 5. ⌘K, "Đổi cảnh đầu ra: Toàn màn". 6. Thoát và mở lại: bố cục đã chọn còn nguyên. 7. Bật Đóng băng rồi đổi bố cục: đầu ra đứng yên, xem trước đổi.

## Không làm

Trình soạn kéo thả, cắt theo vùng, xoay, độ mờ của vùng, bố cục cho màn hình nhắc, vùng cho camera, đồng hồ, logo (thêm `LookComponent` mới khi các thành phần đó có).
