# Mảng TW. Trang soạn: nhập liệu thô trên web, AI dàn trang theo mẫu và rà chính tả, duyệt rồi nhập vào Hệ thống

**Model:** kế hoạch này Fable 5.2; code Opus 5.5; mẫu giao diện và tài liệu Sonnet 5.5 · **Nguồn:** lời Phuoc 2026-12-17 08:55 giờ VN: "Tôi muốn có một trang web để user nhập liệu thô, đẩy ra thiết kế slide theo template, có AI thiết kế và rà chính tả, sau khi duyệt thì sẽ push và nhập vào phần mềm chiếu." · **Trạng thái:** Phuoc chọn dịch vụ web riêng 2026-12-17; chờ văn bản mẫu cho TW.0; chưa code.

## 1. Hiểu yêu cầu và bối cảnh rộng

Hiện nay nội dung đi vào Hệ thống qua một người duy nhất ngồi ở máy chiếu: người đó nhận bài giảng, thông báo, chương trình qua Zalo hay tệp Word, rồi tự gõ, tự dàn trang, tự soát lỗi. Yêu cầu này tách việc đó ra làm ba chặng, mỗi chặng một người phù hợp:

1. **Người soạn** (Mục sư, thư ký, trưởng ban) mở một trang web ở bất cứ đâu, dán nội dung thô hoặc thả tệp.
2. **AI** chia nội dung thành các trang chiếu theo mẫu đã chọn, và rà chính tả. Người soạn xem, sửa, rồi gửi duyệt.
3. **Người duyệt** bấm duyệt. Bộ trình chiếu tự xuất hiện ở máy chiếu, người trực bấm Nhập là có trong Thư viện.

Các phần đã có trong repo mà mảng này phải phối hợp, không làm lại:

| Đã có | Ở đâu | Mảng TW dùng thế nào |
| --- | --- | --- |
| Định dạng `Presentation`, `Slide`, `Element` (chữ, ảnh, hình khối có khung tự do), `Theme` | `docs/dinh-dang-tep.md` mục 2, 3 | Trang soạn xuất **đúng định dạng này**. Không thêm định dạng mới, không đụng tệp nguy hiểm ở chặng đầu |
| Gói mang đi `.tcbundle`, nhập có kiểm SHA-256, hỏi khi trùng mã ("Giữ cả hai", "Thay bản trong thư viện", "Bỏ qua") | mục 7 của tài liệu trên, `LibraryStore` | Là đường nhập duy nhất. Trang soạn tạo `.tcbundle`, app nhập như mọi gói khác |
| Trợ lý soạn trong app: chia trang lời bài hát, dựng chương trình, "Sắp song ngữ bằng AI" (Sonnet 5.5) | `ComposeAssistant` (TA.2) | Giữ nguyên cho người ngồi ở máy. Trang soạn dùng lại **nguyên tắc** của nó: kết quả luôn là bản nháp, AI không tự sửa chữ |
| Nhập PPTX, loạt ảnh | `Importers/PPTX` (TN.1) | Người đã có sẵn PowerPoint vẫn đi đường này. Trang soạn dành cho nội dung **chưa dàn trang** |
| Máy chủ web nội bộ, ghép thiết bị bằng mã, Keychain riêng | `LocalWeb`, `ControlWeb` (remote web) | Dùng lại cách ghép mã và cách cất khoá cho bước nối máy chiếu với Trang soạn |
| Gọi Claude có thời hạn, khoá ở Keychain, đếm chi phí | `LiveCaption/HTTPTransport.swift` | Dùng cho phần app tải gói về (đường mạng có thời hạn) |
| Bản dịch 1925 (`vi1925`), bộ đọc địa chỉ câu `ReferenceParser` | `Scripture` | Kiểm câu Kinh Thánh trích trong nội dung: so với nguyên văn, không cho AI "sửa" lời Kinh Thánh |
| Slate: hệ thống web sẵn có của Phuoc, có tài khoản, lưu trữ NAS, đường dẫn trực tiếp mà app đã đọc được | `docs/kien-truc.md` mục 2b | Ứng viên làm nơi đặt Trang soạn (mục 3) |
| Quy tắc Tin Lành, bối cảnh khách Mỹ, Singapore và người Việt | CHECKLIST mục 1 (2026-12-02) | Lời nhắc AI: thuật ngữ Tin Lành, khớp bản 1925, cảnh báo từ Công giáo |

## 2. Năm nguyên tắc

1. **AI đề nghị, người quyết.** AI không bao giờ tự đổi một chữ nào của người soạn. Mỗi chỗ rà chính tả là một đề nghị có "Nhận" và "Bỏ"; phần dàn trang là bản nháp sửa được.
2. **Lời Kinh Thánh không qua tay AI.** Câu trích được nhận ra bằng địa chỉ (ví dụ "Giăng 3:16"), chữ lấy từ bản dịch đã chọn. Chỗ người soạn gõ khác bản dịch thì báo để người soạn chọn, AI không được viết lại.
3. **Xem trước trên web phải giống màn LED.** Cùng khung vẽ 1920 x 1080, cùng phông (đóng kèm ở cả hai phía), cùng khung và kiểu chữ. Chỗ còn có thể lệch (ngắt dòng của trình duyệt khác Core Text) được chặn bằng `autoFit` co chữ và test đối chiếu ở mục 6.
4. **Máy chiếu chỉ kéo về, không ai đẩy vào được.** App tự hỏi máy chủ bằng HTTPS đi ra; không mở cổng nào vào máy chiếu. Gói về nằm ở "Hộp nhận", **không tự vào Thư viện, không bao giờ tự lên màn**. Khi đang trình chiếu, việc tải chạy nền có thời hạn; mất mạng chỉ là một cảnh báo nhẹ (`plans/do-ben/README.md` mục 5).
5. **Repo công khai.** Khoá AI chỉ nằm ở máy chủ của Trang soạn, không nằm trong trang, không nằm trong repo. Nội dung thật của Hội Thánh không vào test hay ảnh chụp.

## 3. Quyết định 1: Trang soạn đặt ở đâu

Người soạn thường làm ở nhà, trước buổi nhóm, nên trang phải mở được qua Internet. Trang cần bốn thứ ở phía máy chủ: đăng nhập, nơi lưu bản soạn và ảnh, chỗ gọi AI (giữ khoá), và một hàng chờ để máy chiếu kéo về.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. App tự phục vụ trong mạng nội bộ** (dùng `LocalWeb` như remote web) | Không cần máy chủ, không tốn phí, xong nhanh nhất; khoá AI dùng luôn khoá trong Keychain | Chỉ mở được khi máy chiếu đang bật và cùng Wi-Fi. Người soạn ở nhà không dùng được, tức là không đạt mục đích chính. Thêm tải lên máy đang chiếu |
| **B. Dịch vụ web riêng** (trang tĩnh cộng hàm không máy chủ, ví dụ Cloudflare Pages, Workers, R2) | Độc lập, không phụ thuộc dự án khác; mở ở đâu cũng được; phí gần như bằng không ở quy mô một Hội Thánh | Phải tự làm đăng nhập, phân quyền, lưu trữ, sao lưu; thêm một dịch vụ và một tài khoản để trông coi; mã máy chủ nằm trong repo công khai nên phải giữ kỷ luật khoá chặt hơn |
| **C. Làm thành một phần của Slate** (khuyến nghị) | Dùng sẵn tài khoản, phân quyền, lưu trữ NAS, tên miền, quy trình triển khai và sao lưu của Slate; ảnh, video người soạn chọn từ Slate đi thẳng vào gói bằng đường dẫn trực tiếp mà app đã đọc được; một nơi đăng nhập cho mọi người; mở đường cho đề xuất 7 "Chọn từ Slate" | Sửa hai dự án; phụ thuộc Slate đang chạy (Slate ngừng thì không soạn mới được, nhưng máy chiếu không ảnh hưởng vì gói đã kéo về); cần một thread làm trong repo Slate theo quy trình của Slate |

**Phuoc chọn B, dịch vụ web riêng (2026-12-17 09:19 giờ VN, bấm thẻ).** Khuyến nghị ban đầu của kế hoạch là C; lý do của C (dùng sẵn đăng nhập và lưu trữ) nay thành việc phải tự làm ở mục 3a. Phần lõi (bộ dàn trang, mẫu, lời nhắc AI, bộ đóng gói) vẫn viết thành gói TypeScript độc lập với lớp vỏ máy chủ.

### 3a. Dựng dịch vụ riêng thế nào

| Việc | Khuyến nghị | Ưu | Khuyết | Phương án khác |
| --- | --- | --- | --- | --- |
| Nơi chạy | Cloudflare: Pages (trang), Workers (hàm gọi AI, hàng chờ), D1 (bản soạn, tài khoản), R2 (ảnh, gói) | Không có máy chủ để trông; quy mô một Hội Thánh nằm trong mức miễn phí; triển khai bằng GitHub Actions | Thêm một tài khoản nhà cung cấp; dữ liệu nằm ngoài NAS của bạn | Tự chạy trên NAS (dữ liệu ở nhà, nhưng phải lo đường vào từ Internet, chứng chỉ, sao lưu); Vercel cộng Supabase (tương đương, hai nhà cung cấp) |
| Đăng nhập | Liên kết một lần gửi qua email, chỉ địa chỉ trong danh sách mời | Không mật khẩu để quên hay lộ; quản trị mời từng người | Cần dịch vụ gửi thư; người soạn phải mở hộp thư | Đăng nhập Google (nhanh hơn, nhưng buộc mọi người có tài khoản Google) |
| Mã nguồn | Thư mục `Web/trang-soan/` trong repo này | Một CI, test đối chiếu web và app nằm cùng chỗ | Repo công khai: khoá chỉ ở kho bí mật của nhà cung cấp và GitHub Secrets, lời nhắc AI công khai | Repo riêng tư (kín hơn, nhưng test đối chiếu phải chép gói mẫu qua lại) |
| Sao lưu | Xuất D1 và R2 hằng đêm về một nơi của bạn | Mất dịch vụ vẫn còn bản soạn | Thêm một việc định kỳ | Không sao lưu: không khuyến nghị |

Giới hạn và giá của nhà cung cấp sẽ tra lại ở đặc tả TW.4, không dựa vào trí nhớ. **Việc cần bạn** trước TW.4: tạo tài khoản nhà cung cấp, một tên miền hoặc tên miền con cho Trang soạn, và cất khoá triển khai cùng khoá Anthropic vào GitHub Secrets (tôi sẽ gửi từng bước khi tới lúc). Chặng TW.0 đến TW.3 không cần các thứ này.

**Chặng 1 không phụ thuộc máy chủ**: trang xuất tệp `.tcbundle` để tải về và kéo thả vào app.

## 4. Quyết định 2: "AI thiết kế" nghĩa là gì

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **X. AI chọn và điền bố cục trong mẫu** (khuyến nghị) | Mọi trang cùng một ngôn ngữ thị giác, đúng mẫu Hội Thánh; kết quả là trang **sửa được** trong app (chữ là chữ, nên phiên dịch theo bối cảnh trang chiếu TP.8 và màn hình nhắc vẫn đọc được); cùng đầu vào cho kết quả ổn định, test được; rẻ | Cần đầu tư làm mẫu cho đẹp ngay từ đầu; AI không "sáng tác" ngoài mẫu |
| **Y. AI sinh hình tự do** (ảnh hoặc HTML mỗi trang) | Bất ngờ, đa dạng | Mỗi lần một kiểu, dễ ra "giao diện kiểu AI" mà Phuoc đã nói không muốn (2026-11-27); là ảnh nên không sửa được, sai một chữ phải sinh lại; chữ Việt trong ảnh sinh hay sai dấu; đắt và chậm |
| **Z. X cộng ảnh minh hoạ do AI gợi ý** | Như X, thêm ảnh nền hợp chủ đề | Vấn đề bản quyền và thẩm mỹ của ảnh sinh; để chặng sau, chỉ gợi ý từ kho ảnh của Hội Thánh trên Slate |

**Khuyến nghị: X.** Cụ thể:

- **Mẫu Trang soạn** là một bộ gồm bảng màu, phông, nền và 8 đến 10 **bố cục trang**: Tiêu đề lớn, Tiêu đề và ý chính, Danh sách ý, Câu Kinh Thánh, Trích dẫn, Ảnh và chữ, Ảnh toàn màn có chú thích, Thông báo (việc, ngày, nơi), Hai cột, Trang kết. Mỗi bố cục khai báo các ô (khung, kiểu chữ, số dòng và số ký tự tối đa).
- **AI nhận** nội dung thô đã đánh số từng đoạn cùng danh sách bố cục, **trả về** JSON theo lược đồ: mỗi trang dùng bố cục nào, ô nào lấy đoạn số mấy, từ đâu đến đâu. AI trả **vị trí**, không trả chữ (cùng cách "Sắp song ngữ bằng AI" đã làm ở `BilingualAssembler`), nên không thể lén sửa hay bịa nội dung. Hệ thống dựng chữ từ chính văn bản gốc và kiểm: không đoạn nào bị bỏ sót, không ô nào tràn.
- **Tóm ý** (rút một đoạn văn dài thành ba gạch đầu dòng) là việc khác hẳn vì AI phải viết chữ mới. Đây là nút riêng "Tóm ý đoạn này", kết quả hiện cạnh bản gốc để người soạn nhận hay bỏ, và trang đó mang nhãn "AI tóm ý" cho người duyệt thấy.
- **Bộ dàn trang** biến kết quả thành `Element` có khung tuyệt đối (`slot: null`) trên khung vẽ 1920 x 1080. Nhờ vậy chặng đầu **không đổi định dạng tệp**. Khi mảng này ổn, mới xét thêm `Theme.layouts` để đổi mẫu một lần cho cả bộ (đổi định dạng, cần migration và `.bak`, là đề xuất riêng).

## 5. Rà chính tả

Ba lớp, chạy theo thứ tự, mỗi lớp cho ra danh sách đề nghị cùng một dạng (vị trí, chữ cũ, chữ đề nghị, lý do):

1. **Luật, không cần AI:** dấu cách thừa, dấu câu sai chỗ, viết hoa đầu câu, dấu thanh đặt lệch kiểu (hoà và hòa: theo một kiểu thống nhất do Hội Thánh chọn), chữ lặp, ngoặc không đóng. Tức thì, miễn phí.
2. **Kinh Thánh và danh xưng:** nhận địa chỉ câu, so chữ trích với bản dịch đã chọn (1925 mặc định; bản khác khi Hội Thánh có quyền dùng); danh xưng viết hoa theo lệ Tin Lành (Đức Chúa Trời, Chúa Giê-xu, Đức Thánh Linh, Hội Thánh); cảnh báo từ không thuộc cách dùng Tin Lành. Bảng từ sửa được theo Hội Thánh.
3. **AI:** lỗi gõ, lỗi dấu hỏi ngã, từ dùng sai nghĩa, câu tiếng Anh sai ngữ pháp trong trang song ngữ. Lời nhắc cấm viết lại văn phong; mỗi đề nghị phải chỉ đúng một đoạn ngắn. Đề nghị nào không khớp vị trí trong văn bản gốc thì bị loại trước khi hiện.

Người duyệt thấy số đề nghị còn chưa xử lý; bộ còn đề nghị mức "sai rõ" chưa xử lý thì nút Duyệt hỏi lại một lần.

**Model:** dàn trang và tóm ý dùng Claude Sonnet 5.5 (đã chọn cho Trợ lý soạn 2026-12-10); rà chính tả thử Haiku 5.5 trước, không đạt mới lên Sonnet. Chi phí mỗi bộ ước vài xu Mỹ; con số thật đo ở bản thử TW.0 trên 10 văn bản mẫu rồi mới ghi vào đặc tả.

## 6. Dòng công việc và đường vào app

Trạng thái của một bộ: **Nháp**, **Chờ duyệt**, **Đã duyệt**, **Đã vào máy chiếu**; kèm "Trả lại" (người duyệt ghi lý do) và "Có bản sửa" (sửa sau khi đã duyệt thì phải duyệt lại).

Vai: **người soạn** (tạo và sửa bộ của mình), **người duyệt** (duyệt, trả lại, sửa trực tiếp), **quản trị** (mẫu, bảng từ, nối máy chiếu). Một người giữ nhiều vai được; Hội Thánh nhỏ có thể bật "tự duyệt".

Đường vào app, làm theo hai nấc:

- **Nấc 1, tệp:** nút "Tải gói" cho tệp `.tcbundle`; kéo vào app là nhập. Không cần mạng ở máy chiếu, dùng được ngay sau chặng 1.
- **Nấc 2, Hộp nhận:** quản trị nối máy chiếu với Trang soạn một lần bằng mã (máy cất một khoá riêng ở Keychain, mục riêng không bị `.tccfg` xuất ra). App hỏi hàng chờ mỗi 60 giây khi rảnh và mỗi 5 phút khi đang trình chiếu, bằng `URLSession` nền có thời hạn. Có bộ mới thì ô Thư viện hiện chấm "Hộp nhận (2)". Người trực mở, xem trước từng trang, bấm **Nhập** (vào Thư viện qua đúng đường `.tcbundle`) hoặc **Nhập và thêm vào chương trình** hôm nay. Khoá khi đang nhóm (TD.2) vẫn cho thêm, không cho thay mục đang lên màn.
- **Bản sửa của bộ đã nhập:** giữ nguyên mã bộ, tăng số bản. App hiện "Có bản sửa" và so hai bản theo trang. Bộ đang lên màn thì bản sửa đi vào bản nháp (T1.14a), không thay nóng.

Chống lệch giữa web và app: repo `trinh-chieu` giữ **bộ gói mẫu** do bộ đóng gói của Trang soạn sinh ra; test Swift đọc từng gói bằng `DocumentCoding` và dựng ảnh chuẩn bằng `SceneResolver`. Trang soạn đổi cách xuất mà app không đọc được thì CI đỏ ở phía nào sửa.

## 7. Chia chặng và PR

| Chặng | Việc | Nơi làm | Model | Phụ thuộc |
| --- | --- | --- | --- | --- |
| **TW.0** | Bản thử trên 10 văn bản thật (bài giảng, thông báo, chương trình): đo AI dàn trang đúng bao nhiêu, rà chính tả bắt được gì, chi phí, thời gian. Kết quả quyết định lời nhắc và model | Linux, công cụ dòng lệnh | Opus 5.5 | Phuoc gửi 10 văn bản mẫu (xoá tên người thật trước khi đưa vào repo, hoặc để ngoài repo) |
| **TW.0m** | Mẫu giao diện: màn Nhập liệu, màn Dàn trang (danh sách trang, xem trước, bảng đề nghị), màn Duyệt, Hộp nhận trong app; một Mẫu Trang soạn đầu tiên đủ 10 bố cục. Cỡ 390, 820, 1280 cho web; 1280, 1512, 1920 cho Hộp nhận | `design/` | Sonnet 5.5 | **Phuoc duyệt** trước mọi PR giao diện |
| **TW.1** | Lược đồ Mẫu Trang soạn và bộ dàn trang (TypeScript thuần): bản soạn thành `Presentation`; bộ đóng gói `.tcbundle`; bộ gói mẫu và test đối chiếu Swift | Gói `Web/trang-soan` trong repo này, CI Ubuntu | Opus 5.5 | TW.0 |
| **TW.2** | Rà chính tả lớp 1, 2 (luật, Kinh Thánh, danh xưng) | cùng gói | Opus 5.5 | TW.1 |
| **TW.3** | Lớp AI: dàn trang theo vị trí, tóm ý, rà chính tả lớp 3; bộ kiểm trả lời; test bằng trả lời ghi sẵn | cùng gói, phần máy chủ | Opus 5.5 | TW.0, TW.1 |
| **TW.4** | Trang web: Nhập liệu, Dàn trang, xem trước, Tải gói; triển khai lên dịch vụ. **Hết chặng 1: dùng được bằng tệp** | `Web/trang-soan`, cần tài khoản dịch vụ của Phuoc | Opus 5.5 | TW.0m, TW.1 đến TW.3 |
| **TW.5** | Đăng nhập bằng liên kết email, vai, dòng duyệt, lịch sử bản, sao lưu | `Web/trang-soan` (máy chủ) | Opus 5.5 | TW.4 |
| **TW.6** | Hàng chờ cho máy chiếu, nối máy bằng mã; lõi Hộp nhận trong `TrinhChieuCore` (Linux), giao diện Hộp nhận (Mac) | repo này | Opus 5.5 | TW.5, mẫu Hộp nhận |
| **TW.7** | Bản sửa và so bản; ảnh chèn bằng đường dẫn trực tiếp của Slate; thêm Mẫu Trang soạn; lời bài hát và chương trình buổi nhóm đi qua Trang soạn | cả hai | Opus 5.5 | TW.6 |

Ước lượng thô: chặng 1 (TW.0 đến TW.4) khoảng 8 đến 10 ngày làm việc của một chuỗi; chặng 2 (TW.5, TW.6) 8 đến 10 ngày vì tự làm đăng nhập, lưu trữ và sao lưu. Mảng này gần như không cần máy Mac cho tới TW.6, nên chạy song song được với các chuỗi đang mở mà không tranh đợt thử tay.

Thư viện: phần Swift không thêm thư viện nào. Phần web là ngăn xếp mới (TypeScript); danh sách thư viện web sẽ nêu ở đặc tả TW.1 để Phuoc duyệt, theo cùng lệ "không thêm ngoài danh sách đã duyệt".

## 8. Rủi ro

| Rủi ro | Cách chặn |
| --- | --- |
| Xem trước web lệch màn LED (ngắt dòng, phông) | Đóng kèm cùng phông; khung tuyệt đối; `autoFit` co chữ; ảnh chuẩn đối chiếu trong CI; Hộp nhận xem trước bằng chính lõi dựng hình của app trước khi Nhập |
| AI sửa hoặc bịa nội dung | AI chỉ trả vị trí; bộ kiểm loại trả lời không khớp văn bản gốc; tóm ý là nút riêng có nhãn |
| Nội dung Hội Thánh gửi ra dịch vụ AI | Ghi rõ trên trang; nút tắt AI cho từng bộ (khi đó chỉ chạy luật); không gửi tên người soạn, chỉ gửi văn bản |
| Người lạ đẩy nội dung vào máy chiếu | Máy chỉ kéo; khoá riêng từng máy, thu hồi được; gói phải qua trạng thái Đã duyệt; nhập luôn cần người trực bấm |
| Mẫu xấu thì mọi bộ đều xấu | Đầu tư TW.0m: một mẫu làm kỹ, Phuoc duyệt từng bố cục, trước khi viết dòng mã giao diện nào |
| Dịch vụ ngoài ngừng hoặc đổi điều khoản | Gói lõi độc lập với lớp vỏ; sao lưu hằng đêm; nấc tệp luôn dùng được |

## 9. Câu cần Phuoc chọn

1. ~~Trang soạn đặt ở đâu~~: **Phuoc chọn B, dịch vụ web riêng (2026-12-17).** Còn ba điểm ở mục 3a dùng khuyến nghị nếu bạn không nói khác: Cloudflare, đăng nhập bằng liên kết email, mã nằm trong repo này.
2. **Ai dùng** (giả định đang dùng nếu chưa trả lời): chỉ người của Hội Thánh mình, có đăng nhập, khoảng dưới 20 người; chưa mở cho Hội Thánh khác.
3. **Nội dung đợt đầu** (giả định): bài giảng, thông báo, trang chung. Lời bài hát và chương trình buổi nhóm để TW.7 vì app đã có Trợ lý soạn cho hai loại này.
4. **Mười văn bản mẫu** cho TW.0: Phuoc gửi vào thread, càng lộn xộn như ngoài đời càng tốt.
5. **Mẫu đầu tiên**: Phuoc có sẵn bộ nhận diện (màu, phông, logo) của Hội Thánh hay của Oneway Studio để dựng mẫu theo không; nếu không, tôi đề xuất ba hướng ở TW.0m.
