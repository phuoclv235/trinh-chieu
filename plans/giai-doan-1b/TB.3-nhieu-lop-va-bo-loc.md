# TB.3 Cảnh đầu ra nhiều lớp và bộ lọc cho từng lớp

**Model:** Opus 5.5 · **Phụ thuộc:** TB.1, TB.2a (đã merge); chạy sau T1.15 PR 1 (cùng đụng `SceneResolver`) · **Ước lượng:** 5 ngày lõi, 4 ngày dựng hình và giao diện · **Chạy:** PR 1 và PR 2 Linux, PR 3 Mac (cùng đợt với TB.2) · **Chia PR:** ba PR

Lời Phuoc (2026-12-01), khi duyệt mẫu `design/looks.html`: "duyệt look, cho phép thêm nhiều layer và thêm filter cho layer...".

Cách hiểu: như OBS, một Cảnh đầu ra không chỉ có bốn vai cố định (Nền, Trang chiếu, Phụ đề, Nguồn vào) mà **thêm được bao nhiêu lớp tuỳ ý** (ảnh, logo, mảng màu, nhiều nguồn vào), xếp thứ tự trên dưới tự do, và mỗi lớp có **bộ lọc** riêng (cắt, chỉnh màu, làm mờ, bo góc). Học chức năng, không chép giao diện hay tên gọi của OBS.

PR 1 sửa `CoreModel/Document/OutputLook.swift`; PR 2 sửa `RenderScene.swift`. Cả hai là tệp nguy hiểm: không chạy song song với task khác đụng cùng tệp.

## 1. Quyết định thiết kế

| Câu hỏi | Chọn | Ưu | Khuyết |
| --- | --- | --- | --- |
| Lớp mới gồm những loại nào | **Ảnh** (logo, khung trang trí, ảnh PNG có nền trong suốt), **Mảng màu** (tấm nền sau chữ), và **nhiều Nguồn vào** trong cùng một bố cục. Một loại thêm được nhiều lần | Phủ các nhu cầu thật: logo Hội Thánh, tấm nền cho phụ đề, hai cửa sổ Zoom cạnh nhau | Video làm lớp riêng, đồng hồ và chữ tĩnh chưa có: đồng hồ và chữ động đến ở TD.5, video lớp riêng cùng giai đoạn 3 |
| Vai nào vẫn chỉ có một | Trang chiếu, Phụ đề, Nền theo trang | Chữ phải biết co vào đúng một vùng; hai vùng chữ làm ngân sách dòng mơ hồ | Không chiếu cùng một trang ở hai chỗ trong một đầu ra |
| Bộ lọc gồm gì | **Cắt** (bốn cạnh), **Chỉnh màu** (sáng, tương phản, bão hoà), **Làm mờ**, **Bo góc**, **Lật ngang**, cộng **Độ mờ** đã có | Mỗi cái là vài dòng shader, gần như không tốn GPU trừ làm mờ; gộp luôn ĐC11 (chỉnh hình từng nguồn) | Chưa có khoá màu, bảng màu LUT, làm nét, mặt nạ bằng ảnh |
| Bộ lọc không làm ở bản này | Khoá màu (phông xanh): cùng camera ở giai đoạn 3. LUT, làm nét, cuộn chữ, mặt nạ ảnh: chưa có nhu cầu | Giữ danh sách ngắn, đúng nguyên tắc "không thành kho hiệu ứng" | |
| Bộ lọc áp cho lớp nào | Mọi lớp. Riêng **Làm mờ** và **Lật ngang** không áp cho Trang chiếu và Phụ đề | Chữ lên màn không bao giờ bị nhoè hay ngược vì lỡ tay | |
| Giới hạn | Tối đa 16 lớp một bố cục; tối đa 2 lớp đang làm mờ | Giữ ngân sách GPU dưới 3 ms mỗi khung ở 4K khi Zoom chạy | Vượt thì trình soạn báo, không cho thêm |
| Thứ tự lớp | Tự do theo danh sách, kể cả đặt ảnh giữa Nền và Trang chiếu | Đúng cách người dùng nghĩ | Bộ trộn phải bỏ quy tắc "mỗi loại lớp một khe" (mục 3) |

Các giới hạn và danh sách bộ lọc là giả định của tôi, ghi ở `plans/CHECKLIST.md` mục 6; đổi được mà không đổi định dạng tệp (thêm trường tuỳ chọn).

## 2. PR 1 (Linux): mô hình và thao tác soạn

### 2.1 `OutputLook.swift` (tệp nguy hiểm)

```swift
public enum LookComponent {
    case background, slide, captions
    case input(InputSourceID)
    case foreground                     // mới: nơi Lớp phủ của chế độ Trực tiếp hiện ra (T1.17). Chỉ có một, như slide
    case image(MediaID)                 // mới. JSON: {"type":"image","media":"<mã>"}
    case color(RGBA)                    // mới. JSON: {"type":"color","color":"#RRGGBBAA"}
}

public struct LookFilters: Sendable, Hashable, Codable {
    public var crop: UnitInsets         // phần cắt bỏ ở mỗi cạnh của nội dung, 0...0,45; mặc định 0
    public var brightness: Double       // -1...1, mặc định 0
    public var contrast: Double         // 0...2, mặc định 1
    public var saturation: Double       // 0...2, mặc định 1 (0 là đen trắng)
    public var blurRadius: Double       // 0...40, tính theo điểm ảnh ở khung vẽ cao 1080; mặc định 0
    public var cornerRadius: Double     // 0...0,5, tỉ lệ theo cạnh ngắn của vùng; mặc định 0
    public var flipHorizontal: Bool     // mặc định false
    public static let none: LookFilters
    public var isNone: Bool { get }
    public func clamped() -> LookFilters
}

public struct LookRegion {
    // thêm:
    public var name: String?            // tên người dùng đặt ("Logo góc phải"); nil thì giao diện dùng tên theo loại
    public var filters: LookFilters     // JSON bỏ khoá khi `isNone`; thiếu khoá thì là `.none`
}
```

- Mọi trường mới là tuỳ chọn khi giải mã: tệp `looks/*.json` cũ đọc được nguyên vẹn, ghi lại không sinh khoá mới khi không dùng. Có test khứ hồi trên tệp mẫu của TB.1.
- Tệp có lớp `image` hoặc `color` không đọc được bằng bản dựng cũ: ghi rõ ở `docs/dinh-dang-tep.md` mục 10. Làm đúng quy ước của `DocumentMigration` cho thay đổi cộng thêm (nếu quy ước đòi tăng `schemaVersion` thì tăng và thêm bước chuyển đổi không đổi nội dung, giữ `.bak`).
- `region(for:)`, `captionFrame`, `inputFrame`: giữ hành vi (lấy vùng đầu tiên khớp). Thêm `regions(for:)` trả mọi vùng khớp cho nguồn vào xuất hiện nhiều lần.
- Bốn bố cục dựng sẵn không đổi. Bố cục không có vùng `foreground` thì lớp phủ phủ kín khung vẽ, kiểu vừa khung (T1.17).
- Vùng `foreground` mặc định phủ kín, nằm trên vùng Trang chiếu và dưới vùng Phụ đề; làm mờ và lật áp được.

### 2.2 `LookEditing.swift` (mở rộng)

```swift
extension OutputLook {
    /// Thêm lớp. Ảnh, mảng màu, nguồn vào: thêm được nhiều lần. Trang chiếu, phụ đề, nền: nil khi đã có.
    /// nil khi đã đủ `LookEditing.maximumRegions` (16).
    public mutating func addRegion(_ component: LookComponent) -> UUID?
    public mutating func duplicateRegion(_ regionID: UUID) -> UUID?      // lệch 2% sang phải dưới; nil với vai chỉ có một
    public mutating func rename(_ regionID: UUID, to name: String?)
    public mutating func setFilters(_ filters: LookFilters, of regionID: UUID)   // kẹp giá trị; bỏ làm mờ, lật với trang chiếu và phụ đề
    public mutating func resetFilters(of regionID: UUID)
    public mutating func setOpacity(_ opacity: Double, of regionID: UUID)        // nếu chưa có
}
```

- Khung mặc định: ảnh là ô 20% ở góc trên phải trong vùng an toàn, giữ tỉ lệ ảnh nếu biết; mảng màu là dải dưới cùng 20%, màu đen 60%.
- `LookIssue` thêm ba loại: `tooManyBlurs` (hơn 2 lớp đang làm mờ, mức cảnh báo), `missingMedia` (ảnh của lớp không còn trong thư viện, cảnh báo), `invisibleLayer` (độ mờ 0 hoặc cắt hết, ghi chú). `coveredRegion` tính cả lớp ảnh và mảng màu đục (độ mờ 1, không bo góc) là lớp che.
- Test cho từng hàm, cho giới hạn 16 lớp và 2 lớp mờ, và cho việc kẹp giá trị.

### Tiêu chí PR 1

`scripts/check.sh --quick` xanh; ảnh chụp cảnh hiện có không đổi (chưa đụng `SceneResolver`); `docs/thuat-ngu.md` thêm "Lớp" (đã có thì dùng lại), "Bộ lọc | `LookFilters` | Filter, hiệu ứng"; cập nhật `plans/CHECKLIST.md`.

## 3. PR 2 (Linux): hợp đồng dựng hình và `SceneResolver`

### 3.1 `RenderScene.swift` (tệp nguy hiểm)

Bộ trộn hiện giữ "mỗi `LayerKind` một khe" (T1.6), nên không vẽ được hai lớp cùng loại hay một ảnh nằm giữa Nền và Trang chiếu. Sửa hợp đồng theo cách cộng thêm:

```swift
public struct RenderLayer {
    public var kind: LayerKind
    public var contentID: UUID
    public var items: [RenderItem]
    /// Mã khe của lớp. nil: khe theo `kind` như trước. Khác nil: khe riêng (mã vùng của Cảnh đầu ra), để một
    /// cảnh có nhiều lớp cùng `kind` và mỗi lớp tự hoà tan khi nội dung đổi.
    public var key: UUID?
    /// Bộ lọc áp lên cả lớp sau khi vẽ các mục của nó. nil: không lọc.
    public var effects: LayerEffects?
}

public struct LayerEffects: Sendable, Equatable, Codable {
    public var opacity: Double              // 0...1
    public var colorMatrix: ColorAdjust?    // brightness, contrast, saturation
    public var blurRadius: Double           // điểm ảnh của khung vẽ thật (đã nhân tỉ lệ)
    public var cornerRadius: Double         // điểm ảnh
    public var clip: PixelRect?             // vùng của lớp, dùng cho bo góc và để giới hạn vùng làm mờ
}
```

- Hai trường mới bỏ khỏi JSON khi `nil`: mọi ảnh chụp cảnh hiện có **không đổi một byte**, và bản giải mã cũ vẫn đọc được cảnh không dùng tính năng mới.
- Thứ tự vẽ là thứ tự của `layers` trong cảnh (đã đúng như vậy).
- Cắt và lật **không** nằm trong `LayerEffects`: `SceneResolver` tính thẳng vào khung và vùng nguồn của mục. Nếu `RenderItem` chưa có cách diễn đạt "vùng nguồn" cho ảnh, video, nguồn vào thì thêm một trường tuỳ chọn `source: UnitRect?` vào ba case đó theo cùng cách cộng thêm (bỏ khỏi JSON khi là toàn khung); lật ngang là `source` có bề rộng âm. Nếu cách này đụng nhiều chỗ so khớp `case` hiện có đến mức phải sửa trên 15 chỗ thì dừng và hỏi, nêu phương án thay.
- Ghi thay đổi vào `docs/kien-truc.md` mục 5 (hợp đồng `RenderScene`).

### 3.2 `SceneResolver`

- Lớp `image`: `RenderLayer(kind: .overlay, key: vùng.id, contentID: băm(vùng.id, mã ảnh), items: [.image])`. Ảnh mất: bỏ lớp, không vẽ ô trống (nguyên tắc không bao giờ hiện lỗi lên đầu ra).
- Lớp `color`: tương tự với `.color`.
- Nguồn vào thứ hai trở đi: mỗi vùng một lớp `kind: .overlay` có `key`. Nguồn vào đang ghim làm nền (TZ.3) giữ nguyên đường cũ.
- Nền, Trang chiếu, Phụ đề: giữ `key == nil` **khi vùng không có bộ lọc và bố cục không có lớp thêm**, để mọi cảnh hiện có không đổi. Có bộ lọc thì gắn `effects`.
- `contentID` của lớp có bộ lọc không đổi khi chỉ thông số bộ lọc đổi (kéo thanh trượt không được gây hoà tan lại); thông số đổi tức thì ở khung kế.
- Bố cục có vùng `input` mà nguồn chưa bật: bỏ lớp, như hiện nay.
- Đổi Cảnh đầu ra khi đang chiếu: lớp có cùng `key` ở hai bố cục thì trượt thông số, lớp khác `key` thì hoà tan theo thời lượng của mẫu.
- Test: ảnh chụp cảnh mới cho ba bố cục mẫu (logo góc phải trên nền video; tấm nền mờ sau phụ đề; hai nguồn vào cạnh nhau có bo góc); mọi ảnh chụp cũ không đổi; test hiệu năng `SceneResolverPerformanceTests` thêm ca 16 lớp, ngưỡng theo cách TP.3a đã tách Linux và macOS.

### Tiêu chí PR 2

`scripts/check.sh --quick` xanh; không ảnh chụp cảnh cũ nào đổi; thay đổi hợp đồng ghi trong `docs/kien-truc.md`; cập nhật `plans/CHECKLIST.md`.

## 4. PR 3 (Mac): bộ trộn và giao diện

Làm trong cùng đợt Mac với TB.2, **sau** TB.2 PR 1 (trình soạn cơ bản theo mẫu đã duyệt).

### 4.1 `RenderEngine`

- `LayerCompositor`: khe theo `key ?? kind` thay cho chỉ `kind`. Khe có `key` biến mất khỏi cảnh thì hoà tan ra rồi giải phóng.
- `Compose.metal`: thêm ma trận màu, bo góc (khoảng cách tới hình chữ nhật bo, khử răng cưa 1 điểm ảnh), và vùng nguồn. Làm mờ: hai lượt Gauss tách trục trên texture thu nhỏ một phần tư, dùng lại các texture trung gian sẵn có; lớp không mờ không đi qua đường này.
- Đo trên M1 Pro ở đầu ra 4K, có Zoom và Chrome: bố cục 8 lớp có 2 lớp mờ; GPU mỗi khung và khung rớt theo tiêu chí hai mức. Ghi số vào `docs/ket-qua-ban-thu-metal.md`. Không đạt thì hạ giới hạn (số lớp mờ, bán kính) rồi báo, không bỏ tiêu chí.

### 4.2 Giao diện

Phần này mở rộng mẫu đã duyệt: cập nhật `design/looks.html` (nút "Thêm lớp" có ba loại, mục "Bộ lọc" trong cột thuộc tính, tên lớp sửa được, nhân bản lớp) trong PR mẫu riêng chạy trên Linux và **chờ Phuoc xem** trước khi code phần giao diện này. Phần bộ trộn (4.1) không phải chờ.

- Danh sách lớp: thêm, nhân bản, đổi tên, xoá, kéo đổi thứ tự.
- Cột thuộc tính, mục "Bộ lọc": thanh trượt có ô số cho từng thông số, nút "Đặt lại". Kéo thanh trượt thấy ngay trên khung vẽ của trình soạn (bản nháp), chỉ lên màn khi bấm "Áp dụng lên màn".
- Cắt bằng tay nắm ngay trên khung vẽ khi giữ `⌥` (đã có trong ý của mẫu), và bằng bốn ô số.
- Chọn ảnh cho lớp ảnh bằng bảng chọn media sẵn có.

### Danh sách thử tay trên Mac

1. Thêm lớp ảnh logo, kéo về góc phải trên, bo góc 20%.
2. Thêm mảng màu đen 60% dưới phụ đề, đưa xuống dưới lớp Phụ đề trong danh sách.
3. Làm mờ lớp Nền bán kính 20: chữ trang chiếu vẫn nét.
4. Thêm lớp mờ thứ ba: trình soạn báo và không cho.
5. Chỉnh bão hoà của Nguồn Zoom về 0: hình Zoom đen trắng, lớp khác không đổi.
6. Bấm "Áp dụng lên màn" khi đang chiếu: hoà tan, không nháy đen.
7. Đổi sang bố cục "Toàn màn" rồi quay lại: lớp và bộ lọc còn nguyên.
8. Xoá ảnh logo khỏi thư viện: đầu ra không hiện ô lỗi, trình soạn báo "thiếu ảnh".
