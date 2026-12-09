# TZ.10 đến TZ.14 Sân khấu Zoom: Hệ thống tự dựng lưới, tiêu điểm và hiệu ứng cho người dự

**Lập kế hoạch:** Fable 5.2 · **Code:** Opus 5.5 · **Ngày:** 2026-12-09 · **Trạng thái:** kế hoạch mở rộng của `TZ.5-tach-luong-zoom-meeting-sdk.md`. **Phuoc chốt phạm vi 2026-12-09 (mục 0).** Không task nào ở đây được code trước khi bản thử TZ.5 kết luận đi tiếp.

Lời Phuoc (2026-12-09): "dùng tách luồng bằng SDK, nhưng mà ý tôi là thực hiện tất cả các cái chức năng ở trên phần mềm Zoom, ví dụ như là màn hình gallery, spotlight, rồi sắp xếp các cách hiển thị của người ở trong cái meeting đó, rồi nguồn âm thanh, rồi animation cho khi mà spotlight người lên, hoặc là animation khi mà muốn tách bỏ hoặc là ẩn đi những cái khung hình để cho cái hiệu ứng chuyển cảnh sẽ mượt và điệu nghệ."

## 0. Phạm vi Phuoc chốt (2026-12-09, lời thứ hai)

"lưới 25 ô và ưu tiên làm các cái phần về nghe nhìn, kể cả gửi âm thanh, hình, tiếng, không có trò chuyện. Tức là về mặt âm thanh và hình ảnh thì đều ở trong cái tích hợp ở trong cái app này hết. Còn về việc mà điều khiển quản lý phòng Zoom á, thì là sẽ thực hiện ở trên một cái máy khác, vẫn ở trên phần mềm Zoom chính chủ. Nhưng mà phần mềm này là phần mềm trình chiếu về sân khấu, về kết hợp với người tham dự là online, cho nên là tích hợp tất cả những cái khả năng về xử lý hình ảnh, âm thanh."

Đây là **phương án E** (mục 2), nằm giữa B và D. Mục này thắng mọi chỗ khác trong tệp khi lệch nhau:

| Việc | Ở đâu |
| --- | --- |
| Nhận hình từng người, màn chia sẻ; dựng Sân khấu (lưới tới 25 ô, tiêu điểm, hiệu ứng) | Hệ thống |
| Nhận tiếng từng người, trộn, phát ra hội trường | Hệ thống |
| **Gửi hình** của Hệ thống (đầu ra phát) lên Zoom | Hệ thống, qua SDK (không cần camera ảo) |
| **Gửi tiếng** hội trường lên Zoom | Hệ thống, qua SDK |
| Trò chuyện | Không làm |
| Mở phòng, phòng chờ, cho quyền, tắt tiếng người dự, ghi hình, tiêu điểm của Zoom | **Máy khác**, bằng ứng dụng Zoom chính chủ |

Hệ quả:

- **Máy trình chiếu không cần chạy ứng dụng Zoom nữa.** Bớt hẳn tải mà TR.7 đang phải chống (ứng dụng Zoom làm rớt khung LED). Camera ảo (TZ.2) và Cửa sổ phát (TZ.1) thành đường dự phòng.
- Hệ thống vào phòng như **một người dự đủ hình và tiếng** tên "Oneway Studio", không còn là người dự phụ câm. Máy quản lý phòng cho "Oneway Studio" làm đồng chủ phòng một lần mỗi buổi là đủ quyền nhận luồng.
- **SDK thành đường duy nhất cho tiếng Zoom của hội trường.** Cầu nối chết thì hội trường mất tiếng người trên Zoom và người trên Zoom mất hội trường cho tới khi tự nối lại (mục tiêu dưới 10 giây). Vì vậy: giữ ứng dụng Zoom cài sẵn trên máy làm đường lùi bấm một nút, và phần tiếng chỉ dùng cho buổi nhóm thật sau một buổi chạy thử trọn.
- **Khử vọng do ta chịu.** Tiếng gửi thô qua SDK nhiều khả năng không đi qua bộ khử vọng của Zoom (bản thử xác nhận). Cách chắc chắn: bus "Gửi Zoom" trên Wing loại trừ kênh tiếng Zoom về (đã là thiết kế hiện tại, `README.md` mục 3.3). Không dựa vào khử vọng bằng phần mềm.
- Cần **lõi âm thanh** (thu từ kênh USB của Wing, trộn, phát ra kênh chọn được, chỉnh trễ cho khớp hình): kéo phần này của giai đoạn 3 lên, đóng luôn đề xuất 21.
- Tài liệu tham chiếu macOS của Zoom có sẵn các lớp gửi dữ liệu thô (`ZoomSDKRawDataVideoSourceController`, `ZoomSDKRawDataAudioSourceController`); cách dùng và giới hạn (cỡ hình gửi, tần số mẫu, quyền) bản thử TZ.5 kiểm.

## 1. Cách hiểu và chỗ kế hoạch cũ chưa đủ

(Cách hiểu ban đầu của tôi, trước khi có mục 0.) Tôi hiểu: thứ hội chúng thấy trên LED về người dự Zoom (lưới, tiêu điểm, thứ tự, ai hiện ai ẩn, tiếng của ai) do **Hệ thống tự dựng và điều khiển**, với chuyển động của riêng ta, không phải hình chụp giao diện Zoom. Ứng dụng Zoom vẫn chạy bên cạnh cho việc của một máy trạm họp: gửi hình và tiếng hội trường đi, trò chuyện, phòng chờ, quyền chủ phòng. (Nếu ý bạn là bỏ hẳn ứng dụng Zoom thì đó là phương án D ở mục 2.)

Kế hoạch TZ.5 đến TZ.9 mới cho: 6 nguồn rời (Người nói, Chia sẻ, Khe 1 đến 4) đặt vào vùng của Cảnh đầu ra, đổi cảnh bằng hoà tan. Thiếu so với yêu cầu mới:

| Yêu cầu | Kế hoạch cũ | Thiếu |
| --- | --- | --- |
| Lưới (gallery) mọi người | Tối đa 4 khe | Lưới tự chia ô theo số người, nhiều trang |
| Tiêu điểm (spotlight) | Bấm người lên Khe 1 | Tiêu điểm một hoặc nhiều người, kèm dải người còn lại |
| Sắp xếp cách hiển thị | Sửa vùng trong trình soạn cảnh | Đổi bố cục, kéo đổi thứ tự, ẩn người ngay lúc đang nhóm |
| Nguồn âm thanh | Tiếng do ứng dụng Zoom phát (TZ.9 chỉ đưa vào phiên dịch) | Chọn tiếng của ai ra hội trường |
| Hiệu ứng khi đưa lên tiêu điểm, khi ẩn, bỏ khung | Hoà tan cả lớp | Từng khung tự di chuyển, phóng, thu, các khung khác dồn lại mượt |

## 2. Phương án

| Phương án | Ưu | Khuyết | Công thêm |
| --- | --- | --- | --- |
| A. Giữ kế hoạch cũ: 4 khe trong vùng của Cảnh đầu ra, mỗi bố cục là một cảnh, đổi cảnh hoà tan | Không thêm gì | Không có lưới theo số người; đổi bố cục là hoà tan cả khung, không có khung nào "bay" lên tiêu điểm; mỗi cách xếp phải soạn tay một cảnh | 0 |
| **B. "Sân khấu Zoom": một bộ dựng riêng trong lõi dựng hình, tự xếp và làm chuyển động từng khung người, đưa ra như một Nguồn vào duy nhất** | Đủ lưới, tiêu điểm, thứ tự, ẩn hiện, hiệu ứng từng khung; chuyển động chạy trên luồng dựng hình nên mượt cả khi giao diện bận; là một Nguồn vào nên đặt được vào mọi Cảnh đầu ra, chữ và phụ đề vẫn đè lên, xem trước tự giống LED; không sửa `RenderScene`, `ShowCommand`, định dạng tệp; **dùng lại được cho camera thật ở giai đoạn 3** (khung nhận bất kỳ Nguồn vào nào) | Thêm một bộ dựng và một bảng điều khiển; số người hiện cùng lúc bị SDK và băng thông giới hạn (mục 4) | 17 đến 20 ngày |
| C. Chụp cửa sổ lưới của chính ứng dụng Zoom (TZ.3, TZ.4) | Gần như có sẵn; lưới tới 49 người do Zoom lo | Hình và chuyển động là của Zoom, không tuỳ biến; dính tên, viền, biểu tượng; điều khiển phải làm trong Zoom | 0 |
| **E. (Phuoc chốt) B cộng gửi hình, gửi tiếng, nhận và trộn tiếng trong Hệ thống; không trò chuyện, không quản lý phòng (làm ở máy khác bằng ứng dụng Zoom)** | Mọi việc nghe nhìn ở một chỗ; máy trình chiếu không chạy ứng dụng Zoom nên nhẹ hơn; tiếng mờ dần cùng hình, chọn tiếng theo người | SDK là đường tiếng duy nhất (xem mục 0); khử vọng do ta chịu; cần lõi âm thanh; cần thêm một máy và một người quản lý phòng | 28 đến 33 ngày |
| D. Bỏ hẳn ứng dụng Zoom: Hệ thống là máy trạm Zoom duy nhất (gửi hình, tiếng, trò chuyện, phòng chờ, quyền chủ phòng) | Một phần mềm | Viết lại một ứng dụng họp; lỗi Zoom thành lỗi của ta giữa buổi nhóm; mất đường tiếng qua Wing đã ổn | Trên 40 ngày |

**Phuoc chốt E** (2026-12-09). Tôi khuyến nghị làm E theo thứ tự: hình nhận về và Sân khấu trước, gửi hình, rồi tới tiếng hai chiều; trong lúc phần tiếng chưa qua một buổi chạy thử trọn thì tiếng vẫn đi qua ứng dụng Zoom như hôm nay. C và ứng dụng Zoom kèm camera ảo là đường lùi. D (thêm trò chuyện, quản lý phòng) không làm.

Vì sao một bộ dựng riêng mà không đưa từng khung qua `RenderScene`: chuyển động từng khung cần vị trí mới mỗi khung hình. `RenderScene` được thiết kế để đổi **mỗi lần đổi nội dung** và đi qua luồng chính; bơm 60 cảnh mỗi giây qua đó là trái kiến trúc (mục 4 của `docs/kien-truc.md`) và sẽ giật đúng lúc giao diện bận. Bộ dựng Sân khấu chỉ nhận **bố cục đích** (một giá trị nhỏ, đổi khi người trực bấm) và tự nội suy trên luồng dựng hình.

## 3. Thiết kế

### 3.1 Mô hình

```
Cầu nối Zoom ─► ZoomFeedHub: khung hình từng người (theo mã người, không còn chỉ 6 khe)
ZoomMeetingController (@MainActor): StageState (bố cục, thứ tự, ẩn, tiêu điểm)
        │ StageLayout.solve(...) thuần ─► StageTarget (ô đích của từng khung)
        ▼ hộp thư khoá nhẹ
StageRenderer (Metal, luồng dựng hình): nội suy, vẽ khung, tên, viền người nói
        ▼ một texture ─► InputSourceID "zoom-stage"
RenderEngine vẽ như mọi Nguồn vào (vùng trong Cảnh đầu ra, ghim nền, màn hình nhắc)
```

- `zoom-stage` thêm vào bên cạnh `zoom-speaker`, `zoom-share`, `zoom-slot-1…4` của kế hoạch cũ (các nguồn rời vẫn giữ: có lúc chỉ cần một người vào một góc cảnh).
- Sân khấu dựng ngoài màn ở cỡ vùng lớn nhất đang dùng nó, tối đa 1920×1080 (4K không thêm nét vì hình từng người tối đa 720p hoặc 1080p). Không cảnh nào dùng thì không dựng, không đăng ký luồng.
- Mỗi khung là "một Nguồn vào trong một ô", không riêng gì Zoom: giai đoạn 3 thêm camera vào cùng sân khấu mà không viết lại.

### 3.2 Bố cục (tên giao diện đề xuất)

| Bố cục | Nội dung |
| --- | --- |
| Lưới | Mọi người đang hiện, ô đều nhau, tự chia hàng cột theo số người và tỉ lệ vùng, **tối đa 25 ô (5×5)**; quá 25 thì chia trang, người đang nói tự được kéo vào trang đang hiện (tuỳ chọn) |
| Tiêu điểm | Một người kín vùng |
| Tiêu điểm kèm dải | Một đến ba người lớn, những người còn lại thành dải nhỏ ở cạnh dưới hoặc cạnh phải |
| Cạnh nhau | Hai đến bốn người chia đều (đối thoại, phỏng vấn) |
| Chia sẻ kèm người nói | Màn chia sẻ lớn, người nói ở góc hoặc dải bên |

Thao tác lúc đang nhóm: chọn bố cục; đưa một người lên hoặc xuống tiêu điểm; kéo đổi thứ tự; ẩn, hiện từng người; "Ẩn người tắt camera"; "Tự theo người nói" (tiêu điểm tự đổi, có quán tính 1,5 giây); khoá sân khấu (người vào, ra phòng không làm xô lệch bố cục đang lên LED cho tới khi mở khoá). Lưu được **Bố cục sân khấu** có tên để gọi lại một chạm và gắn vào mục chương trình cùng "Cảnh khi vào mục".

Mỗi khung: hình lấp kín ô (cắt giữa) hoặc vừa ô (người dùng điện thoại dọc); bo góc, khe hở, viền người đang nói, nhãn tên (bật tắt, sửa được tên hiện cho đẹp, ví dụ "Mục sư An, Singapore"), biểu tượng tắt tiếng; người tắt camera hiện thẻ tên trên nền tối. Kiểu dáng theo `docs/ui-rules.md`, có mẫu duyệt trước.

### 3.3 Chuyển động

- **Mỗi người một khung có danh tính ổn định.** Đổi bố cục là đổi ô đích; khung tự đi từ ô cũ tới ô mới (vị trí, cỡ, bo góc cùng nội suy), nên đưa lên tiêu điểm là khung đó **lớn dần ngay từ chỗ nó đang đứng trong lưới**, các khung khác dồn lại cùng nhịp.
- Vào: mờ dần kèm phóng từ 92%. Ra hoặc ẩn: thu về 92% kèm mờ, rồi các khung còn lại mới dồn chỗ (lệch nhịp 40 ms mỗi khung để thấy có thứ tự, tổng không quá 0,2 giây).
- Nhịp mặc định 0,45 giây, đường cong ease-in-out; ba mức trong Cài đặt: Cắt ngay, Nhanh 0,25, Mượt 0,45, Chậm 0,7. Đang chuyển mà bấm tiếp thì chuyển hướng từ vị trí hiện tại, không giật về đầu.
- Hình trong khung đổi tỉ lệ (từ ô vuông sang ô ngang) thì vùng cắt nội suy theo, không méo hình.
- Độ phân giải theo cỡ ô: khung sắp lớn lên được đăng ký cỡ cao **ngay khi bắt đầu chuyển**; trong lúc chờ luồng nét tới thì vẫn vẽ luồng cũ phóng to, rồi đổi sang luồng nét bằng hoà tan 0,15 giây (không nháy đen).
- Tính toán chuyển động là hàm thuần của thời gian (kiểm được trên Linux với đồng hồ giả); bộ dựng chỉ đọc `targetPresentationTimestamp`.

### 3.3b Yêu cầu chuyển động Phuoc chốt (2026-12-09, lời thứ ba; thắng mục 3.3 khi lệch)

"Ô lưới tối đa là 25, nhưng mà nếu như người tham dự nhiều hơn thì vẫn có thể lướt qua các trang để xem hết tất cả những người ở trên Zoom. Về hiệu ứng thì là cho hiệu ứng nhẹ nhàng, tinh tế thôi, chứ đừng có mạnh quá. Ví dụ như hiệu ứng tụ lại thì là tụ trôi nhẹ nhẹ từ ở ngoài vào và không có chồng lấn lên nhau, không có đè cạnh nhau. Rồi khi mà một người nói thì là cái ô của người đó sẽ được focus lớn hơn một chút, những cái ô khác có thể là mờ lại một chút. Rồi khi mà spotlight thì có thể có cái animation để cái người đó từ cái khung hiện tại sẽ phóng to lên và các ô khác sẽ xếp thành một dãy hàng nhỏ ở dưới."

| Yêu cầu | Đặc tả |
| --- | --- |
| Phân trang khi quá 25 người | Lưới chia trang 25 ô; lướt trang bằng nút, phím `←` `→` khi bảng Sân khấu đang chọn, và vuốt hai ngón; chỉ báo "Trang 2 / 3" ở bảng điều khiển (trên LED chỉ hiện chấm trang nhỏ, tắt được). Sang trang: cả trang trôi ngang 0,5 giây, trang cũ mờ dần khi ra. Trang không hiện thì không đăng ký luồng hình của người ở trang đó; lúc bắt đầu lướt mới đăng ký, ô chưa có hình hiện thẻ tên rồi hoà tan sang hình. Bảng điều khiển (không phải LED) luôn xem được mọi người để chọn. Tuỳ chọn "Tự lướt trang" mỗi N giây, mặc định tắt |
| Nhẹ nhàng, tinh tế | Không nảy, không xoay, không lật, không vượt quá đích (không overshoot). Chỉ dùng: trôi, đổi cỡ, mờ. Đường cong ease-out mềm; phóng thu khi vào, ra chỉ 96% đến 100% (sửa con số 92% ở mục 3.3). Ba mức nhịp giữ nguyên, mặc định Mượt 0,45 giây |
| Tụ lại: trôi nhẹ từ ngoài vào, không chồng lấn | Khi Sân khấu hiện lên (hoặc có người mới), mỗi khung xuất phát từ vị trí đích lùi ra phía mép gần nhất một quãng ngắn (6% bề rộng vùng), mờ 0 lên 1, trôi vào chỗ. **Bất biến không chồng lấn:** mọi khung đi cùng một phép co giãn quanh tâm vùng (đi theo tia từ tâm), nên tại mọi thời điểm không hai khung nào giao nhau và khe hở không bao giờ nhỏ hơn khe hở đích. Khi đổi chỗ trong lưới (đổi thứ tự, dồn ô) hai khung có thể phải đi qua nhau: khi đó không trôi mà mờ chéo tại chỗ. Bất biến này là test bắt buộc ở TZ.10: lấy mẫu 60 thời điểm mỗi lần chuyển, 1.000 lần chuyển ngẫu nhiên, không cặp khung nào giao nhau |
| Người đang nói: ô lớn hơn một chút, ô khác mờ lại một chút | Trong Lưới: khung người nói phóng 104% quanh tâm ô (nằm trong khe hở nên không đè ô bên; khe hở lưới tối thiểu bằng 5% bề rộng ô để đủ chỗ), viền sáng mảnh; các khung khác sáng còn 82% (làm tối nhẹ, không làm nhoè). Vào 0,3 giây, ra 0,6 giây; có quán tính 1,5 giây để tiếng ho không làm nháy; nhiều người cùng nói thì chỉ người nói lâu nhất được nhấn. Bật tắt được, mặc định bật; mức phóng và mức mờ chỉnh được trong Cài đặt (100 đến 108%, 70 đến 100%) |
| Tiêu điểm: phóng lên từ khung hiện tại, các ô khác thành một hàng nhỏ ở dưới | Đây là bố cục "Tiêu điểm kèm dải", **thành bố cục mặc định khi bấm tiêu điểm**, dải nằm cạnh dưới (cạnh phải là tuỳ chọn). Khung được chọn lớn dần từ đúng ô của nó; các khung khác cùng lúc thu nhỏ và trôi xuống thành một hàng, giữ thứ tự trái sang phải của lưới; hàng dài hơn bề rộng thì cuộn ngang theo trang, người đang nói tự vào tầm nhìn. Khung tiêu điểm đi trên lớp trên cùng trong lúc chuyển, các khung dải đi bên dưới theo đường không cắt nhau (cùng thứ tự hàng). Bỏ tiêu điểm: đi ngược lại về đúng ô cũ |

Con số ở bảng này là đề xuất để dựng mẫu; nhịp và mức độ cuối cùng do Phuoc duyệt trên mẫu chuyển động (mẫu đang làm ở thread khác).

### 3.3c Vùng xem chính của màn LED (Phuoc 2026-12-09, lời thứ tư)

"Lưu ý, màn hình Led cao 3m, bố cục để không gian xem chính sẽ nằm ở 2,5m ở trên, ở dưới dễ bị khuất"

Màn cao 3 m, 0,5 m dưới cùng dễ bị khuất: đó là 1/6 chiều cao, tức 360 điểm ảnh trên màn 4K (2160) hay 180 trên 1080. Vùng xem chính là 5/6 phía trên: 3840 × 1800 trên màn 4K.

| Cách làm | Ưu | Khuyết |
| --- | --- | --- |
| **A. Vùng xem chính là thuộc tính của đầu ra; Sân khấu chỉ dàn trong vùng được giao (khuyến nghị)** | Một chỗ khai, mọi thành phần cùng theo (Sân khấu, lời bài hát, Kinh Thánh, lớp phủ); đầu ra phát lên Zoom không có phần khuất nên không bị co oan; đổi hội trường chỉ đổi một số | Cần một task bố cục chung (xem dưới), đụng định dạng `OutputLook` nên phải có bước chuyển đổi |
| B. Sân khấu tự chừa 1/6 dưới | Làm ngay trong TZ.10, không chờ task khác | Mỗi thành phần tự chừa một kiểu, dễ lệch nhau; hình gửi lên Zoom cũng bị chừa trống vô ích |

Theo A, phần Sân khấu phải bảo đảm:

- **`StageLayout.solve` nhận cỡ vùng bất kỳ, không cố định 16:9.** Vùng 3840 × 1800 (tỉ lệ 32:15) thì bộ dựng vẽ 1920 × 900. Lưới 25 ô trong vùng này: 5 hàng, mỗi ô 16:9 cao tối đa 360 điểm (trên 4K), canh giữa theo chiều ngang.
- **Không khung người, tên, viền người nói hay dải nhỏ nào nằm trong phần khuất.** Bất biến này có test cùng chỗ với bất biến không chồng lấn. Phần khuất chỉ có nền kéo dài xuống.
- **Dải nhỏ khi tiêu điểm** vẫn ở dưới người được tiêu điểm như bạn tả, nhưng là **cạnh dưới của vùng xem chính**, tức mép dưới của dải cách đáy màn 0,5 m. Hai lựa chọn khác có sẵn trong hàng chọn bố cục: dải ở cạnh phải, dải ở cạnh trên. Mẫu chuyển động phải vẽ đường vạch phần khuất để bạn duyệt đúng thực tế.
- Trước khi task bố cục chung xong: Cảnh đầu ra mặc định của LED đặt vùng `zoom-stage` chiếm 5/6 trên của màn (làm được ngay bằng trình soạn Cảnh đầu ra sẵn có), nên TZ.11 và TZ.12 không bị chặn.

**Giả định của tôi, chờ bạn xác nhận:** phần khuất là đúng 0,5 m (1/6), chỉnh được theo từng đầu ra; áp cho màn LED hội trường, không áp cho hình gửi lên Zoom và Màn hình nhắc.

### 3.4 Âm thanh hai chiều (theo mục 0)

```
Wing USB vào (bus "Gửi Zoom", đã loại kênh Zoom) ─► AudioEngine ─► Cầu nối ─► Zoom
Zoom ─► Cầu nối: tiếng từng người (PCM) ─► AudioEngine: trộn theo lựa chọn ─► Wing USB ra (cặp kênh chọn được)
```

- **Chọn tiếng ra hội trường:** Cả phòng; Chỉ người ở tiêu điểm; Chỉ những người đang hiện trên Sân khấu; tắt, mở từng người phía hội trường (không đụng nút tắt tiếng của Zoom, đó là việc của máy quản lý phòng). Đổi lựa chọn thì tiếng mờ chéo cùng nhịp với hình.
- **Gửi đi:** chọn thiết bị và cặp kênh vào; đồng hồ mức; nút tắt tiếng gửi; chỉnh trễ tiếng gửi để khớp hình gửi.
- **Về hội trường:** chọn thiết bị và cặp kênh ra; âm lượng; chỉnh trễ để khớp môi với hình trên LED (hình qua Sân khấu trễ hơn tiếng vài khung).
- Tiếng từng người cũng là nguồn cho phiên dịch (tiếng sạch một người, tự "Người nói mới").
- Người gọi bằng điện thoại không có tiếng riêng: lấy từ luồng trộn cả phòng của SDK.
- Độ bền: mọi xử lý tiếng trên luồng thời gian thực riêng, không cấp phát, không khoá chờ; thiết bị USB rớt rồi cắm lại thì tự nhận theo `uniqueID` và chạy tiếp (quy tắc 0b); cầu nối chết thì tiếng về im lặng (không phát tiếng rè), tự nối lại.
- Hai bước: (1) nhận, trộn, phát về hội trường và vào phiên dịch; (2) gửi tiếng đi. Trước khi (1) và (2) qua một buổi chạy thử trọn, tiếng vẫn đi qua ứng dụng Zoom.

### 3.4b Gửi hình

Cầu nối nhận khung của **đầu ra phát** (cùng cảnh `ScenePublication.broadcast` mà camera ảo và Cửa sổ phát đang dùng, đã loại hình Zoom để không lồng hình) qua IOSurface, đổi sang YUV420p, gửi như camera của "Oneway Studio" ở 720p hoặc 1080p, 30 khung mỗi giây. Gửi dưới dạng **chia sẻ màn hình** (nét hơn cho chữ, Zoom ưu tiên độ phân giải) là tuỳ chọn thứ hai nếu SDK cho gửi chia sẻ thô; bản thử kiểm cả hai. Về sau đầu ra phát nhận thêm camera thật của hội trường (giai đoạn 3) mà không đổi gì ở đây.

### 3.5 Chịu lỗi (bổ sung bảng 5.4 của kế hoạch TZ.5)

| Sự cố | Hành vi |
| --- | --- |
| Một người mất hình, mạng yếu | Khung đó giữ hình cuối 5 giây rồi thành thẻ tên; các khung khác không đổi |
| Người rời phòng khi đang lên LED | Sân khấu khoá: khung thành thẻ tên, giữ chỗ. Không khoá: khung ra theo hiệu ứng, các khung dồn lại |
| Cầu nối chết | Cả sân khấu giữ khung cuối 5 giây rồi trống; tự nối lại; bố cục, thứ tự, người ẩn được nhớ theo tên hiện và trả lại |
| Quá số luồng SDK cho | Khung vượt giới hạn hiện thẻ tên, ưu tiên người ở tiêu điểm rồi người đang nói; bảng điều khiển báo "Đang hiện N trên M người" |
| Bộ dựng Sân khấu lỗi GPU | Nguồn `zoom-stage` giữ texture cuối, cảnh báo nhẹ; các lớp khác của LED không bị ảnh hưởng |

## 4. Giới hạn của SDK và gói Zoom (nói thẳng)

| Giới hạn | Tình trạng | Cách xử lý |
| --- | --- | --- |
| Số luồng hình nhận cùng lúc và cỡ từng luồng | **Tài liệu Zoom không ghi con số**; câu 2 của bản thử TZ.5 đo. Kỳ vọng thận trọng của tôi (chưa có số đo): vài luồng 720p cộng hơn chục luồng nhỏ | **Mục tiêu 25 ô (Phuoc)**; ô lưới 25 nhận 180p (trên vùng 1920 mỗi ô rộng 384 điểm, 180p là vừa đủ), tiêu điểm 720p. Nếu SDK hoặc máy không kham 25 luồng thì hạ xuống số đo được và báo Phuoc, phần còn lại sang trang |
| 1080p | Tuỳ gói và thiết lập tài khoản Zoom (bản thử xác nhận) | Tiêu điểm 720p phóng lên 4K vẫn dùng được cho hình người; ghi rõ trong bài trợ giúp |
| Quyền lấy hình thô theo gói Zoom | Nguồn mâu thuẫn, câu 1 của TZ.5 | Cổng TZ.5 |
| Chỉ phòng của tài khoản đã đăng ký ứng dụng; mọi người thấy báo đang ghi | Đã kiểm (kế hoạch TZ.5 mục 4) | Phòng của nơi khác dùng phương án C |
| Gói miễn phí: cuộc họp 40 phút | Của Zoom, không liên quan SDK | Nêu để bạn biết |
| Tiêu điểm, ghim của chính Zoom | SDK có thể đọc được trạng thái tiêu điểm của chủ phòng hay không: chưa kiểm | Thêm câu 8 vào TZ.5. Đọc được thì có tuỳ chọn "Theo tiêu điểm của chủ phòng" |
| Ảnh đại diện của người tắt camera | Không có trong luồng hình thô | Thẻ tên của ta |
| Tải máy: mỗi luồng là một lần giải mã trong cầu nối | Chưa đo | TZ.5 đo 9, 16 và 25 luồng cùng ứng dụng Zoom trên MacBook; Mac mini M4 đo lại; vượt tiêu chí hai mức thì hạ số ô mặc định |

## 5. Task (theo mục 0)

Thứ tự: TZ.5 (cổng) ► TZ.6 ► TZ.7 ► TZ.10 ► TZ.11 ► TZ.12 ► TZ.14 (gửi hình) ► TZ.13a (tiếng về) ► TZ.13b (tiếng đi). TZ.10 chạy song song với TZ.7 được (Linux). TZ.8 gộp vào TZ.12, TZ.9 gộp vào TZ.13a.

| Mã | Việc | Chạy | Công |
| --- | --- | --- | --- |
| TZ.5 (sửa) | Thêm: câu 8 đọc tiêu điểm của chủ phòng; đo 9, 16, 25 luồng; câu 9 gửi hình thô (camera và chia sẻ, cỡ tối đa); câu 10 gửi tiếng thô (tần số mẫu, có qua khử vọng của Zoom không, trễ); câu 11 đồng chủ phòng có đủ quyền nhận luồng mà không hiện báo ghi không; câu 12 máy không chạy ứng dụng Zoom thì SDK có tự phát tiếng ra loa không và tắt được không | Mac | 3 ngày |
| TZ.6, TZ.7 (sửa) | `ZoomFeedHub` giữ khung theo mã người; kế hoạch đăng ký nhận danh sách ô kèm cỡ; người dự là "Oneway Studio" đủ hình tiếng | Linux, Mac | thêm 1 ngày |
| **TZ.10 Lõi Sân khấu** | `CoreModel/Stage/`: `StageState`, `StageLayoutKind`, `StageLayout.solve` (ô đích theo số người tới 25, tỉ lệ vùng, chia trang), `StageTransition` (nội suy, lệch nhịp, chuyển hướng giữa chừng, hàm thuần của thời gian), `StagePreset` (tệp mới `stage-presets.json` trong thư viện, không đổi tệp cũ), nhớ thứ tự và người ẩn theo tên hiện; lõi chọn tiếng (`StageAudioPolicy`: ai được nghe theo bố cục). Test: 1 đến 49 người mọi bố cục không ô nào chồng hay ra ngoài; 1.000 chuỗi thao tác ngẫu nhiên có hạt giống | Linux | 4 đến 5 ngày |
| **TZ.11 Bộ dựng Sân khấu** | `RenderEngine/StageRenderer`: dựng ngoài màn, khung bo góc, viền người nói, nhãn tên, hoà tan khi đổi luồng nét, nguồn `zoom-stage`. Test ảnh chuẩn với nguồn khung giả; đo 30 phút với 25 khung | Mac | 5 đến 6 ngày |
| **TZ.12 Bảng Sân khấu** | PR 1 mẫu `design/` (Fable): bảng điều khiển trong ô Zoom của T1.20 và cửa sổ riêng phóng lớn (lưới người có hình sống, hàng chọn bố cục, tiêu điểm một chạm, kéo đổi thứ tự, ẩn hiện, khoá, Bố cục đã lưu, trạng thái nối, dải âm thanh: nguồn tiếng, mức, tắt tiếng gửi); clip minh hoạ chuyển động cho Phuoc duyệt nhịp. PR 2, PR 3 code | Linux (mẫu), Mac | mẫu 2 đến 3 ngày, code 6 ngày |
| **TZ.14 Gửi hình lên Zoom qua SDK** | Mục 3.4b; đèn "Đang gửi hình"; mất cầu nối thì tự nối và gửi lại | Mac | 3 ngày |
| **TZ.13a Tiếng về** | Lõi âm thanh tối thiểu (`AudioEngine`: thiết bị ra theo `uniqueID`, cặp kênh, bộ trộn, mờ chéo, trễ); tiếng từng người từ cầu nối; chọn nguồn tiếng; đưa vào phiên dịch | Mac, phần thuần Linux | 6 đến 7 ngày |
| **TZ.13b Tiếng đi** | Thu từ thiết bị và cặp kênh chọn được, đổi tần số mẫu, gửi qua cầu nối; đồng hồ mức, tắt tiếng gửi, trễ; thử vọng với hai máy thật theo bài trợ giúp | Mac | 4 ngày |

Tổng cả mảng (TZ.5 đến TZ.14): khoảng 45 đến 52 ngày công. Mốc dùng được: (1) sau TZ.12: lưới 25 ô và tiêu điểm có chuyển động, hình tiếng gửi đi vẫn qua ứng dụng Zoom; (2) sau TZ.14: bỏ camera ảo; (3) sau TZ.13b và một buổi chạy thử trọn: máy trình chiếu không cần ứng dụng Zoom.

Thao tác đếm được: đưa một người lên tiêu điểm 1 lần bấm vào khung người đó; về lưới 1 lần bấm; đổi bố cục 1 lần bấm; ẩn một người 1 lần bấm (chuột phải hoặc phím H khi đang chọn); đổi nguồn tiếng 1 lần bấm.

## 6. Thuật ngữ đề xuất (TZ.10 ghi vào `docs/thuat-ngu.md`)

| Khái niệm | Tên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Vùng do Hệ thống tự xếp các khung người | Sân khấu | `Stage`, nguồn `zoom-stage` | Gallery view, canvas |
| Ô chứa hình một người trên Sân khấu | Khung người | `StageTile` | Tile, ô |
| Bố cục chia đều mọi người | Lưới | `StageLayoutKind.grid` | Gallery |
| Người được phóng lớn | Tiêu điểm | `spotlight` | Spotlight, pin |
| Cách xếp đã lưu có tên | Bố cục sân khấu | `StagePreset` | Preset, layout |

## 7. Tự đánh giá

1. **Tham khảo:** Zoom (Lưới, Người nói, Tiêu điểm, kéo đổi thứ tự, ẩn người tắt camera), vMix Call và ZoomISO (mỗi người một nguồn), OBS (chuyển động "Move" giữa hai cảnh). Lấy: năm bố cục, tự theo người nói. Làm khác: khung có danh tính nên phóng từ đúng chỗ; khoá sân khấu khi đang lên LED; bố cục gắn vào mục chương trình.
2. **Chất lượng:** không sửa tệp nguy hiểm; chuyển động ngoài luồng chính; mẫu và clip chuyển động duyệt trước khi code giao diện. **Chưa đạt:** số người hiện cùng lúc chưa có số đo, mọi con số ở mục 4 là dự kiến cho tới khi TZ.5 chạy.
3. **Vượt trội:** lời bài hát, Kinh Thánh, phụ đề dịch nằm cùng khung với lưới người dự có chuyển động riêng, điều các phần mềm trình chiếu cho Hội Thánh chưa làm. Khuyết: chỉ với phòng của tài khoản mình.
4. **Ít thao tác:** mọi việc thường gặp 1 lần bấm (mục 5).
