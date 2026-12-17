# Giai đoạn 7 và phần nâng cao còn lại: kế hoạch chuỗi "AI, nhập xuất, tương tác, tiện ích thư viện"

**Lập bằng:** Fable 5.2, 2026-12-17 · **Code:** Opus 5.5 · **Nguồn:** Phuoc 2026-12-17 "Theo lộ trình ban đầu & nâng cao thì sao", rồi "Ok. Làm hết, nhanh"; phạm vi theo `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` mục 5 dòng N10, N12, N13, N14, N16.

Ngoài phạm vi chuỗi này (thread khác đang làm): camera, ghi hình, máy con 2b, đèn, trang phụ đề điện thoại TP.7, LED nâng cao.

## 1. Bối cảnh

Phần chiếu mỗi Chúa Nhật đã chạy thật trong giờ nhóm. Phuoc muốn làm nốt cả lộ trình gốc và phần nâng cao, làm nhanh. Chuỗi này gom 14 task thuộc năm nhóm. Nguyên tắc xếp việc:

1. **Chuỗi Linux không bao giờ chờ.** Mỗi task tách PR 1 là lõi thuần trong `Packages/TrinhChieuCore` (build và test được trên container), không cần mẫu giao diện, khoá API hay tệp mẫu thật. Mẫu `design/` và phần Mac đi sau.
2. **Việc rẻ, chắc, dùng được ngay đi trước; việc rủi ro bắt đầu bằng lõi có công cụ đo**, chỉ bật cho buổi nhóm khi số đo đạt.
3. **AI chỉ gợi ý, người trực quyết định.** Không tính năng nào trong chuỗi này tự đưa nội dung mới lên LED, trừ hai việc người trực đã chủ động bật cho một bài cụ thể (ghi nhịp TA.6, dò lời chế độ tự chuyển TA.7).
4. **Độ bền** theo `plans/do-ben/README.md` mục 5: mọi lỗi tệp, mạng, dịch vụ chỉ làm mất đúng tính năng đó; không chặn luồng chính; có test tệp hỏng, thiếu, định dạng lạ.
5. **Không thêm thư viện ngoài.** Mọi phương án khuyến nghị dưới đây chỉ dùng Foundation, GRDB, ZIPFoundation (đã duyệt) và khung của Apple. `swift-protobuf` đã duyệt cho ProPresenter 7 nhưng tôi đề nghị **không dùng** (mục 3, TN.3).

## 2. Bảng task

Mã mới không trùng mã cũ: `TA.3` đến `TA.7` (AI), `TI.1` (trang tương tác), `TN.2` đến `TN.4` (nhập, xuất), `TS.1` đến `TS.4` (tiện ích thư viện và Nhật ký buổi nhóm). Ước lượng là ngày công, không phải số đo.

| Mã | Tên | Nguồn | Giá trị cho Hội Thánh | Linux | Mẫu | Mac | Đặc tả |
| --- | --- | --- | --- | --- | --- | --- | --- |
| TS.1 | Xem lại Nhật ký buổi nhóm | Đề xuất 2 | Cao: báo cáo bài hát đã dùng, lệch giờ, mốc chương cho bản ghi hình | 1,5 | 0,5 | 1,5 | [TS.1](TS.1-xem-lai-nhat-ky-buoi-nhom.md) |
| TA.3 | Xuất lời và bản dịch có mốc giờ | Đề xuất 17 | Cao: bản chép bài giảng, phụ đề `.srt` cho bản ghi hình | 1,5 | chung TS.1 | 1 | [TA.3](TA.3-xuat-loi-va-ban-dich.md) |
| TS.3 | Dọn media không còn dùng | Đề xuất 9 | Vừa tới cao khi thư viện có nhiều video | 2 | 0,5 | 1,5 | [TS.3](TS.3-don-media.md) |
| TS.4 | Tự xuất gói mang đi | Đề xuất 10 | Cao: bản dự phòng sáng Chúa Nhật | 1,5 | chung TS.3 | 1,5 | [TS.4](TS.4-tu-xuat-goi-mang-di.md) |
| TS.2 | Màn Xử lý xung đột | Đề xuất 8 | Vừa: chỉ cần khi hai máy cùng sửa qua iCloud Drive, Dropbox | 2 | chung TS.3 | 2 | [TS.2](TS.2-xu-ly-xung-dot.md) |
| TN.2 | Nhập ChordPro và tệp SongSelect | Giai đoạn 6 | Vừa: rẻ, chắc | 1,5 | không (dùng hộp Nhập sẵn có) | 0,5 | [TN.2](../giai-doan-6/TN.2-nhap-chordpro-songselect.md) |
| TN.4 | Xuất tờ lời, PDF, ảnh (ĐC19) | Giai đoạn 6 | Vừa: gửi lời cho ban hát, in tờ chương trình | 2 | 0,5 | 2 | [TN.4](../giai-doan-6/TN.4-xuat-anh-pdf.md) |
| TA.5 | Tìm theo nghĩa | Giai đoạn 7 | Vừa: tìm bài hát, câu Kinh Thánh theo chủ đề | 3 | 0,5 | 2 + bản thử 0,5 | [TA.5](TA.5-tim-theo-nghia.md) |
| TA.6 | Ghi nhịp chuyển trang (ĐC17) | Giai đoạn 7 | Thấp tới vừa: bài có nhạc thu sẵn chạy không cần bấm | 2,5 | 0,5 | 2 | [TA.6](TA.6-ghi-nhip-chuyen-trang.md) |
| TA.1 PR 4 | Diễn ý bằng AI, có cổng | TA.1 mục 13 | Vừa: bắt câu Mục sư kể lại, không đọc nguyên văn | 1,5 | không (thẻ gợi ý đã có) | 0,5 | [TA.1 PR 4](TA.1-PR4-dien-y-co-cong.md) |
| TI.1 | Trang tương tác hội chúng | Giai đoạn 4 | Vừa: phụ thuộc hội chúng có chung Wi-Fi | 4 | 1 | 3 | [TI.1](../giai-doan-4/TI.1-trang-tuong-tac-hoi-chung.md) |
| TA.4 | Tự nhận người nói | Đề xuất 29 | Vừa: khỏi bấm "Người nói mới" khi trao mic | 2 | 0,5 | 2,5 | [TA.4](TA.4-tu-nhan-nguoi-noi.md) |
| TA.7 | Dò theo lời hát | Giai đoạn 7 | Chưa biết: nhận dạng kém khi có nhạc (TP.0) | 3 | chung TA.6 | 2 | [TA.7](TA.7-do-theo-loi-hat.md) |
| TN.3 | Nhập ProPresenter, EasyWorship | Giai đoạn 6 | Thấp, trừ khi có kho bài cũ | 4 | không | 0,5 | [TN.3](../giai-doan-6/TN.3-nhap-propresenter-easyworship.md) |

Tổng: Linux khoảng 32 ngày, mẫu 4,5 ngày, Mac khoảng 23 ngày.

## 3. Phương án và khuyến nghị cho từng task

Chi tiết nằm trong từng đặc tả; đây là phần Phuoc cần đọc để quyết.

### TS.1 Xem lại Nhật ký buổi nhóm

Dữ liệu đã ghi từ T1.3 (`logs/*.json`), chưa có màn nào đọc.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Màn riêng trong Thư viện: danh sách buổi, dòng thời gian, bảng bài hát, nút Xuất | Đủ dùng cho báo cáo và soát lệch giờ | Thêm một màn |
| B. Chỉ xuất tệp (văn bản, CSV), không có màn | Rẻ nhất | Phải mở tệp ngoài mới xem được |

**Khuyến nghị A**, lõi làm trước (báo cáo thuần + xuất), màn sau khi duyệt mẫu. Lõi của B nằm trọn trong A.

### TA.3 Xuất lời và bản dịch có mốc giờ

Đã có một nửa: `TranscriptLog` (App) tự ghi `.txt` vào Tài liệu › TrinhChieu › Phiên dịch, nhưng mốc giờ chỉ là chữ, không xuất được phụ đề.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Ghi thêm tệp có cấu trúc (`.jsonl`) cạnh tệp `.txt`, xuất `.srt`, `.vtt`, văn bản song ngữ | Làm phụ đề cho bản ghi hình được ngay; tệp `.txt` giữ nguyên | Thêm một tệp mỗi buổi |
| B. Phân tích ngược tệp `.txt` hiện có | Không đổi cách ghi | Mốc giờ chỉ tới giây, không ghép được câu gốc với bản dịch; dễ vỡ |

**Khuyến nghị A.** Tệp nằm ngoài thư viện (không đi theo iCloud, không vào gói mang đi) vì là lời nói thật. Tôn trọng Tạm dừng: lúc tạm dừng không ghi dòng nào.

### TS.3 Dọn media

Rủi ro chính là xoá nhầm. **Khuyến nghị:** quét mọi nơi tham chiếu (kể cả thùng rác, bản nháp, tệp xung đột), chỉ đề nghị media nhập quá 14 ngày, luôn xem trước, chuyển vào thùng rác 30 ngày, không chạy khi đang nhóm. Phương án "tự dọn định kỳ" không làm: lợi nhỏ, rủi ro lớn.

### TS.4 Tự xuất gói mang đi

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Theo lịch (mặc định 20:00 thứ Bảy), bù khi mở app nếu lỡ lịch, giữ 4 bản | Đúng đề xuất; không cần nhớ | Máy tắt tối thứ Bảy thì chỉ có bản bù lúc mở app sáng Chúa Nhật |
| B. Xuất mỗi khi chương trình Chúa Nhật kế tiếp được lưu | Bản dự phòng luôn mới | Ghi đĩa nhiều khi có video; dễ ghi lúc đang soạn |

**Khuyến nghị A cộng một phần của B:** tới lịch thì xuất; sau lịch, nếu chương trình đổi thì xuất lại khi app rảnh 10 phút. Không bao giờ xuất khi đang nhóm.

### TS.2 Xử lý xung đột

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. So theo đoạn (Câu 1, Điệp khúc…), chọn từng đoạn | Không mất lời khi hai người sửa hai đoạn khác nhau | Phải viết phần so và gộp |
| B. Chỉ chọn cả bản (của bạn hay của máy kia) | Rẻ | Mất phần sửa của một bên |

**Khuyến nghị A cho bộ trình chiếu, B cho loại tài liệu khác** (mẫu trình bày, chương trình, Cảnh đầu ra): những loại này ít khi hai người cùng sửa và so theo đoạn không có nghĩa rõ.

### TN.2 ChordPro và SongSelect

SongSelect có API nhưng cần tài khoản CCLI và thoả thuận đối tác. **Khuyến nghị: không đăng nhập, không gọi API; chỉ nhập tệp người dùng đã tải về** (`.txt` của SongSelect, ChordPro). Hợp âm bị bỏ khi nhập (mô hình trang chưa có hợp âm); khoá nhạc, tempo, số CCLI, bản quyền giữ vào `SongInfo`. Rẻ và chắc, làm sớm.

### TN.3 ProPresenter và EasyWorship (đề nghị làm gọn)

Giá trị thấp nếu Hội Thánh không có kho bài cũ ở hai phần mềm này (câu hỏi 1). Rủi ro cao: ProPresenter 7 là protobuf không có tài liệu chính thức; EasyWorship lưu SQLite, lược đồ đổi theo phiên bản.

| Phương án cho ProPresenter 7 | Ưu | Khuyết |
| --- | --- | --- |
| A. `swift-protobuf` (đã duyệt) + tệp `.proto` do cộng đồng dò ngược | Đọc đủ cấu trúc | Thêm thư viện và mã sinh hàng chục nghìn dòng; lược đồ không chính thức, đổi theo bản ProPresenter |
| B. Bộ đọc dây protobuf tự viết (khoảng 150 dòng), quét mọi trường tìm khối RTF, lấy tên nhóm ở trường chữ gần đó | Không thêm thư viện; chịu được lược đồ đổi | Tên nhóm và thứ tự có thể đoán sai; bỏ hết định dạng |

**Khuyến nghị B**, gắn nhãn "Thử nghiệm" tới khi kiểm với tệp thật. Chỉ lấy lời (thành bài hát sửa được), không giữ bố cục, media, hiệu ứng. EasyWorship: đọc `Songs.db` và `SongWords.db` của bản 6, 7 bằng GRDB; bản 2009 (Paradox) không làm. Cả hai dùng chung bộ bóc chữ RTF. **Xếp cuối chuỗi; nếu Phuoc trả lời không có kho bài cũ thì chỉ làm bộ bóc RTF và ProPresenter 6 (XML, chắc), hoãn phần còn lại.**

### TN.4 Xuất tờ lời, PDF, ảnh

**Khuyến nghị:** lõi dựng "tờ lời" (văn bản, Markdown, HTML in được) trên Linux; Mac in HTML ra PDF bằng khung của hệ điều hành và xuất ảnh từng trang bằng bộ dựng hình sẵn có. Không tự viết bộ tạo PDF.

### TA.5 Tìm theo nghĩa

Câu hỏi kỹ thuật chính là mô hình nhúng. Điều tôi biết và chưa chắc:

- `NLEmbedding` (từ, câu) của Apple: theo trí nhớ của tôi **không có tiếng Việt** (chỉ khoảng bảy ngôn ngữ châu Âu và tiếng Trung).
- `NLContextualEmbedding` (macOS 14 trở lên): mô hình chữ Latin theo tài liệu của Apple phủ 20 ngôn ngữ; **tôi nhớ có tiếng Việt nhưng chưa kiểm được trên container**. Nó cho vectơ theo từng mảnh từ, phải tự lấy trung bình; không được huấn luyện để so nghĩa câu nên chất lượng xếp hạng chưa biết; phải tải tài nguyên lần đầu.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. "Tìm rộng" cục bộ: bảng chủ đề và từ gần nghĩa tiếng Việt, tiếng Anh; tìm kiểu HOẶC xếp theo `bm25` | Chạy được ngay, ngoại tuyến, test trọn trên Linux, không tốn gì | Chỉ thông minh bằng bảng từ; phải soạn bảng |
| B. Nhúng trên máy bằng `NLContextualEmbedding` | Ngoại tuyến, không thêm thư viện | Chưa chắc có tiếng Việt và đủ tốt; chỉ Mac |
| C. Nhúng qua API (Gemini có API nhúng; Claude không có) | Chất lượng tốt nhất | Gửi lời bài hát và câu hỏi tìm ra ngoài; cần mạng mỗi lần tìm; tốn tiền một lần dựng chỉ mục |
| D. Hỏi Claude Haiku "câu Kinh Thánh nào nói về …", kiểm địa chỉ bằng dữ liệu cục bộ | Rất hợp với Kinh Thánh; không cần chỉ mục vectơ | Chỉ cho Kinh Thánh; cần mạng; trễ khoảng 1 giây |

**Khuyến nghị: A làm ngay (PR 1), kèm kho vectơ sau một giao thức `TextEmbedding` (PR 2) để B, C cắm vào không sửa lõi; bản thử B trên Mac đo 30 câu hỏi mẫu rồi mới quyết; D làm cho Kinh Thánh nếu Phuoc muốn (dùng lại gần hết TA.1 PR 4).** Trên Linux, test dùng bộ nhúng băm tất định (`HashingEmbedding`), cũng là phương án dự phòng khi B không đạt.

### TA.6 Ghi nhịp chuyển trang

Tất định, không phụ thuộc nhận dạng. **Khuyến nghị:** nhịp lưu thành tệp riêng trong thư viện (`timings/`), không thêm trường vào tệp bộ trình chiếu (tệp nguy hiểm); chạy theo đồng hồ của bản nhạc (tua, tạm dừng đều đúng); người trực bấm tay thì tự chuyển tạm dừng.

### TA.7 Dò theo lời hát (rủi ro cao)

TP.0 cho thấy nhận dạng kém khi có nhạc. Điểm lợi: ta biết trước lời, nên chỉ cần vài từ khớp để biết đang ở dòng nào.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Tự sang trang theo lời nhận dạng được | Rảnh tay hoàn toàn | Sai một lần giữa bài hát là cả hội chúng thấy |
| B. Chỉ gợi ý: ô trang kế nháy viền khi tới lúc, người trực vẫn bấm | Không bao giờ sai trên LED | Vẫn phải bấm |
| C. Không làm, dùng TA.6 cho bài có nhạc thu sẵn | Không tốn công | Bài hát trực tiếp không được gì |

**Khuyến nghị: làm lõi và công cụ đo trước, phát hành ở chế độ B; chỉ mở chế độ A (từng bài, người trực tự bật) khi đo trên ít nhất ba bản ghi buổi hát thật đạt 90% lần sang trang đúng trong 2 giây và không lần nào nhảy sai.** Không đạt thì dừng ở B và ghi số đo vào `docs/`.

### TA.1 PR 4 Diễn ý bằng AI

Theo phác thảo ở TA.1 mục 13 (phương án C2, có cổng). **Khuyến nghị: code, mặc định tắt**, Phuoc tự bật ở Cài đặt › Phiên dịch để thử; địa chỉ model trả về phải có thật và nguyên văn phải chung ít nhất 3 từ mang nghĩa với lời nói, nếu không thì bỏ. Thẻ diễn ý luôn ở mức "Có thể".

### TI.1 Trang tương tác hội chúng

Kế hoạch gốc chỉ có một dòng tên. Tôi đề xuất phạm vi:

| Phương án | Gồm | Ưu | Khuyết |
| --- | --- | --- | --- |
| A. Theo dõi | Lời bài hát, câu Kinh Thánh đang chiếu; chương trình buổi nhóm | Hữu ích cho người ngồi xa, người khiếm thị (phóng chữ); không cần duyệt | Một chiều |
| B. A + Gửi lời nhắn có duyệt | Câu hỏi, điều cảm tạ, nan đề cầu nguyện vào hộp chờ trên màn điều khiển; người trực duyệt mới dùng | Thật sự "tương tác" | Cần người duyệt; phải chống gửi dồn dập |
| C. B + Bình chọn nhanh | Câu hỏi nhiều lựa chọn, kết quả lên LED | Sinh động cho buổi thanh thiếu niên | Thêm một loại nội dung trên LED; ít dùng trong giờ thờ phượng |

**Khuyến nghị B, hai bước (theo dõi trước, lời nhắn sau); C hoãn.** Giới hạn thật cần nói thẳng: trang chỉ mở được khi điện thoại **cùng mạng Wi-Fi** với máy chiếu (như remote web); khách dùng 4G không vào được. Lời nhắn không bao giờ tự lên LED và mặc định không ghi ra đĩa (nan đề cầu nguyện là chuyện riêng tư).

### TA.4 Tự nhận người nói

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Mỗi mic một kênh USB của Wing; mic nào có tiếng thì là người đó; chỉ gửi **một** kênh đang nói tới bộ nhận dạng | Chắc, không cần mô hình, không tốn gấp đôi lượt nhận dạng | Cần Wing gửi từng mic ra kênh USB riêng; hai người cùng nói thì giữ người trước |
| B. Nhận qua giọng | Không cần đi dây | Cần mô hình mới (thư viện ngoài chưa duyệt) |

**Khuyến nghị A.** Khác với đề xuất 29 ban đầu ("tốn gấp đôi lượt nhận dạng"): chọn kênh trước khi gửi nên vẫn chỉ một luồng nhận dạng.

## 4. Chia PR và thứ tự

Cột "Ngay": code được ngay trên Linux, không chờ gì. Thứ tự Linux là thứ tự làm; mỗi PR độc lập về tệp với PR liền trước để có thể chạy hai chuỗi song song (tối đa 2 theo CLAUDE.md mục 2).

### 4.1 Chuỗi Linux (lõi)

| # | PR | Đụng target | Phụ thuộc | Ngay |
| --- | --- | --- | --- | --- |
| L1 | TS.1 PR 1 báo cáo Nhật ký buổi nhóm, xuất văn bản, CSV, mốc chương | `CoreModel`, `LibraryStore` | | Có |
| L2 | TA.3 PR 1 bản chép có cấu trúc, xuất `.srt`, `.vtt`, song ngữ | `LiveCaption` | | Có |
| L3 | TN.2 PR 1 ChordPro, tệp SongSelect | `Importers` | | Có (mẫu test tự dựng) |
| L4 | TS.3 PR 1 quét tham chiếu media, thùng rác media | `LibraryStore` | | Có |
| L5 | TS.4 PR 1 chính sách sao lưu gói mang đi | `LibraryStore` | | Có |
| L6 | TS.2 PR 1 so và gộp bộ trình chiếu, liệt kê tệp xung đột | `CoreModel`, `LibraryStore` | | Có |
| L7 | TN.4 PR 1 tờ lời: văn bản, Markdown, HTML; tên tệp xuất | `Importers` | | Có |
| L8 | TA.5 PR 1 Tìm rộng (bảng chủ đề, tìm HOẶC) | `LibraryIndex`, `LibraryStore` | | Có |
| L9 | TA.6 PR 1 nhịp trang: mô hình, bộ ghi, bộ phát thuần, tệp `timings/` | `CoreModel`, `LibraryStore` | | Có |
| L10 | TA.1 PR 4 diễn ý có cổng | `LiveCaption` | | Có (transport giả; thử khoá thật bằng `translate-probe` sau) |
| L11 | TI.1 PR 1 lõi trang theo dõi (target `AudienceWeb`) | target mới, `LocalWeb` | | Có (trang HTML tạm theo `design/captions-phone.html`; chỉnh theo mẫu ở PR 3) |
| L12 | TA.5 PR 2 kho vectơ, `TextEmbedding`, `HashingEmbedding`, trộn kết quả | target mới `SemanticSearch` | L8 | Có |
| L13 | TI.1 PR 2 hộp lời nhắn hội chúng | `AudienceWeb` | L11 | Có |
| L14 | TA.4 PR 1 bộ chọn kênh người nói | `LiveCaption` | | Có |
| L15 | TA.6 PR 2 nối nhịp trang vào `ShowController` | `CoreModel` (tệp nguy hiểm, cộng thêm) | L9 | Có, cần coordinator xem phần đụng `ShowState` |
| L16 | TA.7 PR 1 bộ dò lời, `caption-replay --follow` | `LiveCaption`, `CaptionReplay` | | Code ngay; **số đo chờ bản ghi buổi hát thật** |
| L17 | TN.3 PR 1 bóc chữ RTF, ProPresenter 6 | `Importers` | | Có (mẫu tự dựng) |
| L18 | TN.3 PR 2 ProPresenter 7, EasyWorship 6, 7 | `Importers` | L17 | Code được với mẫu tự dựng; **bỏ nhãn "Thử nghiệm" chờ tệp thật**; hoãn nếu Phuoc không có kho bài cũ |

### 4.2 Mẫu giao diện cần Phuoc duyệt (làm song song với L1 đến L8, Sonnet 5.5 hoặc Opus)

| # | Tệp mẫu | Cho task | Chặn |
| --- | --- | --- | --- |
| M1 | `design/service-log.html` (mới): danh sách buổi, dòng thời gian, bảng bài hát, hộp Xuất (gồm xuất lời TA.3) | TS.1, TA.3 | PR Mac của TS.1, TA.3 |
| M2 | `design/library-care.html` (mới): Dọn media, Xử lý xung đột, Cài đặt › Sao lưu | TS.2, TS.3, TS.4 | PR Mac của ba task |
| M3 | `design/audience-web.html` (mới, cỡ 390 / 820 / 1280) và ô "Lời nhắn hội chúng" bổ sung vào `design/live.html`; Cài đặt › Tương tác | TI.1 | TI.1 PR 3, PR 4 |
| M4 | `design/library.html` bổ sung: công tắc "Tìm theo nghĩa" trong ⌘F, nhãn "gần nghĩa", hộp Xuất tờ lời, PDF, ảnh | TA.5, TN.4 | PR Mac của TA.5, TN.4 |
| M5 | `design/live.html` bổ sung: ghi nhịp, chỉ báo "Tự chuyển theo nhịp", viền gợi ý sang trang | TA.6, TA.7 | PR Mac của TA.6, TA.7 |
| M6 | `design/settings-translation.html` bổ sung: bảng Người nói và kênh mic; công tắc Diễn ý, Lưu lời buổi nhóm | TA.4, TA.1 PR 4, TA.3 | PR Mac của TA.4 |

Mẫu ứng dụng Mac kiểm ở 1280, 1512, 1920, chỉ giao diện tối. Riêng `audience-web.html` kiểm ở 390, 820, 1280 và phải có cả nền sáng (điện thoại ngoài sáng) nếu Phuoc đồng ý; mặc định theo trang phụ đề TP.7.

### 4.3 Chuỗi Mac (sau lõi và mẫu tương ứng)

| # | PR | Sau |
| --- | --- | --- |
| X1 | TN.2 PR 2: thêm hai bộ nhập vào hộp Nhập sẵn có | L3 |
| X2 | TA.3 PR 2: `TranscriptLog` ghi thêm `.jsonl`; TS.1 PR 2: màn Nhật ký buổi nhóm, Xuất | L1, L2, M1 |
| X3 | TS.3 PR 2, TS.4 PR 2, TS.2 PR 2: Dọn media, Sao lưu, Xử lý xung đột | L4 đến L6, M2 |
| X4 | TN.4 PR 2: xuất PDF, ảnh | L7, M4 |
| X5 | TA.1 PR 4 phần Mac: công tắc, nối `ClaudeScriptureHinter` | L10 |
| X6 | TA.5 PR 0 bản thử `NLContextualEmbedding`; PR 3 giao diện Tìm theo nghĩa | L8, L12, M4 |
| X7 | TA.6 PR 3 giao diện ghi và phát nhịp | L15, M5 |
| X8 | TI.1 PR 3 nối `AudienceWeb` vào `LocalWebServer`, mã QR; PR 4 ô Lời nhắn | L11, L13, M3; phối hợp TP.7 PR 2 (cùng sửa `LocalWebServer`, `RemoteConnection`) |
| X9 | TA.4 PR 2 thu nhiều kênh, bảng Người nói | L14, M6; cần Wing |
| X10 | TA.7 PR 2 viền gợi ý; PR 3 chế độ tự chuyển (chỉ khi đạt ngưỡng) | L16, M5, số đo |
| X11 | TN.3 PR 3 thêm vào hộp Nhập | L17, L18, tệp thật |

### 4.4 Việc nên làm gọn hoặc hoãn (nói thẳng)

- **TN.3 ProPresenter 7, EasyWorship:** giá trị thấp, rủi ro cao, cần tệp thật. Xếp cuối; hoãn hẳn nếu không có kho bài cũ.
- **SongSelect qua tài khoản CCLI:** không làm. Chỉ nhập tệp đã tải.
- **TA.7 chế độ tự chuyển:** chỉ mở khi số đo đạt; rất có thể dừng ở "chỉ gợi ý".
- **TA.5 nhúng thật (B, C):** chỉ làm sau bản thử; "Tìm rộng" đủ để phát hành trước.
- **TI.1 bình chọn (C):** hoãn.
- **TA.4 nhận qua giọng:** không làm (cần thư viện ngoài).
- **TS.2 so theo đoạn cho loại tài liệu khác bộ trình chiếu:** không làm.

## 5. Thuật ngữ mới đề nghị thêm vào `docs/thuat-ngu.md`

`docs/thuat-ngu.md` là tệp nguy hiểm: coordinator duyệt bảng này rồi PR đầu tiên dùng từ nào thì thêm dòng đó.

| Khái niệm | Tên trên giao diện | Tên trong code |
| --- | --- | --- |
| Màn xem lại một buổi nhóm đã qua | Nhật ký buổi nhóm (đã có) › "Xem lại buổi nhóm" | `ServiceLogReport` |
| Tệp lời gốc và bản dịch có mốc giờ | Bản chép buổi nhóm | `TranscriptDocument` |
| Tìm theo chủ đề, từ gần nghĩa | Tìm theo nghĩa | `SemanticSearch`, `TopicLexicon` |
| Bấm theo nhạc một lần, lần sau tự chuyển | Nhịp trang | `PageTimingTrack` |
| Tự theo lời đang hát | Dò theo lời hát | `LyricFollower` |
| Trang web cho người dự | Trang hội chúng | `AudienceWeb` |
| Câu hỏi, điều cảm tạ, nan đề gửi từ trang hội chúng | Lời nhắn hội chúng | `AudienceMessage` |
| Gợi ý câu từ lời kể lại | Gợi ý diễn ý | `ScriptureSuggestion.Kind.paraphrase` (đã có) |
| Người cầm mic và kênh của họ | Người nói | `SpeakerProfile` |
| Tệp in lời bài hát | Tờ lời | `LyricsSheet` |
| Media không nơi nào dùng | Media không còn dùng | `MediaUsage` |
| Bản gói mang đi tự xuất theo lịch | Bản sao lưu chương trình | `BundleBackupPolicy` |

"Lời nhắn" đã dùng cho lời nhắn trên Màn hình nhắc (`setStageMessage`); vì vậy luôn viết đủ "Lời nhắn hội chúng".

## 6. Câu hỏi cho Phuoc

Không câu nào chặn chuỗi Linux. Chưa trả lời thì làm theo cột "Mặc định".

| # | Câu hỏi | Khuyến nghị | Mặc định nếu chưa trả lời |
| --- | --- | --- | --- |
| 1 | Hội Thánh có kho bài cũ trong ProPresenter (bản mấy) hay EasyWorship không? Có thì gửi 3 đến 5 tệp mẫu (không đưa vào repo) | Không có thì hoãn TN.3 PR 2 | Coi như không có: chỉ làm L17, hoãn L18 |
| 2 | Có dùng CCLI SongSelect không? | Chỉ nhập tệp tải về, không đăng nhập | Như khuyến nghị |
| 3 | Tìm theo nghĩa: có cho gửi lời bài hát và câu tìm kiếm ra dịch vụ ngoài (Gemini) để nhúng không? | Chưa; dùng Tìm rộng cục bộ, thử mô hình của Apple trên Mac trước | Không gửi ra ngoài |
| 4 | Trang hội chúng: người dự có dùng chung Wi-Fi của Hội Thánh không? Cần phần nào: theo dõi lời, gửi lời nhắn, bình chọn? | Theo dõi + lời nhắn có duyệt | Như khuyến nghị; bình chọn hoãn |
| 5 | Lời nhắn hội chúng có cần lưu lại sau buổi nhóm không? | Không lưu; có nút "Chép" từng lời nhắn | Chỉ giữ trong bộ nhớ |
| 6 | Diễn ý bằng AI (TA.1 PR 4): làm và để mặc định tắt, bạn tự bật để thử? | Có | Có, mặc định tắt |
| 7 | Bàn trộn Wing có gửi được mỗi mic một kênh USB riêng không, thường mấy mic nói? | Có thì làm TA.4 theo kênh | Làm lõi; phần Mac chờ câu trả lời |
| 8 | Sao lưu chương trình: thư mục nào (ổ ngoài, NAS), giữ mấy bản, giờ nào? | 20:00 thứ Bảy, giữ 4 bản | Tắt tới khi bạn chọn thư mục |
| 9 | Dò theo lời hát: gửi được 3 bản ghi buổi hát thật (mỗi bản 1 đến 2 bài, lấy từ đường tiếng gửi Zoom) để đo không? | Có thì mới quyết được chế độ tự chuyển | Chỉ phát hành chế độ gợi ý |

## 7. Rủi ro chung

- **Chồng mã chưa thử tay:** 14 task Linux đi nhanh hơn Mac nhiều. Mỗi PR lõi phải tự đủ (test, công cụ dòng lệnh khi có), không để lại mã "chờ Mac mới biết đúng sai".
- **Tệp nguy hiểm:** L15 đụng `ShowState.swift`, `ShowCommand.swift` (cộng thêm); L9, L4 đụng `LibraryFiles.swift`; không PR nào đổi `RenderScene.swift` hay định dạng tệp đã có. Thư mục mới trong thư viện (`timings/`, `.trash/media/`) là cộng thêm, bản cũ bỏ qua; vẫn phải ghi vào `docs/dinh-dang-tep.md`.
- **Lời nói và lời nhắn thật:** TA.3, TI.1 xử lý nội dung riêng tư. Không vào repo, không vào nhật ký `os.Logger` ở mức công khai, không vào gói mang đi.
- **Phối hợp thread khác:** X8 và TP.7 PR 2 cùng cần luồng SSE qua `RemoteConnection.OtherRoutes` (hiện chỉ trả được một lần, không giữ luồng). Ai làm trước thì mở rộng, người sau dùng lại.
