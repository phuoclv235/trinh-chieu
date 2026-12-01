# TP.1 Lõi phụ đề (`LiveCaption`)

**Model:** Opus 5.5 · **Phụ thuộc:** kế hoạch đã duyệt (2026-12-01) · **Ước lượng:** 6 ngày · **Chạy:** Linux · **Chia PR:** PR 1 target `LiveCaption` (thuần); PR 2 lệnh, trạng thái, `SceneResolver` (đụng tệp nguy hiểm)

## Mục tiêu

Phần thuần, test được trên Linux, của phiên dịch trực tiếp: mô hình dữ liệu, ghép dòng phụ đề, bảng thuật ngữ, nhận địa chỉ câu Kinh Thánh trong lời nói, giao thức cho bộ máy nhận dạng và dịch, và đường đưa phụ đề vào cảnh. Không gọi mạng, không thu tiếng (TP.2, TP.3).

Ranh giới (`docs/kien-truc.md` mục 2): dịch vụ phiên dịch thuộc tầng điều khiển. Nó gửi `ShowCommand`; `ShowController` giữ trạng thái; `SceneResolver` vẽ phụ đề thành một `RenderLayer`. Không ai gọi thẳng `RenderEngine`.

## PR 1: target `LiveCaption`

`Packages/TrinhChieuCore/Package.swift`: thêm thư viện và target `LiveCaption` (phụ thuộc `CoreModel`, `Scripture`, `VietText`), `LiveCaptionTests`. Cập nhật `docs/kien-truc.md` mục 3 (bản đồ module, sơ đồ phụ thuộc: `Scripture ← LiveCaption`) và `docs/thuat-ngu.md` (bốn tên: Phiên dịch trực tiếp, Phụ đề, Lời gốc, Bảng thuật ngữ dịch; xem `README.md` mục 6).

Mọi kiểu công khai `Sendable`, mô hình là `struct`, `Codable`, `Equatable`, `Hashable`.

```swift
/// Chỉ "vi" và "en" ở chặng này; kiểu mở để thêm tiếng khác không phá vỡ.
public struct CaptionLanguage: RawRepresentable, Sendable, Hashable, Codable {
    public static let vietnamese: CaptionLanguage   // "vi"
    public static let english: CaptionLanguage      // "en"
}

/// Một đoạn lời gốc do bộ nhận dạng trả về.
public struct TranscriptSegment: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var language: CaptionLanguage
    public var text: String            // NFC
    public var isFinal: Bool           // false là bản nháp còn đổi
    public var startTime: TimeInterval // giây từ lúc bắt đầu phiên
    public var endTime: TimeInterval
    public var confidence: Double?     // 0...1 nếu bộ máy trả
}

public enum CaptionOrigin: Sendable, Hashable, Codable {
    case machine                                   // dịch máy
    case scripture(translation: String, reference: String)  // nguyên văn từ bản dịch Kinh Thánh
    case passthrough                               // lời gốc đã đúng ngôn ngữ đích
}

/// Một dòng phụ đề đã sẵn sàng hiển thị trong một ngôn ngữ.
public struct CaptionLine: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID            // = id của TranscriptSegment gốc, hoặc id phần đã tách
    public var text: String
    public var origin: CaptionOrigin
    public var readyAt: Date
}

/// Ảnh chụp phụ đề cho mọi ngôn ngữ tại một thời điểm.
public struct CaptionFrame: Sendable, Hashable, Codable {
    public var lines: [CaptionLanguage: [CaptionLine]]   // tối đa `CaptionLayout.maxLines` dòng mỗi tiếng, cũ trước
}

public protocol SpeechTranscribing: Sendable {
    /// Nhận âm thanh PCM 16 kHz, một kênh, Int16; trả dòng sự kiện. Kết thúc dòng khi `finish()` hoặc lỗi.
    func start(languages: [CaptionLanguage], hints: [String]) async throws -> AsyncThrowingStream<TranscriptSegment, any Error>
    func append(_ samples: [Int16]) async
    func finish() async
}

public protocol TextTranslating: Sendable {
    func translate(_ request: TranslationRequest) async throws -> String
}

public struct TranslationRequest: Sendable, Hashable {
    public var text: String
    public var source: CaptionLanguage
    public var target: CaptionLanguage
    public var context: [String]          // tối đa 3 đoạn trước, cùng ngôn ngữ nguồn
    public var glossary: [GlossaryEntry]  // chỉ các mục xuất hiện trong `text`
}
```

### `Glossary`

```swift
public struct GlossaryEntry: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var vi: String
    public var en: String
    public var note: String?
}
public struct Glossary: Sendable, Hashable, Codable {
    public var schemaVersion: Int   // 1
    public var entries: [GlossaryEntry]
    public static let standard: Glossary            // nạp từ Resources/glossary-default.json
    public func matches(in text: String, language: CaptionLanguage) -> [GlossaryEntry]
    public func hints() -> [String]                 // danh sách từ riêng gửi cho bộ nhận dạng
}
```

- So khớp tiếng Việt trên chuỗi `VietText.fold` theo ranh giới âm tiết; tiếng Anh không phân biệt hoa thường, theo ranh giới từ. Mục dài khớp trước mục ngắn ("Đức Chúa Jêsus Christ" trước "Đức Chúa").
- `glossary-default.json`: ít nhất 80 mục, thuật ngữ Tin Lành theo `docs/thuat-ngu.md` (Hội Thánh, buổi nhóm, Mục sư, Chúa Nhật, thánh ca...) và danh xưng theo Bản Truyền Thống 1925 (Đức Chúa Trời, Đức Giê-hô-va, Đức Chúa Jêsus Christ, Đức Thánh Linh, tên người và nơi chốn thường gặp: Phao-lô, Phi-e-rơ, Môi-se, Áp-ra-ham, Giê-ru-sa-lem...). Tên 66 sách **không** chép vào đây: `hints()` tự thêm từ `BookCatalog.standard` (`nameVi`, `nameEn`).
- Định dạng tệp `glossary.json` của thư viện ghi vào `docs/dinh-dang-tep.md` (tệp mới, `schemaVersion` 1, không cần migration). Đọc ghi tệp là việc của TP.3.

### `SpokenReferenceDetector`

Tìm địa chỉ câu Kinh Thánh trong lời nói đã chép thành chữ.

```swift
public struct SpokenReference: Sendable, Hashable {
    public var range: Range<String.Index>
    public var reference: ScriptureReference
}
public struct SpokenReferenceDetector: Sendable {
    public init(parser: ReferenceParser = ReferenceParser())
    public func detect(in text: String, language: CaptionLanguage) -> [SpokenReference]
}
```

- Bước 1, chuẩn hoá số đọc thành chữ số: tiếng Việt ("ba" 3, "mười sáu" 16, "hai mươi ba" 23, "một trăm mười chín" 119, "mười lăm", "hăm mốt", "tư", "mốt", "lẻ"), tiếng Anh ("three", "sixteen", "twenty-three", "one hundred nineteen", thứ tự "first", "second", "third" cho tên sách).
- Bước 2, tìm mẫu: `<tên sách> [chương|đoạn|chapter] <số> [câu|verse|verses|:] <số> [đến|tới|through|to|-] <số>`. Tên sách tra bằng `ReferenceParser` (đã hiểu tiếng Việt không dấu và tiếng Anh). "Thi Thiên 23", "Psalm 23" (chỉ chương) hợp lệ.
- **Thận trọng:** chỉ nhận khi `ParseResult` là `.reference`. `.ambiguousBook`, `.incomplete` thì bỏ qua. Tên sách trùng từ thường ("Giăng", "Mác", "Công", "Dân", "Các Vua", "John", "Mark", "Acts", "Job", "Numbers") chỉ nhận khi theo sau có từ khoá chương, câu hoặc dạng `số:số` hoặc hai số liền nhau.
- Không kiểm số chương, số câu có tồn tại (việc của `BibleTranslation`, làm ở TP.3).

### `CaptionComposer`

Biến dòng đoạn chốt và bản dịch thành `CaptionFrame`. Thuần, nhận thời gian qua tham số (không đọc đồng hồ hệ thống).

```swift
public struct CaptionLayout: Sendable, Hashable, Codable {
    public var maxLines = 2
    public var maxCharactersPerLine = 42     // ngân sách ký tự; RenderEngine vẫn co chữ thật
    public var minimumLineDuration: TimeInterval = 1.5
    public var clearAfterSilence: TimeInterval = 6
    public var holdBeforeShow: TimeInterval = 0   // "giữ dòng lại" 0...5 giây
    public var minimumConfidence = 0.5
}
public struct CaptionComposer: Sendable {
    public init(layout: CaptionLayout)
    public mutating func add(_ line: CaptionLine, language: CaptionLanguage, at now: Date)
    public mutating func block(lineID: UUID)              // người trực chặn dòng
    public mutating func clear()
    public mutating func frame(at now: Date) -> CaptionFrame   // gọi mỗi nhịp; áp giữ lại, cuộn, xoá khi lặng
    public func pending(at now: Date) -> [CaptionLanguage: [CaptionLine]]  // dòng đang bị giữ lại, cho màn điều khiển
}
```

Quy tắc:

1. Chỉ dòng đã chốt mới vào khung. **Dòng đã vào khung không bao giờ đổi chữ**; chỉ có thể bị đẩy lên rồi rời khung.
2. Dòng dài hơn ngân sách thì tách thành nhiều dòng: tiếng Việt ngắt ở ranh giới cụm (ưu tiên sau dấu câu, rồi trước các từ nối "và", "nhưng", "vì", "để", "mà", "thì", "là", "của", "trong"; không bao giờ tách giữa một mục của bảng thuật ngữ hay giữa một tên riêng có gạch nối như "Giê-ru-sa-lem"); tiếng Anh ngắt sau dấu câu rồi theo từ. Hai dòng liền nhau lệch độ dài không quá 2 lần khi có thể.
3. Dòng mới đẩy dòng cũ lên; quá `maxLines` thì dòng cũ nhất rời khung, nhưng không trước khi nó đã hiện đủ `minimumLineDuration` (dòng mới chờ trong hàng đợi).
4. Hàng đợi dài quá 3 dòng (người nói nhanh hơn tốc độ đọc): bỏ `minimumLineDuration` xuống 0,8 giây cho tới khi hàng đợi về 1.
5. Sau `clearAfterSilence` không có dòng mới: khung rỗng.
6. Đoạn có `confidence` dưới ngưỡng: không vào khung, vẫn trả trong `pending` kèm cờ để màn điều khiển hiện mờ.
7. Mỗi ngôn ngữ một hàng đợi độc lập.

### `CaptionRouting`

```swift
// `OutputTarget` của PR 1 thay bằng `OutputTarget` (CoreModel, TB.1) ở PR 2: cùng ba case program, broadcast, stage.
public enum SameLanguagePolicy: String, Sendable, Codable { case showOriginal, hide }
/// Với một đoạn lời gốc và ngôn ngữ đích: dịch máy, lấy Kinh Thánh, giữ nguyên, hay bỏ.
public enum CaptionPlan: Sendable, Hashable { case translate, scripture(ScriptureReference), passthrough, skip }
public func plan(for segment: TranscriptSegment, target: CaptionLanguage, policy: SameLanguagePolicy,
                 references: [SpokenReference]) -> CaptionPlan
```

Đoạn mà **toàn bộ** là lời đọc một câu Kinh Thánh ngay sau khi nêu địa chỉ thì `scripture`; đoạn chỉ nêu địa chỉ ("chúng ta mở Giăng 3:16") vẫn `translate`. Cách nhận "đang đọc câu vừa nêu": trong 20 giây sau một `SpokenReference`, đoạn có độ trùng âm tiết (đã `fold`) với nguyên văn câu đó trong bản dịch nguồn từ 70% trở lên. Hàm so trùng nhận nguyên văn qua tham số (TP.3 cấp từ `BibleStore`).

## PR 2: lệnh, trạng thái, cảnh (tệp nguy hiểm, không chạy song song với TZ.3)

### `ShowCommand.swift` (thêm case, không đổi tên case cũ)

```swift
case setCaptionsRunning(Bool)                    // bật, tắt phiên dịch
case setCaptionsPaused(Bool)                     // tạm dừng: không thu, không gửi tiếng
case setCaptionsVisible(OutputTarget, Bool)     // phụ đề có lên nơi này không
case setCaptionLanguage(OutputTarget, String)   // ngôn ngữ đích của nơi này ("vi", "en")
case updateCaptions(CaptionFrameSnapshot)        // dịch vụ phiên dịch đẩy khung mới
case clearCaptions
```

`CaptionFrameSnapshot` (`[String: [String]]`: mã ngôn ngữ tới các dòng chữ, cũ trước) đặt trong `CoreModel` (đầu ra đích dùng `OutputTarget` đã có từ TB.1) để `CoreModel` không phụ thuộc `LiveCaption`; `LiveCaption` có hàm chuyển `CaptionFrame` thành snapshot. Mã hoá JSON theo đúng kiểu các case đang có (khoá `"type"` bằng tên case). Ghi "thêm 6 case, không phá vỡ" trong mô tả PR.

### `ShowState.swift`

```swift
public var captions: CaptionState   // mặc định: tắt, không nơi nào hiện
public struct CaptionState: Sendable, Equatable {
    public var isRunning = false
    public var isPaused = false
    public var visible: Set<OutputTarget> = []                 // mặc định rỗng: phải bật có chủ ý
    public var language: [OutputTarget: String] = [.program: "vi", .broadcast: "en", .stage: "vi"]
    public var frame = CaptionFrameSnapshot()
}
```

### `ShowController`

- `updateCaptions` khi `isRunning == false` hoặc `isPaused == true`: `.ignored(.notLiveable)`.
- `setCaptionsRunning(false)` và `setCaptionsPaused(true)` xoá `frame`.
- `clearAll` và `clearLayer(.message)` xoá `frame` (không tắt phiên dịch).
- Đóng băng: đầu ra chính và cửa sổ phát giữ nguyên cả phụ đề (hành vi sẵn có của `publish()`). Tập dượt: phụ đề không ra `program` và `broadcast`, vẫn ra xem trước.
- Ghi `ServiceLog`: bật, tắt, tạm dừng phiên dịch (thêm ba loại sự kiện; **không** ghi nội dung phụ đề).
- Thêm `public var captionsShouldRest: Bool`: đúng khi mục đang chiếu là `Presentation` có `kind == .song`. Dịch vụ phiên dịch (TP.2) đọc cờ này để tự nghỉ; `CoreModel` không tự tắt gì.

### `SceneSink.swift`, `SceneResolver.swift`

- `ScenePublication` thêm `public var broadcast: RenderScene` (hình cho cửa sổ phát và camera ảo). Khi giải mã bản cũ thiếu trường này: lấy bằng `program`. `AppSceneSink` (TZ.1 đang gửi `program` cho vai `.broadcast`) đổi sang gửi `broadcast`.
- `SceneResolver`: với mỗi nơi trong `state.captions.visible` có dòng cho ngôn ngữ của nơi đó, thêm vào cuối `layers` một `RenderLayer(kind: .message, contentID: <UUID băm ổn định từ các dòng>, items: [...])`:
  - một `RenderItem.color` làm dải nền và một `RenderItem.text` cho các dòng (nối bằng xuống dòng), trong vùng `CaptionRegion`: ngang cách mép 5% (vùng an toàn), đáy cách mép dưới 5%, cao tối đa 18% khung vẽ. Vùng này phải được lấy qua **một hàm duy nhất** `captionFrame(for target: OutputTarget, canvas: PixelSize) -> PixelRect` trong `SceneResolver`. Từ TB.1 PR 1 (#41), hàm này gọi `activeLook(for:state:provider:theme:)` rồi `OutputLook.captionFrame(canvas:)`: đọc vùng `captions` của bố cục đang áp, bố cục không có vùng đó thì trả dải mặc định trên.
  - **Kiểu phụ đề (Phuoc chốt 2026-12-01: B và C là tuỳ chọn, thêm kiểu "Khối"; kiểu A bỏ).** Thêm vào `CoreModel` (cạnh `CaptionFrameSnapshot`, vì `CoreModel` không được import `LiveCaption`; sửa trong PR 2) kiểu `public enum CaptionStyle: String, Sendable, Hashable, Codable, CaseIterable { case band, outline, block }` và vào `CaptionState` trường `style: [OutputTarget: CaptionStyle]` (thiếu khoá thì `.band`; giải mã bản cũ thiếu trường thì rỗng). Lệnh mới `setCaptionStyle(OutputTarget, CaptionStyle)` trong `ShowCommand` (tệp nguy hiểm, thêm cùng đợt với các lệnh phụ đề khác). Gọi `r` là kết quả của `captionFrame(for:canvas:)`:
    - `.band` ("Dải ngang", kiểu B của mẫu): `RenderItem.color` than chì alpha 70% **suốt chiều rộng khung vẽ**, theo chiều dọc lấy đúng `r.minY...r.maxY`; chữ căn giữa trong `r`.
    - `.outline` ("Chữ viền", kiểu C): không có `RenderItem.color`; chữ trong `r` với `TextStroke` đen rộng 6% cỡ chữ và `TextShadow` đen alpha 60%, bán kính 8% cỡ chữ (hai kiểu này đã có trong `Document/TextStyle.swift`, không đổi hợp đồng).
    - `.block` ("Khối"): `RenderItem.color` than chì alpha 85% phủ **đúng** `r`, chữ nằm trong `r` trừ lề 4% mỗi cạnh; khối là một thành phần dàn được như module: vị trí và cỡ do vùng `captions` của Cảnh đầu ra quyết (TB.1), kéo đặt bằng trình soạn TB.2. Ở kiểu này số dòng tối đa không cố định là 2: `CaptionComposer` nhận ngân sách dòng `max(2, min(6, số dòng vừa chiều cao r))` và ngân sách ký tự theo chiều rộng `r` (đặt qua `CaptionLayout.maxLines` và `maxCharactersPerLine` đã có từ PR 1; nơi tính hai số này là dịch vụ phiên dịch ở tầng App, TP.2, vì bộ ghép dòng chạy ngoài `SceneResolver`; quy tắc "đã lên thì không sửa" giữ nguyên).
    - Chung cho ba kiểu: phông và màu chữ của ô thân trong mẫu trình bày đang dùng, cỡ 4,2% chiều cao khung (kiểu Khối: 4,2% hoặc nhỏ hơn để vừa bề ngang `r`, tối thiểu 70%), căn giữa.
    - Bố cục không có vùng `captions` mà kiểu là `.block`: dùng vùng mặc định của `captionFrame` (giống dải dưới) để không bao giờ mất phụ đề.
  - `transition` của lớp phụ đề: cắt (không hoà tan) để chữ không nhoè khi cuộn.
- `RenderScene.swift` **không đổi**. Kiểm lại rằng `RenderEngine` vẽ đúng lớp `message` nằm trên `slide` và đổi `contentID` của lớp này không kích hoạt chuyển cảnh của lớp `slide` (nếu không đúng: dừng, báo coordinator, không tự sửa hợp đồng).
- Màn hình nhắc: nếu `.stage` trong `visible`, vùng ghi chú của `StageLayout` nhường chỗ cho phụ đề.

## Tiêu chí nghiệm thu

1. `LiveCaption` build và test trên Linux, không import khung Apple. Ít nhất **90 test**: 40 cho `SpokenReferenceDetector` (cả hai tiếng, có 10 ca "không được nhận nhầm": "anh Giăng đi chợ", "Mark said", "the acts of kindness"), 25 cho `CaptionComposer` (đủ 7 quy tắc, dùng đồng hồ giả), 15 cho `Glossary`, 10 cho định tuyến.
2. Tách dòng tiếng Việt: bộ 30 câu giảng mẫu trong `Tests/LiveCaptionTests/Fixtures/` không câu nào bị tách giữa tên riêng có gạch nối hay giữa mục bảng thuật ngữ; không dòng nào vượt ngân sách.
3. Tính chất "đã lên thì không sửa": test sinh ngẫu nhiên 1.000 chuỗi sự kiện, mọi `CaptionLine.id` xuất hiện trong hai khung liên tiếp có cùng `text`.
4. `ShowCommand` mới mã hoá và giải mã ổn định (thêm vào `ShowCommandCodingTests`); JSON của các lệnh cũ không đổi một byte (test ảnh chụp sẵn có vẫn xanh).
5. `SceneResolver`: test ảnh chụp cảnh (quy trình của T1.5) cho bốn trường hợp: không phụ đề, phụ đề trên `program`, chỉ trên `broadcast`, đang Tập dượt; trường hợp `program` chụp đủ ba kiểu `band`, `outline`, `block` (kiểu Khối ở một vùng lệch phải, cao 30% khung). `SceneResolverPerformanceTests` không chậm đi quá 10%.
6. Mặc định sau khi nâng cấp: không nơi nào hiện phụ đề, cảnh xuất ra giống hệt trước (test so `ScenePublication.program` trước và sau với `CaptionState` mặc định).
7. `scripts/check.sh --quick` xanh, test lặp 3 lần.

## Danh sách thử tay trên Mac

PR 1: không đụng macOS. PR 2 (qua CI macOS và một phiên ngắn): 1. Mở ứng dụng, chiếu một bài hát, hình không đổi so với trước. 2. Dùng lệnh gỡ lỗi tạm (chỉ trong bản Debug, menu Gỡ lỗi, "Phụ đề thử") đẩy 5 dòng mẫu Việt và Anh. 3. Bật phụ đề cho đầu ra chính: dải phụ đề hiện, 2 dòng, cuộn đúng. 4. Bật Cửa sổ phát (nếu TZ.1 đã merge): thấy tiếng Anh ở đó, tiếng Việt ở đầu ra chính. 5. `F2` xoá chữ: phụ đề còn. `clearAll`: phụ đề mất. 6. Đóng băng rồi đẩy dòng mới: đầu ra đứng yên.
