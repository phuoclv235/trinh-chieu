# Tổng hợp góp ý giao diện của Phuoc

Phuoc dặn 2026-12-30 19:42 giờ VN: "Mở thread riêng tổng hợp hết các góp ý của tôi về giao diện để không bị sót", "Lưu ý tất cả các góp ý trong ngày hôm nay".

Tệp này gom mọi góp ý giao diện theo khu vực màn hình, mỗi góp ý kèm câu nguyên văn, giờ VN, trạng thái và bằng chứng (PR, mã). Thread làm giao diện đọc mục 0 và mục 1 trước khi làm mẫu hay code. Nguồn: project chat, các thread, ghi chú trên mẫu artifact, `plans/CHECKLIST.md` mục 1.

Trạng thái:

- **Đã có**: đã merge vào `main`. Chưa chắc đã phát hành hay đã thử tay.
- **Một phần**: đã làm một phần, phần còn thiếu ghi ngay dưới.
- **Đang làm**: có PR mở hoặc đã chốt mẫu, chưa merge.
- **Thiếu**: chưa ai làm.
- **Cần xác nhận**: đã làm theo cách hiểu, Phuoc chưa trả lời.
- ~~Gạch ngang~~: câu đã bị câu sau của Phuoc thay, không làm theo nữa.

Bản 0.9.49 (phát hành 14:42 VN 30/12) có tới PR 626. PR 627 đến 641 đã merge nhưng chưa phát hành. PR 642, 643 còn mở lúc lập tệp (19:55 VN 30/12).

## 0. Việc còn mở

| # | Việc | Trạng thái | Nơi làm |
| --- | --- | --- | --- |
| 1 | Thanh cuộn mảnh, chỉ hiện khi cuộn hay rê | Thiếu, đã giao thread không viền | Còn `.scrollIndicators(.visible)` ở `MediaPanel.swift` (2 chỗ), `EverythingResults.swift`, `MediaTrashPane.swift`, `ComposeAssistantWindow.swift` |
| 2 | ⚙ khung LED bị cắt, tên bài đầu khung mất đầu, tab và chip Thư viện cắt chữ | Đang làm | PR 643 |
| 3 | Ô gộp Zoom / Dịch / Nhắc ở cửa sổ dưới 1700: tab không chọn chỉ còn biểu tượng (1A) | Đang làm, chờ code sau PR 643 | `MonitorBand.swift` |
| 4 | Tên ô Bảng bấm nhanh bị cắt ở 1180–1280: ô hẹp tự về cỡ Nhỏ, tên một dòng dưới hàng (2A) | Đang làm, chờ code sau PR 643 | khung Media, Bảng bấm nhanh |
| 5 | Tên ô dải trên (Cảnh, Lớp đang lên màn, Màn hình nhắc) chưa in hoa | Một phần, đã giao thread không viền | mẫu tổng [cắt chữ cửa sổ hẹp](https://claude.ai/artifact/QPdGPcSQ9HkFDYnqiewAFc) |
| 6 | Nút tự vẽ còn viền hoặc bo cũ: Về đang chiếu, công tắc Chiếu theo thứ tự, chip lọc Thư viện | Một phần, đã giao thread không viền | mẫu tổng |
| 7 | Tab ô gộp dải trên còn vạch cam đứng yên, chưa trượt kiểu Slate | Một phần | đi cùng việc 3 |
| 8 | Dòng lớp mới: hình nhỏ trượt ra, tên lớp thẳng hàng, nút xoá kiểu C | Đang làm | PR 642 |
| 9 | Sóng Âm thanh nhảy theo tiếng thật; hình nhỏ Clip chạy theo khung | Đang làm | Sóng ở PR riêng sau PR 642. Phuoc hỏi "Hình nhỏ theo clip thì có ổn và nặng không?" (19:51); Phuoc chốt "Đồng ý hình nhỏ 5 khung/s lấy từ 15 khung có sẵn" (19:55): lấy từ nguồn xem trước dùng chung (PR 207), không gắn thêm bộ lấy khung; đã giao thread dòng lớp |
| 10 | Chip thứ tự hát khi khung giữa hẹp dưới 820 điểm (cửa sổ khoảng 1180–1512) thành một hàng cuộn ngang | Không đạt: chuột không vuốt ngang được (19:55); thay bằng việc 14 | PR 643 |
| 11 | Bố cục khay không viền xem bằng mắt ở 1180, 1280, 1512, 1920 | Đã chụp app thật tối 30/12; lỗi cắt chữ thấy được đang sửa | PR 643 |
| 12 | Góp ý trước 30/12: đã liệt kê, chưa kiểm lại trên app sau giao diện không viền | Một phần | `docs/gop-y-giao-dien-truoc-30-12.md` |
| 13 | Viền màu khung slide, bài hát bị đứt ở góc | Thiếu | mục 2.11 |
| 14 | Chip thứ tự hát không đẩy hàng xuống; vẫn thao tác đủ, có thể mở khung nổi | Thiếu (thay cách xuống dòng của PR 631) | mục 2.11 |
| 15 | Tách dải đáy (Trang chiếu, Bảng Zoom, công cụ Media) làm 2, gắn với khung của nó | Thiếu | mục 2.11 |
| 16 | Thanh công cụ trên cùng liền một dải, không có ô nền dưới | Thiếu (đổi lại khay riêng của PR 638) | mục 2.11 |
| 17 | Nút Kiểm tra cạnh nút Trực tiếp, bấm mở cửa sổ | Thiếu (đổi chỗ và cách mở của PR 636) | mục 2.11 |
| 18 | Cột Danh sách ở khung Media: tên "Danh sách" trên đầu, rồi Tất cả, rồi danh sách tự tạo thụt cấp, dưới cùng chỉ nút + | Thiếu, đã giao thread tách danh sách phát theo loại (mẫu trước) | mục 2.12 |
| 19 | Rà toàn app bỏ dòng chữ mô tả chức năng | Thiếu, đã giao thread không viền (mẫu trước/sau) | mục 1, mục 2.12 |
| 20 | Phiên dịch: nhãn "Đã sửa" 10 giây, đèn "Đang gửi", tên nhà cung cấp (mẫu TP.4m, 2/12) | Có vẻ thiếu trong mã | `docs/gop-y-giao-dien-truoc-30-12.md` mục kết quả đối chiếu |

## 1. Quy tắc rút ra từ góp ý (áp cho mọi việc giao diện)

- **Mẫu trước, code sau.** "Làm ra mockup cho tôi duyệt xong rồi mới code nha." (12:14 VN 30/12). Mẫu phải đủ trạng thái: "Chưa thấy đủ mockup" (17:36) khi mẫu dòng lớp thiếu trạng thái.
- **Mẫu xem trên điện thoại đúng tỉ lệ máy.** "Có cách nào tôi xem trên artifact điện thoại thì vẫn thấy đúng tỉ lệ hiển thị như pc..." (06:25 VN 30/12). Dựng ở bề rộng máy cố định (1512 hay 1920) rồi thu nhỏ nguyên khối, có nút "Vừa màn" và "100%".
- **"Nhẹ hơn" nghĩa là sáng hơn, không phải chìm hơn.** Ở vòng mẫu không viền, "phần bấm nó nhẹ hơn nữa" dẫn tới "Không thấy hình nút", "Màu tiệp nền" khi làm nút tối đi.
- **Không vạch, không gạch đầu nút.** "Không dùng gạch đầu nút" (ghi chú trên mẫu không viền, chiều 30/12). Phân biệt bằng màu, chấm, chữ.
- **Hiệu ứng không làm chậm chức năng.** "đây nó chỉ là cái hiệu ứng về phần nhìn thôi, còn về cái phần chức năng thì nó sẽ không có trễ" (12:13 VN). LED đổi ngay, chỉ màn điều khiển có chuyển động.
- **Chuyển động không xê dịch bố cục.** Cùng câu trên: "chìm cái màu nó sẽ opacity xuống, chứ nó không phải là dịch chuyển cái vị trí". Hình nhỏ trượt ra "sẽ không có đẩy show cái hàng text ra bên phải" (17:57).
- **Màu đang lên màn thống nhất.** Mọi thứ đang lên màn dùng màu và nhịp sóng của dòng đang chạy ở Chương trình, đặc tới cuối nút (12:39–12:46 VN).
- **Không cắt chữ ở mọi cỡ cửa sổ.** Bớt dần (chữ đủ → chữ gọn → biểu tượng, câu đủ ở tooltip), không cắt giữa chữ.
- **Bớt chữ mô tả chức năng.** "Ghi nhớ: Giảm thiểu các dòng text mô tả chức năng trên giao diện để không bị rườm rà, rối mắt." (20:13 VN 30/12). Không đặt dòng giải thích dưới nút hay trong khung; ý cần thì đưa vào chú giải khi rê chuột. Nút chỉ có dấu + thì không kèm chữ.
- **Hai thứ tiếng**: chữ mới trên màn điều khiển có bản Anh trong cùng PR (`CLAUDE.md` mục 1).

## 2. Ngày 30/12/2026

Giờ là giờ VN. Câu có dấu "/" là nhiều tin liên tiếp.

### 2.1 Giao diện tổng thể không viền

1. "Cho tôi một cái giao diện tổng thể của app nhưng mà không có dùng cái viền trắng của các cái nút biểu tượng nữa, nhưng mà thay theo đó là các cái phân biệt về màu thôi, màu đen, màu xám, có thể là có bóng đổ thiệt là nhẹ. Cho tôi xem thử." (16:00). Chọn "Nổi nhẹ" (16:21). **Đã có**: PR 637, 641 (bỏ 58 viền xám ở màn phụ). Quy tắc ở `docs/ui-rules.md`.
2. "phương án nổi nhẹ, nhưng mà cái phần bấm nó nhẹ hơn nữa." (16:21) / ghi chú trên mẫu: "Không thấy hình nút", "Màu tiệp nền". **Đã có**: nút #2A2C33 trên khay #17181D (PR 637).
3. "Và cái thanh cuộn... cho nó mảnh thôi." (16:21). **Thiếu**, đã giao thread không viền: xem mục 0 việc 1.
4. "Rồi hạn chế bớt chữ" (16:21). **Một phần**: chấm cam thay vạch (638), đầu khung gọn (636), dòng trạng thái LED lùi về biểu tượng (629). Còn ô gộp dải trên và tên ô Bảng bấm nhanh (mục 0 việc 3, 4).
5. "và phân biệt các cái ô, các cái khung nó rõ ràng." (16:21). **Đã có**: khay bo 10, khe 8 (638), mỗi ô dải trên một khay (641).
6. "Với lại cái đường line màu cam ở giữa là cái đường gì sao tự nhiên nhìn nó bị lạc lõng." (16:21). **Đã có**: chấm cam 6 px cạnh tên khung đang nhận phím (638, `PaneKeyDot`).
7. Ghi chú trên mẫu: "Không thấy ô search". **Một phần**: ô tìm nền giếng (637), dưới 1400 thu thành kính lúp (636); tab và chip Thư viện cắt chữ đang sửa ở PR 643.
8. Ghi chú trên mẫu: "Cho in hoa hoặc đổi màu để biết là title". **Một phần**: THƯ VIỆN, tên khối in hoa; tên ô dải trên chưa (mục 0 việc 5).
9. Ghi chú trên mẫu: "Có ô trượt". **Đang làm** (Cần xác nhận cách hiểu: ô trượt Cỡ thẻ màu xám, không cam): PR 643.
10. Ghi chú trên mẫu: "Nút bo ít lại, phẳng hơn". **Một phần**: nút chung bo 3, phẳng (637); còn nút tự vẽ (mục 0 việc 6).
11. Ghi chú trên mẫu: "Khi chuyển tab sẽ có hiệu ứng giống như chuyển menu trong App Slate" / "hiệu ứng trượt chưa mượt"; "Tham khảo cách thiết kế nè" (16:36, gửi hướng dẫn hiệu ứng của Slate). **Một phần**: phiến trượt kéo giãn ở nhóm phân đoạn, tab Thư viện, ngăn Media (637, 640); tab ô gộp dải trên chưa (mục 0 việc 7).
12. Ghi chú trên mẫu: "Màu nền chưa đồng nhất" / "nền trên đen, nền dưới không đen bằng". **Đã có**: mặt bàn #000, mọi khay #17181D (637, 638).
13. Ghi chú trên mẫu: "Không dùng gạch đầu nút". **Một phần**: bỏ vạch đầu dòng lớp (642), chip thứ tự hát bỏ vạch màu đầu (643); cả hai chưa merge.
14. ~~Ghi chú trên mẫu: "Có thể tách ra task bar một block riêng luôn". Đã có: thanh công cụ là khay riêng (638).~~ thay bởi "Toolbar đầu trên có thể theo kiểu liền lạc, không có ô nền dưới." (19:49, mục 2.11 ý 4).
15. "ok" (16:55): duyệt mẫu vòng 2, đưa vào app.

### 2.2 Thanh công cụ, đầu khung, nút Kiểm tra

1. "Dời cái nút kiểm tra chỗ khung chương trình nó lên trên và khi mà khởi động lên thì nó sẽ tự động chạy kiểm tra, hiện dấu tích xanh hoặc là cảnh báo dấu chấm than, cái icon đó ngay trước nút kiểm tra, và sẽ gom cái thông báo một cái dải thông báo rút màn hình hay là cái gì đó ở trên đầu sẽ vào trong cái nút này." (16:23). **Đã có**: PR 636 (`Status/StatusCheckButton.swift`).
2. Làm gọn đầu khung tối đa (cùng PR 636). **Một phần**: ở 1180–1512 tên bài mất đầu, nút bị cắt; PR 643 sửa.

### 2.3 Khung xem trước LED và dải màn hình trên cùng

1. "Ẩn cái thanh zip 3 ở trên cái màn hình preview của đầu ra, khi nào rà chuột lên trên đó thì mới hiện lên. Rồi cái nút dải của các cái lớp lên màn thì cũng có hiện mờ mờ, chứ bây giờ nó đang trơn tuột." (15:47; "thanh zip 3" hiểu là thanh tua). **Đã có**: PR 629.
2. "Tối ưu phần hiển thị text trên màn preview" (15:50) / "Đúng rồi, dòng bị cắt" (15:51). **Đã có**: dòng trạng thái màn lùi dần (629). ⚙ bị cắt ở ảnh app thật: PR 643.
3. "Ủa, các khung Zoom, Dịch, Nhắc gộp lại 1 ô hả?" (19:33) / "Các góp ý trước của tôi dường như chưa được tổng hợp lại hết để ra bản thay đổi giao diện này phải không?" (19:35) / "cửa sổ hẹp theo khuyến nghị" (19:39). **Đang làm**: giữ ô gộp dưới 1700, phương án 1A (mục 0 việc 3).

### 2.4 Lưới Slides

1. "Thay đổi font text preview slide khi chọn xem chỉ có text để nhìn đẹp" (06:18) / "Đổi font Inter. Bỏ label Trên màn luôn. Số thứ tự của slide thì có nền label cùng màu nền slide, trong suốt 50% đè lên text" (06:37). **Đã có**: PR 603.
2. "Nhãn số dễ nhìn hơn khi chồng chữ" (06:40). **Đã có**: PR 603.
3. "Màu text slide đầm hơn để hợp với style hiện tại, có gradient nhẹ" (06:41). **Đã có**: PR 603.
4. "Text cho canh giữa và cân đối xuống dòng cho phù hợp luôn, tránh bị rớt 1 chữ làm chênh lệch dòng quá dài dòng quá ngắn" (06:43) / "Vẫn đang bị rớt 1 chữ kìa" (06:45). **Đã có**: PR 603 (`SlideTextBalance`).
5. "Slide chiếu chính cũng không được rớt chữ, gom vào 1 hàng hoặc cân đối" (06:46); chọn "A. Cân từng đoạn" (06:53). **Đã có**: PR 604 (LED và mọi xem trước).
6. "Mockup slide active thở như hiện tại" (06:43). **Đã có**: thẻ đang chiếu thở cam (601, 632 dùng chung cho Media).
7. "Cho phép gán nhanh slide thuộc đoạn nào của bài hát bằng cách bấm chuột phải chọn list có sẵn" (07:51); chọn "A. Từ trang này đến hết đoạn" (07:56). **Đã có**: PR 606.
8. "Bây giờ lại không gán nền vào slide bằng kéo thả được" (07:52) / "Cho kéo thả, cho gỡ ra" (07:53). **Đã có**: PR 607.
9. "Thay đổi lại cái cách trình bày lưới... đưa cái thanh dẹp này vào trong dưới đáy của cái hình slide, vẫn giữ màu và số thứ tự của slide... slide đầu tiên của từng đoạn nó sẽ có cái chữ nói là đoạn nào... những cái slide tiếp theo thì chỉ cần giữ là cùng màu thôi." (12:10). **Đã có**: PR 624.
10. "Slide thì chọn dãy màu đặc, tên đoạn ở bên trái, số của slide nằm bên phải" (12:18) / ~~"các màu sắc nó sẽ không có quá chói, nhưng mà cũng sẽ dễ phân biệt" (12:21)~~ thay bởi "vẫn giữ lại kiểu tươi giống như lúc trước" (12:26) / "Màu câu 1 với câu 2 đang khá giống nhau" (12:48) / "Tôi muốn tất cả đều khác để đặt ngẫu nhiên cạnh nhau vẫn phân biệt đc" (12:48). **Đã có**: chín màu tươi riêng (PR 624).
11. "Cái nhãn kế tiếp của cái slide á, thì nó sẽ thay thế bằng một cái mảng mũi tên ở bên trái của cái slide đó..." (16:04); chọn "C. Tab tam giác bám mép" (16:10). **Đã có**: PR 634.
12. "Rồi cái nút kế tiếp với lại cái chữ space á, thì cái chữ space nó bị chìm vào trong cái màu cam á, nhìn không có rõ." (16:25). **Đã có**: PR 635.

### 2.5 Thứ tự hát (dải chip)

1. "Ở phần thứ tự hát thì nó sẽ có thao tác nhanh ngay ở tại trên cái chỗ panel, cái lưới luôn, để thêm bớt và double lên, kéo thả..." (11:51); chọn B: sửa trên chip, lưu riêng các thứ tự, bật "chiếu theo thứ tự" mới nhân bản. **Đã có**: PR 621.
2. "Khi mà thêm bớt chip hoặc là thay đổi vị trí của chip thứ tự hát thì ở dưới nó cũng sẽ có animation, transition cho nó đẹp." (12:02) / "duyệt" (12:07). **Đã có**: PR 621 (`SlideGridMotion.swift`).
3. "Mấy cái chip của thứ tự hát á, nó dài quá thì nó bị cắt mất rồi, nó không có điều chỉnh được ở cái đuôi phía sau." (16:03). **Đã có** từ 1920 (chip xuống dòng, PR 631). Khung giữa hẹp dưới 820 điểm (cửa sổ khoảng 1180–1512): **Cần xác nhận** cuộn ngang (PR 643).

### 2.6 Ô Lớp đang lên màn

1. "Cho cái hiệu ứng khi mà bấm nút clear thì là cái của tất cả các lớp luôn. Thì là cái nút nó sẽ mờ đi, và sau đó là cái phần highlight của cái nguyên cái dải đó nó sẽ rút từ bên phải về bên trái, chìm xuống thật là mượt." (11:48). **Đã có**: PR 616.
2. "Chỗ cái preview của lớp đăng lên màn thì nó cũng đang trồi sụt dựa theo cái độ dài của cái tên lớp, thì tôi cũng muốn nó được đồng bộ lại." (11:53). **Đã có**: cột tên lớp cố định (PR 616), ô đầu dòng rộng cố định (PR 642).
3. "làm theo phương án C, nhưng mà đây nó chỉ là cái hiệu ứng về phần nhìn thôi, còn về cái phần chức năng thì nó sẽ không có trễ, tức là nó vẫn clear mọi thứ cùng một lúc. Hiện tại tôi thấy là khi mà clear thì cái lớp nó bị giật xuống một chút, thì đây không phải là ý của tôi, nó chỉ là quét cái lớp màu đi, mất đi, và nó sẽ chìm xuống ở đây, tức là chìm cái màu nó sẽ opacity xuống, chứ nó không phải là dịch chuyển cái vị trí." (12:13). **Đã có**: PR 616 (LED xoá ngay, hàng đứng yên).
4. "Hiệu ứng của cái phần clear lớp ok rồi, mà tôi muốn thêm cái phần trình bày của lớp á, thì nó sẽ cũng giống như là cái kiểu của slide, theo cái kiểu của nút pad. Nó không có cái viền, không có cái viền trắng. Rồi lớp nào lên thì sẽ có màu cam quét nhẹ, lớp nào không lên thì chìm..." (12:19). **Đã có**: PR 623.
5. "Cho Nút F1 to hơn. Lớp âm thanh ko có thumbnail / Thanh seek của lớp nào có video thì sao, có thể chuyển thành fill màu lớp. / Nhớ có gradient chạy khi đang active lớp" (12:32). **Đã có**: PR 623.
6. ~~"Màu cam đỏ đẹp" (12:35) / "Cần cam đỏ đậm hơn, đẹp hơn" (12:36) / "Không phải màu này, ý tôi là màu cam với màu đỏ gradient." (12:38)~~ thay bởi "Cũng không phải màu này, cái màu giống như là cái màu của khung chương trình đang chạy nhé." (12:39) / "Ở cuối nút ko có opacity như chương trình" (12:43) / chọn "Đặc tới cuối nút, nút pad" (12:46). **Đã có**: PR 623 (`LiveRowSweep(fades: false)`).
7. "Bị bể layout" (15:56, ảnh dòng Nền tràn ô). **Đã có**: PR 629.
8. "Nếu lỡ rê track chuột ở trên cái thanh lớp đăng lên màn của một cái clip làm cho nó chạy cái sticker thì làm sao để hủy?" (17:17); chọn A / "Rồi có thumbnail preview khi seek ko" (17:19) / "Tua trên lớp chưa có preview" (17:20) / "ok" (17:26) / "Huỷ phím J K L luôn" (17:27). **Đã có**: PR 639.
9. "Nút clear cho padding đều các cạnh của nút lớp" (17:28); chọn A (17:30) rồi "khoan" / "cho phương án nút liền với nút được không" / "hiện tại nút clear nằm lọt bên trong, giờ nút clear nối với nút lớp luôn" (17:31) / "Cho liền nhẹ 2 nút, dấu X chìm to cả nút" (17:34) / "Cái nút hủy, lúc nút clear thì cái dấu gạch chưa có đẹp, cái dấu gạch nó phải chìm xuống và cả cái nút luôn. Và cái phím tắt để mà clear thì nó sẽ nằm ở trên... có nền của cái text của cái phím tắt." (17:41) / "Còn cái nút clear thì vẫn chưa đúng ý của tôi. Nút clear thì cái nút nó vẫn tiếp nối với lại cái dải phím tắt nó sẽ có cái nền cùng màu với lại cái nút luôn, và cái dấu chéo thì nó sẽ không có quá thô." (17:43) / "Rồi cái dấu X đó thì sẽ phủ hết cái nút luôn, và cái nút nó cũng sẽ không có bị chìm như hiện tại." (17:57) / "cái dấu X thì cho nó cái màu đen, màu chìm xuống dưới, và cả nội dung phím số cũng vậy. Nói chung làm lại cho đẹp chứ hiện tại nhìn thô quá chừng thô." (17:59); chọn "C · Phím xám đọc rõ" (18:06). Còn hiệu lực: nút xoá phẳng, nối liền nút lớp, X đen chìm mảnh phủ hết nút, chữ phím xám sáng khắc lõm. **Đang làm**: PR 642.
10. "Còn hình thumbnail nhỏ của lớp thì cho ra đầu trước tên lớp, trượt ra thế icon lớp khi play, hết play thì trả lại icon, cũng cao bằng chiều cao lớp luôn" (17:33) / "Khối sống của âm thanh á, sẽ có animation theo cái tiếng." (17:41) / "Mock up cái thumbnail của clip nó sẽ trượt ra như thế nào, và của các cái thumbnail khác sẽ trượt ra như thế nào." (17:43) / "Hình thu nhỏ trượt ra để thay thế cái icon, nhưng mà nó sẽ không có đẩy show cái hàng text ra bên phải, để cho cái hàng tên lớp nó vẫn luôn thẳng với nhau." (17:57) / "chiều cao của cái hình thumbnail nó không có bằng với lại cái chiều cao của cái nút dãy" (17:59) / "Hình trượt ok" (19:09). **Đang làm**: PR 642. Hình Clip giữ ảnh đại diện; sóng Âm thanh theo tiếng thật làm ở PR riêng sau 642 (mục 0 việc 9).

### 2.7 Khung Media

1. "Cho phép xóa nhiều tệp ở trong cái khu quản lý về media một lúc." / "Đồng thời cũng cho phép dọn nếu như mà phát hiện là tệp bị thiếu thì cho phép dọn hoặc là cho phép link lại tệp bị thiếu." (11:37); chọn "A: nút Chọn + tìm lại tệp" (11:44). **Đã có**: PR 613.
2. "Bấm chọn âm thanh để play thì ở trong cái khung play... cái chỗ đang phát nhỏ nhỏ đó, nhưng mà nó không có sticky, nó không có on top." (11:46). **Đã có**: PR 614.
3. "đưa những cái icon nút bấm của cái phần ở bên cái media xuống dưới cái thanh dưới cùng ngang với lại cái bảng zoom để nó tiết kiệm không gian." (15:49); chọn "B. Cả nhóm nút" (15:54). **Đã có**: PR 630.
4. "Bỏ cái thẻ trên lớp clip, trên lớp nền, trên nền vân vân ở trên cái thumbnail khi mà chọn cái clip đó để chiếu lên. Thay vào đó thì sẽ dùng cái hiệu ứng thở giống như là ở bên slide vậy đó." (15:55). **Đã có**: PR 632.
5. "Bổ sung tính năng offset nhạc và hình của clip" / "Chỉnh riêng clip" (08:25); chọn "A. Dời rãnh tiếng (theo mẫu)" (08:32). **Đã có**: PR 608, 611.
6. Tên ô Bảng bấm nhanh bị cắt ("Bà…") ở 1180–1280, ảnh app thật; chọn 2A (19:39). **Đang làm** (mục 0 việc 4).

### 2.8 Cột trái: Chương trình và Thư viện

1. "Ở cái bảng này nó đang chưa có phân biệt rõ giữa cái ô của khung chương trình với lại cái ô ở dưới của thư viện về bài hát nội dung..." (11:50); chọn "A. Hai khay riêng" (11:55). **Đã có**: PR 617.
2. "Chuyển một cái slide nội dung qua bài hát chưa được." (11:44); chọn "Đổi cả bộ Nội dung thành Bài hát" (11:48). **Đã có**: PR 615.

### 2.9 Zoom và Màn hình nhắc

1. "Nguồn vào led rồi không gửi này là cái gì? Và nếu như không gửi lên Zoom thì là cái review nó cũng đừng có lên, đừng có hiện, hay là hiện sau đó để hiểu rằng là đang gửi hay là không gửi." (15:58); chọn "A. Mờ khung + nhãn" (16:03). **Đã có**: PR 633.
2. "bổ sung thêm cái phần mà gửi thông báo cho người đứng ở trên bục á, thì nó sẽ có thêm cái nút nhấp nháy nữa để cho tạo sự chú ý." (11:49); chọn "A · Dải đảo màu" (11:54). **Đã có**: PR 619.

### 2.10 Cửa sổ Soạn thảo

1. "Trong khung soạn thảo thì bố cục đang khá là nhiều, đang khá là rối. Ra lại hết cái bố cục và cái trình bày của khung soạn thảo này để đề xuất cái khung nó hợp lý hơn và nó tối ưu không gian hơn. Cũng như là những cái nút toggle mà để bật tắt thì nó cũng sẽ được canh với nhau đều đặn hơn." (11:53); chọn "C: Hai chế độ Lời / Thiết kế". **Đã có**: PR 618, 620, 622, 625 (T1.32). Chưa thử tay.

### 2.11 Góp ý sau khi xem giao diện không viền (19:49)

"Thêm các ý mới với giao diện mới:" (19:49), năm ý:

1. "viền màu của các khung slide, bài hát.... chưa liền lạc, bị mất ở góc". **Thiếu**.
2. "các chip thứ tự sắp xếp không được đẩy hàng xuống, nhưng vẫn hiện để thao tác đủ, có thể mở ra một khung nổi để thao tác". **Thiếu**. Thay cho cách chip xuống dòng (PR 631, mục 2.5 ý 3) và cuộn ngang (PR 643). Phuoc hỏi "Ở cửa sổ hẹp dưới 820 điểm, chip thứ tự hát cuộn ngang thành một hàng như thế nào" (19:52). Đề xuất: giữ một hàng, mép mờ, nút "+n" ở cuối mở khung nổi đủ chip để kéo, thêm, xoá. Phuoc: "Chuột không có khả năng vuốt ngang" (19:55), nên cuộn ngang của PR 643 không dùng được; mọi chip phải bấm tới được bằng chuột. Đã giao: nút "+N" mở khung nổi, lăn bánh xe thì cuộn ngang, vẽ vào mẫu tổng chờ duyệt.
3. "Dải dưới cùng của chọn Trang chiếu, Bàn Zoom & các công cụ Media cần tách ra làm 2, gắn với khung tương ứng." **Thiếu**. Đổi lại cách gom chung của PR 630 (mục 2.7 ý 3).
4. "Toolbar đầu trên có thể theo kiểu liền lạc, không có ô nền dưới." **Thiếu**. Thay cho ghi chú "tách ra task bar một block riêng" (mục 2.1 ý 14, PR 638).
5. "Nút kiểm tra hiện kế bên nút Trực Tiếp. bấm vào mở ra cửa sổ". **Thiếu**. Đổi chỗ nút và cách mở của PR 636 (mục 2.2 ý 1).

### 2.12 Khung Media và quy tắc bớt chữ (20:13)

1. "Chỗ danh sách Media, đưa title Danh sách lên đầu, dưới là Tất cả, rồi các list custom, phân level dễ nhìn, dưới cùng là Nút bấm dấu cộng thôi, không cần text mô tả chức năng." **Thiếu**, đã giao thread tách danh sách phát theo loại media (mẫu trước rồi code). Mã: cột Danh sách phát ở `MediaPanel.swift`, bề rộng ở `MediaPanelModel.swift`.
2. "Ghi nhớ: Giảm thiểu các dòng text mô tả chức năng trên giao diện để không bị rườm rà, rối mắt." Quy tắc chung (mục 1). Rà toàn app: **Thiếu**, đã giao thread không viền (mẫu trước/sau).

## 3. Các ngày trước 30/12

Ở tệp riêng `docs/gop-y-giao-dien-truoc-30-12.md`: đầu tệp là các quyết định cũ dễ bị giao diện mới làm mất (màu nguồn, in hoa chỉ cho tên khối, ba ô Zoom/Dịch/Nhắc từ 1700, Về đang chiếu luôn hiện...), sau đó là 150 dòng góp ý lọc từ `plans/CHECKLIST.md` mục 1, xếp theo ngày, kèm việc đã làm. Trạng thái ở đó theo CHECKLIST, chưa kiểm lại trên app.

## 4. Cách giữ tệp này đúng

- Mỗi góp ý giao diện mới của Phuoc: thêm vào khu vực đúng ở mục 2 (hoặc mục ngày mới), ghi trạng thái Thiếu, và chép nguyên văn vào `plans/CHECKLIST.md` mục 1 như thường lệ.
- Mỗi PR giao diện merge: sửa trạng thái các góp ý nó xử lý, bỏ dòng khỏi mục 0 khi xong.
- Câu sau của Phuoc thay câu trước: gạch ngang câu cũ, ghi "thay bởi".
