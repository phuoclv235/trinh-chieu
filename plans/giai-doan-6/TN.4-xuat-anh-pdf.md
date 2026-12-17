# TN.4 Xuất tờ lời, PDF và ảnh (ĐC19)

**Model:** Opus 5.5 · **Nguồn:** ĐC19 ở `docs/doi-chieu-tinh-nang.md` ("Gửi lời bài hát cho ban hát, in tờ chương trình"); N14; Phuoc 2026-12-17 · **Phụ thuộc:** không · **Ước lượng:** PR 1 Linux 2 ngày; mẫu M4 nửa ngày; PR 2 Mac 2 ngày.

## 1. Mục tiêu

Ba thứ người phụ trách cần đưa ra ngoài Hệ thống:

1. **Tờ lời:** lời một hay nhiều bài hát (hoặc cả chương trình) để gửi ban hát, in ra giấy: văn bản, Markdown, HTML in được, PDF.
2. **Tờ chương trình:** thứ tự buổi nhóm (giờ, mục, bài hát, đoạn Kinh Thánh) để in hoặc gửi.
3. **Ảnh từng trang chiếu** (PNG, JPEG) đúng như trên LED, để đăng mạng hoặc dùng ở phần mềm khác; gộp thành PDF mỗi trang một ảnh.

## 2. Quyết định

| Phương án cho PDF | Ưu | Khuyết |
| --- | --- | --- |
| **A. Lõi sinh HTML có CSS in; Mac in HTML ra PDF bằng khung của hệ điều hành** | Bố cục chữ do bộ máy trình duyệt lo (tiếng Việt, ngắt trang, hai cột); lõi test được trên Linux bằng so chuỗi | Phụ thuộc WebKit trên Mac để ra PDF |
| B. Tự vẽ PDF bằng Core Text | Kiểm soát từng điểm | Viết lại ngắt dòng, ngắt trang, cột; chỉ Mac, không test được trên Linux |

**Chọn A.** Ảnh trang chiếu dùng bộ dựng hình sẵn có (đường của `SlideThumbnailCache`), không viết bộ vẽ mới.

## 3. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Lời bộ trình chiếu thành văn bản có nhãn | `LyricsText.render(_:)`, `LyricsText.labelName(_:)`, `LyricsText.slideText(_:)` (`Importers/LyricsText.swift`) |
| Xuất OpenLyrics | `OpenLyricsExporter` |
| Thứ tự hát | `Arrangement`, `Presentation.activeArrangementID`, `SlideSequence` (`CoreModel/Show`) |
| Chương trình | `ServicePlan` (`date`, `plannedStart`, `items`, `plannedDuration`) |
| Nguyên văn Kinh Thánh | `BibleStore`, `ScriptureSlideBuilder` |
| Dựng hình một trang thành ảnh nhỏ | `App/TrinhChieu/Live/SlideThumbnailCache.swift` |

## 4. PR 1 (Linux): lõi tờ lời và tờ chương trình

Thư mục mới `Importers/Export/`. (Target `Importers` đã chứa `OpenLyricsExporter`; không lập target mới.)

### 4.1 Mô hình tờ

```swift
public struct SheetOptions: Sendable, Hashable, Codable {
    public enum Paper: String, Sendable, Codable, CaseIterable { case a4, a5, letter }
    public enum Order: String, Sendable, Codable { case asSung, asWritten }   // theo thứ tự hát (lặp điệp khúc) hay mỗi đoạn một lần
    public var paper = Paper.a4
    public var columns = 1                    // 1 hoặc 2
    public var fontSize = 12.0                // pt, kẹp 8...28
    public var order = Order.asWritten
    public var collapseRepeats = true         // asSung: lần lặp sau ghi "(Điệp khúc)" thay vì chép lời
    public var includeSongInfo = true         // số, tác giả, khoá, bản quyền, CCLI
    public var includeSecondaryText = true    // dòng lời dịch song ngữ (phần tử chữ thứ hai của trang)
    public var onePerPage = false             // mỗi bài một trang giấy
    public var title: String?                 // tiêu đề chung của tờ
    public init() {}
}

public struct LyricsSheet: Sendable, Hashable {
    public struct Song: Sendable, Hashable { public var title: String; public var info: [String]; public var sections: [Section] }
    public struct Section: Sendable, Hashable { public var label: String; public var lines: [String]; public var secondary: [String]; public var isRepeatMarker: Bool }
    public var title: String?
    public var songs: [Song]
    public static func build(_ presentations: [Presentation], options: SheetOptions) -> LyricsSheet
}

public struct PlanSheet: Sendable, Hashable {
    public struct Row: Sendable, Hashable { public var time: String?; public var title: String; public var detail: String?; public var isHeader: Bool }
    public var title: String
    public var dateText: String
    public var rows: [Row]
    /// `titles` tra tên bộ trình chiếu; mục Kinh Thánh hiện địa chỉ; giờ từng mục = plannedStart + cộng dồn plannedDuration (thiếu thì bỏ trống).
    public static func build(_ plan: ServicePlan, titles: (UUID) -> String?, mediaNames: (MediaID) -> String?) -> PlanSheet
}
```

Quy tắc `LyricsSheet.build`:

- Chỉ trang `enabled`; trang không có chữ bị bỏ; nhóm không còn trang nào bị bỏ.
- Nhãn qua `LyricsText.labelName`. Các trang của một nhóm nối liền, cách nhau một dòng trống mỏng (trong HTML là khoảng cách nhỏ hơn giữa các đoạn).
- `asSung`: theo `activeArrangementID` (không có thì thứ tự nhóm). Nhóm gặp lần hai với `collapseRepeats`: một `Section` có `isRepeatMarker`, `lines` rỗng.
- Bộ trình chiếu loại `generic` vẫn xuất được (mỗi trang một đoạn, nhãn là `Slide.label` hoặc "Trang n").
- Dòng thông tin bài: "Số 123 · Thánh ca", "Tác giả: …", "Khoá: G", "© …", "CCLI …"; trường trống thì bỏ.

### 4.2 Bộ kết xuất

```swift
public enum SheetRenderer {
    public static func text(_ sheet: LyricsSheet) -> String
    public static func markdown(_ sheet: LyricsSheet) -> String
    /// Một tệp HTML tự đủ: CSS nhúng, không tải gì từ mạng, không có mã lệnh. `@page` theo khổ giấy, lề 15 mm,
    /// `column-count` theo `columns`, mỗi đoạn `break-inside: avoid`, `onePerPage` dùng `break-before: page`.
    public static func html(_ sheet: LyricsSheet, options: SheetOptions) -> String
    public static func text(_ sheet: PlanSheet) -> String
    public static func html(_ sheet: PlanSheet, options: SheetOptions) -> String
}
```

- **Thoát ký tự bắt buộc:** mọi chữ từ thư viện đi qua một hàm `escapeHTML` (`& < > " '`); Markdown thoát `\ * _ # | [ ]` và dấu `>` đầu dòng. Không bao giờ nối chuỗi thô vào HTML.
- HTML dùng phông hệ thống (`-apple-system, "Helvetica Neue", Arial, sans-serif`), chữ đen nền trắng (đây là giấy in, không phải giao diện tối của app), `lang="vi"`.
- Kết quả tất định: cùng đầu vào cho cùng chuỗi (không chèn ngày giờ trừ khi truyền vào).

### 4.3 Tên tệp và kế hoạch xuất ảnh

```swift
public enum ExportFileNamer {
    /// Tên an toàn trên macOS, Windows, ổ FAT: bỏ / \ : * ? " < > | và ký tự điều khiển, bỏ dấu chấm, dấu cách ở đầu cuối,
    /// NFC, giữ dấu tiếng Việt, tối đa 120 byte UTF-8 (cắt không vỡ ký tự), rỗng thì `fallback`.
    public static func clean(_ name: String, fallback: String) -> String
    /// Thêm " 2", " 3"… khi `taken` đã có (so không phân biệt hoa thường).
    public static func unique(_ name: String, extension ext: String, taken: Set<String>) -> String
}

public struct SlideImagePlan: Sendable, Hashable {
    public struct Page: Sendable, Hashable { public var slideID: UUID; public var index: Int; public var fileName: String }
    public var folderName: String
    public var pages: [Page]          // "001 Câu 1.png": số thứ tự 3 chữ số + nhãn nhóm + số trang trong nhóm khi cần
    public static func build(_ presentation: Presentation, order: SheetOptions.Order, fileExtension: String) -> SlideImagePlan
}
```

## 5. Lỗi và độ bền

- Mọi hàm PR 1 thuần, không ném. Bộ rỗng cho tờ rỗng hợp lệ (HTML vẫn mở được, có dòng "Không có lời để xuất").
- Trần: 500 bài mỗi tờ, 2 000 dòng mỗi bài; vượt thì cắt và thêm một dòng ghi chú ở cuối tờ.
- PR 2: dựng ảnh và in PDF chạy ở nền, ưu tiên thấp, có tiến độ và nút Dừng; lỗi một trang (media thiếu) thì trang đó dùng nền trơn, ghi vào bản tóm tắt cuối, không dừng cả lượt; ghi tệp vào thư mục tạm cạnh đích rồi đổi tên; đĩa đầy thì dừng, xoá phần dở, báo một lần.
- Không xuất khi đang Khoá khi đang nhóm; khi có trang đang lên màn thì hỏi lại (dựng ảnh tranh GPU với đầu ra).

## 6. Test bắt buộc (PR 1)

1. Bài mẫu 3 câu 1 điệp khúc, thứ tự hát C1 ĐK C2 ĐK C3 ĐK: `asWritten` 4 đoạn; `asSung` 6 đoạn, hai lần sau của điệp khúc là dấu lặp; tắt `collapseRepeats` thì chép đủ.
2. Trang tắt, trang rỗng, nhóm rỗng bị bỏ.
3. Song ngữ: dòng dịch vào `secondary`; tắt `includeSecondaryText` thì không có.
4. HTML: so với tệp mẫu vàng (golden) cho A4 một cột và A5 hai cột; có `@page`, `column-count`.
5. Thoát ký tự: tên bài `<script>alert(1)</script> & "x"`, lời có `*`, `|`, `#` đầu dòng: HTML không còn thẻ sống, Markdown hiện đúng chữ.
6. Tất định: gọi hai lần ra cùng chuỗi.
7. `PlanSheet`: giờ cộng dồn đúng; mục thiếu thời lượng làm các mục sau trống giờ; bộ đã xoá hiện "Không tìm thấy".
8. `ExportFileNamer`: bảng 25 tên (ký tự cấm, dấu tiếng Việt tổ hợp, 300 ký tự, chỉ dấu chấm, rỗng, trùng hoa thường).
9. `SlideImagePlan`: tên có số thứ tự đủ ba chữ số, không trùng, đúng thứ tự.
10. Hiệu năng (chỉ cảnh báo): 300 bài dựng HTML dưới 300 ms.

Lời trong mẫu test là câu tự đặt.

## 7. PR 2 (Mac), gọn

Sau mẫu M4:

- Menu Tệp › Xuất và trình đơn chuột phải trên bài hát, chương trình: "Tờ lời…", "Tờ chương trình…", "Ảnh các trang…".
- Hộp Tờ lời: khổ giấy, số cột, cỡ chữ, thứ tự, định dạng (PDF, HTML, Markdown, văn bản), bản xem trước (hiện HTML). PDF: nạp HTML vào `WKWebView` không hiện ra màn (tắt JavaScript, không cho tải mạng) rồi tạo PDF theo khổ giấy; thread code tra tài liệu Apple hiện hành cho hàm tạo PDF nhiều trang từ WebKit (in qua `NSPrintOperation` hay `createPDF`), chọn cách cho ngắt trang đúng.
- Hộp Ảnh: cỡ (1920×1080, 3840×2160, hoặc cỡ khung vẽ của đầu ra đã chọn), PNG hay JPEG, "Gộp thành một PDF". Dựng từng trang bằng đường dựng của `SlideThumbnailCache` ở cỡ đầy đủ, tuần tự, nhường GPU cho đầu ra (ngủ giữa các trang khi `MeetingLoad` báo bận).
- Xuất chương trình: Tờ lời của mọi bài trong chương trình theo đúng thứ tự.

### Danh sách thử tay

1. Xuất Tờ lời PDF A4 một bài: mở bằng Xem trước, tiếng Việt đúng dấu, không đoạn nào bị cắt đôi qua trang.
2. Hai cột, A5, cỡ 14: bố cục đúng, xem trước khớp tệp.
3. Xuất tờ lời cả chương trình 6 bài, "mỗi bài một trang giấy": 6 trang trở lên, đúng thứ tự.
4. Xuất ảnh 1080p một bài 12 trang: 12 tệp, tên có số thứ tự, hình giống LED (so với ô xem trước).
5. Bài có video nền: ảnh dùng khung đầu của video hoặc nền trơn, không treo.
6. Bấm Dừng giữa chừng: không còn tệp dở.
7. Xuất khi đang chiếu: có hộp hỏi lại; đồng ý thì đầu ra không rớt khung thấy được.
8. Tờ chương trình: giờ từng mục khớp cột giờ ở khung Chương trình.

## 8. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 10 nhóm test đạt, bản đồ mã, `.changes/`. PR 2: tám bước thử tay.

## 9. Không làm

Xuất PPTX, Keynote; xuất video; tờ lời có hợp âm; gửi email từ app.
