# TB.2a Lõi soạn Cảnh đầu ra

**Model:** Opus 5.5 · **Phụ thuộc:** TB.1 (đã merge) · **Ước lượng:** 2,5 ngày · **Chạy:** Linux · **Chia PR:** một PR

**Vì sao tách khỏi TB.2:** TB.2 (trình soạn kéo thả trong cửa sổ riêng) cần Mac và cần Phuoc duyệt mẫu `design/looks.html`. Mọi phép tính của trình soạn (dời, đổi cỡ, hút, căn, thứ tự, nhân bản, kiểm tra bố cục) là Swift thuần, kiểm được trên Linux. Làm trước thì TB.2 phần Mac chỉ còn vẽ và nối sự kiện.

## Mục tiêu

Thêm vào `CoreModel/Editing/` các thao tác soạn `OutputLook` và bộ kiểm tra bố cục, đúng theo hành vi của mẫu `design/looks.html`. Không giao diện, không đổi định dạng tệp, không đổi `ShowCommand`, không đụng tệp nguy hiểm (`OutputLook.swift` nằm trong `Document/`: **không sửa tệp đó**, mọi thứ mới là extension ở tệp mới).

## Tệp mới `CoreModel/Editing/LookEditing.swift`

Toạ độ: trình soạn làm việc bằng **điểm ảnh của khung vẽ** (`PixelRect` trên `look.canvasSize`); mô hình lưu `UnitRect`. Hai hàm đổi qua lại phải khứ hồi: đổi ra điểm ảnh, làm tròn về điểm ảnh nguyên, đổi lại, rồi đổi ra lần nữa cho đúng cùng số nguyên.

```swift
extension OutputLook {
    public func pixelFrame(of regionID: UUID) -> PixelRect?
    public mutating func setPixelFrame(_ frame: PixelRect, of regionID: UUID)   // làm tròn, kẹp trong khung vẽ, cỡ tối thiểu 2% mỗi chiều
    public mutating func setVisible(_ visible: Bool, of regionID: UUID)
    public mutating func setLocked(_ locked: Bool, of regionID: UUID)
    public mutating func setFit(_ fit: ContentFit, of regionID: UUID)
    public mutating func bringForward(_ regionID: UUID)
    public mutating func sendBackward(_ regionID: UUID)
    public mutating func move(regionAt source: Int, to destination: Int)      // kéo thả trong danh sách thành phần
    public mutating func addRegion(_ component: LookComponent) -> UUID?       // nil khi thành phần đã có vùng; khung mặc định theo thành phần
    public mutating func removeRegion(_ regionID: UUID)
    public mutating func setCanvasSize(_ size: PixelSize)                      // vùng giữ nguyên tỉ lệ (UnitRect không đổi)
    public func duplicated(name: String, id: UUID = UUID()) -> OutputLook      // builtIn = false, mã vùng mới
    public mutating func align(_ regionID: UUID, to edge: LookAlignment, safeInset: Double = LookEditing.safeInset)
    public mutating func nudge(_ regionID: UUID, dx: Double, dy: Double)       // phím mũi tên: 1 điểm ảnh, giữ ⇧ là 10
}

public enum LookAlignment: String, Sendable, CaseIterable {
    case left, centerX, right, top, centerY, bottom, fill   // "fill": phủ kín khung vẽ
}

public enum LookEditing {
    public static let safeInset = 0.03          // vùng an toàn của mẫu: 3% mỗi cạnh
    public static let snapFraction = 0.01       // ngưỡng hút: 1% cạnh dài của khung vẽ
    public static func snapMove(_ rect: PixelRect, in look: OutputLook, moving regionID: UUID) -> (rect: PixelRect, guides: [CanvasGuide])
    public static func snapResize(_ rect: PixelRect, handle: ResizeHandle, in look: OutputLook, moving regionID: UUID) -> (rect: PixelRect, guides: [CanvasGuide])
    public static func check(_ look: OutputLook) -> [LookIssue]
}
```

Quy tắc:

1. Vùng `locked` không đổi khung bởi `setPixelFrame`, `align`, `nudge` (trả về không đổi gì); vẫn đổi được `visible`, thứ tự và `locked`.
2. Bố cục `builtIn` không sửa được: mọi hàm `mutating` ở trên không đổi gì khi `builtIn == true` (trình soạn buộc nhân bản trước). Có test cho từng hàm.
3. Hút: dùng lại `CanvasSnapping.snapMove` và `snapResize` đã có với `threshold = snapFraction × max(rộng, cao)` của khung vẽ, `others` là khung của các vùng **đang hiện** khác. `CanvasSnapping` hiện dùng vùng an toàn cố định 5%: thêm tham số `safeInset: Double = CanvasSnapping.safeInset` vào `snapMove`, `snapResize` (và hàm `targets` nội bộ), mặc định giữ nguyên để trình soạn trang T1.9 không đổi hành vi (test T1.9 phải xanh nguyên vẹn); `LookEditing` truyền 0,03.
4. Đổi cỡ dùng `CanvasSnapping.resized` đã có; `minSize` là 2% cạnh tương ứng của khung vẽ.
5. `addRegion` khung mặc định: `background` và `slide` phủ kín; `captions` là dải dưới theo `OutputLook.captionFrame` mặc định; `input` là nửa trái. Vùng mới nằm trên cùng, trừ `background` luôn chèn dưới cùng.
6. Sau mọi thao tác, `repaired().fixes` của bố cục phải rỗng (bất biến; có test tính chất 500 chuỗi thao tác ngẫu nhiên có hạt giống cố định).

## Kiểm tra bố cục

```swift
public struct LookIssue: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case captionsOverSlide, outsideSafeArea, hiddenSlide, noSlide, coveredRegion }
    public enum Severity: String, Sendable { case warning, note }
    public var id: String               // ổn định: kind + mã vùng
    public var kind: Kind
    public var severity: Severity
    public var regionIDs: [UUID]
    public var share: Double?           // 0...1, cho captionsOverSlide và coveredRegion
}
```

- `captionsOverSlide` (cảnh báo): vùng `captions` đang hiện giao vùng `slide` đang hiện; `share` là phần diện tích vùng phụ đề nằm trên vùng trang chiếu. Đây là ước lượng theo vùng (lõi không biết chữ nằm ở đâu trong trang); trình soạn trên Mac có thể thay bằng số đo theo chữ thật sau.
- `outsideSafeArea` (ghi chú): vùng đang hiện, không phải `background`, có mép ra ngoài vùng an toàn 3%. Một vùng phủ kín khung vẽ (ví dụ `slide` toàn màn, `input` toàn màn) **không** bị báo.
- `noSlide` (cảnh báo): bố cục không có vùng `slide`. `hiddenSlide` (ghi chú): có nhưng đang ẩn.
- `coveredRegion` (cảnh báo): một vùng đang hiện bị vùng khác nằm trên che từ 95% diện tích trở lên (trừ `background`).
- Thứ tự kết quả ổn định: cảnh báo trước, ghi chú sau, trong mỗi nhóm theo thứ tự `Kind` khai báo.
- Chữ hiển thị của từng mục **không** nằm trong lõi (giao diện TB.2 tự viết theo mẫu).

## Tiêu chí nghiệm thu

1. Ít nhất 45 test trong `CoreModelTests/LookEditingTests.swift`: mọi hàm ở trên, cả ba quy tắc khoá, bốn bố cục dựng sẵn qua `check` (bố cục "Chữ toàn màn, phụ đề dải dưới" không có `captionsOverSlide`), khứ hồi toạ độ ở ba khung vẽ 1920×1080, 3840×2160, 3840×1152.
2. Tính chất ở quy tắc 6; và: `duplicated` của bố cục dựng sẵn rồi lưu, đọc lại qua `JSONEncoder`/`JSONDecoder` cho đúng bản đã lưu.
3. Hút: ở khung vẽ 3840×2160, kéo một vùng tới cách mép vùng khác 30 điểm ảnh thì hút (ngưỡng 38,4), cách 45 thì không; giữ `safeInset` mặc định thì các test `CanvasEditingTests` hiện có không đổi một dòng.
4. `OutputLook.swift`, `ShowCommand.swift`, `ShowState.swift`, `RenderScene.swift` không có trong diff.
5. `scripts/check.sh --quick` xanh; tệp `.changes/` (`minor`); thêm `LookEditing` vào `docs/kien-truc.md` mục "Bản đồ module"; cập nhật dòng TB.2a ở bảng Trạng thái.

## Điểm phải dừng và hỏi

- Thêm tham số `safeInset` làm đổi kết quả của bất kỳ test T1.9 nào.
- Cần sửa `OutputLook.swift` để làm được một hàm ở trên.
