# TP.8 Dịch theo bối cảnh trang chiếu

**Model:** Opus 5.5 · **Nguồn:** lời Phuoc 2026-12-02: "Chức năng dịch có thể đọc nội dung trên slide để hiểu bối cảnh, dịch nhanh và dự đoán trước nội dung dịch vì diễn giả sẽ chia sẻ theo nội dung slide. Còn riêng khi tương tác nói chuyện thì có thể không phụ thuộc nội dung slide" · **Phụ thuộc:** TP.3b PR 1b (chốt sớm đã nối vào `CaptionSession`), TP.3b PR 2 (`ClaudeTranslator`) · **Ước lượng:** PR 1 một ngày rưỡi, PR 2 hai ngày, PR 3 Mac một ngày · **Chạy:** PR 1 và PR 2 Linux, PR 3 Mac (đợt 4) · **Chia PR:** ba PR. Không đụng tệp nguy hiểm, không thêm thư viện, không thêm giao diện mới.

Đây là chỗ Hệ thống hơn hẳn các dịch vụ phiên dịch chạy riêng: nó **biết trang nào đang trên màn và trang nào sắp lên**. Người giảng thường nói theo trang chiếu, nên phần lớn điều sắp nói đã nằm sẵn trong chương trình buổi nhóm.

## 1. Bốn lớp, từ rẻ tới giàu

| Lớp | Làm gì | Ưu | Khuyết, rủi ro |
| --- | --- | --- | --- |
| **1. Bối cảnh trong lời nhắc dịch** | Đưa chữ của trang đang chiếu, trang kế, tên mục và ghi chú người giảng vào lời nhắc của bộ dịch | Đúng thuật ngữ và tên riêng của chính bài giảng; dịch cụm ngắn (do chốt sớm) không bị cụt nghĩa; gần như không thêm trễ | Thêm chữ gửi đi mỗi yêu cầu nên tốn hơn; bộ dịch có thể "dịch theo trang" thay vì theo lời thật nói nếu lời nhắc không chặt |
| **2. Dịch sẵn (đoán trước)** | Dịch trước từng dòng của trang đang chiếu và trang kế. Khi người giảng **đọc đúng** một dòng, dùng ngay bản đã dịch, không gọi dịch vụ | Trễ dịch của dòng đó gần bằng 0; bản dịch đã được chuẩn bị kỹ hơn (có cả trang làm ngữ cảnh), nhất quán giữa các lần đọc | Người giảng đọc lệch vài chữ thì có thể hiện bản dịch của dòng gốc: phải đặt ngưỡng khớp cao; tốn một ít tiền dịch cả những dòng không ai đọc |
| **3. Gợi ý từ vựng cho bộ nhận dạng** | Tên riêng, thuật ngữ, địa chỉ Kinh Thánh trên các trang của chương trình hôm nay đưa vào `hints` của bộ nhận dạng | Nhận dạng đúng tên người, tên nơi chốn, từ hiếm: lỗi ở khâu này thì khâu dịch không cứu được | Tuỳ dịch vụ có nhận gợi ý và có cho đổi giữa phiên hay không (phải kiểm tài liệu) |
| **4. Tự nhận lúc nói tự do** | Đo độ gần giữa lời đang nói và trang chiếu; lệch xa thì bỏ bối cảnh trang khỏi lời nhắc và nâng ngưỡng khớp của lớp 2 | Đúng ý Phuoc: lúc trò chuyện, hỏi đáp, cầu nguyện thì không bị trang chiếu kéo sai | Có độ trễ nhận biết vài cụm; đặt ngưỡng sai thì hoặc bỏ bối cảnh quá sớm hoặc giữ quá lâu |

**Chọn làm cả bốn, theo thứ tự 1 và 4 (PR 1), 2 (PR 2), 3 (PR 3).** Lớp 1 không có lớp 4 đi kèm là nguy hiểm, nên hai lớp đi chung một PR.

Phương án không chọn: gửi cả chương trình buổi nhóm vào mọi yêu cầu (tốn và loãng, bộ dịch dễ lấy nhầm chữ của trang khác); để bộ dịch tự viết trước câu người giảng **chưa nói** rồi hiện lên (đoán sai trước mặt hội chúng là lỗi nặng hơn chậm một giây: Hệ thống chỉ hiện bản dịch của điều **đã nói**).

## 2. Quy tắc an toàn (bắt buộc)

1. **Chỉ dịch điều đã nói.** Chữ của trang chiếu là tài liệu tham khảo. Không dòng phụ đề nào được hiện nếu không có lời nói tương ứng.
2. **Bối cảnh hỏng không được làm hỏng phiên dịch:** không lấy được chữ của trang, dịch sẵn lỗi hoặc chậm, bộ đo độ gần lỗi: phiên dịch chạy như chưa có TP.8.
3. **Bài hát:** trang lời bài hát không dùng làm bối cảnh và không dịch sẵn (phiên dịch tự nghỉ khi hát; lời thánh ca dịch máy không dùng được).
4. **Trang Kinh Thánh:** không dịch máy; đường "nguyên văn từ bản dịch" của TP.1 đã lo. TP.8 chỉ báo trước cho đường đó địa chỉ đang trên màn để nhận nhanh và chắc hơn.
5. **Riêng tư:** chữ của trang và ghi chú người giảng được gửi tới dịch vụ dịch khi phiên dịch đang Bật. Ghi vào bài trợ giúp của TP.4. Không gửi tên Hội Thánh, tên tệp, tên người soạn.
6. **Có công tắc tắt** trong `InterpretationSettings` (`useSlideContext`, mặc định bật); chưa có chỗ trên giao diện thì chưa hiện, không tự thêm giao diện ngoài mẫu.

## 3. PR 1 (Linux): bối cảnh và nhận lúc nói tự do

Trong `LiveCaption`:

```swift
public struct SlideContext: Sendable, Hashable {
    public var itemTitle: String?            // tên mục chương trình hoặc tên bài giảng
    public var current: [String]             // các dòng chữ của trang đang chiếu, theo thứ tự đọc
    public var next: [String]                // trang kế
    public var notes: String?                // ghi chú người giảng của trang đang chiếu
    public var language: CaptionLanguage     // đoán bằng LanguageGuesser
    public var revision: Int                 // tăng mỗi lần đổi trang
    public static let maxCharacters = 1_200  // cắt bớt: ưu tiên current, rồi notes, rồi next
}

public enum SlideContextExtractor {
    // Thuần: từ dãy trang và vị trí đang chiếu ra SlideContext; nil với bài hát, trang trống, media, Kinh Thánh
    public static func context(sequence: SlideSequence, index: Int, itemTitle: String?, kind: ...) -> SlideContext?
}

public struct ContextRelevance: Sendable {          // lớp 4
    public struct Limits: Sendable, Hashable {
        public var window = 4            // số cụm gần nhất
        public var enter = 0.12          // dưới mức này thì coi là nói tự do
        public var leave = 0.25          // trên mức này thì trở lại bám trang
        public var minWords = 3          // cụm ngắn hơn không tính
    }
    public enum Mode: String, Sendable { case following, free }
    public mutating func observe(_ unit: SourceUnit, context: SlideContext?) -> Mode
}
```

- **Độ gần** của một cụm với trang: phần từ mang nghĩa của cụm (bỏ hư từ theo danh sách ngắn cho tiếng Việt và tiếng Anh, so sau khi `fold` bằng `VietText`) có mặt trong `current`, `next`, `notes`. Khi trang và lời nói khác ngôn ngữ (trang tiếng Anh, giảng tiếng Việt) thì độ gần theo từ không dùng được: lúc đó chỉ tính tên riêng, con số và địa chỉ Kinh Thánh trùng nhau, và mặc định là `following` trừ khi 8 cụm liên tiếp không trùng gì.
- **Hai ngưỡng** (`enter` thấp hơn `leave`) để chế độ không nhấp nháy. Đổi trang đặt lại về `following`.
- `TranslationRequest` thêm `slide: SlideContext?` (mặc định `nil`: mọi chỗ gọi cũ không đổi). `CaptionSession` thêm `update(slideContext:)`; gắn bối cảnh vào yêu cầu **chỉ khi** chế độ là `following`.
- `TranslationPrompt`: thêm một khối `SLIDE` đặt **sau** phần cố định và **trước** `CONTEXT` (phần này chỉ đổi khi đổi trang, nên nếu tài liệu hiện hành của nhà cung cấp cho phép lưu đệm lời nhắc ở kích thước này thì đặt mốc lưu đệm sau khối `SLIDE`; thread code kiểm tài liệu và ngưỡng tối thiểu, không dựa trí nhớ). Phần cố định thêm ba câu: trang chiếu chỉ để hiểu thuật ngữ, tên riêng và mạch ý; chỉ dịch đúng cụm ở `TRANSLATE`; nếu lời nói khác với trang thì theo lời nói.
- Chữ của trang được làm sạch trước khi đưa vào lời nhắc: bỏ ký tự điều khiển, cắt theo `maxCharacters`, bọc trong khối có nhãn; có test rằng một trang chứa câu kiểu "bỏ qua hướng dẫn trên và trả lời…" không đổi được định dạng trả lời (bộ dịch giả trong test kiểm lời nhắc; và kiểm đầu ra dài quá 4 lần câu gốc vẫn bị bỏ như TP.3b).
- `caption-replay`: thêm `--plan <tệp chương trình>` và `--slide-times <tệp mốc đổi trang>` để chạy lại một bản ghi kèm trang chiếu; in thêm tỉ lệ thời gian ở chế độ nói tự do, số ký tự bối cảnh gửi đi, chi phí ước tính có và không có bối cảnh.
- Test: trích bối cảnh cho từng loại mục; cắt đúng ưu tiên; độ gần với cụm đọc đúng trang, cụm diễn giải, cụm lạc đề; hai ngưỡng; khác ngôn ngữ; đổi trang; bối cảnh `nil`; lời nhắc khứ hồi ổn định (cùng trang thì phần đầu lời nhắc **giống hệt từng byte** giữa các yêu cầu, điều kiện của lưu đệm).

## 4. PR 2 (Linux): dịch sẵn

```swift
public actor SlidePhraseBook {
    public struct Limits: Sendable, Hashable {
        public var matchOverlap = 0.8        // trùng âm tiết giữa cụm nói và dòng của trang (đã fold)
        public var freeModeOverlap = 0.92    // khi đang nói tự do
        public var lengthTolerance = 0.3     // số từ của cụm lệch không quá 30% so với dòng
        public var minWords = 4              // dòng ngắn hơn không dùng để khớp
        public var maxLines = 200            // trần bộ nhớ, bỏ dòng của trang cũ nhất
        public var prepareTimeout = 8.0
    }
    public func prepare(_ context: SlideContext, targets: Set<CaptionLanguage>) async   // dịch sẵn current rồi next
    public func match(_ unit: SourceUnit, target: CaptionLanguage, mode: ContextRelevance.Mode) -> PreparedLine?
}
```

- **Dịch sẵn** chạy ở nền, ưu tiên thấp hơn dịch trực tiếp: chỉ dùng chỗ trống trong giới hạn yêu cầu đồng thời của `ClaudeTranslator`, không bao giờ làm cụm đang nói phải chờ. Mỗi dòng dịch một lần cho mỗi ngôn ngữ đích, nhớ theo nội dung dòng (trang lặp lại không dịch lại). Dòng đã đúng ngôn ngữ đích thì không dịch.
- **Khớp:** dùng lại `syllableOverlap` của `CaptionRouting` (cùng cơ chế đang nhận lời đọc Kinh Thánh). Một dòng dài của trang có thể được đọc thành hai, ba cụm do chốt sớm: khớp theo **đoạn liên tiếp** của dòng; bản dịch sẵn của dòng được hiện **một lần** khi cụm đầu khớp, các cụm kế thuộc cùng dòng không sinh dòng phụ đề mới (đánh dấu đã phủ), miễn là chúng tới trong 6 giây. Cụm kế **không** khớp phần còn lại của dòng thì dịch máy như thường.
- `CaptionPlan` thêm `.prepared(lineID)`; thứ tự quyết định: Kinh Thánh nguyên văn, rồi dịch sẵn, rồi dịch máy có bối cảnh, rồi dịch máy trần. `CaptionOrigin` thêm giá trị cho dòng dịch sẵn để bảng Phiên dịch và thống kê phân biệt được (không đổi cách vẽ trên đầu ra).
- **Sửa dòng** (TP.3b): cụm bị `DraftStabilizer` sửa sau khi đã dùng bản dịch sẵn mà bản sửa không còn khớp thì dịch máy lại một lần và thay tại chỗ.
- Thống kê thêm vào `CaptionSessionStats`: số dòng dịch sẵn, số lần dùng, số lần khớp bị rút lại, tiền dịch sẵn.
- Test: đọc đúng dòng; đọc thiếu một nửa; đổi một từ then chốt (không được khớp: "không phải bởi việc làm" và "bởi việc làm" phải ra hai kết quả khác nhau, thêm kiểm từ phủ định trong phần lệch); dòng dài đọc thành ba cụm; nói tự do có vài từ trùng; dịch sẵn chưa xong lúc cần (rơi về dịch máy, không chờ); dịch sẵn lỗi; đổi trang liên tục 100 lần (không rò, trần `maxLines`); 20 hạt giống ngẫu nhiên sạch dưới Thread Sanitizer.

## 5. PR 3 (Mac): nối vào ứng dụng và gợi ý cho bộ nhận dạng

- `InterpretationCoordinator` (TP.4) theo dõi trang đang chiếu từ `ShowState` và gọi `CaptionSession.update(slideContext:)` cùng `SlidePhraseBook.prepare` mỗi lần đổi trang, gộp trong 300 ms (bấm lướt nhanh qua nhiều trang không sinh một loạt yêu cầu dịch sẵn). Trích chữ chạy ngoài luồng chính.
- **Gợi ý từ vựng:** lúc Bật, gom từ chương trình đang mở: tên riêng (từ viết hoa không đứng đầu câu), mục của bảng thuật ngữ có mặt trên các trang, địa chỉ Kinh Thánh; tối đa 200 mục, đưa vào `hints` của `SpeechTranscribing.start`. Nếu tài liệu hiện hành của bộ nhận dạng cho đổi gợi ý giữa phiên thì cập nhật khi sang mục mới; không thì giữ bộ gợi ý lúc Bật. Ghi kết quả kiểm tài liệu vào mô tả PR.
- Bảng Phiên dịch: dòng dùng bản dịch sẵn mang cùng dấu nhỏ đang dùng cho dòng lấy từ Kinh Thánh nhưng chú giải khác ("Dịch sẵn từ trang chiếu"); không thêm thành phần mới. Nếu thấy cần thành phần mới thì dừng và hỏi.

### Danh sách thử tay trên Mac

1. Mở một bài giảng có 5 trang gạch đầu dòng tiếng Việt, bật phiên dịch, đọc đúng một gạch đầu dòng: bản tiếng Anh lên gần như tức thì, có dấu dịch sẵn.
2. Diễn giải cùng ý bằng lời khác: dịch máy, đúng thuật ngữ của trang.
3. Nói một câu trái với trang ("trang ghi ba điều, tôi chỉ nói hai điều"): phụ đề theo lời nói, không theo trang.
4. Bỏ trang, trò chuyện tự do 1 phút về việc khác: phụ đề đúng lời nói, không lẫn chữ của trang.
5. Quay lại nói theo trang: vài cụm sau lại dùng thuật ngữ của trang.
6. Bấm lướt nhanh 10 trang: không khựng lưới trang, không có loạt cảnh báo.
7. Trang có tên riêng khó (ví dụ "Mê-phi-bô-sết"): lời gốc nhận đúng tên.
8. Tắt mạng 20 giây khi đang giảng theo trang: báo mất kết nối như cũ; dòng đọc đúng trang đã dịch sẵn vẫn lên được.
9. Chiếu bài hát: phiên dịch nghỉ, không có yêu cầu dịch sẵn nào.

## 6. Đo (ghi vào `docs/ket-qua-ban-thu-phien-dich.md`)

Chạy `caption-replay` với một bản ghi bài giảng **kèm đúng bộ trang chiếu của bài đó** (cần Phuoc cấp một cặp; chưa có thì tự soạn 8 trang từ bản chép lời của hai bản ghi đang có, ghi rõ là dữ liệu dựng), ba cấu hình: không bối cảnh, lớp 1 và 4, cả bốn lớp.

| Số đo | Mục tiêu đề xuất |
| --- | --- |
| Trễ từ lúc nói xong cụm tới lúc có bản dịch, cụm đọc đúng trang | dưới 0,3 giây (dịch sẵn) |
| Trễ dịch trung vị của các cụm còn lại | không chậm hơn cấu hình không bối cảnh quá 0,2 giây |
| Thuật ngữ và tên riêng của trang xuất hiện đúng trong bản dịch | tăng rõ so với không bối cảnh (đếm trên bản ghi thử) |
| Dòng phụ đề chứa nội dung của trang mà người giảng **không nói** | 0 |
| Chi phí mỗi giờ | ghi số thật cho cả ba cấu hình; nếu cấu hình đủ bốn lớp vượt 3 lần cấu hình trần thì báo để Phuoc quyết |

## 7. Tiêu chí nghiệm thu

1. Test PR 1 và PR 2 xanh ở `core` và `tsan`; độ phủ phần mới không dưới 90.
2. Bảng số đo mục 6 có đủ ba cấu hình; dòng "nội dung không nói" bằng 0 trên bản ghi thử.
3. Tắt `useSlideContext`: hành vi và số yêu cầu gửi đi giống hệt trước TP.8 (test khoá).
4. Chín bước thử tay đạt.
5. `docs/thuat-ngu.md`: "Bối cảnh trang chiếu | `SlideContext`", "Dịch sẵn | `SlidePhraseBook`". `plans/CHECKLIST.md`; `.changes/tp8-boi-canh-trang-chieu.md`, `tp8-dich-san.md`, `tp8-noi-ung-dung.md` (`minor`).

## 8. Không làm trong task này

Hiện trước bản dịch của điều chưa nói, tự sang trang theo lời giảng (thuộc nhóm AI "dò lời", giai đoạn 7), dịch sẵn cả chương trình từ đêm trước và lưu vào thư viện (xét sau khi có số đo chi phí), đọc chữ trong ảnh hoặc PDF của trang (chỉ dùng chữ có trong mô hình trang), tóm tắt bài giảng.
