# TA.7 Dò theo lời hát

**Model:** Opus 5.5 · **Nguồn:** giai đoạn 7 của kế hoạch gốc; N12 ("Dò lời hát kém khi có nhạc (số đo TP.0)"); Phuoc 2026-12-17 · **Phụ thuộc:** TP.2, TP.3a (đã merge); mẫu M5 chung với TA.6 · **Ước lượng:** PR 1 Linux 3 ngày; PR 2 Mac 1 ngày; PR 3 Mac 1 ngày (chỉ khi đạt ngưỡng) · **Rủi ro: cao.** Có thể dừng ở chế độ gợi ý.

## 1. Mục tiêu và cách tiếp cận

Hội chúng hát tới đâu, trang chiếu theo tới đó. TP.0 cho thấy bộ nhận dạng chép lời hát rất kém khi có nhạc. Điều làm bài toán này vẫn có cửa: **ta biết trước lời**. Không cần chép đúng cả câu; chỉ cần vài từ khớp theo thứ tự để biết ban hát đang ở dòng nào của một bài đã biết, và chỉ cần nhìn tới trang kế.

Ba chế độ, người trực chọn cho từng bài:

| Chế độ | Hành vi | Khi nào dùng được |
| --- | --- | --- |
| Tắt (mặc định) | Như hiện nay | Luôn |
| **Gợi ý** | Ô trang kế trên màn điều khiển nháy viền khi bộ dò tin đã tới lúc; người trực vẫn bấm | Phát hành ngay sau PR 2 |
| **Tự chuyển** | Bộ dò tự gọi sang trang kế | Chỉ mở khi đạt ngưỡng đo ở mục 5 |

Bộ dò **không bao giờ**: lùi trang, nhảy quá một trang về phía trước (trừ quay về điệp khúc theo thứ tự hát), chuyển khi người trực vừa bấm tay trong 4 giây, hay làm gì với bài không có trong thứ tự đang chiếu.

## 2. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Lời đang nhận dạng (bản nháp và câu chốt) | `CaptionSessionEvent.partial(TranscriptSegment)`, `.unit(SourceUnit)` |
| Từ, khoá so khớp gộp dấu | `TextWords.split`, `TextWords.key`, `VietText.foldLoose` |
| Trang theo thứ tự hát | `SlideSequence` |
| Chữ của trang | `Slide.primaryText` |
| Chế độ "Chỉ nghe để gợi ý câu" (nhận dạng mà không dịch) | TA.1 PR 3 |
| Công cụ chạy lại bản chép | `caption-replay` |

## 3. PR 1 (Linux): bộ dò và công cụ đo

Thư mục mới `LiveCaption/Follow/`.

### 3.1 Bộ dò (thuần)

```swift
public struct LyricFollower: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        public var minDwell: TimeInterval = 2.0          // ở mỗi trang ít nhất chừng này
        public var manualHold: TimeInterval = 4.0        // sau khi người trực bấm tay
        public var windowSeconds: TimeInterval = 6.0     // chỉ xét từ nghe được trong khoảng này
        public var tailWords = 3                         // số từ cuối trang hiện tại cần nghe để coi là "hát xong trang"
        public var headWords = 2                         // số từ đầu trang kế cần nghe để coi là "đã sang"
        public var minDistinctWords = 2                  // từ khớp phải có ít nhất chừng này từ không phải từ dừng
        public var autoConfidence = 0.8                  // ngưỡng cho chế độ tự chuyển
        public var hintConfidence = 0.5                  // ngưỡng cho gợi ý
        public init() {}
    }
    public struct Page: Sendable, Hashable { public var slideID: UUID; public var occurrence: Int; public var lines: [String] }
    public enum Event: Sendable, Hashable {
        case hint(next: Page, confidence: Double)        // tới lúc sang trang
        case advance(next: Page, confidence: Double)     // chỉ phát khi `autoAdvance == true`
        case lost                                        // 20 giây không khớp gì: giao diện tắt viền, không làm gì khác
    }

    public init(pages: [Page], limits: Limits = .init(), autoAdvance: Bool)
    /// Trang đang trên màn đổi (do người trực hay do chính bộ dò). `manual`: người trực bấm.
    public mutating func setCurrent(index: Int, manual: Bool, at now: TimeInterval)
    /// Từ mới nghe được. Bản nháp gọi nhiều lần với chữ dài dần: bộ dò chỉ xét phần đuôi mới so với lần trước của cùng `segmentID`.
    public mutating func heard(_ text: String, segmentID: UUID, at now: TimeInterval) -> [Event]
    public mutating func tick(now: TimeInterval) -> [Event]
    public private(set) var stats: Stats                 // số gợi ý, tự chuyển, bị chặn bởi minDwell, manualHold
}
```

Cách tính (mô tả đủ để code; hằng số chỉnh theo số đo):

1. Mỗi trang thành dãy khoá từ; đánh dấu **từ phân biệt**: từ không thuộc danh sách từ dừng và xuất hiện ở không quá 2 trang của bài.
2. Giữ một cửa sổ các khoá từ nghe được trong `windowSeconds`.
3. **Bằng chứng "đã sang trang kế"** `eHead`: độ dài chuỗi con chung theo thứ tự giữa cửa sổ và `headWords + 3` từ đầu của trang kế, tính điểm theo số từ phân biệt khớp. **Bằng chứng "hát xong trang này"** `eTail`: tương tự với `tailWords + 2` từ cuối trang hiện tại.
4. `confidence = max(eHead, 0.7 × eTail)` sau chuẩn hoá về 0...1; trừ điểm khi các từ khớp cũng khớp với phần đầu của **chính trang hiện tại** (dòng lặp lại trong trang).
5. Đủ `hintConfidence` và đã qua `minDwell`, `manualHold`: phát `hint` một lần cho mỗi lần ở trang. Đủ `autoConfidence` và `autoAdvance`: phát `advance`.
6. Trang kế có dòng đầu **giống hệt** dòng đầu trang hiện tại (điệp khúc lặp câu): chỉ dùng `eTail`, và nâng ngưỡng tự chuyển thêm 0,1.
7. Trang cuối của thứ tự hát: không phát gì.
8. Trang chỉ có dưới 2 từ phân biệt (ví dụ "Ha-lê-lu-gia" lặp): bộ dò tắt cho trang đó (`lost` không phát; đơn giản là im).

### 3.2 Công cụ đo

`caption-replay --follow <bộ trình chiếu.json> --transcript <bản chép.jsonl> --truth <mốc thật.json>`:

- Bản chép: dòng `partial`/`unit` có mốc giờ, ghi trên Mac bằng công tắc gỡ lỗi của bảng Phiên dịch (PR 2 thêm; định dạng dùng lại `TranscriptEntry` của TA.3 cộng loại `partial`).
- Mốc thật: lúc người trực thật sự sang từng trang, lấy từ Nhật ký buổi nhóm cùng buổi (`goLive` có `slideID`).
- In: số lần sang trang; **đúng** (bộ dò đề nghị trong khoảng 2 giây trước tới 1,5 giây sau mốc thật), **sớm**, **trễ**, **sót** (không đề nghị), **sai** (đề nghị khi không có lần sang trang nào trong 5 giây quanh đó); tách theo `hint` và `advance`.
- Thêm `--sweep`: quét lưới hằng số (`tailWords`, `headWords`, hai ngưỡng) và in bảng, để chỉnh trên bản ghi thật.

Trong CI chỉ chạy với bản chép **tổng hợp**: sinh từ lời bài mẫu tự đặt, cho rơi ngẫu nhiên 30 đến 70% số từ, thay 10 đến 20% bằng từ sai, trễ ngẫu nhiên 0,3 đến 1,5 giây (hạt giống cố định). Bản ghi thật của Phuoc không vào repo.

## 4. Độ bền

- Bộ dò thuần, không ném, không đụng mạng hay đĩa. Lỗi ở bộ nhận dạng (mất mạng, im lặng) chỉ làm bộ dò im; trình chiếu chạy như không có TA.7.
- Bài trên 400 trang, trang trên 60 dòng: cắt; chữ trống: bộ dò tắt.
- `heard` với chữ 100 000 ký tự: chỉ xét 400 ký tự cuối.
- Chế độ tự chuyển đi qua đúng lệnh "sang trang kế" như phím mũi tên, nên Khoá khi đang nhóm, Đóng băng, hành động theo trang đều giữ đúng luật; đang Đóng băng thì bộ dò không gọi lệnh.

## 5. Ngưỡng mở chế độ Tự chuyển

Đo bằng `caption-replay --follow` trên **ít nhất ba bản ghi buổi hát thật** của Hội Thánh (mỗi bản 1 đến 2 bài, có nhạc, lấy từ đường tiếng gửi Zoom), tổng không dưới 60 lần sang trang:

| Chỉ số | Ngưỡng cho Tự chuyển | Ngưỡng cho Gợi ý |
| --- | --- | --- |
| `advance` đúng | từ 90% | |
| `advance` sai | 0 lần | |
| `advance` sớm quá 2 giây | không quá 2% | |
| `hint` đúng | | từ 60% |
| `hint` sai | | không quá 10% |

Không đạt cột Tự chuyển: không làm PR 3, ghi số đo vào `docs/ket-qua-ban-thu-do-loi-hat.md`, giữ chế độ Gợi ý. Không đạt cả cột Gợi ý: giữ mã lõi (không gắn giao diện), ghi kết luận, đóng task; TA.6 (Nhịp trang) là đường thay thế cho bài có nhạc thu sẵn.

## 6. Test bắt buộc (PR 1)

1. Bản chép hoàn hảo của bài mẫu 8 trang: `hint` đúng ở cả 7 lần sang trang, không sai.
2. Bản chép tổng hợp rơi 50% từ (20 hạt giống): `hint` đúng từ 80% trung bình, sai không quá 5%. (Ngưỡng của bản tổng hợp, không phải bản thật.)
3. Người trực bấm tay: 4 giây sau đó không có sự kiện.
4. `minDwell`: hai trang rất ngắn không bị nhảy liền hai lần trong 2 giây.
5. Không bao giờ phát sự kiện trỏ về trang trước hoặc xa hơn trang kế (kiểm trên 200 lần chạy ngẫu nhiên).
6. Điệp khúc có dòng đầu trùng dòng đầu trang trước: không phát sớm khi mới nghe dòng đầu.
7. Trang toàn từ dừng hoặc 1 từ lặp: bộ dò im.
8. Bản nháp dài dần của cùng `segmentID`: không đếm trùng từ.
9. `autoAdvance == false`: không bao giờ có `advance`.
10. Trang cuối: không sự kiện. 20 giây không khớp: một `lost`.
11. Đầu vào xấu: chữ rỗng, 100 000 ký tự, toàn ký hiệu, bài 0 trang: không sập.
12. Hiệu năng (chỉ cảnh báo): `heard` dưới 200 micro giây với bài 100 trang.

## 7. PR 2 (Mac): chế độ Gợi ý, gọn

Sau mẫu M5:

- Mỗi bài hát có lựa chọn "Dò theo lời hát": Tắt, Gợi ý (và Tự chuyển, ẩn tới PR 3). Lưu ở cài đặt máy theo mã bộ trình chiếu (không đổi tệp bộ trình chiếu).
- Khi bài có bật dò lên màn và bộ nhận dạng đang chạy (phiên dịch bật, hoặc chế độ "Chỉ nghe"): tạo `LyricFollower`, đưa `partial` và `unit` vào; `hint` làm ô trang kế nháy viền 3 giây (màu theo `tokens.css`, tôn trọng "giảm chuyển động").
- Bộ nhận dạng chưa chạy: dòng nhắc nhỏ "Bật Phiên dịch hoặc Chỉ nghe để dò theo lời hát"; không tự bật (tốn tiền).
- Công tắc gỡ lỗi (ẩn, trong trình đơn Trợ giúp khi giữ ⌥): ghi bản chép `partial` có mốc giờ ra tệp để đo.

### Danh sách thử tay

1. Bật Gợi ý cho một bài, bật "Chỉ nghe", hát (hoặc phát bản thu) theo lời: ô trang kế nháy viền gần lúc hết trang.
2. Không bấm: trang không tự đổi.
3. Bấm tay sớm: 4 giây sau không có viền.
4. Tắt nhận dạng: có dòng nhắc, không lỗi.
5. Bài không bật dò: không có viền.
6. Ghi bản chép gỡ lỗi một bài, chạy `caption-replay --follow`: ra bảng số.
7. Đầu ra LED và ô xem trước không đổi gì khi viền nháy (viền chỉ ở màn điều khiển).

## 8. PR 3 (Mac): chế độ Tự chuyển

Chỉ khi mục 5 đạt và Phuoc đồng ý sau khi xem số đo. Hiện lựa chọn "Tự chuyển"; `advance` gọi lệnh sang trang kế; chỉ báo "Đang tự chuyển theo lời hát" và nút tắt nhanh; mọi lần tự chuyển ghi `fromSlide: true` vào Nhật ký buổi nhóm. Danh sách thử tay viết trong PR theo số đo thật.

## 9. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 12 nhóm test đạt, bản đồ mã, `.changes/`. PR 2: bảy bước thử tay. Quyết định về PR 3 ghi vào `plans/CHECKLIST.md` kèm số đo.

## 10. Không làm

Căn theo cao độ hay nhịp nhạc; tô chữ từng từ kiểu karaoke; dò cho bài không có lời soạn sẵn; mô hình nhận dạng chạy trên máy.
