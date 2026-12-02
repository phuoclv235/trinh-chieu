# TP.3b Chốt câu sớm, nhận ngôn ngữ và bộ dịch

**Model:** Opus 5.5 · **Phụ thuộc:** TP.3a (`CaptionSession`, `SentenceAssembler`, đã merge), kết quả TP.0 (2026-12-02) · **Ước lượng:** PR 1 một ngày rưỡi, PR 2 hai ngày · **Chạy:** Linux cả hai PR · **Chia PR:** hai PR. Không đụng tệp nguy hiểm, không thêm thư viện.

## 1. Kết quả TP.0 dẫn tới task này

Số đo của thread Mac (chi tiết ở `docs/ket-qua-ban-thu-phien-dich.md` khi tệp đó vào `main`):

| Điều đo được | Hệ quả |
| --- | --- |
| Dịch bằng Claude Haiku: trễ trung vị 0,8 đến 1,6 giây, khoảng 0,03 đến 0,05 USD mỗi giờ. Sonnet cùng tốc độ, đắt khoảng 19 lần | **Bộ dịch mặc định: Haiku.** Sonnet là lựa chọn trong Cài đặt, không mặc định |
| Gemini Live gửi bản nháp mỗi 0,1 giây nhưng 10 đến 30 giây mới chốt một câu | Chờ câu chốt thì phụ đề trễ 10 đến 30 giây, trượt xa cổng "dưới 4 giây". Phải tự chốt sớm từ bản nháp |
| Chế độ tự nhận Anh, Việt không gắn nhãn ngôn ngữ | Phải tự nhận ngôn ngữ từng câu ở phía Hệ thống |
| Soniox, Deepgram, Speechmatics chưa đo (chưa có khoá) | Bộ nhận dạng **chưa chốt hẳn**. Lõi của task này không phụ thuộc nhà cung cấp, nên vẫn dùng được khi đổi |

## 2. Phương án chống trễ

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Chờ bộ nhận dạng chốt câu rồi mới dịch | Chữ không bao giờ sửa lại | Trễ 10 đến 30 giây với Gemini: không dùng được |
| B. Dịch mọi bản nháp | Nhanh nhất | Mỗi câu dịch hàng chục lần: tốn gấp nhiều lần, chữ trên màn nhảy liên tục, dễ vượt giới hạn tần suất của dịch vụ |
| **C. Tự chốt sớm phần đã ổn định của bản nháp, cắt ở ranh giới cụm, dịch mỗi cụm một lần; chỉ sửa lại khi bộ nhận dạng đổi nhiều** | Trễ dự kiến 2,5 đến 4 giây từ lúc nói tới lúc có chữ dịch; mỗi cụm dịch một lần; chạy với mọi nhà cung cấp | Cụm ngắn hơn câu nên bản dịch có lúc kém tự nhiên hơn dịch cả câu; đôi khi một dòng được sửa lại sau khi đã hiện |
| D. Đổi sang nhà cung cấp chốt câu nhanh (Soniox, Deepgram) | Có thể giải quyết tận gốc, có sẵn nhãn ngôn ngữ | Chưa đo, cần khoá dùng thử từ Phuoc; chưa biết chất lượng tiếng Việt |

**Chọn C ngay, và vẫn đo D** khi có khoá: C là lớp chung nên D đến sau chỉ làm trễ giảm thêm, không bỏ gì đi.

## 3. PR 1: `DraftStabilizer` và `LanguageGuesser` (thuần Swift)

### 3.1 `DraftStabilizer`

Đứng giữa bộ nhận dạng và `SentenceAssembler`. Vào: mọi `TranscriptSegment` (nháp và chốt). Ra: các `TranscriptSegment` có `isFinal == true` do chính nó chốt, cộng sự kiện sửa.

```swift
public struct DraftStabilizer: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        public var stableFor: TimeInterval = 0.7     // phần đầu không đổi qua các bản nháp trong ngần này thì coi là ổn định
        public var minWords = 4                      // không chốt cụm ngắn hơn, trừ khi có dấu kết câu hoặc lặng
        public var maxWords = 14                     // phần ổn định dài tới đây thì chốt dù chưa có dấu
        public var maxHold: TimeInterval = 2.5       // chữ chờ quá lâu thì chốt phần ổn định hiện có
        public var silence: TimeInterval = 0.6       // không có bản nháp mới trong ngần này: chốt hết phần còn lại
        public var reviseThreshold = 0.25            // tỉ lệ từ khác đi để phát sự kiện sửa
        public var reviseWindow: TimeInterval = 8    // chỉ sửa cụm đã chốt trong khoảng này
    }
    public enum Output: Sendable, Hashable {
        case commit(TranscriptSegment)               // isFinal == true, id mới tất định
        case revise(id: UUID, text: String)          // cụm đã chốt nay khác nhiều
    }
    public mutating func ingest(_ segment: TranscriptSegment, now: TimeInterval) -> [Output]
    public mutating func flush(now: TimeInterval) -> [Output]    // gọi theo nhịp 100 ms
}
```

Quy tắc, theo thứ tự:

1. Mỗi lời (`utterance`, theo `id` của đoạn nháp) giữ: các từ đã chốt, và phần đuôi chưa chốt kèm mốc thời gian mỗi từ lần cuối đổi.
2. **Phần ổn định** là đoạn đầu dài nhất của phần đuôi mà mọi từ không đổi trong `stableFor`.
3. Chốt phần ổn định khi nó: kết thúc bằng dấu kết câu; hoặc đủ `minWords` và kết thúc bằng dấu phẩy, chấm phẩy, hai chấm; hoặc đạt `maxWords` (cắt ở ranh giới cụm gần nhất phía trước theo `CaptionLineSplitter`, không xé mục bảng thuật ngữ, không xé địa chỉ Kinh Thánh mà `SpokenReferenceDetector` nhận ra); hoặc từ đầu tiên của nó đã chờ quá `maxHold`.
4. Lặng `silence`: chốt toàn bộ phần đuôi.
5. Bộ nhận dạng gửi đoạn chốt thật (`isFinal == true`) cho lời đó: so với các cụm đã tự chốt. Phần chưa chốt thì chốt nốt. Cụm đã chốt mà khác quá `reviseThreshold` (so theo từ, bỏ qua hoa thường và dấu câu) và còn trong `reviseWindow`: phát `revise`. Khác ít: bỏ qua, giữ bản đã hiện.
6. **Bất biến:** nối các từ của mọi `commit` (sau khi áp `revise`) không lặp và không sót từ nào so với chữ chốt cuối cùng của bộ nhận dạng, trừ sai khác dưới ngưỡng ở quy tắc 5.
7. Bộ nhận dạng vốn chốt nhanh (đoạn chốt tới trước khi có gì để tự chốt): `DraftStabilizer` cho qua nguyên vẹn, không thêm trễ.

**Nối với `SentenceAssembler` (quyết định 2026-12-02, theo câu hỏi của thread code):** khi `stabilizer != nil`, **mỗi cụm do `DraftStabilizer` chốt là một đơn vị dịch**. `CaptionSession` vẫn đưa cụm qua `SentenceAssembler.add` rồi gọi `flush` ngay, để giữ việc cắt cụm dài quá `maxWords`, chuẩn hoá theo bảng thuật ngữ và `SpokenReferenceDetector`; assembler **không gom** các cụm và không chờ `maxAge`. Khi `stabilizer == nil`, hành vi TP.3a giữ nguyên (có test khoá). Lý do: gom lại rồi chờ tới 4 giây làm mất toàn bộ lợi ích chốt sớm; ngữ cảnh câu đã được bù bằng 3 cụm trước trong lời nhắc dịch (mục 4). Khuyết đã biết: địa chỉ Kinh Thánh bị cắt ngang hai cụm ("Giăng ba" rồi "mười sáu"). Xử lý: `DraftStabilizer` không chốt khi cụm kết thúc bằng tên sách hoặc số đang đọc dở (dùng `SpokenTokens` sẵn có, chờ thêm tối đa `maxHold`), và bộ nhận địa chỉ chạy trên cụm hiện tại nối với đuôi 6 từ của cụm trước; có test cho cả hai. Thêm vào thống kê của `caption-replay --stabilize`: trễ từ lúc nói tới lúc chốt cụm, số cụm mỗi phút, số địa chỉ bị lỡ so với chế độ TP.3a trên cùng bản ghi.

`CaptionSession` nhận `revise`: nếu dòng của cụm đó còn trên màn thì dịch lại **một lần** và thay tại chỗ (dùng đường `revise` của trang điện thoại TP.7 và cập nhật dòng trên đầu ra không đổi vị trí); đã trôi khỏi màn thì bỏ. Thêm tham số cấu hình `CaptionSessionConfiguration.stabilizer: DraftStabilizer.Limits?` (`nil`: tắt, hành vi TP.3a).

### 3.2 `LanguageGuesser`

```swift
public enum LanguageGuesser {
    /// Đoán `vi` hay `en` cho một cụm; `nil` khi không đủ căn cứ (cụm ngắn, toàn tên riêng, số).
    public static func guess(_ text: String, among: [CaptionLanguage], previous: CaptionLanguage?) -> CaptionLanguage?
}
```

- Căn cứ: tỉ lệ chữ có dấu tiếng Việt (dùng bảng của `VietText`), từ chức năng thường gặp của mỗi tiếng (danh sách cố định khoảng 150 từ mỗi tiếng, nằm trong mã), và âm tiết không thể là tiếng Việt (phụ âm cuối như `-ed`, `-th`, cụm `str-`). Không dùng mô hình, không gọi mạng.
- Không đủ căn cứ: giữ `previous` (ngôn ngữ của cụm trước); người nói hiếm khi đổi tiếng giữa một cụm ba từ.
- Áp cho đoạn có `language` là giá trị "chưa rõ" do bộ chuyển đổi nhận dạng gắn (thêm hằng `CaptionLanguage.undetermined`, mã `und`); đoạn đã có nhãn từ nhà cung cấp thì không đoán lại.
- Chống giật: đổi ngôn ngữ chỉ có hiệu lực khi hai cụm liên tiếp cùng đoán ra tiếng mới, hoặc một cụm từ 6 từ trở lên có điểm áp đảo.

### 3.3 Test PR 1

- Tệp mẫu **tự soạn** (không phải bản ghi dịch vụ thật, theo quy tắc kho): kịch bản bản nháp kiểu Gemini (nháp mỗi 0,1 giây, chốt sau 12 giây), kiểu chốt nhanh, có sửa từ giữa chừng, có đổi tiếng Anh sang Việt giữa bài, có địa chỉ Kinh Thánh.
- Bất biến 6 trên mọi kịch bản và trên kịch bản sinh ngẫu nhiên có hạt giống (1.000 lượt).
- Trễ: với kịch bản kiểu Gemini, từ lúc một từ xuất hiện lần đầu tới lúc cụm chứa nó được chốt: trung vị dưới 1,5 giây, phân vị 95 dưới 3 giây (đo bằng đồng hồ giả, in ra bởi `caption-replay --stats`).
- Số lần dịch: mỗi cụm một lần cộng số lần `revise`; tỉ lệ `revise` trên kịch bản mẫu dưới 10%.
- `LanguageGuesser`: 200 câu mẫu mỗi tiếng (tự soạn, có câu lẫn tên riêng tiếng Anh trong câu Việt như "Giê-ru-sa-lem", "Zoom", "amen"): đúng từ 97% trở lên với cụm từ 5 từ; cụm ngắn giữ ngôn ngữ trước.
- Độ bền: chuỗi rỗng, một từ dài 100.000 ký tự, 10.000 bản nháp cho một lời, thời gian lùi: không sập, bộ nhớ có trần (bỏ lời đã chốt hết quá `reviseWindow`).
- `caption-replay` thêm cờ `--stabilize` để chạy tệp mẫu qua lớp này.

## 4. PR 2: bộ chuyển đổi dịch `ClaudeTranslator`

- Target `LiveCaption` (hoặc target con `LiveCaptionNet` nếu cần tách phần mạng): cài `TextTranslating` bằng `URLSession` (`FoundationNetworking` trên Linux), gọi API Messages của Anthropic theo **tài liệu API hiện hành** (thread code đọc tài liệu trước khi viết, không dựa trí nhớ). Mã model nằm trong cấu hình, mặc định `claude-haiku-5-5`; lựa chọn thứ hai `claude-sonnet-5-5`.
- Lời nhắc dựng từ `TranslationPrompt` sẵn có: vai trò (thông dịch buổi nhóm Tin Lành, giữ thuật ngữ Hội Thánh), bảng thuật ngữ chỉ gồm mục xuất hiện trong câu, tối đa 3 cụm trước làm ngữ cảnh, yêu cầu **chỉ trả bản dịch của cụm cuối**, không giải thích. Phần cố định của lời nhắc đặt ở đầu để dùng được bộ đệm lời nhắc nếu tài liệu hiện hành cho phép với kích thước này.
- Khoá API: qua giao thức `SecretProviding` (tầng Mac cài bằng Keychain); không bao giờ nằm trong kho, trong nhật ký, trong thông báo lỗi. Test dùng khoá giả.
- **Độ bền:** thời hạn 3 giây mỗi cụm (quá hạn thì cụm đó không có dòng dịch, đã là hành vi của `CaptionSession`); tối đa 4 yêu cầu đồng thời, hàng đợi quá 6 cụm thì bỏ cụm cũ nhất chưa gửi (chữ trễ vô ích hơn chữ thiếu); mã 429 và 5xx: lùi dần 0,5, 1, 2 giây, tối đa 2 lần trong thời hạn; mất mạng: trạng thái `health` chuyển "mất kết nối dịch", tự thử lại mỗi 5 giây, lời gốc vẫn hiện. Trả lời có định dạng lạ, rỗng, hoặc dài hơn 4 lần câu gốc: coi là hỏng và bỏ.
- Đồng hồ chi phí: cộng số token vào và ra do API báo, quy ra tiền theo bảng giá đặt trong cấu hình; `CaptionSessionStats` thêm `translatedUnits`, `revisedUnits`, `droppedUnits`, `estimatedCostUSD`.
- Không gửi gì ngoài chữ của buổi nhóm và bảng thuật ngữ: không tên Hội Thánh, không thông tin máy, không địa chỉ thư.
- Test với máy chủ giả trong tiến trình (`URLProtocol` giả): thành công, chậm quá hạn, 429 rồi thành công, 500 liên tiếp, đứt giữa chừng, trả lời rác, khoá sai (401: dừng thử lại, báo "khoá API không hợp lệ"); kiểm thân yêu cầu không chứa khoá ở chỗ nào ngoài tiêu đề xác thực; hàng đợi bỏ cụm cũ; đồng hồ chi phí. Không có test nào gọi dịch vụ thật trong CI; một test tay `swift run translate-probe` (cần khoá trong biến môi trường) để người có khoá tự thử.
- `docs/kien-truc.md`: ghi `URLSession` tới `api.anthropic.com` là đường mạng ra ngoài duy nhất của phần dịch.

## 5. Tiêu chí nghiệm thu

1. Các test ở 3.3 và mục 4 xanh, sạch dưới Thread Sanitizer.
2. `caption-replay --stabilize --targets vi,en` với kịch bản kiểu Gemini: trễ chốt cụm đạt số ở 3.3; ghi số vào mô tả PR.
3. `plans/CHECKLIST.md`; `.changes/tp3b-chot-som.md` và `.changes/tp3b-bo-dich.md` (`minor`).
4. Sau khi TP.2 có trên Mac: đo đầu cuối với bản ghi thật của Phuoc, mục tiêu trung vị dưới 4 giây từ lúc nói tới lúc chữ dịch lên màn; số đo ghi vào `docs/ket-qua-ban-thu-phien-dich.md`. Không đạt thì chỉnh `Limits` trước, rồi mới xét phương án D.

## 6. Không làm trong task này

Thu tiếng và bộ chuyển đổi nhận dạng (TP.2), giao diện (TP.4), phụ đề gốc của Zoom (TP.6), dịch ngoại tuyến trên máy, ngôn ngữ thứ ba.
