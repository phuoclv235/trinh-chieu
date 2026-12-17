# TA.5 Tìm theo nghĩa (bài hát, Kinh Thánh)

**Model:** Opus 5.5 · **Nguồn:** giai đoạn 7 của kế hoạch gốc; N12 ở `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` ("tìm theo nghĩa cần mô hình nhúng"); Phuoc 2026-12-17 · **Phụ thuộc:** `LibraryIndex` (T1.1), Tìm mọi thứ ⌘F (T1.25), đã merge · **Ước lượng:** PR 1 Linux 1,5 ngày; PR 2 Linux 1,5 ngày; PR 0 bản thử Mac nửa ngày; mẫu M4; PR 3 Mac 2 ngày.

## 1. Mục tiêu

Người soạn gõ ý, không gõ đúng chữ: "bài hát về sự bình an khi lo lắng", "câu Kinh Thánh nói về tha thứ", và nhận được bài hát, câu Kinh Thánh liên quan dù lời không chứa đúng các từ đó. Hiện `LibraryIndex.search` ghép mọi từ bằng VÀ theo tiền tố: thiếu một từ là không ra gì.

Nguyên tắc:

1. **Không làm chậm và không làm đổi kết quả tìm thường.** Kết quả khớp chữ luôn đứng trước; phần "gần nghĩa" là nhóm riêng bên dưới, có nhãn.
2. **Chạy được khi mất mạng** ở mức cơ bản.
3. **Không gửi lời bài hát hay câu tìm kiếm ra ngoài** khi Phuoc chưa đồng ý (README mục 6 câu 3).
4. Dựng chỉ mục ở nền, ưu tiên thấp, không chạy khi đang nhóm.

## 2. Mô hình nhúng: điều biết và chưa biết

- `NLEmbedding` của Apple (từ, câu): theo trí nhớ của tôi không có tiếng Việt. **Không dựa vào.**
- `NLContextualEmbedding` (macOS 14 trở lên): theo tài liệu Apple, mô hình chữ Latin phủ 20 ngôn ngữ; tôi nhớ có tiếng Việt nhưng **chưa kiểm được** (container là Linux). Cho vectơ theo từng mảnh từ, phải tự lấy trung bình thành vectơ câu; không huấn luyện cho so nghĩa câu nên chất lượng chưa biết; phải tải tài nguyên lần đầu (`requestAssets`).
- Claude không có API nhúng. Gemini có; dùng được nhưng là gửi nội dung ra ngoài.

Vì vậy thiết kế hai tầng, tầng nào cũng tự đứng được:

| Tầng | Là gì | Cần gì | PR |
| --- | --- | --- | --- |
| **1. Tìm rộng** | Bảng chủ đề và từ gần nghĩa mở rộng câu hỏi; tìm kiểu HOẶC, xếp theo `bm25` có trọng số | Không gì cả; chạy trên Linux | PR 1 |
| **2. Tìm bằng vectơ** | Kho vectơ + giao thức `TextEmbedding`; bộ nhúng cắm vào sau | Một bộ nhúng: băm tất định (có sẵn), `NLContextualEmbedding` (nếu bản thử đạt), hoặc API (nếu Phuoc cho) | PR 2, PR 0, PR 3 |

## 3. PR 1 (Linux): Tìm rộng

### 3.1 Bảng chủ đề

Tệp mới `LibraryIndex/Semantic/TopicLexicon.swift` và tài nguyên `LibraryIndex/Resources/topics.json` (thêm `resources: [.process("Resources")]` cho target `LibraryIndex` trong `Package.swift`).

```swift
public struct TopicLexicon: Sendable {
    public struct Topic: Sendable, Hashable, Codable { public var id: String; public var vi: [String]; public var en: [String] }
    public struct Term: Sendable, Hashable { public var text: String; public var weight: Double; public var isOriginal: Bool }
    public init(topics: [Topic])
    public static let bundled: TopicLexicon               // nạp lười; tệp hỏng hay thiếu thì bảng rỗng, không sập
    /// Từ gốc của câu hỏi (trọng số 1,0) + từ cùng chủ đề (0,35), bỏ từ dừng, tối đa `limit` từ.
    public func expand(_ query: String, limit: Int = 24) -> [Term]
}
```

- `topics.json`: khoảng 60 đến 80 chủ đề thờ phượng và giảng dạy (bình an, tha thứ, đức tin, hy vọng, cảm tạ, ăn năn, thập tự giá, phục sinh, Giáng Sinh, Tiệc Thánh, báp-têm, truyền giáo, gia đình, hôn lễ, tang lễ, chữa lành, dâng hiến…). Mỗi chủ đề 6 đến 15 từ hoặc cụm từ tiếng Việt và tiếng Anh. Thread code soạn bản đầu bằng thuật ngữ Tin Lành theo `docs/thuat-ngu.md` và Kinh Thánh bản 1925 (ví dụ "yên ủi", "sự bình an", "tha thứ", "tội lỗi", "ân điển", "đức tin"); **Phuoc xem lại tệp này trong PR** vì đây là nội dung, không phải mã.
- Khớp chủ đề: so trên chữ đã gộp dấu (`VietText.foldLoose`); một cụm của chủ đề xuất hiện trong câu hỏi thì cả chủ đề được thêm.
- Từ dừng tiếng Việt và tiếng Anh (bài, hát, câu, về, nói, của, là, the, about, song, verse…) không dùng để tìm; danh sách nhỏ, đặt trong cùng tệp JSON.

### 3.2 Tìm HOẶC trong chỉ mục

Thêm vào `LibraryIndex` (không đổi `search` hiện có, không đổi `indexVersion`):

```swift
extension LibraryIndex {
    /// Tìm kiểu HOẶC: mục chứa ít nhất `minimumMatch` từ. Điểm = bm25 (trọng số cột như `search`) nhân trọng số từ.
    /// Trả rỗng khi `terms` rỗng. Không ném với từ lạ; ký tự đặc biệt của FTS5 được bọc nháy như `matchExpression`.
    public func searchAny(_ terms: [TopicLexicon.Term], kinds: Set<IndexKind>, minimumMatch: Int = 1, limit: Int = 50) throws -> [SearchHit]
}
```

Cách làm gợi ý: biểu thức FTS5 `"t1"* OR "t2"* …`, lấy tối đa `limit × 4` dòng theo `bm25`, rồi tính lại điểm trong Swift theo số từ gốc và từ mở rộng khớp (đọc lại `title`, `subtitle`, đoạn `body` đã gộp dấu). Mục chỉ khớp từ mở rộng mà không khớp từ gốc nào bị nhân 0,5. Thread code được chọn cách khác miễn đạt test.

### 3.3 Gắn vào Tìm mọi thứ

`LibraryStore+EverythingSearch.swift`, `Search/EverythingSearchModels.swift`:

```swift
public struct RelatedResult: Sendable, Hashable { public var songs: [EverythingRow]; public var verses: [EverythingRow] }

extension LibraryStore {
    /// Nhóm "Gần nghĩa" của một câu hỏi: không chứa mục đã có trong `exact`. Chạy ngoài luồng chính; lỗi thì trả rỗng.
    public func searchRelated(_ query: String, translation: BibleTranslation?, excluding exact: EverythingResult, limit: Int = 12) async -> RelatedResult
}
```

`searchEverything` giữ nguyên chữ ký và kết quả. Giao diện (PR 3) gọi `searchRelated` sau, khi người dùng bật "Tìm theo nghĩa" hoặc khi kết quả khớp chữ ít hơn 3.

## 4. PR 2 (Linux): kho vectơ

Target mới `SemanticSearch` (chỉ phụ thuộc `VietText`), có `CLAUDE.md` của module, thêm vào `docs/ban-do-ma.md` và `docs/kien-truc.md` mục 3. `LibraryStore` phụ thuộc thêm target này.

```swift
public protocol TextEmbedding: Sendable {
    var modelID: String { get }              // vào tên tệp kho; đổi mô hình là kho mới
    var dimension: Int { get }
    /// Vectơ đã chuẩn hoá độ dài 1. Ném lỗi thì mẻ đó bị bỏ qua, lần sau thử lại.
    func embed(_ texts: [String]) async throws -> [[Float]]
}

/// Bộ nhúng tất định không cần mô hình: băm từ và cặp từ đã gộp dấu vào `dimension` ô, trọng số log, chuẩn hoá.
/// Dùng cho test trên Linux và làm dự phòng khi không có bộ nhúng thật.
public struct HashingEmbedding: TextEmbedding { public init(dimension: Int = 256) }

public struct EmbeddingRecord: Sendable, Hashable { public var id: String; public var kind: String; public var stamp: String }

public actor EmbeddingStore {
    public init(fileURL: URL, modelID: String, dimension: Int)       // `.cache/embeddings/<modelID>.tcvec`
    public func load() async                                          // tệp thiếu, hỏng, sai phiên bản, sai chiều: bắt đầu rỗng, đổi tên tệp cũ thành .bad
    public func stamps(kind: String) -> [String: String]              // để chỉ nhúng phần chênh, như LibraryIndex.modificationStamps
    public func upsert(_ items: [(EmbeddingRecord, [Float])])
    public func remove(ids: [String])
    public func save() async throws                                   // ghi nguyên tử (tệp tạm rồi đổi tên)
    public func nearest(to query: [Float], kinds: Set<String>, limit: Int, minimumScore: Float = 0.25) -> [(id: String, score: Float)]
    public var count: Int { get }
}

public enum RankFusion {
    /// Trộn hai danh sách theo thứ hạng nghịch đảo (k = 60), giữ thứ tự ổn định khi bằng điểm.
    public static func merge(_ lists: [[String]], limit: Int) -> [String]
}
```

- Định dạng tệp: đầu tệp (chữ ký `TCVEC1`, số chiều, số dòng, độ dài `modelID`), bảng mã và dấu sửa, rồi vectơ lượng tử hoá `Int8` (nhân 127). 35 000 câu × 512 chiều khoảng 18 MB. Đây là bộ đệm trong `.cache/`, xoá đi dựng lại được, **không phải định dạng tệp của thư viện** (không cần migration, không cần `.bak`); vẫn ghi một đoạn ngắn vào `docs/dinh-dang-tep.md` phần bộ đệm.
- `nearest`: tích vô hướng vét cạn trên `Int8` (cộng dồn `Int32`), không cần chỉ mục gần đúng ở cỡ này.
- Trần: 200 000 vectơ, 1 024 chiều; đọc tệp có trần 256 MB.
- `LibraryStore` thêm `rebuildEmbeddings(using:translation:isBusy:)`: lấy phần chênh theo `stamps`, nhúng từng mẻ 64, giữa các mẻ kiểm `isBusy()` (đang nhóm thì dừng, lần sau làm tiếp) và `Task.isCancelled`; và `searchSemantic(_:using:kinds:limit:)` trộn với Tìm rộng bằng `RankFusion`.

## 5. PR 0 (Mac): bản thử `NLContextualEmbedding`

Công cụ dòng lệnh nhỏ trong `Tools/` (không vào app), chạy trên Mac của Phuoc qua Remote Control:

1. `NLContextualEmbedding(language: .vietnamese)` có trả mô hình không; `hasAvailableAssets`, cỡ tải, số chiều.
2. Nhúng 200 câu Kinh Thánh bản 1925 và 50 dòng lời bài hát (lấy từ thư viện của Phuoc, không ghi ra repo), đo thời gian mỗi câu và RAM.
3. 30 câu hỏi mẫu soạn sẵn kèm đáp án mong đợi (đặt trong `Tools/`, câu hỏi tự đặt): tính tỉ lệ đáp án nằm trong 5 kết quả đầu, so với Tìm rộng và `HashingEmbedding`.

Kết quả ghi vào `docs/ket-qua-ban-thu-tim-theo-nghia.md`. **Ngưỡng để dùng:** có tiếng Việt, hơn Tìm rộng ít nhất 15 điểm phần trăm ở "trong 5 kết quả đầu", dưới 20 ms mỗi câu trên M1 Pro. Không đạt thì phát hành với Tìm rộng, và hỏi lại Phuoc về phương án API.

## 6. Độ bền

- Mọi đường tìm theo nghĩa lỗi (tệp kho hỏng, bộ nhúng ném lỗi, tài nguyên chưa tải) thì nhóm "Gần nghĩa" trống; tìm thường không bị ảnh hưởng.
- Dựng chỉ mục không bao giờ giữ luồng chính; huỷ được; không chạy khi đang nhóm; tốn tối đa một lõi.
- Câu hỏi dài trên 500 ký tự: cắt.
- Thư viện đổi trong lúc dựng: phần chênh được nhúng ở lần chạy kế.

## 7. Test bắt buộc

PR 1 (`LibraryIndexTests`, `LibraryStoreTests`):

1. `expand`: "bài hát về sự bình an" ra từ gốc "bình", "an" trọng số 1 và từ chủ đề; từ dừng bị bỏ; không dấu ("binh an") cho cùng kết quả.
2. `topics.json` hợp lệ: mã không trùng, không cụm rỗng, không từ dừng nằm trong chủ đề; tệp hỏng cho bảng rỗng.
3. `searchAny`: chỉ mục mẫu 200 bài tự đặt; bài khớp 3 từ gốc đứng trên bài khớp 1; bài chỉ khớp từ mở rộng đứng dưới; `minimumMatch`.
4. Ký tự đặc biệt (`"`, `*`, `(`, `NEAR`, `OR` viết hoa) không gây lỗi cú pháp FTS5.
5. `searchRelated` không trả mục đã có trong kết quả khớp chữ; `searchEverything` cho kết quả y như trước PR (test sẵn có không đổi).
6. Hiệu năng (chỉ cảnh báo): chỉ mục 5 000 bài + 31 000 câu, `searchAny` 12 từ dưới 80 ms.

PR 2 (`SemanticSearchTests`):

7. `HashingEmbedding` tất định, độ dài 1, hai câu chung nhiều từ gần hơn hai câu không chung từ.
8. `EmbeddingStore`: thêm, sửa, xoá, lưu, nạp lại ra đúng thứ tự `nearest`; sai số lượng tử hoá dưới 0,02.
9. Tệp hỏng (`CorruptCorpus`), cắt cụt, sai chữ ký, sai số chiều, 0 byte: bắt đầu rỗng, không sập, tệp cũ thành `.bad`.
10. Bộ nhúng giả ném lỗi ở mẻ thứ hai: mẻ một được lưu, lần sau chỉ nhúng phần còn lại.
11. `isBusy` trả đúng giữa chừng: dừng, không mất phần đã làm.
12. `RankFusion`: ổn định, không trùng, đúng `limit`.
13. Hiệu năng (chỉ cảnh báo): 35 000 vectơ 512 chiều, `nearest` dưới 30 ms; nạp tệp dưới 150 ms.

## 8. PR 3 (Mac), gọn

Sau mẫu M4 và kết quả PR 0:

- Tìm mọi thứ ⌘F và ô tìm của Thư viện, bảng Kinh Thánh: nhóm "Gần nghĩa" dưới kết quả khớp chữ, mỗi dòng có nhãn nhỏ "gần nghĩa"; công tắc "Tìm theo nghĩa" (nhớ theo máy).
- Nếu PR 0 đạt: `NLContextualEmbedder` (cài `TextEmbedding`) trong `App/`, tải tài nguyên có tiến độ, dựng kho ở nền; trạng thái ở Cài đặt › Thư viện ("Chỉ mục theo nghĩa: 12 400 / 35 000").
- Gõ tới đâu tìm tới đó: tìm thường ngay; "Gần nghĩa" sau khi ngừng gõ 250 ms, huỷ truy vấn cũ.

### Danh sách thử tay

1. ⌘F gõ "bình an": bài có chữ "bình an" đứng trên; nhóm Gần nghĩa có bài nói về yên ủi, lo lắng.
2. Gõ "tha thu" không dấu: như có dấu.
3. Gõ đúng tên một bài: kết quả như trước, không chậm hơn.
4. Tắt "Tìm theo nghĩa": nhóm Gần nghĩa mất.
5. Bảng Kinh Thánh gõ "chăn chiên": có Thi Thiên 23, Giăng 10.
6. Đang dựng chỉ mục thì bắt đầu chiếu: việc dựng dừng (xem trạng thái), đầu ra không giật.
7. Xoá thư mục `.cache/embeddings/`: app mở bình thường, tự dựng lại.

## 9. Tiêu chí xong

PR 1, PR 2: `scripts/check.sh --quick` xanh, test đạt, bản đồ mã, `.changes/`. PR 0: tệp kết quả có số đo và kết luận. PR 3: bảy bước thử tay.

## 10. Không làm

- Nhúng qua API khi chưa có lời đồng ý của Phuoc.
- Hỏi đáp bằng lời tự nhiên ("soạn giúp chương trình về chủ đề…"): thuộc trợ lý soạn TA.2.
- Tìm theo nghĩa trong media.
