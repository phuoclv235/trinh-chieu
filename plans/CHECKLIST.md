# Checklist dự án: yêu cầu của Phuoc, lộ trình, việc đang chờ

Cập nhật: 2026-12-01. Tệp này là **nơi duy nhất** ghi yêu cầu Phuoc đã nêu, thứ tự việc và tiến độ, để không thread nào phải dựa vào trí nhớ của phiên làm việc (Phuoc yêu cầu 2026-12-01).

**Quy tắc cập nhật:** mỗi PR làm xong, mở mới hoặc đổi thứ tự một task phải sửa tệp này trong cùng PR. Mỗi yêu cầu mới của Phuoc được chép **nguyên văn kèm ngày** vào mục 1 ngay trong lượt nhận. Phần lập luận và đặc tả vẫn ở `plans/giai-doan-0-1/`, `plans/giai-doan-1b/`, `docs/doi-chieu-tinh-nang.md`; khi lệch nhau về thứ tự hoặc trạng thái thì tệp này đúng.

## 1. Yêu cầu và quy tắc Phuoc đã nêu

Chép nguyên văn. Cột "Đã đưa vào" ghi nơi yêu cầu được thực hiện.

| Ngày | Lời Phuoc | Đã đưa vào |
| --- | --- | --- |
| 2026-11-26 | Duyệt kế hoạch kiến trúc; phân vai model: kế hoạch Fable 5.2, code Opus 5.5, việc nhỏ Sonnet 5.5 | `CLAUDE.md` mục 2 |
| 2026-11-26 | Trình chiếu đồng bộ nhiều máy, cùng mạng nội bộ, media từ NAS qua link trực tiếp của Slate | Giai đoạn 2b |
| 2026-11-26 | Cần hai bản dịch: Truyền Thống 1925 và Hiệu Đính 2010 (bản 2010 không đưa vào repo, không đóng gói) | T1.12 (1925 xong), T1.13 |
| 2026-11-27 | "Xong thì tự duyệt làm tiếp" | Task xong và CI xanh thì mở task kế tiếp, không chờ |
| 2026-11-27 | Máy chạy buổi nhóm thật là Mac mini M4 bản base; khi chiếu máy còn chạy ứng dụng web và Zoom, phải nhẹ máy | Tiêu chí hai mức; T1.11a, T1.16 |
| 2026-11-27 | Không muốn giao diện kiểu AI; thẩm mỹ cao, độc nhất | `docs/ui-rules.md`, hướng "Bàn trộn" |
| 2026-11-28 | Bỏ giao diện sáng, chỉ giao diện tối | `CLAUDE.md` mục 3 |
| 2026-12-01 | "Ưu tiên làm các chức năng chính trước, với Zoom và chức năng tích hợp phiên dịch trực tiếp AI" | Chặng 1b |
| 2026-12-01 | "Dịch Anh Việt qua lại, nên dùng API, đã có acc Apple Dev, Zoom 2 chiều"; bàn trộn Behringer Wing 48; Zoom bản họp thường | TP.0 đến TP.7, TZ.2, TZ.3 |
| 2026-12-01 | "tôi có thể custom vị trí các thành phần trên màn LED, tham khảo OBS" (chọn phương án A); màn LED "4k, 16:9" | TB.1, TB.2a, TB.2 |
| 2026-12-01 | Kiểu phụ đề: "B&C, thêm option là 1 block để tôi sắp xếp trên LED theo kiểu module" | TP.1 (ba kiểu: Dải ngang, Chữ viền, Khối) |
| 2026-12-01 | "Phần sửa lời, nội dung slide... cũng nên bật cửa sổ riêng để tiện edit khi đang chiếu" (chọn phương án A) | T1.14, T1.14a |
| 2026-12-01 | Duyệt clip chuyển cảnh: "Dissolve ổn" | T1.11a ghi "Đạt" |
| 2026-12-01 | "Rồi lộ trình tổng quát thì sao? Chức năng capture chiếu lên, lấy luồng Zoom... Thì sao" | TZ.3 PR 2, TZ.4 (đề xuất 25) |
| 2026-12-01 | "Đồng bộ lại để khớp, gộp luôn các cải tiến từ các phần mềm sân khấu khác đã phân tích. Luôn update lộ trình và code liên tục để hoàn thành app sớm nhất, đừng để chờ đợi các phản hồi của tôi nếu không liên quan hoặc chưa cần thiết" | Tệp này; chặng 1c (ĐC1 đến ĐC8); mục 2 |
| 2026-12-01 | "Ghi nhớ luôn cập nhật tiến độ, yêu cầu... ra file checklist để không phụ thuộc vào trí nhớ của bạn" | Tệp này |
| 2026-12-01 | "Lộ trình ưu tiên các chức năng nền tảng và AI, thường sử dụng trước các chức năng nâng cao." | Mục 2, thứ tự ở mục 3 và 4 |
| 2026-12-01 | "Đẩy các việc khác trước đi" (khi được nhắc việc duyệt mẫu trình soạn bố cục LED) | Cách hiểu: việc đang chờ Phuoc lùi lại, việc không phải chờ làm trước. TB.2 chuyển xuống cuối chặng 1b, không chặn task nào (mục 4.2, mục 5) |
| 2026-12-01 | "duyệt look, cho phép thêm nhiều layer và thêm filter cho layer..." | Mẫu `design/looks.html` đã duyệt: TB.2 có đặc tả và trở lại hàng đợi. Nhiều lớp và bộ lọc: task TB.3 |
| 2026-12-01 | "Cho khung media với khung slide (nền và element) song song với nhau để tiện thao tác, nhớ là đứng ở khía cạnh là chuyên gia UX UI để thiết kế giao diện thông minh, thao tác nhanh nhất khi trình chiếu" | Task T1.17: mẫu hai bố trí (cạnh nhau, trên dưới) trước, Phuoc duyệt rồi mới code |
| 2026-12-01 | "ý là có layer, foreground, background..." (trả lời câu hỏi về khung Media) | T1.17 mục 1a: ba lớp Lớp phủ, Trang chiếu, Nền; công tắc đích trong khung Media; TB.3 thêm vùng `foreground` |
| 2026-12-01 | "Mở bài hát audio thì sao?", rồi "ok" với đề xuất lớp Âm thanh riêng (độc lập với hình; phát, dừng, mờ dần, lặp, hàng chờ; ra thiết bị đã chọn như Wing qua USB; gắn nhạc vào bài hát trong chương trình; F4 tắt lớp này) | Task T1.18 Lớp Âm thanh cơ bản, kéo một lát của giai đoạn 3 lên chặng 1b; ô Âm thanh trong mẫu T1.17 |
| 2026-12-01 | "Lưu ý tôi cần app này chạy mượt, chống treo, crash"; "Chạy thử sau. tôi nhắc để khi code phải lưu ý. Ngay cả khi play một file video bị lỗi thì app cũng ko bị treo,lỗi theo"; "Hoăc rớt thiết bị ngoại vi thì gắn vào chạy tiếp liền" | Quy tắc độ bền khi code: `CLAUDE.md` mục 1 và `plans/do-ben/README.md` mục 5. Mảng TR (đề xuất) ở mục 4.1; chạy thử dài để sau |
| 2026-12-01 | "Ghi nhớ: Mõi khi tôi nhắn yêu cầu gì thì hãy phân tích, hiểu bối cảnh rộng với các điều liên quan, phối hợp chúng và đề xuất luôn chứ đừng chỉ làm theo đúng chính xác những gì tôi yêu cầu. Hãy luôn hỏi rõ, và luôn đề xuất những phương án tốt, thông minh nhất." | Mục 2 (cách làm việc); `CLAUDE.md` mục 1 |
| 2026-12-01 | "Đồng ý 3 khung" (ngưỡng bấm thẻ lên màn) | Tiêu chí 2 của `plans/giai-doan-0-1/T1.8-dieu-khien-truc-tiep.md` đã sửa thành dưới 3 khung |
| 2026-12-02 | "1920" (màn điều khiển), "Duyệt A, giao diện có thể co giãn bề rộng các khung" | Mẫu T1.17 duyệt bố trí A (hai khung cạnh nhau) cho màn điều khiển 1920; B là dự phòng khi cửa sổ hẹp. Vạch co giãn giữa hai khung và mép hai cột bên (thêm vào mẫu và đặc tả T1.17 mục 3b). T1.17 PR 2, PR 3 và T1.18 PR 2 mở |
| 2026-12-02 | "Tới đâu" (hỏi tiến độ bố cục LED), rồi "Tiến trình zoom, AI, rồi bố cục" | Thứ tự ưu tiên: Zoom, rồi phiên dịch AI, rồi bố cục LED. Mục 5: thứ tự các đợt Mac đổi thành 1, 4, 2; TB.2 không đưa lên trước |
| 2026-12-02 | "đồng ý 3" (duyệt mẫu bổ sung phiên dịch TP.4m, PR #84) | Đồng ý cả ba đề xuất: hiện tên nhà cung cấp; đèn gửi tiếng có chữ "Đang gửi"; nhãn "Đã sửa" tự mất sau 10 giây, nền nháy một lần. Ghi vào đặc tả TP.4 mục 2 |
| 2026-12-02 | "Chức năng dịch có thể đọc nội dung trên slide để hiểu bối cảnh, dịch nhanh và dự đoán trước nội dung dịch vì diễn giả sẽ chia sẻ theo nội dung slide. Còn riêng khi tương tác nói chuyện thì có thể không phụ thuộc nội dung slide" | TP.8 Dịch theo bối cảnh trang chiếu: bối cảnh trong lời nhắc, dịch sẵn dòng của trang, gợi ý từ vựng, tự nhận lúc nói tự do |
| 2026-12-02 | "đẩy nhanh tiến độ" | Chuỗi phiên dịch chạy song song: thread chuỗi TP nhận TP.3b PR 1b (nối lớp chốt sớm vào phiên), TP.3b PR 2 (bộ dịch Haiku), TP.2 PR 1 và các phần TP sau; thread Zoom làm TP.3b PR 1a rồi dừng phần TP |
| 2026-12-02 | "Chế độ chiếu clip loop hoặc stop hoặc cue clip khác có trong kế hoạch chưa" | Trả lời: Lặp đã có; Dừng chỉ ngầm có; phát tiếp clip khác chưa có. Task T1.19 Khi phát hết: bốn chế độ theo từng media (Lặp, Dừng ở khung cuối, Trả lớp, Phát tiếp một media chỉ định) và "tự sang trang khi video hết" theo trang; mặc định ở mục 6 dòng 11 |
| 2026-12-02 | "chưa thấy thay đổi giao diện Media"; "Tôi còn 10h để code hoàn chỉnh app chạy thử sự kiện" | T1.17 PR 3 làm ngay bản tối giản; thứ tự tới hạn (khoảng 4:45 sáng 3/12): khung Media, lớp Âm thanh và F4 (T1.18 PR 2, T1.15 PR 2), khôi phục sau crash (TR.2 PR 2); khoảng 2:45 sáng dừng tính năng, chỉ sửa lỗi |
| 2026-12-02 | "16h"; "10h sáng xong tính năng để chiều chạy"; "Tôi đã dùng hết 70% usage" | Hạn tính năng 10:00 sáng 3/12 (03:00 UTC), sự kiện buổi chiều; từ đó chỉ sửa lỗi và chạy thử trọn buổi. Làm tiết kiệm: ít chụp màn hình, báo cáo ngắn. T1.18 PR 2 bản tối giản đi chung PR #107 (bộ phát, mờ dần, hàng chờ, F4, ⇧F4, ⌥Space, lọc Âm thanh); phần gắn nhạc vào mục chương trình để sau. TR.2 PR 2 (khôi phục sau crash, chế độ an toàn) cũng gộp vào PR #107 |
| 2026-12-02 | "Tự động nhận biết ngôn ngữ để dịch sang ngôn ngữ còn lại, không nhận diện thêm ngôn ngữ khác khi đang chọn cặp ngôn ngữ hiện tại, ví dụ đang chọn Anh Việt 2 chiều thì chỉ giới hạn trong đó để tránh dịch bậy. Phần text khi chế độ dịch 2 chiều thì sẽ layout trái phải thay vì 1 chỗ cho cả 2 ngôn ngữ để tiện theo dõi. Và chữ sẽ trôi push lên, giống giống kiểu tin nhắn messenger"; "Mockup tôi xem thử trc" | Giao thread phiên dịch: làm mẫu trước cho Phuoc duyệt rồi mới code |
| 2026-12-02 | "Hiện tại đã có chức năng xem bối cảnh slide dịch chưa" | TP.8 PR 1 (lõi) đã có; thread Mac nối vào app trong PR #107 (bộ dịch nhận chữ trang đang chiếu, trang kế, ghi chú) |
| 2026-12-02 | "Bổ sung tính năng chiếu lời bài hát song ngữ" | Đề xuất 19; giao thread bố cục LED làm mẫu cho Phuoc duyệt rồi code. Cách tạm cho sự kiện: gõ dòng tiếng Anh dưới dòng tiếng Việt |
| 2026-12-02 | "Có tạo nhiều scene và bố cục co kéo layer, chứ thao tác nhập số liệu ko khả thi" | TB.2 bản tối giản cho sự kiện: cửa sổ "Cảnh đầu ra" (⌥⌘L) kéo dời, kéo tay nắm, hút cạnh, danh sách cảnh tạo, nhân bản, đổi tên, xoá; ô số giữ làm phụ. Chưa có hoàn tác, bản nháp và nút "Áp dụng lên màn" của đặc tả đầy đủ |
| 2026-12-02 | "Có bộ đếm ngược và thông báo cho màn nhắc chiếu ngược" | Bản tối giản trên lõi TD.5 (thread Mac): menu Đồng hồ và ⌘K đặt phút giây, Bắt đầu, Tạm dừng (⌃⌘T), Đặt lại; chữ lớn góc phải màn hình nhắc, vàng dưới 2 phút, đỏ và đếm âm khi hết giờ. Thông báo một dòng (⌃⌘M, Gửi, Xoá) thành dải đỏ đáy màn hình nhắc, không bao giờ lên LED hay Zoom |
| 2026-12-02 | "Chữ trên màn chiếu ngược bị nhỏ, nhìn xa khó thấy" | Màn hình nhắc: chữ trang mặc định 110 (trước 64), trang kế 60, ghi chú 48, giờ 72; ⌃⌘+ và ⌃⌘− chỉnh cỡ chữ trang 50% đến 180%, ⌃⌘0 về mặc định, máy nhớ mức |
| 2026-12-02 | "Lúc chiếu clip thì màn chiếu ngược hiện gì?" | Trước đây không hiện gì về clip. Nay clip ghim ở Nền hoặc Lớp phủ hiện tên và thời gian còn lại cỡ lớn ở hàng trên, vàng khi dưới 10 giây. Hình xem trước nhỏ để sau (tốn thêm một luồng giải mã) |
| 2026-12-02 | "Rồi muốn đẩy màn Zoom lên màn chiếu ngược được chứ?" | ⌃⌘Z xoay vòng hình Zoom trên màn hình nhắc: Tắt, Khung góc, Toàn màn; dùng chung lần chụp với nguồn F5; đồng hồ và thông báo nổi bên trên |
| 2026-12-02 | "Import Media ở đâu? Phân loại category?" | Trước đây chỉ nhập media qua Soạn thảo, chưa có nhóm. Nay khung Media nhận kéo thả tệp, thư mục và nút Nhập… (chọn nhiều); nhóm do người dùng tạo lưu bằng `tags` sẵn có (không đổi định dạng), hàng chip lọc, kéo media vào chip, chuột phải đổi tên, xoá. Tự đọc thời lượng video cũ ở nền |
| 2026-12-02 | "Các chương trình của tôi sẽ chủ yếu trong bối cảnh hội thánh và mục vụ Tin lành. Các thành phần tham dự là khách từ US, Singapore... Và người Việt ở Sài gòn"; "Khi đang dịch thì tự lưu nội dung nói để tạo ra bối cảnh của buổi nói chuyện để dịch sát hơn."; "Ok, final phần dịch" | PR #111: lời nhắc Tin Lành mặc định (Bản Truyền Thống 1925, tiếng Anh quốc tế), ô "Bối cảnh buổi nhóm" trong menu Phiên dịch (vào lời nhắc có lưu đệm), ngữ cảnh 8 câu trong 3 phút, tự ghi lời ra `Tài liệu/TrinhChieu/Phiên dịch`. Phạm vi phiên dịch chốt; tóm tắt định kỳ để sau sự kiện |
| 2026-12-02 | Thử thật trên Mac bản #111 (luồng Mac báo qua coordinator): chế độ Hai chiều ra cụm vụn ("năng của" ra "of"), lặp ("and then in English" rồi "then in English"), thiếu đầu câu | PR #117 (gộp chung với đổi CI): lớp làm liền mạch chữ Gemini (bản nháp bắt đầu lại giữa lời thì nối vào phần đã nghe, bỏ phần lặp đuôi lời trước trong 2 giây, nhãn ngôn ngữ đổi khi hai tin liền nhau), cụm dưới 4 từ chưa hết câu thì gộp với cụm sau. Chờ luồng Mac thử lại |
| 2026-12-02 | "Loại bỏ lỗi dịch bị vô tri để ra 1 câu tối nghĩa được ko" | Cùng PR #117: lời nhắc dịch bảo trả rỗng khi cụm quá vụn, chỉ tiếng đệm hay nghe nhầm, cấm đoán thêm chữ cho thành câu; câu chỉ có tiếng đệm ("ờ", "à", "um") không gửi đi dịch. Không thêm lượt gọi AI |
| 2026-12-02 | "Câu rất ngắn mà có nghĩa thì vẫn giữ chứ, phải so sánh trong bối cảnh và nhận biết style nói chuyện của người nói để dịch cho phù hợp" | Cùng PR #117: lời nhắc bắt buộc dịch câu ngắn có nghĩa ("Amen", "Yes", lời chào, tên), đọc cùng các câu trước để hiểu nghĩa; quy tắc 12 giữ giọng và phong cách người nói (giảng, cầu nguyện, chào, làm chứng) theo các câu trước |
| 2026-12-02 | "Kiểu người hóm hỉnh, nghiêm túc, nói dài lê thê, hay nói gọn cụt..." | Cùng PR #117: quy tắc 12 thêm bốn kiểu: hóm hỉnh giữ nét hài (chuyển câu đùa, chơi chữ cho người nghe vẫn hiểu), nghiêm túc giữ nghiêm, nói dài giữ đủ ý nhưng bỏ lặp lắp bắp và tiếng đệm, nói cụt giữ ngắn gọn không độn chữ |
| 2026-12-02 | "Khi dịch song song 2 ngôn ngữ thì ghi nhớ bối cảnh của riêng 2 người, và cũng phân biệt khi đổi mic cho người khác, người thứ 3, thứ 4... nói thì khác" | Cùng PR #117: Hai chiều vốn giữ ngữ cảnh riêng cho mỗi ngôn ngữ (mỗi người một ngữ cảnh); thêm lệnh "Người nói mới (trao mic)" ⌃⌥⌘N trong menu Phiên dịch: quên ngữ cảnh và phong cách người trước, ghi dấu vào tệp lời. Tự nhận người nói qua giọng (phân biệt người nói) hoặc mỗi mic một kênh: để sau sự kiện, ghi vào docs/de-xuat.md |
| 2026-12-02 | "hướng 1" (lệnh Người nói mới); "Nên có các nút bấm để thao tác trực quan" | Cùng PR #117: khối "Phiên dịch" ở cột phải màn Trực tiếp, bản gọn theo mẫu đã duyệt TP.1m: đèn, trạng thái, Bật/Tắt, chọn chiều dịch, Người nói mới, Bối cảnh, bật tắt phụ đề LED, Zoom, Màn nhắc. Bảng đầy đủ (mức âm, dòng đang giữ, Chặn dòng, Tạm dừng) vẫn ở TP.4 PR 2 |
| 2026-12-02 | "Phần bối cảnh chương trình dịch AI gắn với Chương trình thay vì chung trong phần mềm" | Cùng PR #117: bối cảnh buổi nhóm lưu theo `id` từng Chương trình (cài đặt ứng dụng, khoá `interpretation.eventContexts`), đổi chương trình là đổi bối cảnh cả khi đang dịch; lời nhắc Tin Lành vẫn chung làm nền. Bối cảnh chung cũ chuyển cho chương trình đầu tiên được mở. Chưa nằm trong tệp chương trình (đổi định dạng tệp cần chuyển đổi và .bak): để sau sự kiện, khi cần mang sang máy khác |
| 2026-12-02 | "hoàn chỉnh giao diện luôn đi"; chọn "A. Lớp hiệu ứng trên màn LED" | PR #118: lớp hiệu ứng Core Animation phủ trên cửa sổ LED ở chế độ Hai chiều (`CaptionStyle.overlay`): hai cột kính tối bo góc có vệt sáng, chữ hiện dần từng từ 0,16 giây, dòng cũ đẩy lên mượt 0,65 giây, tối đa 3 dòng, cột người đang nói trôi lên và rỗng. Menu Phiên dịch có công tắc "Hiệu ứng phụ đề trên LED" làm đường lùi về Hai cột thường. Chưa có: kính tự đổi sáng tối theo nền, làm mờ nền thật |
| 2026-12-02 | "Các layer có hiệu ứng bo góc, viền, hiện đại" | Bộ lọc vùng thêm viền và đổ bóng (khoá tuỳ chọn, tệp cũ đọc được, không cần chuyển đổi); bộ dựng hình Metal vẽ bo góc, độ mờ, viền, bóng (phần vẽ hiệu ứng của TB.3 PR 3); trình soạn cảnh có mục Hiệu ứng với kiểu Phẳng, Kính, Viền mảnh, Nổi. Chưa vẽ: làm mờ, chỉnh màu |
| 2026-12-02 | "Bổ sung bản KT tiếng Anh miễn phí luôn"; "KJV" | KJV (phạm vi công cộng) lọc 66 sách bằng `scripts/kinh-thanh-66-sach.py`, tệp nhập ở thư mục dự án `kinh-thanh/kjv.xml`; ô "Song ngữ" trong tab Kinh Thánh; câu đang chiếu kèm KJV làm bối cảnh cho bộ dịch |
| 2026-12-02 | "Thêm chức năng lưu mẫu template cho text" | Mục "Mẫu chữ" trong thẻ Chữ: lưu kiểu chữ có tên (cài đặt của máy), áp cho ô đang chọn hoặc mọi ô cùng vị trí trong bài, lưu trùng tên là cập nhật, xoá mẫu. Chưa đồng bộ giữa các máy (để sau, khi đưa vào thư viện) |
| 2026-12-02 | "Làm sao để chuyển nhanh scene khác nhau trong quá trình chiếu?"; "Nên có nút bấm vì không nhớ hết phím tắt. Có khung quản lý scene, trong scene có thể duplicate cùng loại layer, ví dụ tôi chiếu video size nhỏ, và dưới nền cũng là video đó full size áp filter tối, mờ, blur..."; "Lưu ý tối ưu giao diện và hiệu suất" | Dải nút Cảnh ở cột phải chế độ Trực tiếp (bấm đổi cảnh, ⌃⌥1–9, chuột phải nhân bản, đổi tên, xoá, mở trình soạn). Nhân bản vùng nền (hai vùng dùng chung một lần giải mã ở cỡ vùng lớn nhất), nút đưa lên, đưa xuống, xoá vùng. Độ sáng, tương phản, bão hoà, kiểu "Nền tối" vẽ thật trong shader của lớp. Cả ba nằm trong PR #119. Blur ở độ phân giải giảm chỉ khi kịp trước 03:00 UTC 3/12 |
| 2026-12-02 | "xong" (thử thật #117 trên Mac: câu còn vụn 4 đến 6 cụm, chiều Anh → Việt không chạy, dòng "Empty string." lên LED, mỗi lần đổi chiều ra một tệp lời mới) | PR sửa sau thử thật: gom các cụm chốt sớm thành trọn câu rồi mới dịch (đóng ở dấu kết câu, ngưng nói 0,3 giây sau cụm cuối, hoặc gom quá 2,5 giây); chữ rõ tiếng Anh hay tiếng Việt thì theo chữ, không theo nhãn của bộ nhận dạng; lời đáp ghi chú ("Empty string", "(no speech)") coi như rỗng, lời nhắc dặn trả rỗng thật; một tệp lời cho cả buổi (cùng chương trình, trong ngày), dòng đánh dấu Tắt, Bật, đổi chiều, người nói mới ghi ngay trong tệp |
| 2026-12-02 | "Trong phần tiết mục thì cho phép cue slide/media voiw scene luôn" | Mục chương trình (bài hát, Kinh Thánh, media) có trường `lookID` tuỳ chọn: chuột phải mục, "Cảnh khi vào mục". Vào mục thì LED đổi cảnh cùng trang đầu; trang có hành động `setLook` riêng vẫn thắng; cảnh đã xoá thì giữ cảnh đang chiếu. Tệp cũ đọc được, không đổi phiên bản định dạng |
| 2026-12-03 | "Khung chọn cảnh trên giao diện chiếu chỉ hiện các cảnh mà tôi tick chọn để không bị quá nhiều, lộn xộn" | Dải Cảnh có nút "Chọn cảnh" (tick từng cảnh) và mục chuột phải "Ẩn khỏi dải Cảnh". Lưu danh sách cảnh ẩn trong cài đặt máy (`hiddenStripLooks`), cảnh mới tự hiện; ⌃⌥1–9 theo thứ tự cảnh đã tick; cảnh đang lên LED mà đã ẩn vẫn hiện cuối dải, không số |
| 2026-12-03 | "Bổ sung lớp Clip, nằm trên chữ, dưới lớp phủ" | `LayerKind.clip` giữa `slide` và `overlay`; ghim từ khung Media (công tắc Nền / Clip / Lớp phủ, chuột phải), ô Clip ở dải lớp, F7 xoá. Clip phủ kín khung trên nền đen. Vùng `clip` trong Cảnh đầu ra (định dạng cộng thêm, xem docs/dinh-dang-tep.md mục 10) |
| 2026-12-03 | "Clip cũng cho phép bố cục ở trong scene luôn để có thể co to nhỏ, và cũng có thể chồng double clip đó lên để có lớp trước rõ lớp sau mờ." | `LookComponent.clip` nhân bản được (`allowsCopies`), "Thêm vùng" trong trình soạn cảnh; mọi vùng Clip dùng chung một lần giải mã |
| 2026-12-03 | Thử #122 trên Mac (qua coordinator): chọn cảnh trong trình soạn cũng đổi LED; song ngữ câu VI tách 2 trang mà trang 1 đã hiện trọn câu KJV; ⌃⌥1–9 gõ ra số khi đang ở ô địa chỉ câu; sơ đồ tín hiệu chưa có nút Clip | Trình soạn chỉ soạn (khoá `lookEditor.selectedLook`, nút "Lên LED"); bản thứ hai chia theo tỉ lệ cùng số phần (`TextSplitter.proportional`); `LiveKey.worksWhileTyping` cho phím cảnh. Nút Clip ở sơ đồ tín hiệu để sau sự kiện |
| 2026-12-03 | Thử lại #120 trên Mac (qua coordinator): mất nửa đầu câu trong bản dịch, "I will speak in" mang nhãn vi, xem trước Đầu ra chính đen không phụ đề | PR sửa: bỏ cắt câu theo `maxAge` tính từ đầu lời, gom tới 3,5 giây từ cụm đầu; lời nhắc dặn dịch cả phần câu bị cắt; chữ rõ thì theo chữ cả khi không nhãn; tệp lời ghi mọi dòng dịch một lần; lớp hiệu ứng phụ đề vẽ cả lên bản xem trước |
| 2026-12-02 | "Giờ bật dịch mà nói thì không thấy khung dịch hiện ra"; "Sao không đồng bộ khung xem trước LED với LED luôn?" | Cùng PR #121: lớp hiệu ứng phụ đề vẽ cả lên bản xem trước Đầu ra chính, nên chưa cắm LED vẫn thấy khung dịch; kiểu Khối và Hai cột vốn dựng chung cảnh với LED. **Quy tắc "xem trước = LED"** (ghi vào CLAUDE.md mục 1): mọi lớp vẽ lên đầu ra, kể cả lớp phủ ngoài Metal, phải vẽ y hệt trên bản xem trước của đầu ra đó; xem trước không cần LED cắm vào mới hiện |
| 2026-12-02 | "hiệu ứng push chữ trên khung dịch chưa đạt, dòng dưới đẩy lên trong khi dòng trên không chạy lên mà đứng yên mờ đi khiến cho bị chồng lên nhau. Phải đẩy lên hết, nếu dịch mà có thay đổi text vì dịch chưa đúng thì chữ xoá ngược lại rồi thay để người xem dễ hiểu, chứ không phải thay thế chồng đè" | Cùng PR #121: dòng mới vào từ dưới, cả khối đi lên cùng quãng và cùng nhịp 0,65 giây, dòng rời khung đi lên cùng khối rồi mờ hẳn; bộ dịch sửa chữ thì giữ dòng tại chỗ, xoá ngược các từ khác từ phải sang trái (0,07 giây mỗi từ) rồi mới hiện chữ mới, không chồng chữ |
| 2026-12-03 | "Khung dịch chưa tận dụng hết chiều ngang khung, câu dài mà lại bị cắt ngang xuống dòng"; thử #121 trên Mac (qua coordinator): cảnh tự dựng "Chiếu video" không có phụ đề, chữ xem trước khoảng 5 pt, bản dịch chen "[of the]" | PR sửa: lớp hiệu ứng nối các phần của cùng một câu rồi xuống dòng theo bề rộng thật của cột, phần đầu câu rời bộ ghép thì câu vẫn hiện đủ; cảnh ẩn vùng phụ đề thì lớp hiệu ứng dùng dải phụ đề mặc định; chữ không dưới 9 pt, kính bản xem trước cao thêm cho đủ 3 hàng; ngoặc vuông trong bản dịch bỏ ngoặc giữ chữ, ghi chú âm thanh bỏ hẳn. Đầu ra chỉ gắn vào màn đã gán vai trong Cài đặt, không tự dời, không bao giờ gắn mới lên màn chứa cửa sổ điều khiển |
| 2026-12-03 | "Sửa lỗi đó luôn" (câu tiếng Anh "God so loved the world…" mất trọn, không có cả lời gốc lẫn bản dịch) | Cùng PR #123: lớp chốt sớm đóng lời đã chốt hết sau 8 giây không có bản nháp mới, rồi bỏ mọi chữ tới sau cùng mã lời; khi cổng tiếng nói ngừng gửi âm thanh, Gemini không thấy hết lượt nên câu sau quãng lặng vẫn mang mã lời cũ và bị bỏ trọn. Nay lời mới nhất vẫn mở tới khi có đoạn chốt hay lời sau (tối đa 120 giây). Chưa xác nhận đây là nguyên nhân duy nhất: cần Mac thử lại |
| 2026-12-03 | Thử #123 trên Mac (qua coordinator): câu tiếng Anh sau 8 giây lặng giờ ra được phần đầu ("God so loved the world") nhưng mất đuôi; đoạn cũ bị cắt nửa ở mép trên kính xem trước; số "10" lạc của bộ nhận dạng vào bản dịch | PR chẩn đoán: log mọi đoạn nháp, chốt của Gemini và mọi câu gốc (log stream) để tìm chỗ mất đuôi câu; đoạn không đủ chỗ trong kính thì mờ hẳn. Số "10" lạc: chưa sửa (số đứng đầu câu có thể là thật, như địa chỉ câu Kinh Thánh) |

## 2. Nguyên tắc xếp thứ tự và cách làm việc

**CI (Phuoc duyệt 2026-12-02, "Đổi cả gói"):** PR chỉ chạy CI một lần mỗi lần đẩy; độ phủ chạy 1 lần ở PR, 3 lần ở main; test hiệu năng chỉ cảnh báo; tsan chỉ chạy khi vào main hoặc bấm tay. Hai bước này không chặn merge nhưng **phải đọc kết quả**: đỏ vì lỗi thật (data race, hiệu năng giảm nhất quán) thì sửa ngay. Sau buổi nhóm thử 2026-12-03 bật lại tsan bắt buộc ở PR (kèm đồng hồ giả cho test hẹn giờ).

**Nguyên tắc xếp thứ tự (Phuoc, 2026-12-01):** nền tảng trước, rồi AI và các chức năng dùng mỗi Chúa Nhật, chức năng nâng cao sau cùng. Áp dụng:

1. Nền tảng: mọi thứ để chiếu trọn một buổi nhóm ổn định (giai đoạn 1, sửa sau nghiệm thu, nhẹ máy).
2. Dùng thường xuyên: Zoom hai chiều, bố cục LED, sửa khi đang chiếu, chương trình mẫu, khoá khi đang nhóm, mờ dần khi xoá, đồng hồ, kiểm tra trước buổi nhóm.
3. AI: phiên dịch trực tiếp, rồi gợi ý câu Kinh Thánh, trợ lý soạn (chia trang, dựng chương trình).
4. Nâng cao: hành động theo trang, bảng bấm nhanh, kéo góc và mặt nạ, đồng bộ nhiều máy, camera và trộn hình, remote, nhập từ phần mềm khác, phát hành.

**Cách làm việc:**

- **Với mỗi yêu cầu của Phuoc (2026-12-01):** không chỉ làm đúng nguyên văn. Phân tích bối cảnh rộng, rà các task và đề xuất liên quan trong tệp này, phối hợp chúng, rồi đề xuất phương án tốt nhất kèm ưu, khuyết. Chỗ chưa chắc ý thì hỏi rõ, hỏi gọn một lần, và vẫn làm tiếp phần không phụ thuộc câu trả lời.

- Không để việc đứng chờ khi câu trả lời của Phuoc chưa cần cho việc đó. Chuỗi Linux luôn có task; việc cần Mac gom thành đợt (mục 5).
- Câu hỏi thiết kế đổi được về sau: làm theo phương án khuyến nghị và ghi vào mục 6 để Phuoc xem lại bất cứ lúc nào.
- **Vẫn phải chờ Phuoc** (không đổi): duyệt mẫu giao diện trong `design/` trước khi code giao diện (`CLAUDE.md` mục 1); "Deploy"; thay đổi tiêu chí nghiệm thu đã duyệt; mọi thứ cần tệp, khoá, chứng chỉ, quyền hệ thống hoặc máy của Phuoc.
- Giữ nguyên: thuật ngữ `docs/thuat-ngu.md`, không thêm thư viện ngoài danh sách đã duyệt, tệp nguy hiểm phải có migration.

## 3. Mức hoàn thành theo giai đoạn của kế hoạch gốc

Phần trăm là ước lượng theo số task đã merge so với phạm vi, không phải số đo.

| Giai đoạn | Phạm vi gốc | Mức | Đã kéo sớm hoặc gộp thêm |
| --- | --- | --- | --- |
| 0. Nền móng | Khung repo, CI, mẫu giao diện, bản thử Metal, lõi lệnh | 100% | |
| 1. MVP | Thư viện, Kinh Thánh, chương trình buổi nhóm, trình soạn, lưới trực tiếp, đầu ra chính và màn hình nhắc | 90% | Thêm T1.14 cửa sổ soạn riêng, T1.15, T1.16 |
| 2. Đa đầu ra và LED | Khung vẽ tuỳ ý, trình soạn bố cục, kéo góc, mặt nạ, cảnh đầu ra, màn hình nhắc tuỳ biến, đồng hồ, thông báo, lớp phủ | 25% | Kéo sớm: Cảnh đầu ra có vùng (TB.1, TB.2a, TB.2), nhiều lớp và bộ lọc (TB.3), đồng hồ (TD.5). Gộp ĐC1 đến ĐC9 |
| 2b. Đồng bộ nhiều máy | Máy chủ và các nút trình chiếu | 5% | Gộp ĐC12 (sau 2b) |
| 3. Nguồn vào và âm thanh | Camera, chụp màn hình, NDI, card thu hình, khoá màu, lõi âm thanh, ghi hình | 10% | Kéo sớm: Nguồn Zoom (TZ.3), Nguồn bắt hình chung (TZ.4). Gộp ĐC10, ĐC11, ĐC15, ĐC16 |
| 4. Zoom và tương tác | Camera ảo, âm thanh ảo, mix-minus, nhận người từ Zoom, trang tương tác | 30% | Kéo cả chặng lên 1b (TZ.1, TZ.2, TZ.3) |
| 5. Remote | API, remote web, MIDI, OSC, Stream Deck | 0% | Kéo sớm: trang phụ đề điện thoại (TP.7). Gộp ĐC13, ĐC14 |
| 6. Nhập nâng cao | PPTX, ProPresenter, EasyWorship, SongSelect, ChordPro | 0% | Gộp ĐC19 |
| 7. AI | Chia trang, tìm theo nghĩa, dựng chương trình, gợi ý câu Kinh Thánh, dò lời hát, phụ đề | 15% | Kéo sớm: phiên dịch trực tiếp (TP.0 đến TP.7); theo nguyên tắc mới, phần AI còn lại làm trước các phần nâng cao của giai đoạn 2, 2b, 3. Gộp ĐC17 |
| 8. Mở rộng và phát hành | Lớp web, kịch bản, tách tiến trình, ký, notarize, tự cập nhật | 0% | Ký Developer ID làm sớm ở TZ.2 |

Bị đẩy lùi: kéo góc, mặt nạ, nhiều đầu ra cùng lúc (2), 2b, camera và lõi âm thanh (3), remote (5), nhập nâng cao (6). Thứ tự giữa chúng không đổi.

## 4. Lộ trình theo thứ tự làm

`[x]` xong và đã merge. `[ ]` chưa. Sau mỗi dòng: nơi chạy, trạng thái, PR.

### 4.1 Nền tảng: chốt giai đoạn 0 và 1

- [x] Giai đoạn 0: T0.1, T0.3, T0.4, T0.5, T0.6
- [x] Giai đoạn 1 phần code: T1.1 đến T1.10
- [x] T1.12 Phiên kiểm gộp trên Mac, nhập Bản Truyền Thống 1925 (PR #54, #55)
- [x] Biên bản T1.12 `docs/nghiem-thu-mvp.md`, `plans/feedback-queue.md` (#56)
- [x] T1.15 PR 1 (lõi): lệnh tắt tiếng media cho F4, tên sách đầy đủ khi nhập Kinh Thánh (#58). [Đặc tả](giai-doan-1b/T1.15-sua-sau-nghiem-thu.md)
- [ ] T1.15 PR 2 (Mac, đợt 1): F4 và dòng Âm thanh, xoá bài hát trong ứng dụng, chỉ báo khung hình khi đứng yên, các mục giao diện mức thấp
- [ ] **Mảng Độ bền khi trình chiếu (TR)**, [kế hoạch](do-ben/README.md). Quy tắc khi code (mục 5 của kế hoạch) áp cho mọi PR từ 2026-12-01
  - [x] TR.1 Hàng rào trong CI: Thread Sanitizer, bộ thử lệnh ngẫu nhiên, cấm `try!` và `fatalError` trong đường trình chiếu. [Đặc tả](do-ben/TR.1-hang-rao-ci.md). PR #70: bộ thử lệnh tìm ra 2 lỗi (tua âm thanh tới vô cực, mờ dần vô cực), TSan báo `Mutex` trên Linux (thay bằng khoá `NSLock`); job `tsan`, workflow `fuzz-dem` hằng đêm (chạy tay được sau khi merge)
  - [x] TR.2 Sổ trạng thái buổi nhóm, khôi phục đúng trang sau crash dưới 3 giây, chế độ an toàn. PR 1 lõi (Linux), PR 2 ghép Mac. 3 đến 4 ngày. [Đặc tả](do-ben/TR.2-so-trang-thai-va-khoi-phuc.md). PR 1 xong #73 (`ShowSnapshot`, `ShowJournal`, `RecoveryDecision`, khứ hồi trong bộ thử lệnh; `record` p99 0,5 µs, 2,6 lần ghi mỗi giây); PR 2 Mac xong trong #107 (2026-12-02; đã thử kill -9, ⌘Q, chế độ an toàn; chưa đo thời gian tới hình trên LED)
  - [ ] TR.3 Màn chắn giữ khung cuối và tự mở lại. Mac, 4 ngày. *Đề xuất, chờ Phuoc chọn phương án (mục 7)*
  - [ ] TR.4 Giám sát treo và nhật ký sự cố cục bộ. PR 1 lõi Linux (1 ngày rưỡi), PR 2 Mac (2 ngày). [Đặc tả](do-ben/TR.4-giam-sat-treo-va-nhat-ky-su-co.md). **PR 1 lõi xong #91** (thread Độ bền: `StallDetector`, `IncidentThrottle`, `ActivityMarker`, `CommandBreadcrumbs`, `IncidentLog`, test riêng tư; lệch đặc tả: `StallDetector.observe` nhận thêm `lastBusyEnded` để phát `ended` đúng thời lượng). PR 2 Mac: đợt Mac 2 (`MainThreadWatchdog`, MetricKit, cảnh báo lúc mở)
  - [ ] TR.6 Chịu lỗi tệp và thiết bị, cắm lại là chạy tiếp: PR 1 bộ tệp hỏng chuẩn và test (Linux, CI macOS); PR 2 Mac rà và sửa (thời hạn mở tệp, màn hình, thiết bị âm thanh, ổ thư viện). [Đặc tả](do-ben/TR.6-chiu-loi-tep-va-thiet-bi.md). PR 1 chia hai: **PR 1a lõi xong #82** (thread Độ bền: sửa 5 lỗi tắt app hoặc treo: XML có UTF-8 hỏng, JSON lồng sâu trên Mac, bản dịch Kinh Thánh hỏng, chỉ mục hỏng tìm thiếu, gói bom nén; target `CorruptCorpus`, test bộ nhập, thư viện, chỉ mục, gói mang đi, bản nháp, bản dịch Kinh Thánh; XML lồng quá 512 tầng bị từ chối); PR 1b test media trên CI macOS (`MediaProbe`, `ImageLoader`, `VideoPlayerPool`, `PDFImporter`, dựng cảnh; **xong #95**); PR 2 Mac: đợt Mac 2
  - [ ] TR.7 Mượt khi Zoom đang họp (đo TZ.1: rớt 94 đến 127 khung mỗi phút khi Zoom chia sẻ Cửa sổ phát): thử 1280×720, ưu tiên camera ảo TZ.2, đo lại trên Mac mini M4. Mac, hội trường. *Sẵn sàng:* [đặc tả](do-ben/TR.7-muot-khi-zoom-dang-hop.md) (PR 1 đo và ba biện pháp không cần camera ảo; PR 2 sau TZ.2) **Lõi Linux xong #102** ( B2 `BroadcastPacing`, B6 `MeetingLoad`, B7 bài trợ giúp `App/Resources/Help/cai-zoom-de-trinh-chieu-muot.md`). Còn cho Mac: công cụ đo `scripts/do-zoom-tai.sh`, ma trận đo, B1 chép hình đầu ra chính, B3 mặc định 1280×720, gắn B2 vào vòng vẽ Cửa sổ phát, gắn B6 vào hàng đợi nền, PR 2 camera ảo
  - [ ] TR.5 Chạy thử dài 3 đến 4 giờ dưới tải Zoom và Chrome. *Để sau theo lời Phuoc*
- [ ] **T1.16 Tối ưu CPU lúc đứng yên** (thuộc mảng TR) (đo được 12,8 đến 16,1%, ngân sách 3%). Mac, PR 1 đo tách phần, PR 2 sửa. **Lõi Linux xong #102** ( `SceneActivity.isStatic`, test 1.000 cảnh ngẫu nhiên); đo và gắn vào `FramePacer`, ô xem trước, giao diện là việc Mac. *Sẵn sàng:* [đặc tả](do-ben/T1.16-toi-uu-cpu-luc-dung-yen.md)
- [ ] T1.11a Nghiệm thu MVP trên Mac mini M4, 3 màn, đầu ra 4K, có Zoom và Chrome; một buổi nhóm thật. *Chờ Phuoc ở hội trường*
- [ ] T1.13 Nhập Bản Hiệu Đính 2010. *Chờ tệp của Phuoc*

### 4.2 Dùng thường xuyên: Zoom hai chiều, bố cục LED, sửa khi đang chiếu (chặng 1b)

- [ ] **T1.17 Khung Media song song với khung Trang chiếu** ở chế độ Trực tiếp: ba lớp Lớp phủ, Trang chiếu, Nền; bấm media là lên lớp đang chọn (Nền hoặc Lớp phủ), chữ giữ nguyên; ghim qua các trang; hàng Hay dùng với phím `⌃1` đến `⌃9`. PR 1 mẫu (Linux) **xong, Phuoc duyệt bố trí A 2026-12-02** (PR #64; `design/live.html`, ảnh `design/screenshots/live-media-*`, ghi chú ở `design/README.md` mục T1.17); [đặc tả](giai-doan-1b/T1.17-khung-media-song-song.md). PR 2 lõi (Linux): **xong** (PR #66: `setLayerMedia`, `LayerState.media`, lớp phủ trong cảnh, nền ghim tự nhả khi sang mục có nền riêng, `QuickMedia`). PR 3 Mac **xong bản tối giản (#107, 2026-12-02)** ( dải lớp, khung Media bố trí A, công tắc Nền | Lớp phủ, Bảng bấm nhanh ⌃1 đến ⌃9, F6, ⇧F3, ba vạch co giãn). Còn cho PR sau: bố trí B, ⌥ bấm xem trước, kéo media lên thẻ trang, nền ghim trên hình thu nhỏ thẻ trang, phím B, O và Tab giữa hai khung, các chế độ Trả lớp và Phát tiếp trên thẻ (nút lặp đã có)
- [ ] **T1.18 Lớp Âm thanh cơ bản**: lớp thứ tư không có hình; bấm tệp âm thanh là phát, hình không đổi; F4 mờ dần rồi dừng, `⇧F4` cắt ngay; lặp, hàng chờ đơn giản; gắn nhạc vào mục chương trình, tự phát là tuỳ chọn mặc định tắt. PR 1 lõi (Linux) **xong (#65)**: sáu lệnh, `AudioLayerState`, hàng chờ, nhạc của mục, `audioClearAction` cho F4, `AudioSink`; Tập dượt bỏ qua lệnh phát (không giữ rồi xả); [đặc tả](giai-doan-1b/T1.18-lop-am-thanh.md). PR 2 phát tiếng và giao diện (Mac): **xong bản tối giản (#107)**: bộ phát, mờ chéo, F4, ⇧F4, ⌥Space, hàng chờ, lọc Âm thanh, cảnh báo tệp hỏng; còn ô chọn nhạc của mục chương trình và thanh tiến độ. Bộ trộn, EQ, chọn cặp kênh vẫn ở giai đoạn 3
- [ ] **T1.19 Khi phát hết** (Phuoc 2026-12-02): việc một clip làm khi chạy tới cuối. Theo media: Lặp, Dừng ở khung cuối, Trả lớp, Phát tiếp một media chỉ định; theo trang: tự sang trang khi video của trang phát hết (Vòng trước giờ nhóm nhờ đó chạy đúng tới hết video). Tín hiệu `mediaDidEnd` từ bộ phát về bộ điều khiển, đổi ý tại chỗ ở dải lớp, tệp hỏng không kéo chuỗi tự chạy. [Đặc tả](giai-doan-1b/T1.19-khi-phat-het.md). PR 1 lõi (Linux, Opus 5.5, 2 ngày), chia hai: **PR 1a dữ liệu** (`EndAction`, `MediaAssetInfo.endAction`, `hasAudio`, `autoAdvance(onMediaEnd:)`, `ShowContentProvider.mediaInfo`, định dạng tệp mục 16): và **PR 1b** lệnh `mediaDidEnd`, `setLayerEndAction`, trạng thái, Vòng trước giờ nhóm, sổ trạng thái, `MediaProbe.apply` ghi `hasAudio`: gộp chung PR #106 cho kịp sự kiện (2026-12-02). PR 2 mẫu bổ sung `design/live.html`: *Hoãn* theo lời Phuoc 2026-12-02 (dở dang cất ở git stash trong container, coi như làm lại từ đặc tả mục 6.1). Còn để sau: kiểm tra trước buổi nhóm (TD.8) cho "Phát tiếp" trỏ tới media đã xoá; `{{video}}` về 0 khi hết (phía bộ phát). PR 3 Mac (đợt 2, cùng T1.17 PR 3): sau PR 1 và sau khi mẫu được duyệt. **T1.17 PR 3 không bị chặn:** nút lặp của mẫu đã duyệt nối vào `endAction` (bật là Lặp, tắt là Dừng ở khung cuối): xong trong PR #107
- [x] TZ.1 PR 1 Mẫu Cửa sổ phát (#36)
- [x] TZ.1 PR 2 Cửa sổ phát cho Zoom (#59)
- [x] TZ.3 PR 1 Lõi Nguồn Zoom (#47)
- [x] TZ.3 PR 2 Chụp cửa sổ Zoom đưa lên đầu ra (#61). Còn thử với Zoom thật (cần bấm cho phép "Ghi màn hình"). **Lệch mẫu:** nút lớp "Nguồn Zoom" (F5) nằm trong Luồng tín hiệu theo đặc tả TZ.3; mẫu T1.17 đưa Nguồn Zoom vào khung Media, nên T1.17 PR sau sẽ chuyển và bỏ nút, giữ F5 và ⌘K (coordinator chốt 2026-12-02)
- [x] TZ.4 PR 1 (lõi) Nguồn bắt hình chung: danh sách Nguồn vào, chọn cửa sổ khớp, nguồn nào cần chụp (#77). [Đặc tả](giai-doan-1b/TZ.4-nguon-bat-hinh-chung.md). Lệch đặc tả: cửa sổ đúng tiêu đề đang thu nhỏ thì chờ; phép kiểm nguồn vào của TD.8 chỉ xét Cảnh đầu ra tự tạo
- [ ] TZ.4 PR 2 (Mac, đợt 1): chụp cửa sổ, ứng dụng, màn hình; thẻ trong khung Media. Sau TZ.3 PR 2
- [x] TB.1 Lõi Cảnh đầu ra có vùng (#41, #44)
- [x] TB.2a Lõi soạn Cảnh đầu ra (#52)
- [ ] TB.2 Trình soạn Cảnh đầu ra (kéo thả bố cục LED). Mac, đợt 2. Mẫu Phuoc duyệt 2026-12-01. *Sẵn sàng:* [đặc tả](giai-doan-1b/TB.2-trinh-soan-canh-dau-ra.md)
- [ ] **TB.3 Nhiều lớp và bộ lọc cho từng lớp** (ảnh, logo, mảng màu, nhiều nguồn vào; cắt, chỉnh màu, làm mờ, bo góc, lật). PR 1 Linux (mô hình, thao tác soạn, kiểm tra bố cục): **xong** (PR #67). PR 2 Linux (hợp đồng dựng hình `key`, `effects`, `source`; `SceneResolver` vẽ lớp ảnh, mảng màu, lớp phủ theo vùng, nhiều vùng nguồn vào, bộ lọc): **xong** (PR #68). PR 3 Mac sau TB.2 PR 1. Gộp ĐC11. [Đặc tả](giai-doan-1b/TB.3-nhieu-lop-va-bo-loc.md). Phần giao diện bộ lọc chờ Phuoc xem mẫu bổ sung
- [x] T1.14 PR 1 Mẫu Cửa sổ Soạn thảo (#45); T1.14a Lõi bản nháp (#53)
- [ ] T1.14 PR 2, PR 3 Cửa sổ Soạn thảo riêng, sửa nháp rồi Áp dụng. Mac. *Chờ Phuoc duyệt mẫu ở #45 nếu chưa; đặc tả đã có*
- [ ] TZ.2 Camera ảo. Mac. PR 1 đầu ra bề mặt đã merge (#89). **PR 2 tiện ích camera, cài đặt, ký** (#92): đã cài thật và thử với Zoom 2026-12-02 (Zoom hiện lời bài hát, `→` đổi trang khoảng 0,4 giây, thoát thì khung chờ, mở lại tự nối, chạy cùng Cửa sổ phát). Thêm trạng thái Cần mở lại và tự mở lại luồng nhận kẹt. Còn Phuoc thử tay: tiếng một lần, camera thứ hai, gỡ; đo 10 phút với Zoom (tiêu chí 4); bản Developer ID chỉ khi "Deploy"

### 4.3 Dùng thường xuyên: dòng chảy buổi nhóm (chặng 1c, từ đối chiếu tính năng)

Phần lõi chạy trên Linux ngay; phần giao diện cần mẫu `design/` được Phuoc duyệt rồi vào đợt Mac.

- [x] TD.1 PR 1 (lõi) Chương trình mẫu (ĐC4) (#60). [Đặc tả](giai-doan-1c/TD.1-chuong-trinh-mau.md)
- [ ] TD.1 PR 2 (Mac): giao diện tạo chương trình từ mẫu, "Lưu thành mẫu". *Cần mẫu `design/` được Phuoc duyệt*
- [x] TD.2 PR 1 (lõi) Khoá khi đang nhóm (ĐC6) (#62). [Đặc tả](giai-doan-1c/TD.2-khoa-khi-dang-nhom.md)
- [ ] TD.2 PR 2 (Mac): công tắc, phím `⌘L`, lời nhắc bật khoá. *Cần mẫu `design/` được Phuoc duyệt*
- [x] TD.3 PR 1 (lõi) Mờ dần khi xoá lớp (ĐC7) (#69): `clearLayer(_:fade:)`, `clearFadeDuration` 0,5 giây, F1 cắt, bấm lặp khi đang mờ thì cắt. [Đặc tả](giai-doan-1c/TD.3-mo-dan-khi-xoa-lop.md)
- [ ] TD.3 PR 2 (Mac, đợt 2): hạ tiếng video, phím `⇧`, Cài đặt. *Sẵn sàng*
- [ ] **TD.8 Kiểm tra trước buổi nhóm** (ĐC8 và đề xuất 13): quét chương trình báo media thiếu, phông thiếu, bản dịch chưa nhập, đầu ra chưa gắn; cảnh báo tải máy. PR 1 lõi (Linux) **xong** PR #75 (`CoreModel/Preflight`; tràn chữ dời sang PR 2). [Đặc tả](giai-doan-1c/TD.8-kiem-tra-truoc-buoi-nhom.md). PR 2 Mac: *cần mẫu `design/` được Phuoc duyệt*
- [ ] **TD.5 Chữ động và bộ đồng hồ** (ĐC5): giờ hiện tại, đếm ngược, đếm lên, thời gian video còn lại, tên mục kế; thẻ `{{…}}` trong ô chữ, không đổi định dạng tệp; bốn đồng hồ. PR 1 lõi (Linux) **xong** PR #76 (`DynamicText`, `TimerState`, lệnh Đồng hồ; số còn lại của video, nhạc do bộ phát báo ở PR 2). [Đặc tả](giai-doan-1c/TD.5-chu-dong-va-bo-dong-ho.md). PR 2 Mac: *cần mẫu `design/` được Phuoc duyệt*

### 4.4 AI

- [x] TP.1m Mẫu giao diện phiên dịch (#37, #39); TP.1 Lõi phụ đề (#40, #46); TP.3a Phiên phụ đề và công cụ chạy lại (#49, #50)
- [ ] TP.0 Bản thử đo chọn nhà cung cấp. Công cụ `SpeechProbe` **xong (#63)**: Soniox, Deepgram, Speechmatics (thay Google Chirp vì chỉ có gRPC), Gemini Live; dịch bằng Claude Haiku, Sonnet. Phuoc đã gửi 2 bản ghi (Anh 53 s, Việt 51 s) và lưu khoá Gemini, Anthropic. **Đo Gemini + Haiku/Sonnet xong 2026-12-02** (6 lần, `docs/ket-qua-ban-thu-phien-dich.md`); còn Soniox, Deepgram, Speechmatics (cần khoá) và bản chép chuẩn để tính sai chữ
- [x] TP.7 PR 1 (lõi, Linux) Trang phụ đề trên điện thoại: bộ phát SSE, giao thức, bộ đọc HTTP, trang; không phụ thuộc nhà cung cấp. [Đặc tả](giai-doan-1b/TP.7-trang-phu-de-dien-thoai.md). PR #72 (target `CaptionWeb`, `docs/giao-thuc-phu-de-web.md`, `caption-replay --sse`; HEAD `/events` không mở luồng)
- [ ] TP.7 PR 2 (Mac, đợt 4): tầng mạng, mã QR, ghép vào phiên dịch
- [ ] TP.2 Thu tiếng và nhận dạng: Gemini Live sau lớp chốt sớm, bộ chuyển đổi thay được. [Đặc tả](giai-doan-1b/TP.2-thu-tieng-va-nhan-dang.md). **PR 1 phần thuần (Linux) xong** (PR #96: `AudioFormatConverter` về 16 kHz một kênh, `LevelMeter`, `SpeechGate` theo tiếng nền, `ReconnectPolicy` và `AudioRingBuffer` 5 giây, `GeminiLiveMessages` và `GeminiLiveDecoder`). PR 2 Mac (đợt 4): thu tiếng từ thiết bị, kết nối WebSocket thật với khoá, đo trễ đầu cuối, thử `translate-probe` với khoá thật
- [x] **TP.3b Chốt câu sớm, nhận ngôn ngữ và bộ dịch** (theo kết quả TP.0 2026-12-02: Haiku dịch 0,8 đến 1,6 giây; Gemini chốt câu sau 10 đến 30 giây nên phải tự chốt sớm từ bản nháp). Linux, hai PR; PR 1 chia hai: **PR 1a lõi chốt sớm xong** PR #80 (`DraftStabilizer`, `LanguageGuesser`, `caption-replay --stats`; `stableFor` 0,6, `maxHold` 1,8 để đạt trễ trung vị dưới 1,5 giây), **PR 1b nối vào phiên xong** PR #88 (`CaptionSessionConfiguration.stabilizer`, `CaptionSession.revise`, `CaptionComposer.replace`, `SentenceAssembler.closeChunk`; dịch lại một lần khi cụm đổi nhiều, bản dịch cũ hơn không đè bản mới). **PR 2 bộ dịch xong** PR #81 (`ClaudeTranslator`, `HTTPTransport`, `translate-probe`). Lệch đặc tả PR 2: test dùng `HTTPTransport` giả thay `URLProtocol` giả; chi phí nằm ở `ClaudeTranslator.usage` (phiên đã đếm dịch, lỗi, hết giờ). Còn trên Mac: `swift run translate-probe` với khoá thật; đo đầu cuối sau TP.2. [Đặc tả](giai-doan-1b/TP.3b-chot-som-va-bo-dich.md)
- [ ] TP.4 Giao diện phiên dịch. [Đặc tả](giai-doan-1b/TP.4-giao-dien-phien-dich.md). **PR 1 lõi trạng thái xong** (PR #99 đã merge: `InterpretationStatus` với bảng ưu tiên chín trạng thái và mã ghi chú, `SetupCheck`, `InterpretationSettings` giải mã khoan dung và `configuration()`), PR 2 bảng Phiên dịch (Mac, đợt 4), PR 3 tab Cài đặt (Mac). **TP.4m (mẫu bổ sung năm điểm) xong, Phuoc duyệt 2026-12-02 ("đồng ý 3": giữ tên nhà cung cấp trong danh sách, đèn gửi tiếng có chữ "Đang gửi", nhãn "Đã sửa" tự mất sau 10 giây)** (PR #84, `design/README.md` mục TP.4m); PR 3 hết bị chặn bởi mẫu
- [ ] TP.5 Phụ đề lên đầu ra. [Đặc tả](giai-doan-1b/TP.5-phu-de-len-dau-ra.md). **PR 1 lõi nhịp và dòng ổn định xong** (PR #100: Dải ngang và Chữ viền mỗi dòng một khối chữ cao một dòng, nhóm canh giữa, AutoFit co tới 0,7; `CaptionOutputPacer` dòng mới và khung rỗng đi ngay, sửa gộp tối đa 4 lần mỗi giây, khung cuối luôn tới qua `tick`), PR 2 bộ đệm hình dòng chữ, đo dưới tải (Mac, đợt 4, sau TP.4 PR 2)
- [ ] **TP.8 Dịch theo bối cảnh trang chiếu** (Phuoc 2026-12-02). [Đặc tả](giai-doan-1b/TP.8-dich-theo-boi-canh-trang-chieu.md): bối cảnh trang trong lời nhắc dịch và tự nhận lúc nói tự do (PR 1, Linux), dịch sẵn dòng của trang (PR 2, Linux), nối ứng dụng và gợi ý từ vựng cho bộ nhận dạng (PR 3, Mac). Sau TP.3b PR 2. **PR 1 xong** (PR #103: `SlideContext`, `SlideContextExtractor`, `ContextRelevance` cửa sổ 4 cụm, ngưỡng 0,12 và 0,25, khác ngôn ngữ 8 cụm; khối `SLIDE` trong lời nhắc, Claude đặt mốc lưu đệm sau khối này; `useSlideContext` trong thiết lập và cấu hình phiên; `caption-replay --plan --slide-times`; bảng số đo mục 6 cần bản ghi kèm bộ trang thật)
- [ ] TP.6 Phụ đề gốc của Zoom. Linux, 2 ngày. Đặc tả: `plans/giai-doan-1b/TP.6-phu-de-goc-cua-zoom.md`. *Sau TP.3b PR 2*
- [ ] TA.1 Gợi ý câu Kinh Thánh khi nghe lời giảng (đề xuất 18; dùng lại TP.1, TP.2). *Sau TP.2*
- [ ] TA.2 Trợ lý soạn: chia trang lời bài hát, dựng chương trình từ văn bản (giai đoạn 7 gốc). *Chờ đặc tả; làm sau phiên dịch*
- [ ] Phần AI còn lại của giai đoạn 7: tìm theo nghĩa, dò theo lời hát, ĐC17 ghi nhịp chuyển trang

### 4.5 Nâng cao (sau các mục trên, thứ tự gốc)

- [ ] TD.4 Hành động theo trang và Thao tác nhanh (ĐC1). Đổi định dạng tệp và `ShowCommand` (tệp nguy hiểm; thay đổi cộng thêm, không cần migration). [Đặc tả](giai-doan-1c/TD.4-hanh-dong-theo-trang.md). PR 1 lõi chia hai: **PR 1a dữ liệu xong** PR #78 (`SlideAction`, `Slide.actions`, `Macro`, `macros/` trong thư viện), **PR 1b chạy hành động, tự sang trang và Thao tác nhanh trong bộ điều khiển xong** PR #85 (`goLive(runActions:)`, `runMacro`, `setAutoAdvancePaused`, `cancelAutoAdvance`, `ShowState.autoAdvance`, `failedActions`, `ShowSettings.runSlideActions`, nhật ký `fromSlide`, ảnh chụp khôi phục hẹn giờ ở trạng thái tạm dừng). PR 2 Mac: *cần mẫu `design/` được Phuoc duyệt*
- [ ] TD.6 Vòng trước giờ nhóm (ĐC3). [Đặc tả](giai-doan-1c/TD.6-vong-truoc-gio-nhom.md). **PR 1 lõi xong** PR #90 (`PreServiceLoop.build`, `isLoop`, đồng hồ đếm ngược `{{countdown}}` ở góc, `PlanPresentationItem.atPlannedStart` chờ bấm / dừng / sang mục kế, `ShowState.plannedStartEvent`, chống nhảy đồng hồ, hoãn khi Đóng băng tối đa 60 giây). **Mẫu `design/live.html` (hộp thoại, dấu vòng, cảnh báo Đã tới giờ nhóm) xong, Phuoc duyệt 2026-12-02 ("Đồng ý 5": cảnh báo vàng nhẹ không chuông khi tới giờ nhóm; mỗi ảnh mặc định 8 giây và chỉnh riêng được từng ảnh)**; PR 2 Mac hết bị chặn bởi mẫu. Việc thêm: `PreServiceLoop.Entry` cần trường số giây riêng của từng ảnh (PR 1 #90 mới có số giây chung)
- [ ] TD.7 Bảng bấm nhanh (ĐC2), gộp vào hàng "Hay dùng" của khung Media (T1.17). [Đặc tả](giai-doan-1c/TD.7-bang-bam-nhanh.md). **PR 1 lõi xong** PR #93 (`QuickBoard` tệp `quick-board.json`, `QuickBoardResolver` ô ghim rồi ô tự lấp, bật tắt lớp phủ và nhạc, ô mất đích; `ShowState.planResume`: hết trang của nguồn ngoài chương trình thì sang trang về đúng trang chương trình đang dở; `LibraryStore.quickBoard`, tệp hỏng giữ `.bak`). **Mẫu hàng Bảng bấm nhanh trong `design/live.html` xong, Phuoc duyệt 2026-12-02 ("Đồng ý 5": tên "Bảng bấm nhanh" thay "Hay dùng"; ô ghim phân biệt bằng biểu tượng ghim nhỏ; mở rộng bằng nút "Mở rộng · N ô")**; PR 2 Mac hết bị chặn bởi mẫu
- [ ] T1.11b 9 bài hướng dẫn trong ứng dụng (sau khi giao diện ổn định)
- [ ] Giai đoạn 2 phần còn lại: ĐC9 nền sinh bằng shader (làm đầu vì nhẹ máy hơn video), nhiều đầu ra cùng lúc, kéo góc, mặt nạ, ảnh thử, màn hình nhắc tuỳ biến (đề xuất 15), lời nhắn, lớp phủ nhiều kênh
- [ ] Giai đoạn 2b: đồng bộ nhiều máy; rồi ĐC12 máy dự phòng nóng
- [ ] Giai đoạn 3: camera, NDI, card thu hình, lõi âm thanh, ghi hình; ĐC10 mốc trên video; ĐC11 chỉnh hình từng nguồn; ĐC7 phần tiếng; đề xuất 21, 22; ĐC15, ĐC16 (thấp)
- [ ] Giai đoạn 4 phần còn lại: âm thanh ảo, mix-minus bằng phần mềm, trang tương tác hội chúng
- [ ] Giai đoạn 5: API, remote web, MIDI, OSC, Stream Deck; ĐC13 phím gán được; ĐC14 phát sự kiện và gửi lệnh ra thiết bị
- [ ] Giai đoạn 6: nhập PPTX, ProPresenter, EasyWorship, SongSelect, ChordPro; ĐC19 xuất ảnh, PDF
- [ ] Giai đoạn 8: lớp web, kịch bản, tách tiến trình, ký và notarize, tự cập nhật
- Ngoài lộ trình: ĐC18 phát trực tiếp YouTube, Facebook (xem mục 6, dòng 3)

## 5. Hai chuỗi và các đợt Mac

```
Chuỗi Linux:  đã xong: T1.17 PR 1, PR 2, T1.18 PR 1, TB.3 PR 1, PR 2, TD.3 PR 1, TR.1, TP.7 lõi, TR.2 lõi, TD.8 lõi, TD.5 lõi, TZ.4 lõi, TD.4 PR 1a, TP.3b PR 1a, TP.3b PR 2, TD.4 PR 1b, TD.6 PR 1 (#90), TD.7 PR 1 (#93) ► gia cố kiểm thử. Zoom còn lại (TZ.3 PR 2, TZ.4 PR 2, TZ.2) đều cần Mac. Chuỗi TR (thread "Code mảng độ bền chống treo và chịu lỗi", từ 2026-12-02): TR.6 PR 1 và các phần TR. Chuỗi TP (thread "Code phiên dịch AI chốt sớm và bộ dịch", từ 2026-12-02): đã xong TP.3b PR 2, TP.3b PR 1b, TP.2 PR 1 (#96), TP.4 PR 1 (#99), TP.5 PR 1 (#100), TP.8 PR 1 (#103); GẤP 2026-12-02: phiên dịch chạy thật trong app (#109, đã thử tay trên Mac 2026-12-02: chạy được, bản dịch cuối 1 đến 3 giây; bảng riêng để sau) ► TP.8 PR 2 (tạm cất) ► TP.6
Chuỗi Độ bền (Linux, song song): TR.6 PR 1a xong #82 ► TR.4 PR 1 lõi cùng TR.6 đọc tệp có thời hạn xong #91 (`BoundedFileReader`, lịch thử lại 1, 2, 5 giây) ► TR.6 PR 1b xong #95 (CI macOS; phát hiện bộ phát video chờ mãi với tệp hỏng) ► TR.6 PR 2a thời hạn mở video 5 giây trong `VideoPlayerPool` xong #101 (CI macOS: cả 29 biến thể hỏng nay báo hỏng) ► #102: lõi T1.16 và TR.7 (`SceneActivity`, `BroadcastPacing`, `MeetingLoad`, bài trợ giúp Zoom); thời hạn mở video hai mức (5 giây báo nhưng giữ player, video tốt mở chậm tự lên lại; 30 giây mới bỏ hẳn), sửa CI macOS đỏ trên main. Phần Linux của chuỗi Độ bền đã hết; còn lại cho đợt Mac: TR.4 PR 2 (`MainThreadWatchdog`, MetricKit, cảnh báo, số đo thật), TR.6 PR 2 (thử lại 1, 2, 5 giây, hỏng giữa chừng, `DeviceWatcher`, loa theo `uniqueID`, ổ NAS treo). Gắn lại màn theo định danh bền đã có sẵn trong `OutputPlanner` của app (UUID màn, danh sách `missing`), không cần lõi mới; phần thiết bị còn lại là việc Mac (TR.6 PR 2: `DeviceWatcher` chống dội 500 ms, loa theo `uniqueID`, không rơi về loa máy, ổ NAS treo).
Chuỗi Mac:    đợt 1 (Zoom) ► đợt 4 (phiên dịch AI) ► đợt 2 (bố cục LED, khung Media) ; đợt 3 khi có hội trường (Phuoc 2026-12-02: Zoom, AI, rồi bố cục)
```

T1.15, T1.18, T1.19, TD.2, TD.3, TD.4, TD.5 đều sửa `ShowCommand.swift` hoặc `ShowState.swift`; TB.3, T1.18, T1.19, TD.1 và TD.4 sửa `CoreModel/Document/*`; TB.3 PR 2 sửa `RenderScene.swift`. Các task này chạy nối tiếp, không song song.

| Đợt Mac | Gồm | Cần từ Phuoc |
| --- | --- | --- |
| 1 | TZ.3 PR 2, TZ.4, phần giao diện của T1.15 | Mac bật; bấm cho phép "Ghi màn hình" một lần; Zoom đã đăng nhập |
| 2 | TB.2, TB.3 PR 3, T1.17 PR 3, T1.19 PR 3, T1.18 PR 2, T1.14 PR 2 và PR 3, phần giao diện của TD.1, TD.2, TD.3 | Mac bật; mẫu đã duyệt |
| 3 (hội trường) | TZ.2, T1.16, T1.11a, một buổi nhóm thật | Chứng chỉ Developer ID; Mac mini và 3 màn; bấm cho phép phần mở rộng hệ thống |
| 4 | TP.0, TP.2, TP.4, TP.5; phần giao diện của TD.5, TD.8 | 3 bản ghi âm; khoá API dùng thử |

## 6. Giả định đang dùng và đề xuất chờ Phuoc xác nhận

Việc không dừng vì các dòng này. Phuoc đổi dòng nào thì sửa dòng đó và task liên quan.

| # | Câu hỏi | Đang làm theo | Trạng thái |
| --- | --- | --- | --- |
| 1 | Gộp ĐC1 đến ĐC8 vào lộ trình | Có, thành TD.1 đến TD.8; năm mục dùng thường xuyên làm trước, ba mục nâng cao làm sau | Theo lời Phuoc 2026-12-01 |
| 2 | Thêm Nguồn bắt hình chung (TZ.4) | Có, ngay sau Nguồn Zoom; camera và card thu hình giữ ở giai đoạn 3 | Giả định, theo câu hỏi của Phuoc về "capture chiếu lên" |
| 3 | Hội Thánh có phát trực tiếp YouTube, Facebook không | Giả định chỉ dùng Zoom; ĐC18 ngoài lộ trình | Giả định. Nếu có: thêm task ở giai đoạn 3, khoảng 5 ngày |
| 4 | Có bàn trộn hình rời, camera quay quét, máy chiếu điều khiển qua mạng không | Giả định không; ĐC14 chỉ làm khung chung và OSC | Giả định. Có thiết bị nào thì thêm giao thức đó |
| 5 | Ngưỡng "bấm thẻ lên màn dưới 2 khung" (đo được 43 ms, tức 2,6 khung; đường ống cửa sổ vốn 2 đến 3 chu kỳ theo `docs/kien-truc.md` mục 4.1) | Dưới 3 khung (50 ms ở 60 Hz). Tiêu chí T1.8 đã sửa; số đo 43 ms của T1.12 đạt | **Phuoc đồng ý 2026-12-01** |
| 6 | Trễ dưới tải khi Zoom chia sẻ màn hình vượt ngưỡng khoảng 1 khung, hình vẫn mượt | Chưa đổi ngưỡng; đo lại trên Mac mini M4 ở 4K trong T1.11a rồi trình Phuoc | Chờ số đo |
| 7 | CPU cảnh tĩnh 3% | Giữ ngưỡng, mở T1.16 | Đang làm theo tiêu chí đã duyệt |
| 9 | Nhiều lớp và bộ lọc gồm những gì | Lớp thêm được: ảnh, mảng màu, nhiều nguồn vào. Bộ lọc: cắt, chỉnh màu (sáng, tương phản, bão hoà), làm mờ, bo góc, lật ngang, độ mờ. Tối đa 16 lớp, 2 lớp mờ. Chưa làm: khoá màu (giai đoạn 3), LUT, làm nét. Tôi tự chọn ở TB.3 PR 1: đếm lớp làm mờ tính cả lớp đang ẩn (để bật hiện không vượt giới hạn); mảng màu tràn mép không bị báo ra ngoài vùng an toàn; ảnh mới là ô vuông theo điểm ảnh khi chưa biết tỉ lệ; bản nhân bản mở khoá | Giả định theo lời Phuoc 2026-12-01; thêm bộ lọc sau không đổi định dạng tệp |
| 10 | Lớp Âm thanh: những chỗ tôi tự chọn | F4 mờ dần 1,5 giây, `⇧F4` cắt ngay; "Tự phát khi lên màn" mặc định tắt; nhạc phát tiếp khi sang mục khác; một bản một lúc, bản mới mờ chéo 1 giây; hàng chờ đơn giản, danh sách phát có tên để TD.6; chọn cặp kênh trên Wing để giai đoạn 3 | Giả định, đổi được bằng hằng số hoặc Cài đặt |
| 8 | Cỡ chữ trang phụ đề điện thoại | 20 px mặc định, 32 px cỡ lớn, người xem tự đổi | Giả định, đổi một hằng số |
| 11 | Khi phát hết (T1.19): những chỗ tôi tự chọn | Clip nội dung (có tiếng, hoặc dài hơn 90 giây) mặc định Dừng ở khung cuối, không phải Trả lớp; video không tiếng tới 90 giây mặc định Lặp; media nhập trước đây giữ hành vi cũ. Tệp hỏng không kích hoạt "Phát tiếp…" hay "Trả lớp", chỉ Vòng trước giờ nhóm đi tiếp sau 8 giây. Clip ghim không bao giờ tự đổi trang. Để sau: Lặp N lần, chạy Thao tác nhanh khi hết. Không làm: "media kế trong danh sách" | Giả định, đổi được bằng hằng số; thêm chế độ sau không đổi định dạng tệp |

## 7. Việc đang chờ Phuoc

Không việc nào chặn chuỗi Linux.

- [ ] Chọn cách chống crash: A + C (lưu trạng thái, tự mở lại, Màn chắn giữ khung cuối; khuyến nghị) hay B (tách tiến trình dựng hình ngay). Không chặn TR.1, TR.2
- [x] Chọn bố trí khung Media: **A** (Phuoc 2026-12-02), kèm co giãn bề rộng các khung. Ba đề xuất thêm của mẫu (PNG trong suốt mặc định lên Lớp phủ; dải lớp thay Luồng tín hiệu khi cột phải hẹp; nền ghim tự nhả khi sang mục có nền riêng) Phuoc không phản đối: làm theo khuyến nghị, đổi được nếu Phuoc nói khác
- [ ] Xem mẫu bổ sung cho nút "Thêm lớp" và mục "Bộ lọc" khi có (chỉ chặn phần giao diện của TB.3 PR 3)
- [ ] Xem và duyệt mẫu Cửa sổ Soạn thảo (PR #45), nếu chưa (chặn T1.14 PR 2)
- [ ] Xem mẫu bổ sung "Khi phát hết" (biểu tượng chế độ trên thẻ video, trình đơn, dải lớp mười giây cuối) khi T1.19 PR 2 xong (chỉ chặn phần giao diện của T1.19 PR 3)
- [ ] Bật Mac cho đợt 1 và bấm cho phép "Ghi màn hình"
- [x] Chứng chỉ Developer ID và Apple Development đã cài (2026-12-02)
- [x] Đăng ký MacBook vào tài khoản nhà phát triển (Phuoc chạy 2026-12-02)
- [ ] Một buổi ở hội trường với Mac mini M4 và màn LED (chặn T1.11a, T1.16)
- [ ] Ba bản ghi âm 10 đến 15 phút và khoá API dùng thử (chặn TP.0 và nửa sau phiên dịch). Đã có 2 bản ngắn và khoá Gemini, Anthropic (2026-12-01); đủ để đo bước đầu
- [ ] Tệp Bản Hiệu Đính 2010 (chặn T1.13)
