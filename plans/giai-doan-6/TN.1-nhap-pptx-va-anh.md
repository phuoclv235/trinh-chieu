# TN.1 Nhập PPTX và kéo thả loạt ảnh thành trang chiếu

**Model:** đặc tả Fable 5.2; code Opus 5.5 · **Nguồn:** Phuoc 2026-12-15 20:23 giờ VN: "Cho phép import pptx vào thành slide, cũng như cho kéo thả một loạt ảnh vào, mỗi ảnh thành một slide" · **Kéo sớm từ:** giai đoạn 6 (nhập nâng cao) · **Phụ thuộc:** T1.4 (`PDFImporter`, `MediaSlides`, `ImportRegistry`), ZIPFoundation (đã duyệt cho việc đọc PPTX, `docs/kien-truc.md` mục 6) · **Không đổi định dạng tệp.**

Bối cảnh: diễn giả khách thường gửi bài giảng bằng PowerPoint; nhiều Hội Thánh giữ thánh ca dưới dạng PPTX; ảnh thông báo, ảnh sự kiện thường đến thành cả loạt. Hiện app chỉ nhập lời (văn bản, OpenLyrics) và PDF; ảnh kéo vào chỉ thành Media hoặc thành phần tử trên trang đang mở. Hàm `MediaSlides.presentation(fromImages:)` có sẵn từ T1.4 nhưng chưa nơi nào gọi.

## 1. Phương án nhập PPTX

macOS không có bộ dựng PPTX công khai (Quick Look chỉ cho ảnh trang đầu, khung riêng tư không dùng được cho bản ký Developer ID).

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Giữ nguyên hình: nhờ PowerPoint, Keynote hoặc LibreOffice trên máy xuất PDF ở nền, rồi mỗi trang thành một ảnh (dùng lại `PDFImporter`) | Trang chiếu trông y như bản gốc (phông, bố cục, biểu đồ, SmartArt); ít mã mới; dùng lại đường PDF đã bền | Máy phải có một trong ba app (Keynote miễn phí, thường có sẵn); lần đầu macOS hỏi quyền điều khiển app; chữ không sửa được; mất hoạt hình, video nhúng; mỗi tệp mất 5 đến 30 giây |
| B. Tự đọc PPTX (ZIP + XML): lấy chữ, ảnh, ghi chú thành trang sửa được | Không cần app nào khác; chạy và test được trên Linux; chữ sửa được, tìm được, dùng mẫu của Hệ thống (rất hợp thánh ca PPTX); lấy được ghi chú diễn giả cho màn hình nhắc | Không giống bản gốc (mất nền, biểu đồ, SmartArt, bảng); muốn giống phải viết bộ dựng rất lớn |
| **C. Cả hai, chọn khi nhập: "Giữ nguyên hình" (A, kèm tên trang và ghi chú lấy bằng bộ đọc của B) hoặc "Lấy lời thành bài hát" (B bản gọn)** | Bài giảng của khách giữ đúng hình; thánh ca PPTX thành bài hát thật của thư viện (đổi mẫu, song ngữ, tìm kiếm, phiên dịch theo bối cảnh TP.8); máy không có Keynote vẫn nhập được chữ | Nhiều việc hơn (3 PR); thêm một bước hỏi khi nhập |

**Phuoc chọn C (bấm thẻ 2026-12-15 20:28 giờ VN).** Phần chung của cả ba phương án (bộ đọc PPTX ở lõi, kéo thả ảnh) làm trước, không phụ thuộc lựa chọn. Chế độ thứ ba "Trang sửa được giữ vị trí chữ và ảnh" (B đầy đủ) để sau, ghi ở `docs/de-xuat.md`.

## 2. Kéo thả loạt ảnh

Nơi thả quyết định ý nghĩa, không hỏi thêm:

| Thả vào | Kết quả |
| --- | --- |
| Soạn thảo khi chưa mở bộ nào, hoặc `⌘I` chọn ảnh | Tạo một bộ trình chiếu mới, mỗi ảnh một trang, mở ngay trong trình soạn |
| Danh sách trang của bộ đang mở (`SectionList`) | Chèn mỗi ảnh thành một trang mới tại chỗ thả, trong đoạn đó; một bước hoàn tác cho cả loạt |
| Khung vẽ của trang đang mở | Một tệp: như hiện nay (thành phần tử trên trang). Từ hai ảnh trở lên: mỗi ảnh một trang mới ngay sau trang đang mở |
| Chương trình ở chế độ Trực tiếp (`PlanPanel`), tệp từ Finder | Tạo bộ trình chiếu từ các ảnh (PPTX theo hộp chọn mục 4) rồi thêm vào chương trình tại chỗ thả. Khoá khi đang nhóm vẫn cho thêm, như thả bài từ thư viện (TD.2, mẫu chặng 1c đã duyệt) |
| Khung Media | Như hiện nay: chỉ vào Media |

Quy tắc:

1. **Thứ tự** theo tên tệp kiểu Finder (số so theo giá trị: `anh-2` trước `anh-10`; không phân biệt hoa thường, dấu), không theo thứ tự hệ thống đưa vào vì thứ tự đó không ổn định. Hàm thuần ở lõi `NaturalFileOrder` để test trên Linux.
2. **Thả thư mục:** lấy ảnh trực tiếp trong thư mục (không đi sâu), tên bộ là tên thư mục.
3. **Tên bộ:** một ảnh: tên ảnh; nhiều ảnh cùng một thư mục: "<tên thư mục> (n ảnh)"; còn lại: "Ảnh (n)".
4. **Trang:** nền đen, một phần tử ảnh `fit` phủ khung vẽ của mẫu đang dùng (không méo, không cắt); `label` của trang là tên tệp bỏ đuôi.
5. **Loại tệp:** mọi loại `ImageLoader` đọc được (PNG, JPEG, HEIC, TIFF, GIF tĩnh, WebP, BMP). Thả lẫn ảnh với lời, PDF, PPTX: mỗi loại đi đường của nó, các ảnh gom thành một bộ; video và âm thanh trong loạt thả vào Soạn thảo bị bỏ qua kèm dòng báo.
6. **Trùng ảnh:** `importMedia` định danh theo nội dung nên ảnh đã có không chép lần hai.
7. **Giới hạn:** quá 300 ảnh một lần thì nhập 300 ảnh đầu và báo.

## 3. Bộ đọc PPTX ở lõi (`Importers`)

`PPTXReader.read(_ data: Data, filename:) throws -> PPTXDeck`, thuần Swift, thêm phụ thuộc ZIPFoundation cho target `Importers`.

- Đọc `ppt/presentation.xml` (`sldIdLst` cho thứ tự, `sldSz`), `ppt/_rels/presentation.xml.rels`, từng `ppt/slides/slideN.xml` và `_rels` của nó, `ppt/notesSlides`.
- Mỗi trang: `index`, `isHidden` (`show="0"`), `title` (ô `title` hoặc `ctrTitle`), `textBoxes` (vai `title`/`subtitle`/`body`/`other`, khung theo EMU đổi ra tỉ lệ 0 đến 1, các đoạn chữ; `a:br` thành xuống dòng; bỏ ô số trang, ngày, chân trang), `pictures` (khung, đường dẫn trong gói), `notes`, cờ `hasVideo`, `hasAudio`, `hasChart`, `hasTable`, `hasSmartArt`.
- `PPTXDeck.mediaData(at:)` đọc một ảnh trong gói khi cần.
- Nhận `.pptx`, `.ppsx`, `.potx` (cùng cấu trúc).
- **Lỗi tiếng Việt có tên tệp** (`ImportError`): tệp `.ppt` đời cũ hoặc có mật khẩu (đầu tệp `D0 CF 11 E0`): "…bạn mở bằng PowerPoint hoặc Keynote, lưu lại dạng .pptx không mật khẩu rồi nhập lại"; không phải ZIP; thiếu `ppt/presentation.xml`; không có trang nào.
- **Độ bền:** trần mỗi tệp XML 20 MB sau giải nén, mỗi ảnh 200 MB, 2000 trang, tổng đọc 1 GB; vượt thì ném lỗi, không cấp phát theo số ghi trong đầu ZIP; XML qua `XMLTreeNode` (đã có trần độ sâu, không nạp thực thể ngoài); đường dẫn quan hệ có `..` hoặc ra ngoài gói bị bỏ; không `try!`, không ép mở. Test với bộ `CorruptCorpus` (cắt cụt, lật bit, ZIP bom nén).

`PPTXLyrics.presentation(from: PPTXDeck, filename:)`: chế độ "Lấy lời thành bài hát". Tên bài: tiêu đề trang đầu nếu trang đầu chỉ có tiêu đề, không thì tên tệp. Mỗi trang PPTX có chữ thành một trang lời (chữ của các ô `body`, `other` theo thứ tự trên xuống, trái sang phải); trang không chữ bị bỏ; nhãn đoạn nhận theo `LyricsText` ("Câu 1", "ĐK", "1.") nếu dòng đầu là nhãn, không thì mỗi trang một đoạn, khối lặp lại thành Điệp khúc (quy tắc sẵn có của văn bản không nhãn). Trang dài hơn `maxLinesPerSlide`: chỉ cảnh báo, không tự chia (như T1.4).

## 4. Chế độ "Giữ nguyên hình" (Mac)

`PPTXConverter` (gói `TrinhChieuMedia`, target `MediaImport`): tìm app chuyển đổi theo thứ tự Keynote (`com.apple.Keynote`, `com.apple.iWork.Keynote`; xuất PDF ra mọi thư mục), PowerPoint (`com.microsoft.Powerpoint`; đúng phông nhất nhưng hộp cát chỉ cho ghi vào thư mục riêng của nó, nên xuất vào đó rồi chuyển ra), LibreOffice (`soffice --headless --convert-to pdf`, không cần quyền). Lệch so với bản đầu (PowerPoint trước): đổi khi code vì hộp cát của PowerPoint hay hỏi quyền tệp. Chạy `osascript` hoặc `soffice` ở **tiến trình con** có thời hạn 120 giây; hết hạn thì dừng tiến trình con và báo lỗi của riêng tệp đó. App chuyển đổi mở không lấy tiêu điểm, đóng tài liệu không lưu, không thoát app nếu người dùng đang mở sẵn.

- Sau khi có PDF: `PDFImporter` với khung vẽ của mẫu đang dùng (LED 3840×2160 thì ảnh đủ nét), tên đoạn "PowerPoint".
- Ghép kết quả `PPTXReader` theo số trang: `label` = tiêu đề trang, `notes` = ghi chú diễn giả (lên màn hình nhắc), trang ẩn → `enabled = false`. Số trang PDF lệch số trang PPTX (app xuất bỏ trang ẩn) thì ghép theo các trang không ẩn; vẫn lệch thì bỏ ghép và cảnh báo.
- Báo cáo nhập ghi cảnh báo theo trang: video hoặc âm thanh nhúng không đưa vào ("bạn thêm video từ khung Media"), hoạt hình và chuyển cảnh không giữ.
- Quyền: thêm `NSAppleEventsUsageDescription` ("Hệ thống nhờ Keynote hoặc PowerPoint chuyển tệp trình chiếu thành ảnh từng trang.") và entitlement `com.apple.security.automation.apple-events`. Người dùng từ chối quyền: báo cách bật lại ở Cài đặt hệ thống › Quyền riêng tư và bảo mật › Tự động hoá, kèm gợi ý dùng chế độ lấy lời.
- Máy không có app nào trong ba: chế độ này mờ, kèm dòng "Cần Keynote (miễn phí trên App Store) hoặc PowerPoint".
- **Đang trình chiếu** (có đầu ra đang lên màn): vẫn cho nhập nhưng hộp chọn ghi rõ "Việc chuyển đổi mở Keynote, có thể làm máy chậm vài giây"; mọi việc chạy nền, không chạm vòng dựng hình.

**Hộp chọn chế độ:** hộp thoại chuẩn của macOS (`NSAlert`, như hộp báo nhập Media hiện có), không có giao diện tự vẽ nên không cần mẫu `design/`: tiêu đề "Nhập <tên tệp> theo cách nào?", nút "Giữ nguyên hình" (mặc định khi có app chuyển đổi), "Lấy lời thành bài hát", "Huỷ", ô "Dùng cách này cho các tệp PPTX còn lại" khi thả nhiều tệp. Kết quả từng tệp vẫn hiện ở bảng báo cáo nhập sẵn có.

Nơi nhận PPTX: mọi nơi đang nhận lời và PDF (`⌘I`, thả vào Soạn thảo), thêm thả vào Chương trình ở Trực tiếp (như ảnh ở mục 2).

## 5. Chia PR

| PR | Nội dung | Chạy ở |
| --- | --- | --- |
| 1 | Lõi: `NaturalFileOrder`, `PPTXReader`, `PPTXLyrics`, tên bộ ảnh, chèn nhiều trang ảnh một bước hoàn tác (`PresentationEdits`); test tệp mẫu tự sinh và tệp hỏng | Linux |
| 2 | Mac: kéo thả ảnh theo bảng mục 2; nhập PPTX chế độ "Lấy lời thành bài hát" | Mac, CI macOS |
| 3 | Mac: `PPTXConverter`, chế độ "Giữ nguyên hình", hộp chọn, quyền Tự động hoá | Mac, cần thử tay với Keynote và PowerPoint |

Phuoc chọn C nên làm cả ba phần. Khi code, ba phần gộp vào một PR để chạy CI một lần (lõi test trên Linux, phần Mac build trên CI macOS).

## 6. Nghiệm thu

1. Thả 40 ảnh tên `IMG_1` đến `IMG_40` vào Soạn thảo trống: một bộ 40 trang đúng thứ tự số, dưới 5 giây với ảnh 4 MB trên MacBook M1 Pro, giao diện không đứng.
2. Thả 5 ảnh vào giữa danh sách trang của một bộ đang mở: 5 trang mới đúng chỗ; `⌘Z` một lần gỡ cả 5.
3. Trong loạt có một ảnh hỏng: các ảnh khác vẫn vào, bảng báo cáo nêu tên ảnh hỏng.
4. PPTX 30 trang có tiếng Việt, ảnh, ghi chú: "Giữ nguyên hình" cho 30 trang ảnh giống bản gốc, tên trang đúng tiêu đề, ghi chú lên màn hình nhắc.
5. PPTX thánh ca 6 trang: "Lấy lời thành bài hát" cho một bài hát 6 trang lời, đổi mẫu được, tìm được theo lời.
6. Tệp `.ppt` đời cũ, tệp có mật khẩu, tệp cắt cụt, ZIP bom nén: báo lỗi tiếng Việt có tên tệp, app không treo, không sập.
7. Đang chiếu video trên LED thì nhập PPTX 30 trang: LED không rớt quá 2 khung (đo bằng `RenderStatistics`).
8. Từ chối quyền Tự động hoá: báo đúng hướng dẫn, chế độ lấy lời vẫn chạy.

## 7. Thử tay (PR 2, PR 3)

1. Kéo 10 ảnh từ Finder vào Soạn thảo trống; xem thứ tự, tên bộ.
2. Mở bộ đó, kéo thêm 3 ảnh vào giữa danh sách trang; bấm `⌘Z`.
3. Kéo 2 ảnh vào khung vẽ; kéo 1 ảnh vào khung vẽ.
4. Ở Trực tiếp, kéo một thư mục ảnh vào Chương trình; bấm chiếu từng trang lên LED.
5. `⌘I` chọn một PPTX bài giảng, chọn "Giữ nguyên hình"; lần đầu đồng ý quyền điều khiển Keynote; so vài trang với bản gốc.
6. Nhập một PPTX thánh ca, chọn "Lấy lời thành bài hát"; đổi mẫu, chiếu thử.
7. Nhập một tệp `.ppt` cũ và một tệp không phải PPTX đổi đuôi; đọc thông báo.
8. Đang phát clip trên LED, nhập một PPTX; nhìn LED có khựng không.
