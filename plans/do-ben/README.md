# Mảng Độ bền khi trình chiếu (TR)

**Lập kế hoạch:** Fable 5.2 · **Code:** Opus 5.5 · **Ngày:** 2026-12-01 · **Trạng thái:** đề xuất, đã xếp vào `plans/CHECKLIST.md` mục 4.1 (nền tảng).

Lời Phuoc (2026-12-01): "Lưu ý tôi cần app này chạy mượt, chống treo, crash". Rồi: "Chạy thử sau. tôi nhắc để khi code phải lưu ý. Ngay cả khi play một file video bị lỗi thì app cũng ko bị treo,lỗi theo". Rồi: "Hoăc rớt thiết bị ngoại vi thì gắn vào chạy tiếp liền".

Đọc các lời trên: việc cần ngay là **quy tắc khi code** (mục 5, đã ghi vào `CLAUDE.md`). Chạy thử dài (TR.5) để sau. Các task TR còn lại là đề xuất của tôi, xếp chỗ ở mục 4.

## 1. Hiện trạng (rà `docs/kien-truc.md` mục 1, 4, 4.1 và mã hiện có)

| Rủi ro | Đang có | Còn thiếu |
| --- | --- | --- |
| Giao diện treo (luồng chính bận) | Vòng vẽ mỗi đầu ra chạy luồng riêng, lấy cảnh qua hộp thư: giao diện treo thì **đầu ra vẫn vẽ cảnh cuối**, video nền vẫn chạy | Không ai phát hiện, ghi lại lần treo; chưa có ngân sách thời gian cho luồng chính; phím điều khiển chết theo giao diện |
| Ứng dụng crash | Một tiến trình (tách tiến trình đặt ở giai đoạn 8). Nguyên tắc "không bao giờ đen màn" chỉ che lỗi nguồn media | Crash là mất hết: màn LED lộ màn nền macOS, mở lại phải tìm lại chương trình và trang đang chiếu. Chưa lưu trạng thái buổi nhóm, chưa tự mở lại, chưa có nhật ký crash |
| Rò bộ nhớ, chậm dần sau nhiều giờ | Chưa đo lần nào quá vài phút | Chạy thử dài 3 đến 4 giờ |
| Lỗi tranh chấp luồng | Swift 6 strict concurrency bắt lúc biên dịch | Chưa chạy Thread Sanitizer; còn 8 chỗ `try!`, `fatalError`, `precondition` ngoài test |
| Thiết bị rút, cắm lại giữa buổi | Mất tệp media: giữ texture cuối | Chưa thử có hệ thống: rút màn, rút thiết bị âm thanh, mất mạng |
| Khựng hình dưới tải | Tiêu chí hai mức (mục 4.1); T0.6 đã chọn biện pháp | CPU cảnh tĩnh 13 đến 16% so với 3% (T1.16). **Số đo TZ.1 với Zoom thật 2026-12-01 (MacBook M1 Pro, đầu ra 4K): khi Zoom chia sẻ Cửa sổ phát, màn LED rớt 94 đến 127 khung mỗi phút (ngưỡng dưới 6), WindowServer 54%; tắt Cửa sổ phát vẫn rớt 23 khung mỗi phút khi Zoom đang họp** |

## 2. Phương án chống crash

| Phương án | Ưu | Khuyết | Công |
| --- | --- | --- | --- |
| A. Giữ một tiến trình; gia cố, lưu trạng thái liên tục, tự mở lại và trở về đúng trang trong vài giây | Rẻ, không đổi kiến trúc; lợi cho cả lúc mất điện, máy khởi động lại | Trong 2 đến 3 giây mở lại, màn LED lộ màn nền macOS | 6 ngày |
| **A + C. Như A, thêm "Màn chắn": một tiến trình phụ rất nhỏ giữ khung hình cuối trên mỗi màn đầu ra, và là thứ mở lại Hệ thống** | Hội chúng chỉ thấy hình đứng yên vài giây, không thấy màn nền; tiến trình phụ gần như không có mã nên khó hỏng | Video và tiếng vẫn ngắt vài giây; thêm một tiến trình phải ký và đóng gói | 10 ngày |
| B. Tách lõi dựng hình ra tiến trình riêng ngay bây giờ (kéo việc giai đoạn 8 lên) | Giao diện crash thì đầu ra, video, tiếng không hề hấn | 15 đến 20 ngày, đụng mọi đường hình (video, Nguồn Zoom, phụ đề), rủi ro thêm trễ; mọi task đang chạy phải dừng chờ | 15 đến 20 ngày |

**Phuoc chọn A + C ngày 2026-12-15** (thẻ "Làm Màn chắn TR.3 ngay"); đặc tả: [TR.3](TR.3-man-chan-va-tu-mo-lai.md).

**Khuyến nghị: A + C bây giờ, B giữ ở giai đoạn 8** và xét lại bằng số liệu thật: nếu chạy thử dài và các buổi nhóm đầu cho thấy còn crash ở tầng giao diện thì kéo B lên. Ranh giới lệnh và trạng thái tuần tự hoá được (đã có) làm cho A hôm nay là nền của B sau này, không bỏ đi.

## 3. Các task

| Mã | Việc | Chạy | Công | Tiêu chí chính |
| --- | --- | --- | --- | --- |
| TR.1 | **Hàng rào trong CI:** Thread Sanitizer cho test lõi (Linux) và test media (macOS); bộ thử lệnh ngẫu nhiên có hạt giống (1 triệu lệnh vào `ShowController` và `SceneResolver`, không crash, bất biến trạng thái giữ đúng); kịch bản cấm `try!`, `fatalError`, ép mở trong mã chạy khi trình chiếu (gỡ 8 chỗ hiện có hoặc ghi lý do) | Linux | 2 ngày | CI đỏ khi vi phạm |
| TR.2 | **Sổ trạng thái buổi nhóm và khôi phục:** ghi `ShowState` ra đĩa sau mỗi lệnh được nhận (ghi nguyên tử, ngoài luồng chính, gộp 100 ms); mở lại sau lần thoát không sạch thì trở về đúng chương trình, mục, trang, các lớp, Cảnh đầu ra, Khoá, vị trí nhạc. **Chế độ an toàn** sau 2 lần crash trong 60 giây: mở mà không tự khôi phục media, không bắt hình, phụ đề tắt | lõi Linux, ghép Mac | 3 ngày | Từ lúc tiến trình sống lại tới lúc hình đúng trang lên màn: dưới 3 giây trên Mac mini M4 |
| TR.3 | **Màn chắn và tự mở lại** ([đặc tả](TR.3-man-chan-va-tu-mo-lai.md)): tiến trình phụ nhận ảnh khung cuối của mỗi đầu ra mỗi lần đổi cảnh (khi có video: tối đa 5 lần mỗi giây), giữ một cửa sổ nằm ngay dưới cửa sổ đầu ra; Hệ thống chết thì Màn chắn vẫn còn hình và mở lại Hệ thống; không mở lại quá 3 lần liên tiếp | lõi Linux, ghép Mac | 4 ngày | Giết tiến trình bằng tay giữa bài hát: màn LED không lộ màn nền; trang đúng trở lại dưới 5 giây |
| TR.4 | **Giám sát treo và nhật ký sự cố:** đo nhịp luồng chính; nghẽn trên 100 ms ghi cảnh báo kèm ngăn xếp (bản dựng thử), trên 2 giây ghi sự cố; thu chẩn đoán crash và treo bằng MetricKit; lưu cục bộ, **không gửi đi đâu**; lần mở kế tiếp báo ngắn ở màn điều khiển. Phím chiếu khẩn (sang trang, F1) xử lý được khi giao diện nghẽn: xét trong đặc tả | Mac | 3 ngày | Cố ý chặn luồng chính 3 giây: đầu ra không rớt khung, sự cố được ghi |
| TR.5 | **Chạy thử dài:** kịch bản tự bấm 3 đến 4 giờ dưới tải chuẩn (Zoom đang họp, Chrome mở), có video nền, phụ đề, nhạc; ghi bộ nhớ, khung rớt, số texture, nhiệt | Mac, rồi Mac mini ở hội trường. **Để sau theo lời Phuoc** | 3 ngày | Không crash, không treo; bộ nhớ sau giờ đầu tăng dưới 50 MB; khung rớt giờ cuối không xấu hơn giờ đầu |
| TR.6 | **Chịu lỗi tệp và thiết bị, cắm lại là chạy tiếp:** rà mã hiện có theo quy tắc 0b (đầu ra gắn theo định danh màn, thiết bị phát theo `uniqueID`, ổ NAS nối lại); kịch bản thử rút và cắm từng loại thiết bị; bộ tệp hỏng chuẩn (video lỗi, cụt, 0 byte, codec lạ, ảnh quá lớn) dùng chung cho test media; rút và cắm lại màn LED, màn nhắc, thiết bị âm thanh USB; mất mạng khi đang phiên dịch; tệp media hỏng; đĩa đầy khi lưu | Mac | 3 ngày | Không crash, không treo; đầu ra tự về đúng màn khi cắm lại; cảnh báo ở màn điều khiển |
| T1.16 | **Tối ưu CPU lúc đứng yên** (đã có trong lộ trình, nay thuộc mảng này) | Mac | 2 đến 3 ngày | Tiêu chí đã duyệt: cảnh tĩnh gần 0 |
| TR.7 | **Mượt khi Zoom đang họp:** theo số đo TZ.1 ở mục 1. Thử theo thứ tự: Cửa sổ phát 1280×720; không vẽ Cửa sổ phát khi Zoom không chia sẻ; **ưu tiên camera ảo (TZ.2) thay cho chia sẻ cửa sổ** vì không qua WindowServer; đo lại trên Mac mini M4 ở T1.11a rồi mới kết luận | Mac, hội trường | 2 ngày đo và thử | Tiêu chí hai mức ở `docs/kien-truc.md` mục 4.1, không đổi |

Tổng: khoảng 19 ngày công cộng T1.16. Không thêm thư viện ngoài (Thread Sanitizer, MetricKit, XPC đều của Apple hoặc của trình biên dịch).

## 4. Vị trí trong lộ trình

- **Làm ngay trên chuỗi Linux, trước các tính năng mới:** TR.1, rồi phần lõi của TR.2. Lý do: mọi lệnh và trạng thái thêm sau đó (T1.18, TB.3, TD.3) được hàng rào kiểm ngay từ đầu, rẻ hơn nhiều so với quay lại vá.
- **Đợt Mac 1 và 2:** phần Mac của TR.2, TR.3, TR.4, TR.6.
- **Đợt Mac 3 (hội trường, Mac mini M4):** TR.5, TR.7, T1.16, chung với T1.11a. TR.5 chạy khi Phuoc gọi; tôi đề nghị có một lượt trước buổi nhóm thật đầu tiên.
- Cái giá: các tính năng chặng 1b và 1c lùi khoảng 1 tuần trên chuỗi Linux và khoảng 2 tuần trên chuỗi Mac.

## 5. Quy tắc độ bền khi code (bắt buộc cho mọi task, từ 2026-12-01)

Áp cho mọi PR từ hôm nay; điểm 3 và 4 áp từ khi TR.1 merge. Đây là tiêu chí thêm, không thay tiêu chí nào đã duyệt.

0. **Cô lập lỗi.** Một tệp media, nguồn vào hay dịch vụ hỏng (video lỗi, tệp thiếu, định dạng lạ, mất mạng, khoá API sai) chỉ làm hỏng đúng lớp của nó: lớp đó giữ khung cuối hoặc để trống, các lớp khác và mọi phím điều khiển chạy như thường, màn điều khiển hiện một cảnh báo nhẹ. Mở, giải mã, tải đều chạy ở nền và có thời hạn (mặc định 5 giây cho mở tệp, rồi coi là hỏng); không bao giờ chặn luồng chính hay vòng dựng hình. Mỗi task đọc tệp hoặc nguồn ngoài phải có test với tệp hỏng, tệp cụt giữa chừng, tệp 0 byte, tệp thiếu và định dạng lạ.

0b. **Thiết bị rớt thì cắm lại là chạy tiếp.** Áp cho màn hình và đường HDMI, thiết bị âm thanh (Wing qua USB), camera, thẻ thu hình, bàn phím và remote, ổ media trên NAS. Khi rớt: chỉ phần dùng thiết bị đó dừng, các đầu ra và lớp khác không đổi, màn điều khiển báo rõ thiết bị nào mất. Khi cắm lại: Hệ thống tự nhận, gắn lại **đúng vai cũ** (đầu ra nào, thiết bị phát nào, nguồn vào nào) theo định danh bền của thiết bị chứ không theo thứ tự cắm, và tiếp tục từ trạng thái đang có trong vòng 2 giây, không phải bấm gì, không khởi động lại. Không tự chuyển vai sang thiết bị khác khi thiết bị gốc vắng (ví dụ không tự đẩy đầu ra LED sang màn điều khiển). Mỗi task thêm một loại thiết bị phải có bước rút và cắm lại trong danh sách thử tay.
1. Không đọc ghi đĩa, giải mã, gọi mạng hay chờ khoá trên luồng chính trong đường trình chiếu; việc đồng bộ trên luồng chính không quá một khung (16 ms).
2. Không `try!`, `fatalError`, ép mở trong mã chạy khi trình chiếu. Lỗi đi về `WarningCenter`; đầu ra giữ khung cuối.
3. Lệnh và trường trạng thái mới phải có mặt trong bộ thử lệnh ngẫu nhiên và trong Sổ trạng thái (hoặc ghi rõ vì sao không cần khôi phục).
4. Test sạch dưới Thread Sanitizer.
5. PR có phần Mac: danh sách thử tay có ít nhất một bước gây lỗi (tệp hỏng, rút thiết bị, mất mạng) và một bước "giết tiến trình giữa chừng" nếu task thêm trạng thái.
6. Task thêm nguồn hình, tiếng hoặc luồng mới: ghi số đo bộ nhớ và khung rớt sau 30 phút chạy liên tục.
7. **Không nuốt lỗi im lặng (TR.9 mục 3.3, từ 2026-12-25).** Dịch vụ nền tự tắt, tự đóng kết nối, bỏ qua một tệp hay một thiết bị thì phải ghi một sự kiện có mã (`EventCatalog`, `docs/ma-su-kien.md`) và, nếu người trực cần biết, đưa lên `WarningCenter`. `try?` bỏ kết quả và khối `catch { }` rỗng chỉ được dùng kèm chú thích `// im-lang: <lý do>`; `scripts/lint-do-ben.sh` chặn chỗ mới, chỗ cũ giữ theo mốc `scripts/lint-do-ben-moc-im-lang.txt` và chỉ được hạ. Ví dụ phải tránh (dò lỗi 25/12): mất ổ thư viện không cảnh báo; tệp nhạc hỏng không báo; remote và trang hội chúng tắt im lặng khi ổ chưa gắn; bộ nhớ tăng 5,3 MB mỗi phút không ai thấy; Kết nối Claude quá trần bị đóng im lặng.

## 6. Đặc tả

Mỗi task có tệp riêng trong thư mục này trước khi code. Thứ tự viết: TR.1, TR.2 (hai task đầu chuỗi Linux), rồi TR.3, TR.4, TR.6, TR.5, TR.7.

**TR.9 (Phuoc duyệt 2026-12-25):** [công cụ chẩn đoán, nhật ký rõ ràng, độ bền khi thiết bị chập chờn](TR.9-chan-doan-nhat-ky-thiet-bi-chap-chon.md).
