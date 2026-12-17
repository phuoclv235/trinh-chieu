# TN.2 Nhập ChordPro và tệp SongSelect

**Model:** Opus 5.5 · **Nguồn:** giai đoạn 6 của kế hoạch gốc; N14 ở `plans/doi-chieu-ke-hoach-goc-2026-12-16.md`; Phuoc 2026-12-17 · **Phụ thuộc:** T1.4 (bộ nhập, đã có) · **Ước lượng:** PR 1 Linux 1,5 ngày; PR 2 Mac nửa ngày · **Chia PR:** PR 1 lõi (code ngay, mẫu test tự dựng), PR 2 đăng ký vào hộp Nhập (không cần mẫu giao diện mới).

## 1. Mục tiêu và giới hạn

Nhập được hai loại tệp lời bài hát phổ biến ngoài OpenLyrics và văn bản thô:

- **ChordPro** (`.cho`, `.crd`, `.chopro`, `.chordpro`, `.pro`): văn bản có chỉ thị `{title: …}` và hợp âm trong ngoặc vuông.
- **Tệp lời của SongSelect** (`.txt` tải từ CCLI SongSelect): văn bản có chân trang "CCLI Song # …".

Giới hạn nói thẳng:

- **Không đăng nhập SongSelect, không gọi API của CCLI.** API cần tài khoản và thoả thuận đối tác; ta chỉ đọc tệp người dùng đã tự tải về theo giấy phép của họ.
- **Hợp âm bị bỏ.** Mô hình trang chiếu chưa có hợp âm; chỉ giữ lời. Khoá nhạc, tempo, số CCLI, tác giả, bản quyền vào `SongInfo`.
- Tệp `.usr` cũ của SongSelect: không làm (CCLI đã thôi cấp); nếu Phuoc có tệp loại này thì thêm sau.

## 2. Cái đã có (dùng lại, không viết lại)

| Đã có | Ở đâu |
| --- | --- |
| Giao thức bộ nhập, lỗi, cảnh báo, danh sách bộ nhập | `Importers/DocumentImporter.swift` (`DocumentImporter`, `ImportOutcome`, `ImportWarning`, `ImportError`, `ImportRegistry.standard`) |
| Lời đã phân tích thành đoạn, dựng bộ trình chiếu | `ParsedLyrics`, `ParsedLyrics.makePresentation(fallbackTitle:now:)` (`LyricsText.swift`) |
| Nhận nhãn "Câu 1", "ĐK", "Chorus", "Verse 2" | `LyricsText.knownLabel(_:)` |
| Chia trang theo số dòng | `LyricsText.parse(_:maxLinesPerSlide:)`, `defaultMaxLinesPerSlide` |
| Đoán bảng mã (UTF-8, UTF-16, Windows-1258) | `TextDecoding`, `PastedText.decode`, `PastedText.looksBinary` |
| Trần cỡ tệp văn bản | `PlainLyricsImporter.maxBytes` (1 MB) |

## 3. PR 1 (Linux): hai bộ nhập

Tệp mới: `Importers/ChordPro.swift`, `Importers/SongSelectText.swift`. Không thêm target, không thêm phụ thuộc.

### 3.1 ChordPro

```swift
public struct ChordProImporter: DocumentImporter {
    public static let displayName = "ChordPro"
    public static let fileExtensions = ["cho", "crd", "chopro", "chordpro", "pro"]
    public var now: @Sendable () -> Date
    public static func canImport(_ data: Data, filename: String) -> Bool
    public func importDocuments(from data: Data, filename: String) throws -> ImportOutcome
}

/// Phân tích thuần, để test không qua tệp.
public enum ChordProParser {
    public static func parse(_ text: String) -> (lyrics: ParsedLyrics, info: SongInfo, warnings: [ParsedLyrics.Issue])
    /// "A[D]mazing [G]grace" thành "Amazing grace". Công khai để TA.2 dùng khi người dùng dán lời có hợp âm.
    public static func stripChords(_ line: String) -> String
}
```

`canImport`: dữ liệu không phải nhị phân (`PastedText.looksBinary` sai), cỡ không quá 1 MB, và trong 200 dòng đầu có ít nhất một chỉ thị đã biết dạng `{tên}` hoặc `{tên: giá trị}` đứng trọn một dòng. **Đuôi `.pro` không đủ để nhận** (ProPresenter 7 cũng dùng `.pro`, là tệp nhị phân): luôn dò nội dung. Tệp `.txt` có chỉ thị ChordPro cũng được nhận.

Chỉ thị (không phân biệt hoa thường, nhận cả tên tắt):

| Chỉ thị | Xử lý |
| --- | --- |
| `title`/`t`, `subtitle`/`st` | Tên bài; phụ đề đầu tiên thành tác giả nếu chưa có `artist` |
| `artist`, `composer`, `lyricist` | `SongInfo.authors` (gộp, bỏ trùng) |
| `key`, `tempo`, `copyright`, `ccli` | Trường tương ứng của `SongInfo`; `tempo` không phải số thì bỏ |
| `start_of_verse`/`sov`, `start_of_chorus`/`soc`, `start_of_bridge`/`sob`, kèm `label="…"` hoặc `: nhãn` | Mở đoạn với nhãn; không có nhãn thì Câu, Điệp khúc, Đoạn nối tự đánh số |
| `end_of_*`/`eov`, `eoc`, `eob` | Đóng đoạn |
| `comment`/`c`, `ci`, `cb` | Nếu chữ là nhãn đã biết (`LyricsText.knownLabel`) thì mở đoạn mới với nhãn đó; không thì bỏ |
| `chorus` | Lặp lại điệp khúc gần nhất trong thứ tự hát (không chép lời) |
| `start_of_tab`/`sot` … `eot`, `start_of_grid` … `end_of_grid` | Bỏ cả khối, một cảnh báo |
| `new_song`/`ns` | Kết thúc bài, bắt đầu bài mới: một tệp ra nhiều bộ trình chiếu |
| `define`, `chord`, `capo`, `meta`, `x_*`, chỉ thị lạ | Bỏ lặng lẽ (`capo` không ảnh hưởng lời) |

Quy tắc dòng lời:

- Dòng bắt đầu bằng `#` là chú thích, bỏ.
- Bỏ mọi `[…]` có nội dung trông như hợp âm (bắt đầu bằng `A` đến `G`, hoặc `N.C.`, hoặc rỗng); `[…]` khác giữ nguyên chữ bên trong (có người viết "[x2]"), thêm cảnh báo một lần mỗi tệp.
- Sau khi bỏ hợp âm: gộp khoảng trắng thừa; "A - men" do hợp âm chen giữa (`A-[G]men`) giữ đúng "A-men"; dòng chỉ còn khoảng trắng hoặc gạch nối coi là dòng trống.
- Dòng trống ngoài khối `start_of_*`: ngắt đoạn. Đoạn không có nhãn: "Câu n" theo thứ tự.
- Mỗi đoạn chia trang theo `LyricsText.defaultMaxLinesPerSlide` bằng đúng hàm chia sẵn có (không viết lại luật chia).
- Thiếu `title`: lấy tên tệp không đuôi.

### 3.2 Tệp lời SongSelect

```swift
public struct SongSelectTextImporter: DocumentImporter {
    public static let displayName = "SongSelect (văn bản)"
    public static let fileExtensions = ["txt"]
    …
}
```

Dạng tệp (theo các tệp CCLI cấp; **thread code không có tệp thật, dựng mẫu theo mô tả này, đánh dấu trong PR là cần Phuoc thử với một tệp thật nếu có**):

```
Tên bài hát
                      (dòng trống)
Verse 1
Dòng lời…
                      (dòng trống)
Chorus
Dòng lời…
                      (dòng trống)
Tác giả A | Tác giả B
CCLI Song # 1234567
© 2001 Nhà xuất bản
For use solely with the SongSelect Terms of Use. All rights reserved. www.ccli.com
CCLI License # 0000000
```

- `canImport`: văn bản, không quá 1 MB, có dòng khớp `CCLI Song #` theo sau là chữ số (không phân biệt hoa thường, cho phép thiếu dấu cách). Bộ nhập này đứng **trước** `PlainLyricsImporter` trong danh sách.
- Dòng đầu không rỗng là tên bài. Các khối cách nhau bằng dòng trống; dòng đầu khối là nhãn nếu `LyricsText.knownLabel` nhận (Verse, Chorus, Bridge, Pre-Chorus, Ending, Intro, Tag, kèm số; nhận cả "(Repeat)" ở cuối và bỏ nó).
- Chân trang: từ dòng `CCLI Song #` trở đi và dòng tác giả ngay trước nó (dòng có `|` hoặc đứng ngay trên dòng CCLI) không vào lời. Số bài vào `SongInfo.ccli`; dòng `©` vào `copyright`; tác giả tách theo `|`.
- **Dòng "CCLI License # …" bị bỏ, không lưu ở đâu** (số giấy phép của Hội Thánh không thuộc về bài hát; repo công khai, tránh rò vào tệp mẫu hay ảnh chụp).
- Dòng "For use solely…" bỏ.

### 3.3 Đăng ký

`ImportRegistry.standard` thành: `OpenLyricsImporter`, `ChordProImporter`, `SongSelectTextImporter`, `PlainLyricsImporter`. Kiểm lại test sẵn có của `PlainLyricsImporter`: tệp `.txt` thường (không có chỉ thị, không có dòng CCLI) vẫn do nó nhận như trước.

## 4. Lỗi và độ bền

- Không ném gì ngoài `ImportError`; không `try!`, không ép mở.
- Tệp rỗng: `ImportError.empty`. Tệp nhị phân mang đuôi `.pro`/`.cho`: `canImport` sai, rơi về `unsupportedFormat` với câu sẵn có (TN.3 sau này nhận `.pro` nhị phân).
- Tệp không có dòng lời nào sau khi bỏ hợp âm (bản chỉ có hợp âm): `ImportError.invalidContent(filename:reason: "Tệp chỉ có hợp âm, không có lời.")`.
- Chỉ thị thiếu `}`: coi cả dòng là lời, một cảnh báo có số dòng.
- Khối `start_of_chorus` không đóng: tự đóng ở cuối tệp hoặc ở `start_of_*` kế, một cảnh báo.
- Dòng dài trên 2 000 ký tự: cắt ở 2 000, cảnh báo. Trên 5 000 dòng: dừng đọc, cảnh báo.
- Nhiều bài trong một tệp (`new_song`): bài lỗi không chặn bài khác; bài rỗng bị bỏ kèm cảnh báo.
- Bảng mã: qua `TextDecoding` như `PlainLyricsImporter`.

## 5. Test bắt buộc

`ImportersTests/ChordProTests.swift`, `SongSelectTextTests.swift`; mẫu trong `Tests/ImportersTests/Fixtures/` là **bài tự đặt** (lời bịa vài dòng, tên tác giả bịa, số CCLI bịa như `0000001`), không chép bài có bản quyền.

1. ChordPro đủ chỉ thị: tên, tác giả, khoá, tempo, CCLI, ba đoạn có nhãn, số trang đúng.
2. `stripChords`: bảng 20 dòng mẫu (hợp âm đầu dòng, cuối dòng, liền nhau, giữa chữ có gạch nối, `[N.C.]`, `[x2]`, `[]`, ngoặc không đóng).
3. Dòng chỉ có hợp âm bị bỏ, không sinh trang rỗng.
4. `{chorus}` lặp điệp khúc trong thứ tự hát, không nhân đôi nhóm.
5. `{comment: Câu 2}` và `{c: Chorus}` mở đoạn; `{comment: chơi nhẹ}` bị bỏ.
6. `new_song`: ra hai bộ trình chiếu, mỗi bộ đúng tên.
7. Khối tab bị bỏ kèm một cảnh báo.
8. `canImport`: tệp nhị phân đuôi `.pro` sai; tệp `.txt` có `{title:}` đúng; tệp `.txt` thường sai.
9. SongSelect: tên, ba khối, tác giả tách theo `|`, CCLI, bản quyền; **không chuỗi nào của kết quả chứa số giấy phép** (kiểm bằng cách mã hoá JSON bộ trình chiếu rồi tìm).
10. SongSelect không có chân trang CCLI: do `PlainLyricsImporter` nhận, kết quả như trước PR này.
11. Tiếng Việt có dấu ở UTF-8 có BOM, UTF-16, Windows-1258: đúng dấu.
12. Tệp hỏng (`CorruptCorpus` trên hai mẫu chuẩn, 200 biến thể có hạt giống): không sập, không treo, mỗi biến thể hoặc ra kết quả hoặc ném `ImportError`.
13. Hiệu năng (chỉ cảnh báo): tệp ChordPro 5 000 dòng dưới 100 ms.

## 6. PR 2 (Mac), gọn

- Hộp Nhập sẵn có: thêm đuôi của hai định dạng vào bộ lọc chọn tệp và vào danh sách kéo thả; tên định dạng hiện theo `displayName`.
- Bài nhập từ ChordPro có cảnh báo "Hệ thống đã bỏ hợp âm" một dòng trong bảng kết quả nhập (cảnh báo đã do lõi sinh).

### Danh sách thử tay

1. Kéo một tệp `.cho` vào Thư viện: bài xuất hiện, đúng tên, đúng đoạn, không còn hợp âm.
2. Mở bài: khoá nhạc, tác giả, CCLI có trong thông tin bài hát.
3. Nhập tệp `.txt` tải từ SongSelect (nếu có): đúng đoạn, chân trang không lẫn vào lời.
4. Nhập một tệp `.txt` lời thường: vẫn như trước.
5. Kéo một tệp `.pro` của ProPresenter 7: báo chưa nhận dạng được, app không treo.
6. Nhập 20 tệp cùng lúc có một tệp hỏng: 19 bài vào, một dòng lỗi có tên tệp.

## 7. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 13 nhóm test đạt, `Importers/CLAUDE.md` và `docs/ban-do-ma.md` cập nhật (`scripts/ban-do.py --sync`), có `.changes/`. PR 2: sáu bước thử tay.

## 8. Không làm

- Hiện hợp âm trên Màn hình nhắc (cần mô hình hợp âm; đề xuất riêng nếu ban hát cần).
- Xuất ChordPro (không có hợp âm để xuất; xuất lời xem TN.4).
- Tải thẳng từ SongSelect.
