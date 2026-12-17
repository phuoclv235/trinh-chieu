# Giai đoạn 3 (phần gọn): camera, cảnh "camera + lời" gửi Zoom, ghi hình, cặp kênh tiếng clip

Lập bằng Fable 5.2 ngày 2026-12-16 theo lời Phuoc: "ok, tiếp tục bổ sung các tính năng hay, cần thiết" và thứ tự K2, K3 của `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` (mục N1, N2, D13). Nhu cầu gốc Phuoc nêu 2026-12-03: "ghép camera FX30 + lời lên Zoom".

Tệp này là phần lập luận và thứ tự. Bốn đặc tả đi kèm:

| Task | Việc | Đặc tả |
| --- | --- | --- |
| TV.1 | Camera làm Nguồn vào (USB, card thu HDMI) | [TV.1](TV.1-camera-lam-nguon-vao.md) |
| TV.2 | Cảnh "camera + lời": vùng camera luôn bật, chữ dàn theo vùng, hai bố cục dựng sẵn cho hình gửi Zoom | [TV.2](TV.2-canh-camera-va-loi.md) |
| TG.1 | Ghi hình một đầu ra kèm tiếng | [TG.1](TG.1-ghi-hinh.md) |
| TK.1 | Chọn cặp kênh cho tiếng clip và nhạc trên thiết bị nhiều kênh (Wing) | [TK.1](TK.1-cap-kenh-tieng-clip.md) |
| TV.5 | Tách nền người, chồng lên trang chiếu (đặc tả code 2026-12-17) | [TV.5](TV.5-tach-nen-nguoi.md) |
| TZ.18 | Nhiều luồng hình gửi Zoom, "Cầu nối gửi" (đặc tả code 2026-12-17) | [TZ.18](TZ.18-nhieu-luong-gui-zoom.md) |

Tư vấn thiết bị (card thu, cáp 10 m, camera PTZ): [thiet-bi-camera.md](thiet-bi-camera.md). Bản kế hoạch khác cùng chủ đề của PR 292 ([camera-va-ghi-hinh.md](camera-va-ghi-hinh.md)) đã được thay bằng bộ tệp này; đối chiếu ở mục 8.

Số ngày là ước lượng. Chỗ nào ghi "cần đo" hay "cần thử" nghĩa là chưa có số trên máy thật.

## 1. Bối cảnh rộng: mảnh nào đã có, mảnh nào thiếu

Đã đọc trên `main` (`c289a2a`):

- **Đường đưa khung vào lõi dựng hình đã tổng quát.** `InputFrameSource` và `InputFrameHub` (`Packages/TrinhChieuMedia/Sources/RenderEngine/InputFrames.swift`, `WindowCaptureSource.swift`) nhận mọi nguồn khung; chú thích trong mã đã ghi "sau này camera". Camera chỉ là thêm một nguồn.
- **Vòng đời bắt, mất, thử lại đã là hàm thuần.** `CaptureSupervisor` (`Packages/TrinhChieuCore/Sources/CoreModel/Input/CaptureSupervisor.swift`): thử lại 1, 2, 5 giây, dừng sau 2 giây thôi cần, giữ khung cuối 5 giây. Camera dùng lại nguyên, không viết lại.
- **Danh sách Nguồn vào của máy** (`InputSource`, `InputSourceList`) lưu ở cài đặt ứng dụng, giải mã khoan dung: thêm loại `camera` thì bản cũ chỉ bỏ qua phần tử lạ.
- **Hình gửi Zoom đã là một đầu ra riêng** (vai `broadcast`, bố cục chọn ở ô Zoom tab Gửi đi; `App/TrinhChieu/Zoom/ZoomSendController.swift` gửi 1280×720 ở 25 khung mỗi giây qua Cầu nối). Ghi hình cũng chỉ cần thêm một "đầu ra bề mặt" của vai này, như camera ảo và `zoom-send` đang làm.
- **Tiếng gửi lên Zoom đã thu từ một cặp kênh của Wing** (`App/TrinhChieu/Zoom/ZoomAudioCapture.swift`; theo định tuyến Phuoc cho biết 2026-12-11: bus "ZOOM DI" ra USB 25–26, trong đó đã có tiếng hội trường và tiếng clip quay về qua kênh RETURN). Đây đúng là tiếng người xem từ xa nghe, nên ghi hình dùng chung nguồn này, không cần bộ trộn trong app.

Ba chỗ thiếu thật sự (không chỉ là "thêm một nguồn"):

1. **Cảnh gửi Zoom hiện bỏ mọi nguồn vào** (`SceneResolver.outputScene(... showsInputs: false)`), để hình Zoom không quay vòng lên Zoom. Camera không gây vòng lặp nên phải được giữ lại.
2. **Nguồn vào chỉ hiện khi đang "ghim" lên lớp Zoom** (một nguồn một lúc, cho màn LED). Muốn màn LED chiếu Sân khấu Zoom trong khi hình gửi đi là camera thì camera phải hiện theo **vùng của bố cục**, không theo việc ghim.
3. **Trang chiếu đặt vào vùng bằng cách co cả trang** (`RegionTransform`). Dải dưới cao 28% thì cả trang co còn 28%, chữ nhỏ không đọc được trên Zoom. Cần chế độ "chữ dàn theo vùng" (bộ dựng chữ đã có `AutoFit`).

## 2. Ba câu chờ Phuoc: phương án, ưu khuyết, giả định đang dùng

Câu 2.1 Phuoc đã trả lời 2026-12-16 (xem cuối mục 2.1). Hai câu 2.2, 2.3 Phuoc chưa trả lời riêng nên làm theo khuyến nghị; đều đổi được về sau mà không phải làm lại (ghi ở `plans/CHECKLIST.md` mục 6).

### 2.1 FX30 nối vào Mac bằng gì

Theo hướng dẫn của Sony cho ILME-FX30 (mục "USB Streaming", tra 2026-12-16): qua USB máy cho 4K chỉ ở 15 hoặc 12,5 khung mỗi giây, 1080p ở 60, 50, 30, 25, và chỉ còn 720p nếu cáp hay cổng là USB 2.0; hình nén MJPEG hoặc YUV420; khi đang phát qua USB thì **Picture Profile bị tắt** và các chức năng mạng không dùng được; vẫn quay vào thẻ nhớ được ("Movie Rec During Streaming").

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. USB-C thẳng vào Mac (máy tự thành webcam) | Không mua gì thêm; một sợi cáp | Tối đa 1080p; mất Picture Profile (màu S-Cinetone, S-Log); phải dùng cáp và cổng USB 3 nếu không chỉ còn 720p; cáp USB thụ động chỉ vài mét nên camera phải gần Mac; mỗi lần cắm phải chọn chế độ phát trên máy |
| B. HDMI qua card thu hình chuẩn UVC | Hình sạch tới 4K hoặc 1080p 60; giữ Picture Profile; cáp HDMI đi xa hơn; camera vẫn quay vào thẻ như thường | Phải có card thu; phải tắt "HDMI Info. Display" trên máy để không dính chữ thông số |
| C. Qua mạng (NDI, RTMP) | Không dây | Cần thư viện chưa duyệt, trễ cao; không làm |

**Khuyến nghị và giả định: hỗ trợ cả A và B bằng một đường mã** (cả hai đều hiện ra với macOS như một thiết bị quay phim chuẩn, cùng một lớp `AVCaptureDevice`), mặc định xin 1920×1080 ở 30 khung mỗi giây. Dùng thật trong buổi nhóm thì B đáng hơn vì giữ màu và đặt camera xa được; A để thử nhanh. Thêm không tốn công: iPhone dùng làm camera qua tính năng Camera Liền mạch của macOS cũng hiện trong cùng danh sách.

**Phuoc trả lời 2026-12-16 (19:20 giờ VN):** "Camera đặt cách Mac 10m", "chưa có card HDMI", "Tôi cũng định trang bị webcam ptz, chưa biết nên loại nào", "Có thể sẽ chiếu camera lên LED". Hệ quả:

- **Cách nối chính là B (HDMI + card thu).** 10 m vượt xa tầm cáp USB 3 thụ động (vài mét), còn cáp USB nối dài dễ tụt về USB 2.0, khi đó FX30 chỉ còn 720p. A (USB) chỉ còn để thử tại bàn. Mã không đổi: vẫn một đường `AVCaptureDevice`.
- **Cần mua:** một card thu HDMI chuẩn UVC và một sợi HDMI quang 10 đến 15 m. Chi tiết và giá ở [thiet-bi-camera.md](thiet-bi-camera.md).
- **Chiếu camera lên LED** làm độ trễ từ ống kính tới LED thành số phải đo (M1, rủi ro ở mục 5), và làm "Luôn sẵn sàng" (camera chạy sẵn để bấm là lên ngay) đáng có: thêm vào TV.1.
- **Camera PTZ:** app nhận hình PTZ qua HDMI + card thu y như FX30 (ngân sách 2 camera vừa đủ FX30 + một PTZ). Điều khiển quay, zoom, vị trí nhớ từ app là task đề xuất mới TV.4 (mục 8).

Còn chưa biết (không chặn): máy để hệ 25 hay 30 khung mỗi giây. Điện lưới Việt Nam 50 Hz nên thường đặt camera hệ 25 hoặc 50 khung để đèn không nháy trên hình; khi đó đặt bản ghi 25 khung (TG.1 đã có ô chọn).

### 2.2 Ghi hình cái gì

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Hình gửi Zoom (vai `broadcast`)** | Đúng bản người xem từ xa thấy (camera kèm lời, phụ đề); một luồng mã hoá; dùng lại đường "đầu ra bề mặt" đã có | Bố cục ghi luôn giống bố cục gửi Zoom |
| B. Màn LED (vai `program`) | Lưu đúng thứ hội chúng thấy | Thường chỉ là lời trên nền, không có người; ít giá trị để đăng lại |
| C. Camera sạch | Bản gốc để dựng lại | FX30 tự quay vào thẻ được rồi, không cần app làm; thêm một luồng mã hoá |
| D. Nhiều luồng cùng lúc | Linh hoạt nhất | Nặng máy trong lúc Zoom đang họp; chưa có nhu cầu |

**Khuyến nghị và giả định: A, nhưng bộ ghi viết tổng quát theo vai đầu ra**, nên Cài đặt có ô "Ghi: Hình gửi Zoom / Màn LED" (B gần như miễn phí). C để camera tự lo. D không làm.

### 2.3 Ghi vào đâu

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Ổ trong hoặc ổ ngoài, chép sang NAS sau buổi nhóm** | Tốc độ ghi ổn định; không phụ thuộc mạng lúc đang chiếu | Phải chép sau (tự chép là đề xuất để sau) |
| B. Ghi thẳng NAS | Xong là có sẵn trên NAS | Mạng chậm hay rớt làm rớt khung hoặc hỏng tệp; trái quy tắc "không phát, ghi thẳng qua mạng khi đang chiếu" đã dùng cho media |

**Khuyến nghị và giả định: A.** Mặc định `~/Movies/TrinhChieu/`, chọn được thư mục khác (kể cả ổ ngoài). Chọn thư mục trên ổ mạng thì vẫn cho nhưng có nhãn cảnh báo. Ổ ngoài bị rút giữa chừng: tự ghi tiếp phần hai vào thư mục mặc định trên ổ trong, không mất phần đã ghi.

Ước lượng dung lượng (theo tốc độ bit chọn ở TG.1, chưa đo): H.264 1080p 30 khung, 12 Mbps hình và 192 kbps tiếng, khoảng 5,5 GB mỗi giờ; HEVC 8 Mbps khoảng 3,7 GB mỗi giờ.

## 3. Quyết định thiết kế chính

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Camera hiện ở đâu | Hai cách cùng tồn tại: (1) **ghim** như mọi Nguồn vào (bấm thẻ camera trong khung Media, lên lớp Zoom của màn LED, màn nhắc); (2) **vùng Camera trong bố cục** luôn hiện khi bố cục đó đang dùng, ở bất kỳ đầu ra nào kể cả hình gửi Zoom | (2) cho phép LED chiếu Sân khấu Zoom còn Zoom nhận camera kèm lời, đúng nhu cầu gốc |
| Bố cục dựng sẵn trỏ tới camera nào | Mã bí danh `camera-main` ("Camera chính"): máy nào đánh dấu camera nào là chính thì bố cục dùng camera đó | Bố cục nằm trong thư viện (đi theo sang máy khác), camera là của từng máy; bí danh nối hai bên mà không ghi mã thiết bị vào thư viện |
| Nhận lại camera sau khi rút cắm | Khớp mã thiết bị trước; không thấy thì khớp theo kiểu máy và tên nếu chỉ có đúng một ứng viên | Mã thiết bị quay phim USB trên macOS đi theo **cổng cắm**, không theo máy (Apple xác nhận trên diễn đàn nhà phát triển, 2026): cắm sang cổng khác là mã đổi. Chỉ khớp mã thì trái quy tắc "cắm lại là chạy tiếp" |
| Chữ trong dải dưới | Vùng trang chiếu thêm chế độ "Chữ dàn theo vùng": lấy các khối chữ của trang, đặt vào khung của vùng, tự co cho vừa, có hộp nền mờ chỉ hiện khi có chữ | Co cả trang thì chữ quá nhỏ; hộp nền gắn với chữ nên không có dải đen trơ khi chưa lên trang |
| Ghi hình nằm ở đâu trong kiến trúc | Ngoài `ShowCommand`, `ShowState`: là chức năng của máy như camera ảo và gửi Zoom, điều khiển qua bảng hành động chung (phím gán, remote, ⌘K) | Không đụng tệp nguy hiểm; trạng thái ghi không thuộc "đang chiếu gì" |
| Tệp ghi không hỏng khi app sập | Tệp `.mov` ghi theo từng đoạn ngắn (phân mảnh mỗi 2 giây, đoạn đầu 1 giây) | Theo tài liệu Apple, tệp ghi kiểu này vẫn phát được tới đoạn cuối đã ghi dù không kịp đóng tệp; sập thì mất nhiều nhất vài giây cuối. Cần thử `kill -9` trên Mac để xác nhận |
| Tiếng của bản ghi | Mặc định "Giống tiếng gửi lên Zoom" (cùng thiết bị, cùng cặp kênh, giữ stereo); chọn được cặp khác | Wing đã trộn sẵn; không làm bộ trộn trong app (N4 vẫn ngoài lộ trình) |
| Nặng máy | Bộ mã hoá phần cứng; hàng đợi đầy thì **bỏ khung của bản ghi**, không bao giờ chờ trong vòng dựng hình; cảnh đứng yên thì nối lại khung cũ, không dựng lại | Quy tắc độ bền: đầu ra chính luôn ưu tiên hơn bản ghi |
| Cặp kênh tiếng clip | Làm bản thử nửa ngày trên Mac để chọn giữa hai đường (TK.1): thiết bị gộp riêng của app có "kênh stereo ưa dùng", hoặc lấy tiếng khỏi `AVPlayer` đưa qua `AVAudioEngine` | Đường thứ nhất giữ nguyên đồng bộ hình tiếng và ít mã, nhưng chưa chắc `AVPlayer` tuân theo; phải thử mới biết |

## 4. Chia việc và thứ tự

Hai chuỗi như lộ trình đã chốt: Linux làm lõi ngay, Mac nối vào sau khi K2 (độ bền còn hở) xong.

**Chuỗi Linux (Opus 5.5), làm ngay, lần lượt:**

| # | PR | Ước lượng |
| --- | --- | --- |
| L1 | TV.1 PR 1: lõi camera (`InputSource.Kind.camera`, `CameraMatcher`, `CameraFormatPicker`, ngân sách riêng, bí danh Camera chính) | 1 ngày |
| L2 | TV.2 PR 1: vùng camera luôn bật, giữ camera trong cảnh gửi Zoom, "Chữ dàn theo vùng", hai bố cục dựng sẵn | 1,5 ngày |
| L3 | TG.1 PR 1: lõi ghi hình (cài đặt, tên tệp, canh dung lượng, đổi ổ khi lỗi, sổ ghi dở, máy trạng thái, phép kiểm trước buổi nhóm) | 1,5 ngày |
| L4 | TK.1 PR 1: `ChannelPair` thuần, gom ba chỗ tính cặp kênh về một | 0,5 ngày |

**Mẫu giao diện (một task, làm song song L1 đến L4, cần Phuoc duyệt trước khi code giao diện):** TV.0m, ba màn trong `design/`: (1) thêm loại Camera vào hộp Nguồn vào (`design/input-sources.html` đã duyệt, bổ sung); (2) nút Ghi trên thanh công cụ với bốn trạng thái và thẻ Cài đặt › Ghi hình (mẫu mới `design/recording.html`); (3) ô "Chữ dàn theo vùng" và mục "Camera chính" trong trình soạn Cảnh đầu ra (`design/looks.html`, bổ sung). Cỡ 1280, 1512, 1920, giao diện tối. Ước lượng 1 ngày.

**Chuỗi Mac (sau K2):**

| # | PR | Ước lượng | Cần |
| --- | --- | --- | --- |
| M0 | TK.1 PR 0: bản thử chọn đường cho cặp kênh | 0,5 ngày | Wing hoặc thiết bị nhiều kênh bất kỳ |
| M1 | TV.1 PR 2: bắt hình camera, quyền, rút cắm, đo trễ | 2,5 ngày | L1; FX30 hoặc webcam bất kỳ |
| M2 | TV.2 PR 2 và TV.1 PR 3: giao diện camera, bố cục gửi đi, trình soạn | 2 ngày | L2, M1, mẫu đã duyệt |
| M3 | TG.1 PR 2: bộ ghi (đầu ra bề mặt, mã hoá, tiếng, sập không hỏng tệp), đo tải | 3 ngày | L3 |
| M4 | TG.1 PR 3: giao diện ghi hình | 1,5 ngày | M3, mẫu đã duyệt |
| M5 | TK.1 PR 2: cặp kênh cho tiếng clip và nhạc | 1 đến 2,5 ngày tuỳ đường M0 chọn | L4, M0 |

Tổng: Linux khoảng 4,5 ngày, mẫu 1 ngày, Mac khoảng 10,5 đến 12 ngày (bản đối chiếu ước 12,5 đến 14,5 cho N1, N2, D13; rẻ hơn vì dùng lại `CaptureSupervisor`, đầu ra bề mặt và bộ thu tiếng Zoom).

**Xong K3 khi:** chiếu camera lên LED và lên Zoom kèm lời; rút cắm camera thì tự chạy tiếp; ghi trọn một buổi 90 phút khi Zoom đang họp mà bản ghi rớt không quá 0,1% số khung và đầu ra chính không rớt thêm so với lúc không ghi (ngưỡng đề xuất, chốt lại sau lần đo đầu ở M3).

## 5. Rủi ro và cách chặn

| Rủi ro | Cách chặn |
| --- | --- |
| Ghi hình cùng lúc Zoom họp, gửi hình và nhận nhiều luồng làm rớt khung LED (T1.16, TR.7 còn hở) | M3 bắt buộc đo có và không ghi, có và không Zoom; vượt ngưỡng thì mặc định hạ xuống 720p dùng chung bề mặt `zoom-send` và báo Phuoc. Vì vậy chuỗi Mac của K3 đứng sau K2 |
| Trễ camera qua USB hay card thu làm lệch hình với tiếng thật trong hội trường khi chiếu camera lên LED | M1 đo trễ từ ống kính tới LED. Trên khoảng 100 ms thì ghi rõ trong bài trợ giúp: camera hợp cho Zoom và bản ghi, lên LED chỉ nên dùng cho cảnh không cần khớp miệng. Với Zoom và bản ghi, độ trễ này không ai thấy |
| Hình trong bản ghi lệch tiếng (tiếng đi qua Wing nhanh hơn hình qua camera) | TG.1 có ô "Bù trễ tiếng" tính bằng mili giây, mặc định lấy theo số đo M1 |
| Camera ảo của chính Hệ thống hiện trong danh sách camera, chọn nhầm tạo vòng lặp | TV.1 loại thiết bị của Hệ thống khỏi danh sách |
| Ổ đầy giữa buổi nhóm | Canh dung lượng: cảnh báo khi còn dưới 15 phút, dừng sạch khi còn dưới 2 GB; phép kiểm trước buổi nhóm báo trước |
| `AVPlayer` không theo "kênh stereo ưa dùng" của thiết bị gộp | M0 thử trước; không được thì đi đường lấy tiếng qua `AVAudioEngine` (đắt hơn 1,5 ngày) |

## 6. Không làm trong đợt này

NDI, card DeckLink, khoá màu, kênh trong suốt, Syphon (N5, cần thư viện ngoài hoặc thiết bị chưa có); bộ trộn và EQ trong app (N4); chỉnh màu từng nguồn vào (ĐC11, thành TV.3 ở mục 8) và mốc trên video (ĐC10), làm ở K4; ghi nhiều luồng cùng lúc; phát trực tiếp YouTube, Facebook (N17); tự chép bản ghi sang NAS sau buổi nhóm và xuất MP4 (đưa vào `docs/de-xuat.md` khi TG.1 xong); điều khiển camera PTZ từ app (đề xuất TV.4 ở mục 8, chờ Phuoc mua camera).

## 7. Nguồn đã tra (2026-12-16)

Nguồn về thiết bị nằm ở cuối [thiet-bi-camera.md](thiet-bi-camera.md).

- Sony, hướng dẫn ILME-FX30, "USB Streaming (movie)": <https://helpguide.sony.net/ilc/2220/v1/sr/contents/TP1000669419.html>
- Apple Developer Forums, "AVCaptureDevice.uniqueID for UVC devices is unstable": <https://developer.apple.com/forums/thread/836729>
- Apple, `AVAssetWriter.initialMovieFragmentInterval`: <https://developer.apple.com/documentation/avfoundation/avassetwriter/initialmoviefragmentinterval>

Tên API của Apple trong các đặc tả là theo hiểu biết lúc viết; Opus tra tài liệu hiện hành (Context7 hoặc trang Apple) trước khi dùng, lệch thì ghi ở mục "Điểm lệch so với đặc tả" của PR.

## 8. Đối chiếu với bản kế hoạch của PR 292

Ngày 2026-12-16 có hai bản kế hoạch camera và ghi hình được viết song song. Coordinator chốt bộ tệp này là bản dùng để code (PR 299 lõi TV.1 và PR 300 mẫu TV.0m đã làm theo nó). Bản kia, [camera-va-ghi-hinh.md](camera-va-ghi-hinh.md), giữ lại để tham khảo, có ghi chú "đã được thay thế" ở đầu tệp.

**Khác nhau chính và bên nào thắng:**

| Điểm | Bộ tệp này (dùng) | Bản PR 292 | Vì sao |
| --- | --- | --- | --- |
| Kiểu nguồn | `InputSource.Kind.camera(CameraIdentity)`, mã `camera-<uuid>`, bí danh `camera-main` | `Kind.captureDevice`, mã `device-<uuid>` | PR 299 và mẫu đã theo tên này; bí danh Camera chính cần cho bố cục dựng sẵn |
| Camera trong cảnh gửi Zoom | Vùng camera "luôn bật", có "Chữ dàn theo vùng" | Tạo Cảnh từ mẫu, camera phải ghim | Đúng nhu cầu "camera + lời" mà không phải ghim tay |
| Mã hoá mặc định | H.264 12 Mbps, chọn được HEVC | HEVC | H.264 mở và dựng được ở mọi máy |
| Đoạn phân mảnh | 1 giây đầu, rồi mỗi 2 giây | 10 giây | Sập thì mất ít hơn |
| Sau khi sập | Báo, người dùng bấm ghi lại | Tự ghi tiếp | Tránh tự ghi thứ không mong muốn |
| Mã nhật ký | `rec` | `record` | Đã có trong đặc tả TG.1 mà thread code đang theo |

**Ý lấy từ bản PR 292 đưa vào bản chính (đã sửa trong đặc tả):**

| Ý | Vào đâu |
| --- | --- |
| "Luôn sẵn sàng" (`keepWarm`): camera chạy sẵn để bấm là lên ngay | TV.1 mục 1 và PR 2 |
| Lý do lỗi riêng "thiết bị đang bị ứng dụng khác dùng" (`Reason.inUse`) | TV.1 PR 2 |
| Lớp giả thiết bị (`CameraDeviceProviding`) để CI không cần camera thật | TV.1 PR 2 |
| Gợi ý hệ 25, 50 khung khi camera khai 25 hoặc 50 | TV.1 PR 2, TG.1 |
| Bộ thu tiếng riêng của bản ghi, **không sửa** `ZoomAudioCapture` | TG.1 mục 1 và PR 2 |
| Chèn tiếng im khi thiết bị tiếng rớt, theo dõi lệch đồng hồ | TG.1 PR 2 |
| Tệp mốc chương `<tên>.chapters.txt` theo mục chương trình | TG.1 PR 1 và PR 2 |
| Giới hạn đã biết: phụ đề hiệu ứng (lớp Core Animation) không có trong đầu ra bề mặt nên không vào bản ghi | TG.1 mục 5 |

**Ý để lại làm task sau (chưa có đặc tả riêng; thiết kế gốc ở bản PR 292):**

| Task | Việc | Khi nào |
| --- | --- | --- |
| TV.3 | Chỉnh hình từng nguồn (ĐC11): lật gương đã có ở TV.1; thêm xoay 180 độ, sáng, tương phản, bão hoà, nhiệt màu, sắc xanh tím (`SourceAdjust`). Nút "Đo trễ" (`LatencyProbe`) và "Trễ tiếng" cho tiếng gửi Zoom (`AudioDelayLine`) | Sau khi TV.1 đến TG.1 chạy trên Mac và có số đo trễ thật |
| TZ.18 (Phuoc hỏi 2026-12-16) | Gửi tới 3 luồng hình lên Zoom (trang chiếu, camera 1, camera 2) bằng thêm "Cầu nối gửi". Đánh giá và phương án: [nhieu-luong-gui-zoom-va-tach-nguoi.md](nhieu-luong-gui-zoom-va-tach-nguoi.md) | Bản thử trên Mac trước (1 ngày), rồi mới đặc tả |
| TV.5 (Phuoc hỏi 2026-12-16) | Tách nền người bằng Vision của macOS, chồng người lên trang chiếu trong hình gửi Zoom và bản ghi. Cùng tệp trên | Bản thử trên đoạn quay thật trước (1 ngày), rồi mới đặc tả |
| TV.4 (đề xuất mới) | Điều khiển camera PTZ từ app bằng VISCA qua mạng: gọi vị trí nhớ bằng nút, bằng Hành động của mục và của trang ("vào mục Giảng thì camera về bục giảng") | Sau khi Phuoc mua camera PTZ; cần mẫu máy cụ thể để thử |
