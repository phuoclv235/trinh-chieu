# TZ.10 đến TZ.13 Sân khấu Zoom: Hệ thống tự dựng lưới, tiêu điểm và hiệu ứng cho người dự

**Lập kế hoạch:** Fable 5.2 · **Code:** Opus 5.5 · **Ngày:** 2026-12-09 · **Trạng thái:** kế hoạch mở rộng của `TZ.5-tach-luong-zoom-meeting-sdk.md`, chờ Phuoc xác nhận cách hiểu ở mục 1. Không task nào ở đây được code trước khi bản thử TZ.5 kết luận đi tiếp.

Lời Phuoc (2026-12-09): "dùng tách luồng bằng SDK, nhưng mà ý tôi là thực hiện tất cả các cái chức năng ở trên phần mềm Zoom, ví dụ như là màn hình gallery, spotlight, rồi sắp xếp các cách hiển thị của người ở trong cái meeting đó, rồi nguồn âm thanh, rồi animation cho khi mà spotlight người lên, hoặc là animation khi mà muốn tách bỏ hoặc là ẩn đi những cái khung hình để cho cái hiệu ứng chuyển cảnh sẽ mượt và điệu nghệ."

## 1. Cách hiểu và chỗ kế hoạch cũ chưa đủ

Tôi hiểu: thứ hội chúng thấy trên LED về người dự Zoom (lưới, tiêu điểm, thứ tự, ai hiện ai ẩn, tiếng của ai) do **Hệ thống tự dựng và điều khiển**, với chuyển động của riêng ta, không phải hình chụp giao diện Zoom. Ứng dụng Zoom vẫn chạy bên cạnh cho việc của một máy trạm họp: gửi hình và tiếng hội trường đi, trò chuyện, phòng chờ, quyền chủ phòng. (Nếu ý bạn là bỏ hẳn ứng dụng Zoom thì đó là phương án D ở mục 2.)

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
| D. Bỏ hẳn ứng dụng Zoom: Hệ thống là máy trạm Zoom duy nhất (gửi hình, tiếng, trò chuyện, phòng chờ, quyền chủ phòng) | Một phần mềm | Viết lại một ứng dụng họp; lỗi Zoom thành lỗi của ta giữa buổi nhóm; mất đường tiếng qua Wing đã ổn | Trên 40 ngày |

**Khuyến nghị: B**, dựng trên TZ.7 (Cầu nối Zoom). C giữ làm đường lùi và cho phòng của tài khoản khác. D không làm (đề xuất 30 giữ nguyên).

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
| Lưới | Mọi người đang hiện, ô đều nhau, tự chia hàng cột theo số người và tỉ lệ vùng; quá số ô tối đa thì chia trang, người đang nói tự được kéo vào trang đang hiện (tuỳ chọn) |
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

### 3.4 Nguồn âm thanh

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **1. (bước đầu) Tiếng vẫn do ứng dụng Zoom phát ra Wing như hôm nay** | Không rủi ro vọng; khử vọng của Zoom còn nguyên; không chờ bản thử | Không chọn được tiếng của riêng ai trong Hệ thống |
| **2. (bước sau, TZ.13) Cầu nối nhận tiếng thô từng người; Hệ thống trộn và phát ra thiết bị đã chọn (Wing qua USB)** | Chọn "Cả phòng", "Chỉ người ở tiêu điểm", "Chỉ những người đang hiện", tắt tiếng từng người phía hội trường, tiếng mờ dần cùng nhịp với hình; đưa thẳng vào phiên dịch | Phải tắt loa của ứng dụng Zoom, khử vọng dựa hẳn vào bus "Gửi Zoom" loại trừ kênh Zoom trên Wing (đã là thiết kế hiện tại); phụ thuộc câu 3 của bản thử TZ.5; cần bộ trộn nhỏ (kéo một lát lõi âm thanh giai đoạn 3 lên); người gọi bằng điện thoại không có tiếng riêng |

Khuyến nghị: làm 1 trước, 2 là TZ.13 sau khi phần hình chạy ổn một buổi nhóm thật. Tiếng là thứ hỏng thì cả hội trường nghe thấy, nên đi sau hình.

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
| Số luồng hình nhận cùng lúc và cỡ từng luồng | **Tài liệu Zoom không ghi con số**; câu 2 của bản thử TZ.5 đo. Kỳ vọng thận trọng của tôi (chưa có số đo): vài luồng 720p cộng hơn chục luồng nhỏ | Lưới mặc định tối đa 9 ô, nới lên 16 hoặc 25 theo số đo; ô nhỏ nhận 180p hoặc 360p, tiêu điểm 720p |
| 1080p | Tuỳ gói và thiết lập tài khoản Zoom (bản thử xác nhận) | Tiêu điểm 720p phóng lên 4K vẫn dùng được cho hình người; ghi rõ trong bài trợ giúp |
| Quyền lấy hình thô theo gói Zoom | Nguồn mâu thuẫn, câu 1 của TZ.5 | Cổng TZ.5 |
| Chỉ phòng của tài khoản đã đăng ký ứng dụng; mọi người thấy báo đang ghi | Đã kiểm (kế hoạch TZ.5 mục 4) | Phòng của nơi khác dùng phương án C |
| Gói miễn phí: cuộc họp 40 phút | Của Zoom, không liên quan SDK | Nêu để bạn biết |
| Tiêu điểm, ghim của chính Zoom | SDK có thể đọc được trạng thái tiêu điểm của chủ phòng hay không: chưa kiểm | Thêm câu 8 vào TZ.5. Đọc được thì có tuỳ chọn "Theo tiêu điểm của chủ phòng" |
| Ảnh đại diện của người tắt camera | Không có trong luồng hình thô | Thẻ tên của ta |
| Tải máy: mỗi luồng là một lần giải mã trong cầu nối | Chưa đo | TZ.5 đo 9 và 16 luồng cùng ứng dụng Zoom trên MacBook; Mac mini M4 đo lại; vượt tiêu chí hai mức thì hạ số ô mặc định |

## 5. Task

Thứ tự: TZ.5 (cổng) ► TZ.6 ► TZ.7 ► TZ.10 ► TZ.11 ► TZ.12 ► TZ.13. TZ.8 của kế hoạch cũ (chọn nguồn một chạm trong ô Zoom) gộp vào TZ.12 để chỉ làm mẫu và duyệt một lần. TZ.9 gộp vào TZ.13.

| Mã | Việc | Chạy | Công |
| --- | --- | --- | --- |
| TZ.5 (sửa) | Thêm câu 8 (đọc tiêu điểm của chủ phòng) và đo 9, 16 luồng | Mac | 2 ngày (không đổi) |
| TZ.6, TZ.7 (sửa) | `ZoomFeedHub` giữ khung theo mã người (không chỉ 6 khe); `ZoomSubscriptionPlanner` nhận danh sách ô kèm cỡ | Linux, Mac | thêm 1 ngày |
| **TZ.10 Lõi Sân khấu** | `CoreModel/Stage/`: `StageState`, `StageLayoutKind`, `StageLayout.solve` (ô đích theo số người, tỉ lệ vùng, chia trang), `StageTransition` (nội suy, lệch nhịp, chuyển hướng giữa chừng, hàm thuần của thời gian), `StagePreset` (lưu trong thư viện, tệp mới `stage-presets.json`, không đổi tệp cũ), nhớ thứ tự và người ẩn theo tên hiện. Test: 1 đến 49 người mọi bố cục không ô nào chồng hay ra ngoài; 1.000 chuỗi thao tác ngẫu nhiên có hạt giống; ảnh chụp bố cục dạng JSON | Linux | 4 ngày |
| **TZ.11 Bộ dựng Sân khấu** | `RenderEngine/StageRenderer`: dựng ngoài màn, khung bo góc, viền người nói, nhãn tên (dùng bộ dựng chữ sẵn có, lưu đệm), hoà tan khi đổi luồng nét, nguồn `zoom-stage`. Test ảnh chuẩn với nguồn khung giả; đo 30 phút 9 khung | Mac | 5 ngày |
| **TZ.12 Bảng Sân khấu** | PR 1 mẫu `design/` (Fable): bảng điều khiển trong ô Zoom của T1.20 và cửa sổ riêng phóng lớn, gồm lưới người có hình sống, hàng chọn bố cục, tiêu điểm một chạm, kéo đổi thứ tự, ẩn hiện, khoá, Bố cục đã lưu, trạng thái nối; clip minh hoạ chuyển động cho bạn duyệt nhịp. PR 2, PR 3 code | Linux (mẫu), Mac | mẫu 2 ngày, code 5 đến 6 ngày |
| **TZ.13 Nguồn âm thanh** | Tiếng thô từng người, bộ trộn nhỏ, chọn nguồn tiếng, mờ dần cùng hình, đưa vào phiên dịch (thay TZ.9) | Mac | 4 đến 5 ngày, chỉ khi câu 3 của TZ.5 đạt |

Tổng cả mảng (TZ.5 đến TZ.13): khoảng 33 đến 38 ngày công, trong đó Sân khấu thêm 17 đến 20 ngày so với kế hoạch đã duyệt. Mốc dùng được đầu tiên (lưới và tiêu điểm có chuyển động, tiếng qua Zoom như cũ): sau TZ.12.

Thao tác đếm được: đưa một người lên tiêu điểm 1 lần bấm vào khung người đó; về lưới 1 lần bấm; đổi bố cục 1 lần bấm; ẩn một người 1 lần bấm (chuột phải hoặc phím H khi đang chọn).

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
