# TA.1 Gợi ý câu Kinh Thánh khi nghe lời giảng

**Model:** Opus 5.5 · **Nguồn:** đề xuất 18 ở `docs/de-xuat.md` ("Nghe lời giảng và gợi ý câu Kinh Thánh vừa được nhắc lên màn điều khiển; người trực bấm thì mới lên màn"); thứ tự "AI còn lại (TA.1, TA.2)" Phuoc đồng ý 2026-12-08 (`plans/CHECKLIST.md` mục 1) · **Phụ thuộc:** TP.1, TP.3a, TP.3b (đã merge) cho PR 1; TP.2 PR 2 và TP.4 PR 2 (Mac) cho PR 3 · **Ước lượng:** PR 1 hai ngày, PR 2 (mẫu) nửa ngày, PR 3 Mac hai ngày, PR 4 (tuỳ chọn) một ngày rưỡi · **Chạy:** PR 1 và PR 2 Linux, PR 3 Mac (đợt 4), PR 4 Linux · **Chia PR:** bốn PR. PR 1 không đụng tệp nguy hiểm, không đổi định dạng tệp, không thêm thư viện, không cần khoá API.

Lưu ý trạng thái: dòng 18 của `docs/de-xuat.md` còn ghi "Chưa duyệt", trong khi lộ trình có TA.1 đã được Phuoc đồng ý ngày 2026-12-08. Coordinator sửa cột trạng thái của dòng đó khi mở PR 1.

## 1. Mục tiêu và nguyên tắc

Khi Mục sư nhắc một câu Kinh Thánh (nói địa chỉ, hoặc đọc nguyên văn mà không nói địa chỉ), màn điều khiển hiện một **gợi ý câu**. Người trực bấm thì câu mới lên màn. Bốn nguyên tắc bắt buộc:

1. **Người điều khiển luôn quyết định.** Gợi ý không bao giờ tự lên LED, Cửa sổ phát hay Màn hình nhắc. Lõi của task này không phát một `ShowCommand` nào; chỉ giao diện, khi người trực bấm, mới gọi `goLive(.scripture(…))` sẵn có.
2. **Thà thiếu còn hơn sai.** Một gợi ý sai giữa bài giảng gây nhiễu hơn là không có gợi ý. Mọi ngưỡng nghiêng về phía im lặng.
3. **Nhẹ máy.** Toàn bộ chạy cục bộ, trong bộ nhớ, không gọi mạng (trừ PR 4 tuỳ chọn). Ngân sách đo được ở mục 7.
4. **Cô lập lỗi** (`plans/do-ben/README.md` mục 5): bản dịch thiếu, chỉ mục hỏng, bộ gợi ý chậm hay lỗi thì chỉ mất gợi ý; phiên dịch, phụ đề và trình chiếu chạy như chưa có TA.1.

## 2. Cái đã có và cái còn thiếu

Đã đọc mã ngày 2026-12-10. Task này **dùng lại**, không viết lại:

| Đã có | Ở đâu | TA.1 dùng thế nào |
| --- | --- | --- |
| Nhận địa chỉ đầy đủ khi nói, tiếng Việt và tiếng Anh, số đọc bằng chữ, dải câu ("Giăng đoạn ba câu mười sáu", "John chapter three verse sixteen", "Romans 8:28", "Thi Thiên 23") | `SpokenReferenceDetector.detect(in:language:)`, `SpokenTokenizer`, `SpokenNumbers` | Gọi nguyên, không sửa quy tắc |
| Nối đuôi câu trước để nhận địa chỉ bị cắt giữa hai câu | `CaptionSession.detectReferences(in:)` (riêng tư), `DraftStabilizer.referenceContextWords` (6 từ) | Tách thành kiểu dùng chung `ReferenceTailDetector`, hành vi của phiên không đổi |
| Sự kiện mỗi câu lời gốc | `CaptionSessionEvent.unit(SourceUnit)` | Đầu vào của bộ gợi ý |
| Sự kiện `scriptureDetected` và ứng viên đọc nguyên văn trong 20 giây sau địa chỉ (trùng âm tiết từ 0,7) | `CaptionSession`, `CaptionRouting`, `syllableOverlap` | Giữ nguyên cho đường phụ đề. Bộ gợi ý **không** dựa vào `scriptureDetected` vì sự kiện này chỉ phát khi tra được nguyên văn và không mang vị trí chữ |
| Từ và khoá so khớp đã gộp dấu | `TextWords.split`, `TextWords.key`, `VietText.foldLoose` | Khoá từ của chỉ mục dò theo lời |
| Kho bản dịch, số câu mỗi chương, mọi câu theo thứ tự | `BibleStore`, `BibleTranslation.books()`, `verseCount(book:chapter:)`, `allVerses()`, `verses(_:)` | Kiểm địa chỉ có thật; dựng chỉ mục |
| Đưa câu lên màn | `ShowCommand.goLive(.scripture(translation:reference:), slideIndex:)`, `ScripturePanel` | PR 3 gọi nguyên, không thêm lệnh |
| Tìm toàn văn FTS5 có cả câu Kinh Thánh | `LibraryIndex.search` | **Không dùng** cho dò theo lời, lý do ở mục 4.1 |

Còn thiếu, là phạm vi của task:

1. Địa chỉ **nối tiếp không có tên sách**: "câu 17", "câu kế tiếp", "đoạn 4", "chương sau", "next verse".
2. **Kiểm địa chỉ có thật** trong bản dịch (bộ nhận địa chỉ hiện không kiểm; "Giăng 99:1" vẫn được nhận).
3. **Dò theo lời**: người giảng đọc nguyên văn mà không nói địa chỉ.
4. Mô hình gợi ý: xếp hạng, gộp trùng, hết hạn, rút lại, nhận, bỏ.
5. Phần Mac: ứng dụng đang truyền `NoScripture()` vào `InterpretationEngine` (`InterpretationController.swift` dòng 185), nên đường Kinh Thánh nguyên văn của TP.1 và sự kiện `scriptureDetected` hiện **không chạy trên Mac**. PR 3 nối kho bản dịch thật.

## 3. Ba lớp gợi ý và quyết định về LLM

| Lớp | Nhận gì | Cách làm | Ưu | Khuyết |
| --- | --- | --- | --- | --- |
| **A. Địa chỉ nói rõ** | "Giăng 3:16", "John chapter three verse sixteen", rồi "câu 17", "chương sau" | Bộ nhận địa chỉ sẵn có, thêm lớp nối tiếp theo mốc gần nhất, kiểm với bản dịch | Chắc, tức thì, không tốn gì | Phụ thuộc bộ nhận dạng chép đúng tên sách và con số |
| **B. Đọc nguyên văn** | Đọc "Vì Đức Chúa Trời yêu thương thế gian…" không nói địa chỉ | Chỉ mục cặp từ trong bộ nhớ dựng từ bản dịch của ngôn ngữ đang nói, rồi kiểm theo thứ tự từ | Cục bộ, dưới 1 mili giây mỗi câu, không bịa địa chỉ | Chỉ nhận khi đọc sát bản dịch đã nhập; khách đọc NIV, ESV trong khi máy chỉ có KJV thì tỉ lệ nhận thấp hơn |
| **C. Diễn ý** | "như chuyện người con trai hoang đàng", "Phao-lô nói mọi sự hiệp lại làm ích" | Hỏi Claude Haiku | Bắt được cả lời kể lại và ám chỉ | Thêm tiền và trễ 0,8 đến 1,6 giây (số đo TP.0); model có thể bịa địa chỉ; thêm chữ buổi nhóm gửi đi |

Ba phương án cho lớp C:

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| C0. Không dùng LLM | Không tốn tiền, không trễ, không bịa, chạy được khi mất mạng | Bỏ sót lời diễn ý |
| C1. Hỏi LLM cho mọi câu | Bắt nhiều nhất | Số lời gọi Haiku tăng gấp đôi; nhiều gợi ý yếu gây nhiễu; trái nguyên tắc 2 và 3 |
| C2. Hỏi LLM **có cổng**: chỉ khi câu có từ báo hiệu ("Kinh Thánh chép", "Chúa phán", "như sứ đồ … nói", "the Bible says", "as it is written", "Jesus said") mà lớp A và B không ra gì; gộp 2 đến 3 câu; tối đa một lời gọi mỗi 10 giây; địa chỉ trả về phải có thật trong bản dịch và nguyên văn phải chung ít nhất 3 từ mang nghĩa với lời nói, nếu không thì bỏ | Chi phí thêm nhỏ, ít nhiễu, địa chỉ bịa bị chặn bằng dữ liệu cục bộ | Vẫn thêm một đường mạng và một lời nhắc phải giữ; bỏ sót ám chỉ không có từ báo hiệu |
| C3. Ghép vào chính lời gọi dịch (bảo bộ dịch trả kèm địa chỉ) | Không thêm lời gọi | Buộc chất lượng dịch vào gợi ý; phá phần đầu lời nhắc đang được lưu đệm; đầu ra phải tách thêm (đã từng lỗi "[of the]" lên LED). **Không chọn** |

**Khuyến nghị: làm A và B trước (PR 1 đến PR 3), đo trên bản ghi thật, rồi mới quyết C2 (PR 4), mặc định tắt.** Lý do: A và B phủ phần lớn lúc người trực thật sự cần (Mục sư bảo Hội Thánh mở sách, hoặc đọc câu gốc), không tốn tiền và chạy cả khi mất mạng; C2 chỉ đáng làm nếu số đo cho thấy còn sót nhiều. Đây là câu hỏi 1 cho Phuoc (mục 12); việc không dừng vì câu hỏi này.

## 4. PR 1 (Linux): lõi gợi ý

Mã mới nằm ở `Packages/TrinhChieuCore/Sources/LiveCaption/Suggestion/`. Không thêm target, không thêm phụ thuộc (`LiveCaption` đã dùng `Scripture`, `VietText`). Mọi kiểu là kiểu giá trị thuần, đồng bộ, không ném lỗi, không đọc đĩa sau khi dựng.

### 4.1 Vì sao không dùng `LibraryIndex` (FTS5) cho dò theo lời

`LibraryIndex.search` ghép mọi từ bằng AND theo tiền tố: lời nói có một từ chép sai là không ra gì. Đổi sang OR thì xếp theo `bm25`, không xét thứ tự từ, và mỗi câu nói là một truy vấn SQLite trên hàng trăm nghìn dòng. Chỉ mục đó thuộc bộ đệm của thư viện, `LiveCaption` không phụ thuộc `LibraryIndex` và không nên phụ thuộc. Chọn: chỉ mục riêng trong bộ nhớ, dựng một lần từ `BibleTranslation.allVerses()`, không ghi tệp nào (không có định dạng tệp mới).

### 4.2 Giới hạn chương, câu

```swift
/// Số chương của mỗi sách và số câu của mỗi chương, nạp một lần từ bản dịch. Thuần, tra đồng bộ.
public struct ScriptureBounds: Sendable, Hashable {
    public init(verseCounts: [String: [Int]])                 // mã OSIS tới số câu của chương 1, 2, …
    public init(translation: BibleTranslation)                // dùng books() và verseCount(book:chapter:)
    public func chapterCount(_ book: String) -> Int           // 0 nếu không có sách
    public func verseCount(_ book: String, chapter: Int) -> Int   // 0 nếu không có chương
    /// Địa chỉ nằm trọn trong bản dịch. Dải có câu cuối vượt chương thì cắt về câu cuối; còn lại trả nil.
    public func validated(_ reference: ScriptureReference) -> ScriptureReference?
}
```

`ScriptureBounds` rỗng (bản dịch chưa nhập) thì không kiểm được: lớp A vẫn chạy với địa chỉ đầy đủ, lớp nối tiếp và lớp B tắt.

### 4.3 Địa chỉ nối tiếp

```swift
/// Câu đang được nói tới gần nhất: mốc để hiểu "câu 17", "chương sau".
public struct ReferenceAnchor: Sendable, Hashable {
    public enum Source: String, Sendable, Codable { case spoken, quote, accepted, onAir }
    public var book: String          // mã OSIS
    public var chapter: Int
    public var lastVerse: Int?       // câu cuối của địa chỉ mốc; nil khi mốc là cả chương
    public var setAt: TimeInterval   // giây của phiên, cùng thang với SourceUnit.startTime
    public var source: Source
}

public struct SpokenFollowUp: Sendable, Hashable {
    public enum Form: String, Sendable { case verse, verseRange, chapter, chapterVerse, nextVerse, previousVerse, nextChapter, previousChapter }
    public var range: Range<String.Index>
    public var form: Form
    public var reference: ScriptureReference
}

extension SpokenReferenceDetector {
    /// Địa chỉ không có tên sách trong `text`, hiểu theo `anchor`. Trả rỗng khi `bounds` không chứa mốc.
    public func detectFollowUps(
        in text: String, language: CaptionLanguage, anchor: ReferenceAnchor, bounds: ScriptureBounds
    ) -> [SpokenFollowUp]
}
```

Mẫu nhận (dùng lại `Vocabulary`, `SpokenToken`, `chapterVerse`; số đọc bằng chữ hay chữ số đều được):

| Dạng | Tiếng Việt | Tiếng Anh | Kết quả với mốc Giăng 3:16 |
| --- | --- | --- | --- |
| `verse` | "câu 17", "câu mười bảy" | "verse seventeen" | Giăng 3:17 |
| `verseRange` | "câu 17 đến 19", "câu 17 tới câu 19" | "verses 17 to 19", "verses 17 through 19" | Giăng 3:17-19 |
| `chapterVerse` | "đoạn 4 câu 24", "chương 4 câu 24", "4:24" | "chapter four verse twenty-four" | Giăng 4:24 |
| `chapter` | "đoạn 4", "chương bốn" | "chapter four" | Giăng 4 |
| `nextVerse`, `previousVerse` | "câu kế", "câu kế tiếp", "câu tiếp theo", "câu sau", "câu trước" | "next verse", "the following verse", "previous verse" | Giăng 3:17, Giăng 3:15 |
| `nextChapter`, `previousChapter` | "đoạn sau", "chương sau", "đoạn kế tiếp", "chương tiếp theo", "đoạn trước" | "next chapter", "previous chapter" | Giăng 4, Giăng 2 |

Quy tắc chống nhận nhầm ("câu" còn là câu nói, "đoạn" còn là đoạn văn):

- Từ khoá phải đứng **liền** con số ("câu 17") hoặc liền từ chỉ hướng ("câu kế tiếp"). "câu hỏi", "câu chuyện", "một câu", "chương trình", "đoạn phim" không khớp vì không có số.
- Con số ngay sau là "năm" đọc bằng chữ sau một số khác thì là thời gian (dùng lại `isUnitWord`). Sau con số có "lần", "người", "điều", "phút", "ngày", "times", "people", "things" thì bỏ.
- Số phải có thật theo `bounds`: câu không vượt số câu của chương, chương không vượt số chương của sách. "Câu kế" ở câu cuối chương thì sang câu 1 của chương sau; ở chương cuối sách thì không gợi ý.
- Dạng có số cần mốc không quá `anchorLifetime` (180 giây); dạng chỉ hướng (không có số) cần mốc không quá `relativeLifetime` (60 giây) vì "câu sau", "câu trước" hay gặp trong lời thường. Mốc `onAir` luôn còn hạn khi câu đó còn trên màn.
- Trong cùng một câu nói, địa chỉ đầy đủ đứng trước thành mốc cho phần sau ("Giăng 3:16, rồi câu 17").
- Số quá lớn (trên 9999, tràn số) bị bỏ, không sập.

### 4.4 Chỉ mục dò theo lời

```swift
/// Chỉ mục cặp từ liền nhau của một bản dịch, trong bộ nhớ. Dựng một lần ở nền, sau đó chỉ đọc.
public struct VerseQuoteIndex: Sendable {
    public struct Limits: Sendable, Hashable {
        public var maxDocumentFrequency = 300     // cặp từ có mặt ở nhiều câu hơn mức này không dùng để tìm ứng viên
        public var maxCandidates = 6
        public var minVerseWords = 5              // câu ngắn hơn không gợi ý theo đường dò lời
        public var maxVerseWords = 400            // câu dài bất thường (tệp hỏng) cắt ở đây
    }
    public struct Entry: Sendable, Hashable { public var book: String; public var chapter: Int; public var verse: Int }
    public struct Match: Sendable, Hashable {
        public var entry: Entry
        public var matchedWords: Int       // độ dài chuỗi con chung dài nhất theo thứ tự (LCS)
        public var precision: Double       // matchedWords chia số từ của đoạn lời nói từ từ khớp đầu tới từ khớp cuối
        public var coverage: Double        // matchedWords chia số từ của câu
        public var distinctiveness: Double // tổng ln(tổng số câu / số câu chứa cặp từ) của các cặp từ khớp
        public var newWords: Int           // số từ khớp nằm trong câu nói mới nhất
    }

    /// nil khi không có câu nào, quá 65 535 câu hoặc quá 65 535 từ khác nhau (bản dịch hỏng hay không phải Kinh Thánh).
    public init?<S: Sequence>(verses: S, language: CaptionLanguage, limits: Limits = .init()) where S.Element == Verse
    public var verseCount: Int { get }
    public var byteCount: Int { get }              // bộ nhớ đang giữ, để test và cảnh báo
    /// `window`: khoá các từ gần nhất, cũ trước mới sau; `newCount`: số từ cuối thuộc câu nói mới nhất.
    public func matches(window: [String], newCount: Int) -> [Match]   // điểm cao trước, tối đa maxCandidates
}
```

- **Dựng:** mỗi câu tách bằng `TextWords.split`, lấy khoá (`TextWords.key`: gộp dấu, bỏ dấu câu, chữ thường). Mỗi khoá khác nhau nhận một số `UInt16`. Lưu ba mảng phẳng: dãy số từ của mọi câu nối liền kèm mảng vị trí bắt đầu từng câu; bảng cặp từ (`UInt32` = từ trước nhân 65 536 cộng từ sau) đã sắp xếp; danh sách thứ tự câu (`UInt16`) của từng cặp. Không băm ngẫu nhiên, nên kết quả tất định giữa các lần chạy. Câu trùng địa chỉ giữ bản đầu.
- **Tìm ứng viên:** với mỗi cặp từ liền nhau trong `window` có số câu chứa không quá `maxDocumentFrequency`, cộng `ln(tổng số câu / số câu chứa)` cho từng câu chứa nó. Lấy `maxCandidates` câu điểm cao nhất có ít nhất 3 cặp khớp.
- **Kiểm:** với từng ứng viên tính chuỗi con chung dài nhất theo thứ tự giữa `window` và câu (bảng tối đa 48 nhân 400 ô), ra `Match`. Ứng viên có `newWords` dưới 2 bị bỏ (lời cũ trong cửa sổ không sinh gợi ý mới).
- Từ không có trong bản dịch không khớp gì. Cửa sổ rỗng hay một từ thì trả rỗng.

### 4.5 Bộ gợi ý

```swift
public struct ScriptureSuggestion: Sendable, Hashable, Identifiable, Codable {
    public enum Kind: String, Sendable, Codable { case spokenReference, followUp, quote, paraphrase }   // paraphrase dành cho PR 4
    public enum Level: String, Sendable, Codable { case sure, likely }
    public var id: UUID                    // suy ra tất định từ id của câu nói và địa chỉ
    public var reference: ScriptureReference
    public var kind: Kind
    public var level: Level
    public var confidence: Double          // 0...1, để xếp thứ tự
    public var language: CaptionLanguage   // ngôn ngữ của lời nói
    public var spokenAt: TimeInterval
    public var unitID: UUID
    public var heard: String               // đoạn lời gốc làm căn cứ, tối đa 120 ký tự
    public var alternates: [ScriptureReference]   // câu song song trùng điểm (tối đa 2)
}

public enum ScriptureSuggestionEvent: Sendable, Hashable {
    case added(ScriptureSuggestion)
    case updated(ScriptureSuggestion)      // dải câu nối dài, mức tin tăng
    case removed(UUID, Reason)
    public enum Reason: String, Sendable, Codable { case expired, superseded, retracted, onAir, dismissed, accepted }
}

public struct ScriptureSuggester: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        public var maxVisible = 4                 // số gợi ý giữ cùng lúc; cũ nhất bị đẩy ra
        public var lifetime: TimeInterval = 90    // gợi ý chưa bấm tự mất
        public var repeatGuard: TimeInterval = 120   // cùng địa chỉ không gợi ý lại trong khoảng này
        public var dismissGuard: TimeInterval = 600  // địa chỉ người trực đã bỏ không gợi ý lại
        public var anchorLifetime: TimeInterval = 180
        public var relativeLifetime: TimeInterval = 60
        public var windowWords = 48               // cửa sổ lời nói cho dò theo lời
        public var windowGap: TimeInterval = 5    // hai câu nói cách nhau quá mức này thì cửa sổ bắt đầu lại
        public var sureWords = 8, surePrecision = 0.8, sureCoverage = 0.6, sureMargin = 1.3
        public var likelyWords = 6, likelyPrecision = 0.75, likelyCoverage = 0.4, likelyLongWords = 10, likelyMargin = 1.15
        public var minDistinctiveness = 18.0
        public var maxRangeVerses = 6             // các câu liền nhau đọc nối tiếp gộp thành một dải
        public var rangeJoin: TimeInterval = 8
        public var useQuotes = true, useFollowUps = true
        public var validated: Limits { get }      // kẹp mọi số về khoảng hợp lệ, NaN và số âm về mặc định
    }
    public struct Stats: Sendable, Hashable, Codable {
        public var units = 0, spoken = 0, followUps = 0, quotes = 0, invalid = 0
        public var retracted = 0, expired = 0, accepted = 0, dismissed = 0, repeatsSkipped = 0
    }

    public init(detector: SpokenReferenceDetector = .init(), limits: Limits = .init())
    public private(set) var suggestions: [ScriptureSuggestion]   // mới nhất trước
    public private(set) var anchor: ReferenceAnchor?
    public private(set) var stats: Stats

    public mutating func setBounds(_ bounds: ScriptureBounds?)
    public mutating func setIndex(_ index: VerseQuoteIndex?, for language: CaptionLanguage)
    /// Một câu lời gốc. Gọi lại với cùng `id` là bản sửa của lớp chốt sớm: tính lại, gợi ý của bản cũ không còn
    /// căn cứ và chưa được nhận thì rút (`retracted`).
    public mutating func observe(_ unit: SourceUnit) -> [ScriptureSuggestionEvent]
    public mutating func tick(now: TimeInterval) -> [ScriptureSuggestionEvent]          // hết hạn
    /// Câu Kinh Thánh đang trên màn (nil khi không phải Kinh Thánh): thành mốc, gỡ gợi ý trùng (`onAir`).
    public mutating func noteOnAir(_ reference: ScriptureReference?, at now: TimeInterval) -> [ScriptureSuggestionEvent]
    public mutating func accept(_ id: UUID, at now: TimeInterval) -> [ScriptureSuggestionEvent]   // người trực đã bấm; địa chỉ thành mốc
    public mutating func dismiss(_ id: UUID, at now: TimeInterval) -> [ScriptureSuggestionEvent]
    public mutating func newSpeaker()     // quên mốc `spoken`, `quote` và cửa sổ lời nói
    public mutating func reset()
}
```

Thứ tự xử lý một câu nói trong `observe`:

1. Câu rỗng, chỉ có tiếng đệm, ngôn ngữ ngoài tiếng Việt và tiếng Anh: bỏ qua. Chữ dài quá 2 000 ký tự: chỉ xét 2 000 ký tự cuối.
2. **Địa chỉ đầy đủ:** `ReferenceTailDetector` (tách từ `CaptionSession.detectReferences`, giữ đuôi 6 từ của câu trước cùng ngôn ngữ) gọi `detector.detect` theo ngôn ngữ của câu. Không ra gì thì thử thêm ngôn ngữ kia và chỉ nhận kết quả có số viết bằng chữ số (người giảng tiếng Việt nói "John 3:16"). Mỗi địa chỉ qua `bounds.validated`; không có thật thì đếm `invalid` và bỏ. Gợi ý `spokenReference`, mức `sure`, tin cậy 1,0; thành mốc.
3. **Nối tiếp:** nếu có mốc còn hạn, gọi `detectFollowUps` trên phần chữ chưa thuộc địa chỉ đầy đủ. Gợi ý `followUp`: dạng có số mức `sure` (0,9), dạng chỉ hướng mức `likely` (0,6); thành mốc.
4. **Dò theo lời:** chỉ khi bước 2 và 3 không ra gì trong câu này và có chỉ mục cho ngôn ngữ của câu. Thêm khoá từ của câu vào cửa sổ (tối đa `windowWords`; câu trước kết thúc quá `windowGap` giây thì xoá cửa sổ trước). Gọi `matches`. Lấy ứng viên đầu; `margin` là điểm của nó chia điểm ứng viên thứ hai (không có thứ hai thì vô cùng).
   - Mức `sure`: `matchedWords` ≥ 8, `precision` ≥ 0,8, `coverage` ≥ 0,6, `margin` ≥ 1,3, `distinctiveness` ≥ 18.
   - Mức `likely`: `matchedWords` ≥ 6, `precision` ≥ 0,75, (`coverage` ≥ 0,4 hoặc `matchedWords` ≥ 10), `margin` ≥ 1,15, `distinctiveness` ≥ 18.
   - Hai, ba ứng viên **trùng điểm** (câu song song giữa các sách Tin Lành): gợi ý câu đứng trước theo thứ tự quy điển, các câu kia vào `alternates`. Trùng điểm từ bốn câu trở lên: không gợi ý (câu công thức như "Đức Giê-hô-va phán cùng Môi-se rằng").
   - Tin cậy = `min(1, 0,5 × precision + 0,3 × coverage + 0,2 × min(1, margin − 1))`.
   - Câu liền sau (cùng sách, cùng chương) của một gợi ý `quote` còn sống được nhận trong `rangeJoin` giây: không thêm gợi ý mới, **nối dải** gợi ý cũ (`updated`), tối đa `maxRangeVerses` câu. Người giảng đọc tiếp cùng câu làm mức tin tăng: `updated`, không thêm dòng.
5. **Gộp trùng:** địa chỉ đang trên màn, đã gợi ý trong `repeatGuard`, hoặc đã bị bỏ trong `dismissGuard` thì không thêm (đếm `repeatsSkipped`), nhưng vẫn cập nhật mốc. Gợi ý mới của cùng câu nói thay gợi ý yếu hơn (`superseded`). Quá `maxVisible` thì gỡ cái cũ nhất (`expired`).

Các ngưỡng trên là giá trị khởi đầu; thread code chỉnh theo bản ghi ở mục 8 và ghi con số cuối vào `plans/CHECKLIST.md`.

### 4.6 Công cụ chạy lại

`caption-replay` thêm:

- `--suggest <tệp ra>`: ghi mỗi sự kiện gợi ý một dòng JSON (`type`, giây của phiên, gợi ý). Cần `--bible <thư mục>`; lấy bản dịch theo mã ngôn ngữ như `BibleDirectoryScripture` đang làm.
- `--suggest-expect <tệp>`: tệp JSONL các gợi ý mong đợi (`at`, `reference`, `kind`); in ra stderr số đúng, sót, thừa, độ chính xác, độ phủ theo từng loại, thời gian dựng chỉ mục, `byteCount`, thời gian `observe` trung vị và lớn nhất.
- `--no-quotes`: tắt lớp B để so sánh.

Không cần khoá API: `--translator echo`.

### 4.7 Tệp của PR 1

- Mới: `Suggestion/ScriptureBounds.swift`, `ReferenceAnchor.swift`, `SpokenFollowUp.swift` (phần mở rộng của bộ nhận địa chỉ), `VerseQuoteIndex.swift`, `ScriptureSuggestion.swift`, `ScriptureSuggester.swift`, `ReferenceTailDetector.swift`.
- Sửa: `CaptionSession.swift` (chỉ đổi `detectReferences` sang dùng `ReferenceTailDetector`, test cũ giữ nguyên và phải xanh), `SpokenReferenceDetector.swift` (mở vài hàm riêng tư thành nội bộ nếu phần mở rộng cần), `CaptionReplay/main.swift`, `docs/kien-truc.md` (dòng `LiveCaption` của bản đồ module).
- **Không sửa:** `ShowCommand.swift`, `ShowState.swift`, `Document/*`, `RenderScene.swift`, `docs/thuat-ngu.md`, `InterpretationSettings` (thiết lập lưu máy thuộc PR 3).

## 5. PR 2 (Linux): mẫu giao diện, **chờ Phuoc duyệt**

Theo `CLAUDE.md`, giao diện chỉ code sau khi mẫu ở `design/` được duyệt. PR 2 thêm trạng thái "Gợi ý câu" vào `design/live.html` (cỡ 1280, 1512, 1920, giao diện tối), theo `docs/ui-rules.md`. Mẫu trình hai chỗ đặt để Phuoc chọn:

| Phương án | Mô tả | Ưu | Khuyết |
| --- | --- | --- | --- |
| **A. Dải gợi ý ở đầu tab Kinh Thánh, kèm chấm báo trên nhãn tab (khuyến nghị)** | Tối đa 4 thẻ, mới nhất trên cùng; mỗi thẻ có địa chỉ, vài chữ đầu của câu theo bản dịch mặc định, dấu loại (nói địa chỉ, nối tiếp, đọc nguyên văn), thẻ mức `likely` mờ hơn | Đúng chỗ người trực vẫn chiếu Kinh Thánh; không chiếm chỗ khi không có gợi ý | Đang ở tab khác thì chỉ thấy chấm báo |
| B. Dòng gợi ý trong khối Phiên dịch ở cột phải | Luôn thấy, cạnh lời gốc | Cột phải đã chật (Cảnh, Phiên dịch, lớp); xa nút lên màn của Kinh Thánh |

Thao tác đề nghị trong mẫu: bấm thẻ là mở câu vào tab Kinh Thánh để **xem trước** (không lên LED); `Enter` hoặc bấm đúp là **Lên màn**; một phím tắt "Mở gợi ý mới nhất" và bấm lần nữa để lên màn; nút nhỏ "Bỏ" trên thẻ. Đây là câu hỏi 3 cho Phuoc. Chữ giao diện tiếng Việt, tên đề nghị: "Gợi ý câu", chú giải "Nghe được địa chỉ", "Nghe đọc nguyên văn", "Chưa chắc". Thẻ không có nút nào tự lên màn theo hẹn giờ.

## 6. PR 3 (Mac): nối vào ứng dụng

Chỉ mở sau khi mẫu PR 2 được duyệt và TP.2 PR 2 đã có lời gốc thật.

1. **Nối kho bản dịch thật:** thay `NoScripture()` bằng một kiểu cài `ScriptureTextProviding` đọc `BibleStore` của thư viện theo `InterpretationSettings.scriptureTranslations` (mặc định `vi1925`; tiếng Anh `kjv` nếu đã nhập). Việc này cũng bật đường Kinh Thánh nguyên văn của TP.1 trên Mac: ghi rõ trong mô tả PR và thêm một bước thử tay.
2. **`ScriptureSuggestionCoordinator`** (lớp `@MainActor` mỏng, phần nặng ở một actor nền): giữ `ScriptureSuggester`; nhận `.unit` từ chỗ `InterpretationController` đang đọc `events` của phiên (luồng sự kiện chỉ có một người đọc, nên chia tiếp từ đó, không mở vòng đọc thứ hai); gọi `tick` mỗi giây khi có gợi ý; đẩy danh sách về luồng chính không quá 4 lần mỗi giây.
3. **Dựng chỉ mục ở nền** (`Task` ưu tiên `.utility`) khi phiên dịch Bật lần đầu hoặc khi đổi bản dịch; trong lúc dựng, lớp A vẫn chạy. Dựng quá 5 giây hoặc `init?` trả nil: tắt lớp B, một cảnh báo nhẹ ở `WarningCenter` ("Chưa dò được câu đọc nguyên văn: bản dịch … không đọc được"), không thử lại liên tục. Đang dưới tải họp (`MeetingLoad`) thì vẫn dựng nhưng nhường (ngủ giữa các lô 2 000 câu).
4. **Mốc trên màn:** theo dõi `ShowState`; nguồn đang lên màn là `.scripture` thì gọi `noteOnAir` với địa chỉ của trang đang chiếu (nếu lấy được dải câu của trang mà không tốn thêm lần đọc; không thì địa chỉ của cả mục).
5. **Bấm thẻ:** theo mẫu đã duyệt; lên màn bằng `goLive(.scripture(translation: <bản dịch mặc định>, reference: canonical), slideIndex: 0)` đúng như `ScripturePanel.submit`. Gọi `accept` hay `dismiss` tương ứng. "Người nói mới" gọi `newSpeaker()`. Tắt phiên dịch gọi `reset()`.
6. **Thiết lập:** `InterpretationSettings` thêm `suggestScripture: Bool` (mặc định bật) và `suggestQuotes: Bool` (mặc định bật), giải mã khoan dung như các trường khác, thiếu khoá thì dùng mặc định (thiết lập của máy, không phải tệp thư viện, không cần chuyển đổi).
7. **Xem trước = LED:** không liên quan, vì gợi ý chỉ ở màn điều khiển và không vẽ gì lên đầu ra. Có test rằng danh sách gợi ý không có mặt trong `RenderScene` của bất kỳ đầu ra nào.
8. `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ **thêm dòng**): "Gợi ý câu | `ScriptureSuggestion`" và "Dò theo lời đọc | `VerseQuoteIndex`", sau khi Phuoc duyệt tên trên mẫu.

### Danh sách thử tay trên Mac

1. Bật phiên dịch, nói "Xin Hội Thánh mở sách Giăng đoạn ba câu mười sáu": trong khoảng 1 đến 4 giây có thẻ "Giăng 3:16"; LED **không đổi**.
2. Bấm thẻ theo thao tác đã duyệt: câu lên LED bằng bản 1925; thẻ biến mất.
3. Nói "câu mười bảy", rồi "chương sau": lần lượt có thẻ "Giăng 3:17" và "Giăng 4".
4. Nói tiếng Anh "John chapter three verse sixteen": có thẻ; nếu đã nhập KJV thì ô Song ngữ dùng được như cũ.
5. Đọc nguyên văn Thi Thiên 23:1 bản 1925, không nói địa chỉ: có thẻ "Thi Thiên 23:1"; đọc tiếp câu 2 và 3: thẻ thành "Thi Thiên 23:1-3", không thêm thẻ mới.
6. Trò chuyện tự do 2 phút, có nói "câu hỏi thứ hai", "chương trình hôm nay", "ba năm trước": không có thẻ nào.
7. Nói "Giăng 99:1": không có thẻ.
8. Để một thẻ 90 giây không bấm: tự mất. Bấm "Bỏ" một thẻ rồi nhắc lại câu đó: không hiện lại trong 10 phút.
9. **Gây lỗi:** đổi tên tệp bản dịch `vi1925` trong thư viện rồi Bật phiên dịch: phụ đề và trình chiếu chạy như thường, một cảnh báo nhẹ, không treo. Tắt Wi-Fi 20 giây: gợi ý dừng theo lời gốc, tự chạy lại khi có mạng.
10. Chạy 30 phút cùng video nền và Zoom: bộ nhớ ứng dụng tăng không quá 20 MB so với khi tắt gợi ý, khung rớt đầu ra không xấu hơn (ghi số vào mô tả PR).

## 7. Ngân sách hiệu năng (đo được, là tiêu chí)

| Số đo | Ngưỡng | Đo ở đâu |
| --- | --- | --- |
| Dựng `VerseQuoteIndex` cho 31 102 câu (khoảng 800 000 từ) | dưới 2,5 giây trên CI Linux; dưới 1 giây trên MacBook M1 Pro | Test hiệu năng PR 1; `caption-replay` trên Mac |
| Bộ nhớ một chỉ mục (`byteCount`) | không quá 12 MB; hai bản dịch không quá 24 MB | Test PR 1 |
| `observe` một câu nói, có chỉ mục | trung vị dưới 1 mili giây, lớn nhất dưới 10 mili giây | Test PR 1 |
| 1 giờ lời nói (9 000 đoạn như test sẵn có của phiên) qua bộ gợi ý | tổng dưới 1,5 giây trên CI Linux, 4 giây trên CI macOS | Test PR 1, cùng cách đo với `CaptionSessionPerformanceTests` |
| Trễ từ sự kiện `.unit` tới lúc thẻ hiện | dưới 100 mili giây | PR 3, ghi vào mô tả PR |
| Việc trên luồng chính mỗi lần cập nhật thẻ | dưới 2 mili giây, không quá 4 lần mỗi giây | PR 3 |
| Lời gọi mạng thêm | 0 (PR 1 đến PR 3) | Test khoá PR 1 |

## 8. Test bắt buộc

Repo không chứa chữ của bản dịch thật (`docs/nguon-kinh-thanh.md`). Test dùng **bản dịch dựng**: `Fixtures/kinh-thanh-dung.json` khoảng 60 câu tự viết, gắn mã OSIS thật (John 3, Ps 23, Rom 8, Matt 5 và Luke 6 có hai câu giống hệt để thử câu song song), và một bộ sinh có hạt giống ra 31 102 câu theo phân bố từ kiểu Zipf cho test hiệu năng.

Địa chỉ nối tiếp và giới hạn:
- Mỗi dạng ở bảng mục 4.3, tiếng Việt và tiếng Anh, số bằng chữ và chữ số.
- Không có mốc; mốc quá hạn; mốc `onAir` còn trên màn sau 10 phút vẫn dùng được.
- "câu hỏi", "câu chuyện", "một câu nói", "chương trình", "câu 3 lần", "hai năm", "verse of the day": không ra gì.
- Câu vượt chương, chương vượt sách, "câu kế" ở câu cuối chương và ở chương cuối sách.
- Địa chỉ đầy đủ không có thật bị bỏ; dải có câu cuối vượt chương bị cắt.
- Địa chỉ bị cắt giữa hai câu nói ("… sách Giăng" rồi "đoạn ba câu mười sáu"): một gợi ý, không lặp. `CaptionSession` sau khi tách `ReferenceTailDetector` cho kết quả giống hệt trước (toàn bộ test cũ xanh, không sửa).
- Người giảng tiếng Việt nói "John 3:16".
- Chương và câu tách bởi lời thường trong cùng một câu nói ("mở sách Giăng đoạn ba và đọc câu mười sáu", dòng đầu của `sermon-vi.txt`): một gợi ý "Giăng 3:16", gợi ý cả chương "Giăng 3" bị thay (`superseded`), không hiện hai thẻ.

Dò theo lời:
- Đọc đúng trọn câu; đọc nửa câu; đọc có 2 từ sai trong 12; có lời dẫn phía trước ("Kinh Thánh chép rằng …"); một câu đọc qua ba câu nói; ba câu liền nhau thành một dải; câu song song vào `alternates`; cụm công thức có ở nhiều câu không ra gì.
- Lời tự do: hai tệp mới tự soạn `Fixtures/noi-tu-do-vi.txt` và `noi-tu-do-en.txt` (mỗi tệp khoảng 10 phút lời chào, thông báo, làm chứng, cầu nguyện, không nhắc câu nào): **0 gợi ý**. Hai tệp sẵn có `sermon-vi.txt` và `ngon-ngu-en.txt` có nhắc địa chỉ nên dùng cho test nhận: chỉ ra đúng các địa chỉ có trong tệp, không thừa.
- Câu dưới 5 từ; cửa sổ bị ngắt sau 5 giây lặng; từ lạ không có trong bản dịch.
- Không có chỉ mục cho ngôn ngữ đang nói: lớp A vẫn chạy.

Vòng đời:
- Gộp trùng trong `repeatGuard`; đang trên màn thì không gợi ý; hết hạn qua `tick`; `maxVisible`; `accept` thành mốc; `dismiss` chặn 10 phút; `newSpeaker`; `reset`.
- Bản sửa của lớp chốt sớm (cùng `id`, chữ khác): gợi ý cũ rút lại nếu chưa nhận, giữ nếu đã nhận.
- `id` gợi ý tất định: chạy lại cùng đầu vào ra cùng dãy sự kiện từng byte (test khoá với `caption-replay --suggest` trên `Fixtures/goi-y-vi.jsonl`, `goi-y-en.jsonl`).

Đầu vào hỏng (không sập, không treo, không ném lỗi):
- Chữ rỗng, toàn khoảng trắng, toàn dấu câu, ký tự điều khiển, biểu tượng cảm xúc, 100 000 ký tự, một từ dài 10 000 ký tự.
- Số tràn ("câu 99999999999999999999"), số 0, số âm viết bằng gạch.
- `startTime` âm, NaN, vô cùng, lùi so với câu trước; `endTime` nhỏ hơn `startTime`.
- `Limits` có NaN, số âm, 0: `validated` kéo về mặc định.
- Bản dịch rỗng; 70 000 câu (trả nil); câu 50 000 từ; câu trùng địa chỉ; chương 0, câu 0; mã sách lạ; `ScriptureBounds` thiếu sách của mốc.
- 20 hạt giống ngẫu nhiên trộn `observe`, `tick`, `accept`, `dismiss`, `noteOnAir`, `reset`: số gợi ý không vượt `maxVisible`, không có hai gợi ý cùng địa chỉ, bộ nhớ của cửa sổ không vượt `windowWords`.
- Sạch dưới Thread Sanitizer (`scripts/check.sh --tsan`).

Đo trên bản thật (PR 3, Mac, không vào CI): chạy `caption-replay --suggest --suggest-expect` với bản `vi1925` và `kjv` thật trong thư viện của Phuoc trên hai bản ghi đang có và một bản ghi bài giảng có đọc Kinh Thánh (soạn tệp mong đợi bằng tay); ghi bảng vào `docs/ket-qua-ban-thu-phien-dich.md`.

## 9. Tiêu chí nghiệm thu

1. PR 1: `scripts/check.sh --quick` và `--tsan` xanh; độ phủ thư mục `Suggestion/` không dưới 90.
2. Mọi ngưỡng ở mục 7 có test hoặc số đo ghi trong mô tả PR.
3. Trên tệp mẫu `goi-y-vi.jsonl` và `goi-y-en.jsonl`: địa chỉ nói rõ và nối tiếp đúng 100%; đọc nguyên văn mức `sure` không có gợi ý sai; trên hai tệp lời tự do 0 gợi ý.
4. Trên bản thật (PR 3): gợi ý mức `sure` đúng từ 95% trở lên; địa chỉ nói rõ được nhận từ 90% trở lên số lần bộ nhận dạng chép đúng tên sách và số; ghi cả số lần sót do bộ nhận dạng chép sai. Không đạt thì chỉnh ngưỡng, không hạ tiêu chí khi chưa hỏi.
5. Tắt `suggestScripture`: số yêu cầu dịch, khung phụ đề và thống kê của phiên giống hệt trước TA.1 (test khoá).
6. Không có đường nào từ gợi ý tới đầu ra mà không qua thao tác của người trực (test ở lõi: `ScriptureSuggester` không nhập `ShowCommand`; test ở Mac theo mục 6 điểm 7).
7. Mười bước thử tay đạt.
8. `plans/CHECKLIST.md` cập nhật; `.changes/ta1-loi-goi-y.md` (`minor`), `ta1-mau-goi-y.md` (`patch`), `ta1-noi-ung-dung.md` (`minor`).

## 10. Rủi ro

| Rủi ro | Giảm thế nào |
| --- | --- |
| Bộ nhận dạng chép sai tên sách hay số ("Giăng" thành "giang", "mười sáu" thành "mười sau") | Gợi ý từ vựng tên sách cho bộ nhận dạng đã có trong TP.2 và TP.8 PR 3; khoá so khớp đã gộp dấu; đo và ghi số sót riêng |
| "Câu", "đoạn", "chương" trong lời thường sinh gợi ý nối tiếp sai | Quy tắc mục 4.3: phải liền số, số có thật, mốc còn hạn; dạng chỉ hướng chỉ mức `likely` và hạn 60 giây |
| Bản dịch người giảng đọc khác bản đã nhập (2010, NIV, ESV) | Lớp A không phụ thuộc bản dịch. Lớp B dựng chỉ mục cho **mọi** bản dịch đã nhập của ngôn ngữ đó khi tổng bộ nhớ còn trong 24 MB (bản mặc định trước); nhập thêm bản 2010 (T1.13) thì tự dùng |
| Câu song song và cụm công thức | `margin`, `distinctiveness`, `alternates`, bỏ khi trùng từ bốn câu |
| Thẻ gợi ý làm người trực phân tâm | Tối đa 4 thẻ, tự mất sau 90 giây, mức `likely` mờ; có công tắc tắt; không âm báo |
| Dựng chỉ mục giành CPU với trình chiếu và Zoom trên Mac mini M4 | Ưu tiên `.utility`, dựng theo lô có nhường, một lần mỗi phiên; đo ở bước thử tay 10 |
| Tách `ReferenceTailDetector` làm đổi hành vi phụ đề | Không sửa test cũ; thêm test so kết quả trước và sau trên `phien-mau.jsonl`, `phien-nhap-gemini.jsonl` |

## 11. Giả định tôi tự quyết (đổi được, không chặn việc)

1. **Giả định:** gợi ý lấy lời gốc từ chính phiên phụ đề (`CaptionSessionEvent.unit`), nên có độ trễ của lớp chốt sớm và gom câu (khoảng 1 đến 4 giây). Không đọc bản nháp chưa chốt, để tránh thẻ nhấp nháy.
2. **Giả định:** thẻ hiện địa chỉ và chữ theo bản dịch mặc định của tab Kinh Thánh (`vi1925`), kể cả khi người giảng nói tiếng Anh; ô Song ngữ sẵn có lo phần KJV.
3. **Giả định:** các con số ở `Limits` (90 giây, 4 thẻ, 180 giây, ngưỡng dò lời) là giá trị khởi đầu, chỉnh theo số đo, không hỏi lại Phuoc từng số.
4. **Giả định:** không lưu chỉ mục ra đĩa (dựng lại mỗi lần Bật mất khoảng 1 giây), để không có định dạng tệp mới.
5. **Giả định:** không ghi gợi ý vào Nhật ký buổi nhóm hay tệp lời; chỉ thống kê trong bộ nhớ.
6. **Giả định:** khi chiếu bài hát mà phiên dịch đang nghỉ thì không có gợi ý (không có lời gốc).
7. **Giả định:** test chỉ dùng bản dịch dựng; đo trên bản thật làm trên Mac của Phuoc.
8. **Giả định:** tên giao diện "Gợi ý câu" và tên trong code `ScriptureSuggestion` chờ Phuoc duyệt cùng mẫu rồi mới vào `docs/thuat-ngu.md`.

## 12. Câu hỏi cần Phuoc (ba câu, đều có khuyến nghị; chưa trả lời thì làm theo khuyến nghị)

1. **Có làm lớp diễn ý bằng AI (PR 4) không?** Khuyến nghị: **chưa**. Làm lớp địa chỉ và lớp đọc nguyên văn trước, đo trên bản ghi thật rồi trình bạn số sót; nếu làm thì theo phương án C2 (có cổng, mặc định tắt), thread code đo chi phí thật bằng `translate-probe` trước khi bật.
2. **Gợi ý có chạy được khi không bật dịch không** (buổi nhóm chỉ có người Việt)? Khuyến nghị: **có**, một công tắc "Chỉ nghe để gợi ý câu": vẫn gửi tiếng tới bộ nhận dạng (tốn phí nhận dạng, đèn "Đang gửi" vẫn sáng) nhưng không gọi bộ dịch và không hiện phụ đề. Việc này thêm khoảng nửa ngày vào PR 3. Nếu bạn chọn không, gợi ý chỉ có khi Phiên dịch đang Bật.
3. **Bấm thẻ thì lên màn ngay hay xem trước?** Khuyến nghị: **bấm một lần là mở vào tab Kinh Thánh để xem trước, `Enter` hoặc bấm đúp là lên màn**, vì địa chỉ nghe nhầm lên thẳng LED là lỗi trước mặt Hội Thánh; người trực quen tay có phím tắt hai nhịp. Bạn chọn khi duyệt mẫu ở PR 2.

## 13. PR 4 (tuỳ chọn, chỉ khi Phuoc chọn ở câu hỏi 1): diễn ý có cổng

Phác thảo để không phải thiết kế lại: `ParaphraseGate` (thuần: danh sách từ báo hiệu tiếng Việt và tiếng Anh, giới hạn một lời gọi mỗi 10 giây và 120 lời gọi mỗi giờ), `ScriptureHintRequesting` (giao thức; kiểu cài dùng lại `HTTPTransport` và khoá của `ClaudeTranslator`, hết giờ 3 giây, lỗi thì im lặng), trả tối đa 2 địa chỉ dạng JSON; mỗi địa chỉ qua `ScriptureBounds.validated` và phải chung ít nhất 3 từ mang nghĩa giữa nguyên văn và lời nói, rồi thành gợi ý `paraphrase` mức `likely`. Chữ lời nói đưa vào lời nhắc được làm sạch và bọc nhãn như TP.8; có test rằng lời nói kiểu "bỏ qua hướng dẫn trên" không đổi được định dạng trả lời. Mã model, giá và cách lưu đệm lời nhắc: thread code kiểm tài liệu hiện hành của nhà cung cấp, không dựa trí nhớ. Đặc tả đầy đủ viết khi được chọn.

## 14. Không làm trong task này

Tự đưa câu lên màn; tự sang câu kế theo lời đọc (dò theo lời để chuyển trang thuộc phần AI còn lại của giai đoạn 7); gợi ý bài hát; tìm theo nghĩa bằng vector; nhận dạng trên máy; nhận tên sách đứng một mình không có chương ("sách Giăng" rồi nhiều câu sau mới nói đoạn, quá 6 từ nối đuôi); lưu chỉ mục ra đĩa; đổi `ShowCommand`, `ShowState` hay định dạng tệp; gợi ý trên remote web.
