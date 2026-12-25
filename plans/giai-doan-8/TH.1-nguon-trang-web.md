# TH.1 Nguồn trang web (lớp web của giai đoạn 8)

Fable 5.2 lập, 24/12/2026, thread "Làm tiếp các tính năng nâng cao". Đây là mục đầu của gói A ở `plans/CHECKLIST.md` mục 4.11. Phuoc chọn gói A 24/12 20:03 giờ VN. **Phuoc "Triển khai" 24/12 20:13 giờ VN: duyệt, mẫu A cửa sổ rời (cách hiểu của coordinator khi hai thẻ duyệt đang mở).** Code theo mục 10.

Kết luận: thêm một loại Nguồn vào mới, **Nguồn trang web**, là một trang web chạy ngay trong Hệ thống (`WKWebView` của macOS, không thêm thư viện ngoài). Trang đi cùng đường với camera và Nguồn bắt hình (`InputFrameHub`), nên lên được Nền, Lớp phủ, lớp Zoom, vùng của Cảnh đầu ra, hình gửi Zoom, bản ghi hình và máy con mà không phải viết lại phần dựng hình. Người điều khiển bấm vào trang ở một cửa sổ riêng trên màn điều khiển; LED hiện đúng trang đó, không có con trỏ.

## 1. Bối cảnh và mục tiêu

- Kế hoạch gốc, giai đoạn 8: "lớp web". Đối chiếu 16/12 xếp N15, mức thấp tới vừa. Tới 24/12 chưa có dòng mã nào (CHECKLIST mục 3).
- Nhu cầu thật đã có: Phuoc 23/12 08:14 giờ VN "Capture màn Kahoot không lên, chỉ màn đen", "Chỉ nội dung bị đen". Thread TZ.19 nghi trình duyệt ngừng vẽ khi cửa sổ bị che. Lỗi WebKit 331092 (đang mở, 2026) mô tả đúng hiện tượng: khi cửa sổ bị che hoặc ở Space khác, WebKit coi trang là ẩn và phần hình trong bản chụp ScreenCaptureKit thành trống; Chromium có lỗi tương tự. Nghĩa là **chụp cửa sổ trình duyệt ngoài không bao giờ chắc**, vì người điều khiển luôn để cửa sổ Hệ thống đè lên trên.
- Trang web chạy trong Hệ thống thì Hệ thống giữ được trang luôn vẽ, không phụ thuộc cửa sổ nào đang nằm trên.
- Dùng ở buổi nhóm: Kahoot, Mentimeter, Slido; bảng điểm, đồng hồ đếm ngược dạng web; trang thông báo của Hội Thánh; trang phụ đề và trang hội chúng của chính Hệ thống (TP.7, TI.1) đưa lên LED; bản đồ, biểu mẫu.

Ứng dụng tham khảo: OBS (Browser Source: cỡ khung, CSS riêng, tắt nguồn khi không hiện, tải lại khi lên hình), vMix (Web Browser input), ProPresenter (nguồn web). Lấy của OBS bốn tuỳ chọn đó; không chép giao diện.

Tiêu chí (đo trên Mac mini M4, cùng tải Zoom như TR.7):

| Tiêu chí | Ngưỡng |
| --- | --- |
| Trang đang lên LED, cửa sổ điều khiển trang bị che hoàn toàn hoặc thu nhỏ | Hình trên LED vẫn chạy, không đen, tối thiểu 25 khung mỗi giây với trang có chuyển động |
| Trang tĩnh đang lên LED 4K 60 | LED không rớt thêm khung so với một ảnh tĩnh cùng cỡ (đo 10 phút) |
| Trang không tải được, mất mạng, hết hạn 15 giây | LED giữ khung cuối (hoặc trống nếu chưa có khung), một cảnh báo nhẹ, phần còn lại chạy bình thường |
| Tiến trình WebKit của trang bị sập hoặc bị buộc thoát | Hệ thống không sập, LED giữ khung cuối, trang tự tải lại trong 10 giây |
| Không dùng Nguồn trang web nào | CPU, GPU, bộ nhớ thêm bằng 0 (không tạo `WKWebView`) |
| Trang có tiếng đang lên màn | Người dự Zoom nghe được trong 1 giây, không vang đôi; hội trường nghe qua cùng fader với tiếng clip |
| Một trang 1080p đang lên | Bộ nhớ thêm dưới 400 MB, CPU thêm dưới 8% một lõi với trang tĩnh (ước lượng, chốt ở PR 0) |

## 2. Khảo sát: tự làm hay dùng mã có sẵn

| Lựa chọn | Giấy phép, độ lớn | Hợp với dự án | Kết luận |
| --- | --- | --- | --- |
| **`WKWebView` của macOS** | Có sẵn trong hệ điều hành, 0 MB | Đã dùng ở `SheetExportWindow`; trang chạy ở tiến trình riêng nên trang sập không kéo Hệ thống sập (đúng quy tắc độ bền) | **Chọn** |
| Chromium Embedded Framework (cách OBS làm, `obsproject/obs-browser`) | BSD, nhưng gói thêm khoảng 300 MB, phải ký và notarize cả bộ, tự cập nhật bản vá bảo mật | Có chế độ dựng ngoài màn chính thức, chất lượng cao nhất | Loại: quá nặng cho Mac mini M4 base, thêm thư viện ngoài, gánh vá bảo mật |
| Electron Capture (`steveseguin/electroncapture`) và các app trình duyệt rời | MIT | Là app riêng, vẫn phải chụp cửa sổ, quay lại lỗi bị che | Loại |
| Giữ cách chụp cửa sổ trình duyệt ngoài, thêm cảnh báo khung đen | Không thêm gì | Không sửa được nguyên nhân | Chỉ làm phần cảnh báo (mục 9) |

Không có gói mã nguồn mở nào bọc `WKWebView` thành nguồn khung Metal ở mức dùng được; phần này tự viết, khoảng 400 dòng.

## 3. Cách lấy khung hình từ trang (điểm rủi ro chính)

`WKWebView` không có chế độ dựng ngoài màn công khai. Ba cách, phải đo ở PR 0 trước khi chốt:

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| **A. Trang nằm trong cửa sổ của Hệ thống, chụp cửa sổ đó bằng `ScreenCaptureSource` đã có** (khuyến nghị) | Dùng lại nguyên đường TZ.4 (khung `IOSurface`, không chép qua CPU, 30 hay 60 khung); video và canvas trong trang lên đủ | Khi cửa sổ bị che, WebKit coi trang là ẩn. Phải tắt phát hiện che của `WKWebView` bằng một lệnh nội bộ của WebKit (`_setWindowOcclusionDetectionEnabled:`), gọi có kiểm tra tồn tại; lệnh nội bộ có thể đổi theo bản macOS |
| B. Gọi `takeSnapshot` theo nhịp | Chỉ dùng lệnh công khai | Mỗi khung đi qua CPU (báo cáo trên diễn đàn Apple: khoảng 37 khung mỗi giây ở 1280 × 960 sau khi tối ưu); video trong trang có thể không lên; tốn CPU khi Zoom đang họp |
| C. Cửa sổ trang luôn nằm trên một vùng không bị che | Không dùng lệnh nội bộ | Chiếm chỗ màn điều khiển, người dùng vẫn che được |

Hướng chọn: **A là đường chính, B là đường lùi tự động** khi lệnh nội bộ không còn (trang tĩnh vẫn lên đúng, trang động chậm hơn, kèm một dòng cảnh báo nhẹ "Trang web đang chạy ở chế độ chậm"). Ứng dụng phát hành ngoài App Store nên dùng lệnh nội bộ không vi phạm quy định cửa hàng; rủi ro là bản macOS mới đổi lệnh, đã có B đỡ.

PR 0 (bản thử, chỉ chạy trên Mac Studio, không vào app) phải trả lời:

1. Cách A: cửa sổ bị che, thu nhỏ, ở Space khác, màn điều khiển khoá thì khung có chạy tiếp không, bao nhiêu khung mỗi giây, với ba trang mẫu (chữ tĩnh, canvas động, video HTML5).
2. Cách B: số khung mỗi giây và CPU ở 1280 × 720 và 1920 × 1080.
3. Nền trong suốt (`drawsBackground` tắt) có giữ được alpha qua đường chụp không.
4. Tiếng của trang đi ra thiết bị nào (mặc định của macOS hay chọn được), có tắt tiếng được bằng lệnh công khai không, và với WING là thiết bị mặc định thì tiếng có về kênh 25 RETURN rồi lên Zoom không. **Đường B:** thu được tiếng của riêng trang (tiến trình WebKit) bằng process tap hoặc ScreenCaptureKit không, tắt được đường ra gốc không, độ trễ bao nhiêu, phát lại qua đường tiếng clip có vang đôi không.
5. Bộ nhớ, CPU của tiến trình WebKit với một và hai trang.

Kết quả ghi vào mục 13 của tệp này. Nếu cả A lẫn B không đạt tiêu chí hàng đầu của mục 1 thì dừng, báo Phuoc, không code tiếp.

## 4. Mô hình (lõi, Linux)

- `InputSource.Kind` thêm `case webPage(WebPageRef)`; mã nguồn bắt đầu bằng `web-`. Không đụng tệp nguy hiểm: `InputSource` lưu trong cài đặt ứng dụng, không nằm trong định dạng tệp thư viện.
- `WebPageRef` (`Sendable, Hashable, Codable`, đọc khoan dung: thiếu trường thì lấy mặc định):

| Trường | Mặc định | Ghi chú |
| --- | --- | --- |
| `url` | bắt buộc | Qua `WebPagePolicy` (mục 6) |
| `viewport` | 1920 × 1080 | Chọn sẵn: 1280 × 720, 1920 × 1080, 1080 × 1920, hoặc nhập; giới hạn 320 đến 3840 mỗi cạnh |
| `pageZoom` | 1,0 | 0,5 đến 3,0; chữ trang to lên cho LED |
| `transparentBackground` | tắt | Chỉ hiện ở giao diện nếu PR 0 câu 3 đạt |
| `customCSS` | rỗng | Tối đa 4.096 ký tự; để ẩn thanh, nút của trang |
| `muted` | tắt | Xem mục 7 |
| `keepAlive` | tắt | Bật thì trang chạy sẵn cả khi chưa lên màn (mục 5) |
| `reloadOnAir` | tắt | Tải lại mỗi lần lên màn (bảng điểm cần số mới) |

- **Đọc bản cũ và bản mới:** bản Hệ thống cũ gặp loại `webPage` phải bỏ qua riêng nguồn đó chứ không mất cả danh sách. PR 1 kiểm cách `InputSourceList` đọc từng phần tử; nếu đang đọc cả mảng một lượt thì sửa thành đọc khoan dung từng phần tử, có test. Bản cũ đã phát hành không sửa được, nên ghi chú phát hành nêu rõ: quay về bản trước 0.9.x thì các Nguồn trang web không hiện.
- `InputDemand`: ngân sách riêng `defaultWebPageLimit = 2` trang chạy cùng lúc (giả định, mục 11). Quá ngân sách thì nguồn mới không chạy và báo như camera.
- `SceneResolver.InputGate`: Nguồn trang web theo cùng luật với Nguồn bắt hình (lên hình gửi Zoom khi "Gửi cả nguồn vào lên Zoom" bật hoặc khi nằm trong vùng camera của Cảnh). `carriesMeeting` luôn sai với trang web, trừ khi địa chỉ thuộc `zoom.us` (chặn hình họp quay vòng).
- Máy con: không thêm gì, đi theo đường chuyển tiếp nguồn vào TM.9 như Nguồn bắt hình.
- `SourceAdjust`, vùng cắt, `frameRate` (15, 30, 60) dùng lại nguyên.

## 5. Vòng đời và độ bền (theo `plans/do-ben/README.md` mục 5)

- Không tạo `WKWebView` nào khi không có Nguồn trang web đang cần. Trang được tạo khi nguồn lên một đầu ra, lên Xem thử, mở cửa sổ điều khiển trang, hoặc có `keepAlive`.
- Nguồn rời mọi đầu ra quá 5 phút và không `keepAlive`: giữ một ảnh cuối làm hình thu nhỏ, giải phóng trang. Lên lại thì tải lại; trong lúc tải hiện ảnh cuối.
- Tải trang chạy ở nền, hạn 15 giây. Quá hạn, mất mạng, lỗi chứng chỉ: giữ khung cuối, một cảnh báo nhẹ ở `WarningCenter` (mã `input`), nút "Tải lại" ở thẻ nguồn. Không hộp thoại chặn.
- Tiến trình nội dung của WebKit sập (`webViewWebContentProcessDidTerminate`): giữ khung cuối, tải lại theo nhịp 1, 2, 5, 10 giây, tối đa 5 lần rồi dừng và báo.
- Hộp thoại của trang (`alert`, `confirm`, `prompt`, hỏi trước khi rời trang): không bao giờ mở hộp chặn trên luồng chính; `alert` hiện thành dòng trong cửa sổ điều khiển trang, `confirm` trả "Huỷ" nếu cửa sổ đó đang đóng.
- Trang ngốn bộ nhớ: theo dõi bộ nhớ tiến trình nội dung mỗi 10 giây (cách đo chốt ở PR 0 câu 5); vượt 1,5 GB thì cảnh báo, không tự tắt khi đang lên màn.
- Không `try!`, `fatalError`, ép mở. Test với: địa chỉ sai, trang trả 404, 500, chuyển hướng vòng, trang không bao giờ tải xong, tệp HTML hỏng, tiến trình nội dung bị giết.

## 6. Bảo mật

Trang web là mã lạ chạy trong máy trình chiếu, nên khoá chặt:

- `WebPagePolicy` (lõi, có test): chỉ nhận `https`. `http` chỉ cho địa chỉ máy này và mạng nội bộ (`localhost`, `127.0.0.0/8`, `10/8`, `172.16/12`, `192.168/16`, `.local`), để dùng trang của chính Hệ thống và thiết bị trong hội trường. Cấm `file`, `data`, `javascript`, `blob` ở thanh địa chỉ và ở liên kết.
- Không có cầu JavaScript nào từ trang về Hệ thống (không `WKScriptMessageHandler` ở thế giới của trang). Trang không gọi được lệnh trình chiếu.
- Kho dữ liệu riêng `WKWebsiteDataStore(forIdentifier:)` chỉ cho Nguồn trang web, tách khỏi cửa sổ Hướng dẫn và Xuất tờ lời. Giữ đăng nhập giữa các lần mở (Kahoot của người dẫn). Cài đặt có nút "Xoá dữ liệu trang web".
- Từ chối mọi yêu cầu camera, micro, vị trí, thông báo, tải tệp xuống, mở cửa sổ mới (liên kết mở cửa sổ mới thì mở ngay trong trang).
- Cookie, mật khẩu của trang **không** đi vào Xuất cấu hình (`.tccfg`), gói mang đi, nhật ký. Nhật ký chỉ ghi tên máy chủ của địa chỉ, không ghi phần sau dấu `?`.
- Repo công khai: test chỉ dùng HTML viết sẵn trong test, không địa chỉ thật của Hội Thánh.
- **Lộ mật khẩu lên LED:** người điều khiển gõ mật khẩu trong cửa sổ điều khiển trang thì LED thấy theo. Cách chặn: nút **Giữ hình** (`⌘.` trong cửa sổ đó) đóng băng khung đang lên màn trong lúc thao tác; và mặc định, trang chưa lên màn thì không ai thấy. Thẻ nguồn và cửa sổ hiện rõ viền đỏ "Đang lên màn LED" khi trang đang lên.

## 7. Tiếng của trang, và đường lên Zoom

**Hình lên Zoom:** có, theo mục 4 (`InputGate`): Nguồn trang web lên hình gửi Zoom khi nút "Nguồn vào LED" (Gửi cả nguồn vào lên Zoom, TZ.19) bật, hoặc khi nằm trong vùng camera của Cảnh gửi Zoom. Không cần làm gì thêm.

**Tiếng lên Zoom: bắt buộc** (Phuoc 24/12 20:12 giờ VN: "Cho zoom nghe luôn"). Người dự Zoom phải nghe được tiếng của trang mà người điều khiển không phải chỉnh gì thêm. Tiếng gửi Zoom của Hệ thống đi qua Wing: mọi thứ vào kênh 25 "RETURN" đều vào bus B2 "ZOOM DI" (`docs/huong-dan-lap-dat.md`), và tiếng clip tới kênh 25 theo ô "Âm thanh media › Thiết bị ra" và cặp kênh đã chọn. Vậy yêu cầu quy về: **tiếng trang phải đi cùng đường với tiếng clip.**

| Cách | Ưu | Khuyết |
| --- | --- | --- |
| **B. Hệ thống tự thu tiếng của trang rồi phát lại qua đường tiếng clip** (khuyến nghị, đường chính) | Luôn đúng thiết bị và cặp kênh của tiếng clip, kể cả khi dùng kênh 3–4; hội trường, Zoom, bản ghi hình đều có; có thanh âm lượng và đồng hồ mức riêng; theo được Trễ tiếng | Phải thu tiếng của tiến trình WebKit (Core Audio process tap của macOS 14.2 trở lên, hoặc thu tiếng theo ứng dụng của ScreenCaptureKit) và tắt đường ra gốc để khỏi vang đôi; chưa chắc làm được, phải đo ở PR 0 |
| A. Để tiếng trang ra thiết bị mặc định của macOS, yêu cầu máy chiếu đặt WING làm mặc định | Không thêm mã âm thanh | `WKWebView` không có lệnh công khai chọn thiết bị ra; sai khi loa mặc định không phải WING, hoặc khi tiếng clip đã chuyển sang kênh 3–4 (kênh 25 đổi nguồn USB 3/4, tiếng trang ở USB 1/2 không còn kênh nhận); không vào bản ghi |

Chọn **B là đường chính, A là đường lùi** nếu PR 0 cho thấy B không làm được. Dù đường nào:

- Tiêu chí nghiệm thu thêm: mở một trang có tiếng, người dự Zoom ở máy khác nghe được trong 1 giây, không vang đôi, không vọng lại (tiếng Zoom về không quay vào trang).
- Kiểm tra trước buổi nhóm: có Nguồn trang web bật tiếng mà tiếng trang không tới được đường tiếng clip (đường B hỏng, hoặc đường A mà thiết bị mặc định của macOS khác thiết bị ra của Âm thanh media) thì báo rõ "Người dự Zoom sẽ không nghe tiếng trang web".
- Nút tắt tiếng theo từng nguồn; gỡ trang khỏi mọi đầu ra thì tiếng mờ tắt trong 0,3 giây (trừ khi "Luôn chạy sẵn" và người dùng bật "Giữ tiếng khi rời màn", mặc định tắt).
- Độ bền: bộ thu tiếng hỏng thì chỉ mất tiếng trang kèm một cảnh báo nhẹ; hình trang, tiếng clip, tiếng Zoom không bị đụng. Wing rút ra cắm lại thì tiếng trang tự chạy tiếp như tiếng clip.

## 8. Giao diện (cần mẫu `design/web-source.html`, Phuoc duyệt trước khi code)

Mẫu phải có, cỡ 1280, 1512, 1920, giao diện tối:

1. Ngăn Nguồn vào của khung Media: thẻ "Thêm trang web" cạnh "Thêm camera"; thẻ Nguồn trang web (hình thu nhỏ, tên, tên máy chủ, chấm trạng thái: đang tải, đang chạy, lỗi, chế độ chậm).
2. Hộp "Trang web": ô địa chỉ (kiểm tra ngay theo `WebPagePolicy`, lời báo không trách người dùng), tên, cỡ khung, thu phóng, tiếng, "Luôn chạy sẵn", "Tải lại mỗi lần lên màn", mục mở rộng CSS riêng.
3. **Cửa sổ điều khiển trang**: thanh trên có lùi, tới, tải lại, ô địa chỉ, thu phóng, tắt tiếng, Giữ hình; thân là chính trang đó; viền và nhãn "Đang lên màn LED".
4. Trạng thái lỗi: không tải được, mất mạng, trang sập đang tải lại, quá ngân sách hai trang.
5. Menu chuột phải thẻ: như thẻ Nguồn vào hiện có (Lên lớp Zoom, Lên Nền, Lên Lớp phủ, Ghim vào Bảng bấm nhanh) thêm "Mở cửa sổ điều khiển trang", "Tải lại".

Hai phương án cho chỗ đặt cửa sổ điều khiển trang sẽ đặt cạnh nhau trong mẫu: (a) cửa sổ rời (khuyến nghị: không chiếm chỗ lưới trang, kéo sang màn khác được); (b) khung gắn trong ngăn kéo đáy vùng giữa như Bảng Zoom (luôn trong tầm mắt, nhưng nhỏ và che Trang chiếu).

Chữ giao diện có cả bản tiếng Anh theo TQ.1 (`scripts/ngon-ngu.py`).

## 9. Việc đi kèm nên làm cùng

- **Cảnh báo khung đen cho Nguồn bắt hình** (ý đã ghi ở TZ.19): nguồn chụp cửa sổ cho khung đen hoàn toàn quá 3 giây thì hiện cảnh báo nhẹ kèm gợi ý "Thêm trang này làm Nguồn trang web". Lõi đo độ sáng khung làm ở PR 1.
- Kiểm tra trước buổi nhóm (TD.8): chương trình có dùng Nguồn trang web thì kiểm tải được địa chỉ, hạn 5 giây, báo "cần mạng".
- Lệnh ⌘K: "Thêm trang web…", "Tải lại trang web: tên", "Mở cửa sổ điều khiển trang: tên".
- Hành động của mục, của trang (TD.4, TD.9): dùng lại hành động đưa Nguồn vào lên lớp đã có; không thêm loại hành động mới.

## 10. Chia PR

| PR | Nội dung | Nơi chạy | Ước lượng |
| --- | --- | --- | --- |
| PR 0 | Bản thử đo năm câu ở mục 3, công cụ dòng lệnh nhỏ, kết quả vào mục 13 | Mac Studio | 0,5 ngày |
| PR 1 | Lõi: `WebPageRef`, `WebPagePolicy`, loại `webPage`, đọc khoan dung, ngân sách, `InputGate`, đo khung đen; thuật ngữ; test | Linux | 1 ngày |
| PR 2 | Mẫu `design/web-source.html` và artifact cho Phuoc duyệt | Linux | 0,5 ngày |
| PR 3 | `WebPageSourceController`, `WebPageSource` (đường A, lùi B), cửa sổ điều khiển trang, thẻ và hộp theo mẫu, độ bền mục 5, bảo mật mục 6 | Mac | 3 ngày |
| PR 3b | Tiếng của trang đi cùng đường tiếng clip (mục 7 đường B, hoặc đường lùi A kèm phép kiểm), thử với người dự Zoom thật | Mac | 1,5 ngày |
| PR 4 | Mục 9: cảnh báo khung đen, kiểm tra trước buổi nhóm, ⌘K; bài Hướng dẫn | Mac | 1 ngày |

PR 0, PR 1, PR 2 chạy song song được. PR 3 chờ PR 0 đạt, PR 1 merge và mẫu được duyệt. Ước lượng là phỏng đoán theo các task cùng cỡ (TZ.4 PR 2b, TX.1), không phải số đo.

Xung đột cần tránh: thread giao diện Anh Việt (TQ.1) đang sửa chữ giao diện; thread chụp cửa sổ lên Zoom (TZ.19) đụng `InputGate`. PR 1 rebase sau khi hai thread đó merge phần đang mở.

## 11. Giả định (tự quyết, đổi được)

1. Tối đa 2 trang chạy cùng lúc.
2. Cỡ khung mặc định 1920 × 1080 dù LED 4K: chữ trang web to hơn, nhẹ máy hơn; đổi được từng nguồn.
3. Tự giải phóng sau 5 phút rời màn.
4. Một kho dữ liệu chung cho mọi Nguồn trang web (đăng nhập một lần dùng cho mọi trang cùng máy chủ).
5. Không có chặn quảng cáo, không có danh sách trang được phép: người điều khiển tự chịu trách nhiệm trang mình đưa lên.
6. Không hỗ trợ video có khoá bản quyền (Netflix và tương tự): WebKit tự chặn khi chụp, không tìm cách vượt.

## 12. Cần Phuoc chốt

1. Gói A: Phuoc đã chọn 24/12 20:03 giờ VN.
2. Duyệt đặc tả này, nhất là việc dùng một lệnh nội bộ của WebKit ở đường A (mục 3) có đường lùi B.
3. Duyệt mẫu `design/web-source.html` (artifact https://claude.ai/artifact/KW1bJfvdCZyts6TKzQzizN, dựng 24/12, đã kiểm ở 1280, 1512, 1920 không tràn) và chọn A cửa sổ rời hay B khung gắn (mục 8).
4. Tiếng trang web lên Zoom: Phuoc đã chốt 24/12 "Cho zoom nghe luôn" (mục 7, đường B). Với đường B tiếng trang cũng vào bản ghi hình.

## 13. Kết quả bản thử PR 0

Lượt 2, 24/12/2026, Mac Studio, `Tools/web-probe` ở 8250ce2, đủ quyền Ghi màn hình và Thu tiếng, máy thức, trang mẫu tự vẽ 61 khung/giây. Ghi theo dạng khung chụp / khung khác nhau / khung trang tự vẽ, mỗi giây. Khung trống 0 ở mọi ô. (Lượt 1 trước đó thiếu quyền và màn ngủ nên bỏ.)

**Câu 1, cách A (ScreenCaptureKit chụp cửa sổ của Hệ thống):**

| Trang, phát hiện che | Hiện rõ | Che kín | Thu nhỏ | Đẩy ra ngoài màn | Ẩn |
| --- | --- | --- | --- | --- | --- |
| Chữ tĩnh, bật | 16/1/0 | 43/0/0 | 0/0/0 | 14/0/0 | 0/0/0 |
| Chữ tĩnh, tắt | 35/0/0 | 34/0/0 | 0/0/0 | 32/0/0 | 0/0/0 |
| Canvas, bật | 59/8/61 | 0/0/0 | 0/0/0 | 61/28/63 | 0/0/0 |
| Canvas, tắt | 61/61/64 | 0/0/64 | 0/0/0 | 60/60/63 | 0/0/0 |
| Video, bật | 57/8/60 | 0/0/0 | 0/0/0 | 61/28/64 | 0/0/0 |
| Video, tắt | 59/57/62 | 0/0/63 | 0/0/0 | 58/56/60 | 0/0/0 |

Đọc: tắt phát hiện che (`_setWindowOcclusionDetectionEnabled:`) thì trang **vẫn tự vẽ khi bị che kín** (64 khung), nhưng ScreenCaptureKit **không trả khung nào** cho cửa sổ bị che kín hay thu nhỏ. Cửa sổ đẩy ra ngoài vùng màn hình thì chụp đủ khoảng 60 khung.

**Câu 2, cách B (`takeSnapshot` theo nhịp), phát hiện che bật:**

| Cỡ | Hiện rõ | Che kín | Thu nhỏ |
| --- | --- | --- | --- |
| 1280 × 720 | 248 ảnh, 39,4 khác nhau, trang 60; CPU bản thử 17%, WebContent 4% | 102,6 / 0,2 / 0; 16%, 2% | 102,1 / 0,2 / 0; 16%, 2% |
| 1920 × 1080 | 111 / 52,4 / 60; 14%, 3% | 45,2 / 0,2 / 0; 12%, 1% | 45,1 / 0,2 / 0; 12%, 1% |

Đọc: khi bị che, `takeSnapshot` vẫn trả ảnh nhưng trang ngừng vẽ (phát hiện che đang bật), nên ảnh đứng yên. **Chưa đo** tổ hợp "tắt phát hiện che + `takeSnapshot`" khi bị che. Lỗi 0.

**Câu 3, nền trong suốt:** alpha ở góc 255 ở cả A và B. Nền trong suốt **không giữ được**: ẩn tuỳ chọn `transparentBackground` trên giao diện, đường thay là Khoá màu (TV.7).

**Câu 4, tiếng:** trang phát ra thiết bị mặc định (Mac Studio Speakers), do tiến trình `com.apple.WebKit.GPU` phát (khác tiến trình WebContent). Core Audio process tap thu được đúng mức (đỉnh 0,37), trễ từ lệnh phát tới mẫu có tiếng 304 ms (đạt ngưỡng 1 giây). ScreenCaptureKit thu tiếng theo cửa sổ (103 gói) và theo ứng dụng (105 gói) đều 0 gói có tiếng: **không dùng được**. `pauseAllMediaPlayback` không dừng tiếng; `_setPageMuted:` có. Còn phải nghe tay: `mutedWhenTapped` có tắt đường ra gốc không, và thử với WING.

**Câu 5, tải máy:** một trang canvas: bản thử 4%, 30 MB; WebContent 6%, 43 MB. Hai trang: WebContent 6% 43 MB và 5% 45 MB. Trang tĩnh 1080p: 0%, WebContent 20–35 MB. Đạt ngưỡng 400 MB và 8%.

**Kết luận đối chiếu mục 1:** tiêu chí hàng đầu ("cửa sổ điều khiển trang bị che hoàn toàn hoặc thu nhỏ, LED vẫn chạy tối thiểu 25 khung") **không đạt** với A như đặc tả (0 khung khi che, thu nhỏ) và chưa chứng minh được với B. Đạt khi trang nằm ở cửa sổ đặt ngoài vùng màn hình (A, khoảng 60 khung). Theo mục 3 dừng code TH.1 PR 2, PR 3 tới khi Phuoc chọn hướng; các hướng nêu ở thẻ chọn ngày 24/12. Đường tiếng chốt: process tap (đường B mục 7).


### Lượt 3 (Mac Studio, 24/12 23:43–23:53 giờ VN, @bc72479)

- Câu 2 cách B (ảnh / khác nhau / trang tự vẽ mỗi giây): 720p che bật hiện rõ 246,5/39,4/60; che kín 103,1/0,2/0; thu nhỏ 101,9/0,2/0. 720p che tắt: che kín 247,4/30,6/60 (**tắt phát hiện che thì `takeSnapshot` vẫn ra hình mới khi bị che**); thu nhỏ 101,1/0,2/0. 1080p che bật hiện rõ 113,7/52,4/60; che kín 45,7/0,2/0. 1080p che tắt: che kín 114,7/39,4/60; thu nhỏ 46,2/0,2/0. CPU bản thử 12–17%, WebContent 1–4%.
- Câu 6 đỗ 600 giây (che tắt, trang video 1920×1080): chụp 57–61 khung/giây suốt 10 phút, trống 0, trang tự vẽ 60–64/giây; bản thử 4–5%, 29–30 MB; WebContent 7–8%, 49–62 MB, không tăng dần. Kéo vào màn: 59 khung/giây ngay 2 giây đầu; đỗ lại: 60.
- **Lượt 5 (25/12, Mac Studio, `--only park3`, cửa sổ đục):** chạm 40 / 8 / 4 / 2 / 1 điểm đều chụp 58–61 khung mỗi giây, trang vẽ 60–63; alpha 0 thì không chụp được khung nào. Chốt `WebPagePark.overlap` = 2 điểm. Số "khác nhau" chỉ ~21/giây ở mọi mức là do cách đếm của bản thử, không phải hình đứng: chữ ký khung lấy lưới 32 × 18 điểm cách nhau 40 điểm ảnh, ô vuông 120 điểm ảnh chạy 8 điểm ảnh mỗi khung chỉ đổi điểm lấy mẫu mỗi 5 khung (~12/giây), cộng chữ số "khung N" thỉnh thoảng trúng điểm lấy mẫu. ScreenCaptureKit không gửi khung khi nội dung không đổi, nên chụp ~60/giây đã cho thấy hình đổi ~60 lần mỗi giây.
- Hai điểm chưa rõ, đo ở lượt 4 (câu 7, `--only park2`): (1) khung **khác nhau** chỉ 22–24/giây khi đỗ (lượt 2 ngoài màn 56/giây); (2) macOS kéo cửa sổ đặt ở -20000 về {-1880, -906}, vẫn chạm góc màn chính khoảng 40 điểm, nên chưa biết đỗ **hẳn** ngoài mọi màn có còn hình không. Lượt 4 dùng cửa sổ không bị kéo về (`constrainFrameRect`) và đặt bên trái hợp các màn, so hai trang (video, canvas) ở ba chỗ. Trên máy chiếu ba màn, chỗ đỗ không được rơi vào màn LED hay màn nhắc.

### Lượt 4 (Mac Studio, 24/12, @818bfdc, một màn 1920×1080)

| Trang | Chỗ | Chụp | Khác nhau | Trang tự vẽ |
| --- | --- | --- | --- | --- |
| video | hiện rõ | 60,8 | 21,8 | 63,4 |
| video | đỗ chạm góc màn (-1880, -906) | 60,3 | 20,8 | 62,9 |
| video | đỗ hẳn ngoài mọi màn (-2320, 0) | 1,7 | 1,7 | 63,2 |
| canvas | hiện rõ | 60,7 | 21,7 | 63,1 |
| canvas | đỗ chạm góc màn | 61,1 | 21,9 | 63,7 |
| canvas | đỗ hẳn ngoài mọi màn | 1,8 | 1,8 | 63,8 |

- **Đỗ hẳn ngoài mọi màn không dùng được** (WindowServer gần như ngừng gửi khung). Phải để một góc nhỏ chạm **màn điều khiển** (không bao giờ LED, màn nhắc hay màn của hình gửi Zoom), và đặt lại chỗ đỗ khi đổi hay rút màn. Lượt 5 (câu 8, `--only park3`) tìm phần chạm nhỏ nhất ở góc dưới trái.
- "Khác nhau" 21–22/giây cả lúc hiện rõ: do cách đếm (băm một lưới điểm thưa, hộp đỏ và chữ nhỏ không phải lúc nào cũng trúng điểm lấy mẫu), không phải chụp lặp khung; lượt 2 cửa sổ 1280 nên lưới trúng nhiều hơn. Chỉ số dùng được là "chụp" và "trống".

## 14. Bản đồ mã và thuật ngữ (làm ở PR 1, PR 3)

- `docs/thuat-ngu.md`: "Nguồn trang web" (`InputSource` với `kind` `.webPage`, `WebPageRef`; tránh "Browser source", "lớp web"); "Cửa sổ điều khiển trang"; "Giữ hình".
- `docs/ban-do-ma.md`: dòng tra "Trang web lên LED bị đen, đứng, không tải, mất đăng nhập" trỏ `App/TrinhChieu/Inputs/WebPageSourceController.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Input/WebPagePolicy.swift`; mã nhật ký `input`.

## 15. Nguồn tham khảo

- Lỗi WebKit 331092, hình trong cửa sổ bị che thành trống khi chụp bằng ScreenCaptureKit: https://bugs.webkit.org/show_bug.cgi?id=331092
- Diễn đàn Apple, dựng `WKWebView` ngoài màn và tốc độ `takeSnapshot`: https://developer.apple.com/forums/thread/710015
- OBS Browser Source: https://github.com/obsproject/obs-browser
