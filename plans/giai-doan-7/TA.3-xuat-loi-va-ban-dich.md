# TA.3 Xuất lời và bản dịch có mốc giờ (Bản chép buổi nhóm)

**Model:** Opus 5.5 · **Nguồn:** đề xuất 17 ở `docs/de-xuat.md`; N13 ở `plans/doi-chieu-ke-hoach-goc-2026-12-16.md`; Phuoc 2026-12-17 · **Phụ thuộc:** TP.3a, TP.4 (đã merge) · **Ước lượng:** PR 1 Linux 1,5 ngày; PR 2 Mac 1 ngày · **Chia PR:** PR 1 lõi (code ngay), PR 2 Mac (nút Xuất nằm trong mẫu M1 của TS.1).

## 1. Mục tiêu

Sau buổi nhóm có một **Bản chép buổi nhóm**: lời gốc và bản dịch, có mốc giờ chính xác, xuất được thành:

- phụ đề `.srt`, `.vtt` cho bản ghi hình (một ngôn ngữ mỗi tệp);
- văn bản song ngữ (`.txt`, `.md`) để đăng lại bài giảng hoặc soát bản dịch.

## 2. Cái đã có và còn thiếu

`App/TrinhChieu/Interpretation/TranscriptLog.swift` đã tự ghi `Phiên dịch <ngày giờ>.txt` vào Tài liệu › TrinhChieu › Phiên dịch: câu gốc (`recordSource`), dòng dịch đã chốt (`record(_ frame:)`), dòng đánh dấu (`mark`). Thiếu: mốc giờ máy đọc được, liên hệ giữa câu gốc và bản dịch, bộ xuất phụ đề, chỗ bấm xuất, công tắc tắt.

Lõi đã có để dùng lại: `SourceUnit` (`id`, `startTime`, `endTime`, `language`, `text`), `CaptionLine` (`id`, `text`, `origin`, `readyAt`), `CaptionSessionEvent.unit`.

## 3. Quyết định

- **Ghi thêm tệp `.jsonl` cạnh tệp `.txt`** (cùng tên, đuôi khác). Tệp `.txt` giữ nguyên cho người đọc. Lý do và phương án bị loại ở `README.md` mục 3.
- **Nơi lưu không đổi:** ngoài thư viện, nên không đi theo iCloud Drive của thư viện, không vào gói mang đi.
- **Tôn trọng Tạm dừng:** khi phiên dịch tạm dừng, không có dòng nào được ghi (đã đúng với `.txt` vì phiên không phát sự kiện); tệp `.jsonl` ghi thêm dòng `mark` "Tạm dừng", "Tiếp tục" để bộ xuất không kéo dài phụ đề qua khoảng lặng.
- **Công tắc "Lưu lời buổi nhóm"** ở Cài đặt › Phiên dịch, mặc định bật (giữ hành vi hiện tại). Tắt thì không ghi cả hai tệp.

## 4. PR 1 (Linux): lõi

Thư mục mới `Packages/TrinhChieuCore/Sources/LiveCaption/Transcript/`. Không thêm target, không thêm phụ thuộc.

### 4.1 Mô hình và mã hoá dòng

```swift
/// Một dòng của Bản chép buổi nhóm. Mỗi dòng một đối tượng JSON trong tệp `.jsonl`.
public struct TranscriptEntry: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable { case header, source, translation, mark }
    public var kind: Kind
    public var at: Date                  // giờ máy lúc ghi
    public var start: Date?              // lúc bắt đầu nói (source) hoặc lúc dòng dịch lên màn (translation)
    public var end: Date?                // source: lúc hết câu; translation: nil, bộ xuất tự tính
    public var language: CaptionLanguage?
    public var text: String
    public var unitID: UUID?             // câu gốc; dòng dịch mang id câu gốc nó dịch khi biết
    public var lineID: UUID?             // CaptionLine.id, để một dòng sửa lại thay dòng cũ
    public var speaker: String?          // TA.4 điền; thiếu thì không có
    public var note: String?             // mark: "Người nói mới", "Tạm dừng", "Tiếp tục", "Đổi chiều"
}

public enum TranscriptCoding {
    public static let version = 1
    /// Một dòng JSON kết thúc bằng "\n"; khoá sắp theo thứ tự cố định; ngày ISO 8601 có mili giây.
    public static func encodeLine(_ entry: TranscriptEntry) -> Data
    /// Đọc khoan dung: dòng hỏng, dòng cắt cụt ở cuối tệp, khoá lạ đều bỏ qua và đếm vào `skipped`.
    public static func decode(_ data: Data, maxEntries: Int = 200_000) -> TranscriptDocument
}

public struct TranscriptDocument: Sendable, Hashable {
    public var header: TranscriptEntry?          // dòng đầu: hướng dịch, phiên bản
    public var entries: [TranscriptEntry]        // đã sắp theo `start ?? at`, ổn định
    public var skipped: Int
    public var languages: [CaptionLanguage]      // theo thứ tự xuất hiện
}
```

Ghép dòng dịch với câu gốc: `CaptionLine.id` được suy ra từ `id` câu gốc (`CaptionComposer.partID(_:index:)`). Thread code đọc `CaptionComposer.swift` và thêm hàm công khai `CaptionComposer.unitID(ofLine:candidates:)` hoặc cách tương đương để tìm câu gốc của một dòng; nếu không suy ngược được chắc chắn thì `unitID` để nil và bộ xuất ghép theo thời gian (dòng dịch thuộc câu gốc gần nhất kết thúc trước `start` của nó, cùng hướng dịch). **Không đổi cách sinh id hiện có.**

Dòng cùng `lineID` xuất hiện lại (bản dịch được sửa, TP.3b `revise`): dòng sau thay dòng trước khi đọc.

### 4.2 Bộ dựng phụ đề

```swift
public struct SubtitleCue: Sendable, Hashable { public var index: Int; public var start: Double; public var end: Double; public var text: String }

public struct SubtitleOptions: Sendable, Hashable {
    public var maxCharactersPerLine = 42
    public var maxLines = 2
    public var minDuration = 1.2
    public var maxDuration = 7.0
    public var gap = 0.08                 // khoảng hở tối thiểu giữa hai phụ đề
    public var charactersPerSecond = 17.0 // dùng khi phải tự tính lúc hết
    public init() {}
}

public enum TranscriptExport {
    /// Phụ đề của một ngôn ngữ. `origin` là lúc bản ghi hình bắt đầu; dòng trước `origin` bị bỏ, dòng vắt qua thì cắt.
    public static func cues(_ document: TranscriptDocument, language: CaptionLanguage, origin: Date, options: SubtitleOptions = .init()) -> [SubtitleCue]
    public static func srt(_ cues: [SubtitleCue]) -> String     // "00:01:02,345 --> 00:01:05,000", CRLF
    public static func vtt(_ cues: [SubtitleCue]) -> String     // "WEBVTT" + dấu chấm cho mili giây
    /// Văn bản song ngữ: mỗi câu gốc một đoạn, bản dịch ngay dưới, mốc "[09:12:05]" theo `timeZone`; dòng mark thành "--- … ---".
    public static func text(_ document: TranscriptDocument, timeZone: TimeZone) -> String
    /// Markdown: bảng hai cột Gốc | Dịch, mỗi người nói một tiêu đề khi có `speaker`.
    public static func markdown(_ document: TranscriptDocument, timeZone: TimeZone) -> String
}
```

Quy tắc phụ đề:

- Lấy dòng `source` khi `language` là ngôn ngữ nói, dòng `translation` khi là ngôn ngữ đích.
- Lúc hết của một dòng: `end` nếu có; không thì `min(start của dòng kế − gap, start + max(minDuration, số ký tự / charactersPerSecond))`, kẹp trong `maxDuration`. Dòng `mark` "Tạm dừng" chặn mọi phụ đề đang mở.
- Dòng dài hơn `maxCharactersPerLine × maxLines` tách thành nhiều phụ đề nối tiếp, chia thời gian theo số ký tự; ngắt ở dấu câu rồi tới dấu cách; không ngắt giữa một chữ tiếng Việt (dùng `TextWords.split`).
- Hai phụ đề không bao giờ chồng giờ; phụ đề rỗng sau khi cắt khoảng trắng bị bỏ.
- Ký tự `-->` trong lời bị đổi thành `->` (tránh phá cú pháp); thẻ `<…>` trong VTT được thoát.
- Số thứ tự liên tục từ 1.

### 4.3 Bộ ghi thuần

```swift
/// Giữ trạng thái "dòng nào đã ghi" để App chỉ việc nối Data vào tệp. Thuần, không đụng đĩa.
public struct TranscriptRecorder: Sendable {
    public init(direction: String, startedAt: Date)
    public mutating func header() -> Data
    public mutating func source(_ unit: SourceUnit, sessionStart: Date, speaker: String?) -> Data
    /// So khung mới với khung trước theo `CaptionLine.id`; chỉ trả dòng mới hoặc dòng đổi chữ.
    public mutating func frame(_ frame: CaptionFrame, at now: Date) -> Data
    public mutating func mark(_ note: String, at now: Date) -> Data
}
```

`SourceUnit.startTime` là giây của phiên: `start = sessionStart + startTime`. Bộ ghi giữ tối đa 64 `lineID` gần nhất mỗi ngôn ngữ để không lớn dần.

## 5. Độ bền

- Mọi hàm không ném lỗi. Tệp 0 byte, tệp không phải JSON, tệp cắt giữa dòng (app sập khi đang ghi): đọc được phần lành.
- Trần đọc: 64 MB (qua `BoundedFileReader`) và 200 000 dòng; vượt thì cắt và báo `skipped`.
- Ghi tệp (PR 2) ở hàng đợi nền của `TranscriptLog`, lỗi ghi chỉ vào nhật ký `caption`, không báo lên màn điều khiển quá một lần mỗi phiên.
- Nội dung lời nói **không** ghi vào `os.Logger` ở mức công khai.

## 6. Test bắt buộc (PR 1)

`LiveCaptionTests/TranscriptTests.swift`:

1. Mã hoá rồi đọc lại 1 000 dòng: bằng nhau; khoá theo thứ tự cố định (so chuỗi mẫu).
2. Tệp hỏng (dùng `CorruptCorpus`): cắt cụt, chèn byte rác giữa tệp, dòng dài 5 MB, UTF-8 sai: không sập, dòng lành còn nguyên, `skipped` đúng.
3. Dòng cùng `lineID` lặp: giữ bản sau.
4. SRT mẫu so từng byte (CRLF, dấu phẩy mili giây); VTT mẫu so từng byte.
5. Không chồng giờ: sinh ngẫu nhiên có hạt giống 500 dòng, kiểm `cue[i].end <= cue[i+1].start`.
6. Dòng dài 300 ký tự tiếng Việt: tách đúng trần, không cắt giữa chữ, tổng thời gian giữ nguyên.
7. `origin` giữa buổi: dòng trước bị bỏ, mốc đầu không âm.
8. "Tạm dừng" rồi "Tiếp tục" cách 10 phút: không phụ đề nào vắt qua.
9. Văn bản song ngữ: câu gốc và bản dịch đứng cạnh nhau khi có `unitID`; khi thiếu thì ghép theo thời gian đúng.
10. `-->` và `<b>` trong lời không phá tệp.
11. Hiệu năng (chỉ cảnh báo): 20 000 dòng (buổi 3 giờ) đọc và dựng SRT dưới 300 ms.

Mẫu test là câu tự đặt, không lấy từ bài giảng thật.

## 7. PR 2 (Mac), gọn

- `TranscriptLog` dùng `TranscriptRecorder`: mở thêm tệp `.jsonl` cùng tên, nối `Data` trả về; `mark` cho Người nói mới, Tạm dừng, Tiếp tục, Đổi chiều.
- `AppSettings`/`InterpretationSettings`: thêm `saveTranscript` (mặc định `true`, giải mã khoan dung); công tắc ở Cài đặt › Phiên dịch theo mẫu M6.
- Bảng Phiên dịch: nút "Xuất lời buổi này…" (bật sau khi Tắt); màn Nhật ký buổi nhóm (TS.1 PR 2): mục "Bản chép buổi nhóm" khi có tệp cùng ngày.
- Hộp xuất: chọn loại (`.srt`, `.vtt`, `.txt`, `.md`), ngôn ngữ (với phụ đề), mốc gốc ("Lúc bắt đầu ghi hình" khi có bản ghi cùng buổi của TG.1, "Lúc bật phiên dịch", hoặc nhập giờ).

### Danh sách thử tay

1. Bật phiên dịch 3 phút, Tắt: trong thư mục Phiên dịch có cả `.txt` và `.jsonl`.
2. Xuất `.srt` tiếng Anh, mở cùng bản ghi hình bằng trình phát bất kỳ: chữ lệch tiếng dưới 1 giây.
3. Bấm Tạm dừng 30 giây giữa chừng: không có phụ đề trong khoảng đó.
4. Bấm "Người nói mới": văn bản song ngữ có dòng đánh dấu.
5. Tắt "Lưu lời buổi nhóm", chạy lại: không tệp nào được tạo.
6. Thoát app bằng Buộc thoát khi đang ghi, mở lại, xuất tệp dở: ra được phần đã ghi.
7. Ổ đầy hoặc thư mục bị khoá: phiên dịch vẫn chạy, chỉ có một cảnh báo nhẹ.

## 8. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 11 nhóm test đạt, bản đồ mã cập nhật (`LiveCaption/CLAUDE.md`), có `.changes/`. PR 2: bảy bước thử tay đạt.

## 9. Không làm

- Tự gắn phụ đề vào tệp ghi hình (để sau TG.1).
- Sửa lời trong app trước khi xuất (người dùng sửa tệp bằng trình soạn văn bản).
- Tóm tắt bài giảng bằng AI.
