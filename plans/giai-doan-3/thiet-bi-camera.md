# Thiết bị cho camera: card thu HDMI, cáp 10 m, camera PTZ

Lập bằng Fable 5.2 ngày 2026-12-16 theo lời Phuoc (19:20 giờ VN): "Camera đặt cách Mac 10m", "chưa có card HDMI", "Tôi cũng định trang bị webcam ptz, chưa biết nên loại nào", "Có thể sẽ chiếu camera lên LED".

Đây là tư vấn mua thiết bị, không phải đặc tả code. Giá là giá tra ngày 2026-12-16; chỗ nào ghi "chưa kiểm ở Việt Nam" là mới có giá hãng ở Mỹ, cần hỏi nhà phân phối trước khi quyết. Chưa thiết bị nào trong tệp này được cắm thử với Hệ thống.

## 1. Tóm tắt khuyến nghị

| Việc | Khuyến nghị | Ước tính |
| --- | --- | --- |
| Đưa hình FX30 về Mac (10 m) | Cáp HDMI quang 10 đến 15 m + card thu HDMI chuẩn UVC (Elgato Cam Link 4K) + đầu đổi USB-C sang USB-A loại USB 3 | Card khoảng 2,6 triệu đồng; cáp và đầu đổi cần hỏi giá |
| Camera PTZ | Chọn theo chỗ đặt: đặt xa như FX30 (khoảng 10 m) thì loại **zoom quang 20 lần** (nhóm B, mục 4); đặt gần sân khấu (dưới khoảng 5 m) và muốn hình đẹp ngang FX30 thì **OBSBOT Tail 2** (nhóm A) | 15 đến 40 triệu đồng tuỳ nhóm |
| Điều kiện bắt buộc khi mua PTZ | Có cổng HDMI hoặc SDI ra hình sạch, có cổng mạng và **điều khiển VISCA qua mạng** | Để app nhận hình ngay và về sau điều khiển được từ app |

## 2. Vì sao 10 m thì không dùng USB

| Cách nối 10 m | Ưu | Khuyết |
| --- | --- | --- |
| **HDMI quang (AOC) + card thu ở cạnh Mac (khuyến nghị)** | Đi 10 đến 30 m không suy hao; giữ Picture Profile (màu S-Cinetone) của FX30; tới 1080p 60 hoặc 4K 30; app nhận như một camera thường | Cáp quang có chiều (đầu "Source" cắm vào camera), giòn hơn cáp đồng, không bẻ gập; phải mua card thu |
| HDMI đồng thường 10 m | Rẻ | Ở 10 m hay chập chờn, mất hình bất chợt; không nên cho buổi nhóm |
| USB-C của FX30 nối dài 10 m | Không cần card thu | Cáp USB 3 thụ động chỉ vài mét; cáp nối dài chủ động dễ tụt về USB 2.0, khi đó FX30 chỉ cho 720p (theo hướng dẫn của Sony); mất Picture Profile khi phát qua USB |
| SDI | Bền nhất, có khoá đầu cắm, đi 50 đến 100 m | FX30 không có cổng SDI, phải thêm bộ đổi HDMI sang SDI và card thu SDI; chỉ đáng khi camera PTZ mua về cũng dùng SDI |
| Qua mạng (NDI, SRT) | Một sợi mạng | App chưa nhận NDI (cần thư viện chưa duyệt), trễ cao hơn; để sau |

Lưu ý khi đặt FX30: tắt "HDMI Info. Display" để hình không dính chữ thông số; cổng HDMI của FX30 là cỡ lớn (Type A), chỗ cắm nên có kẹp giữ cáp vì cáp quang nặng.

## 3. Card thu HDMI

| Lựa chọn | Ưu | Khuyết |
| --- | --- | --- |
| **Elgato Cam Link 4K (khuyến nghị), khoảng 2,6 triệu đồng** | Chuẩn UVC, macOS nhận không cần cài gì; 1080p 60 hoặc 4K 30; được dùng rộng, ổn định | Đầu cắm USB-A, Mac mini M4 chỉ có USB-C nên cần đầu đổi loại USB 3; mỗi card một camera |
| Card thu UVC không tên (vài trăm nghìn đồng) | Rẻ | Màu và độ trễ thất thường, có loại ghi "4K" nhưng chỉ thu 1080p 30 nén mạnh; không nên cho buổi nhóm |
| Bộ trộn có cổng USB (kiểu Blackmagic ATEM Mini) | Một sợi USB cho nhiều camera, chuyển camera bằng nút cứng | Đắt hơn; Hệ thống chỉ thấy một hình đã trộn, không ghép riêng từng camera với lời được; chưa cần |

Hai camera (FX30 và một PTZ) thì hai card thu, cắm thẳng vào hai cổng USB-C của Mac, không qua bộ chia USB chung với Wing. Hệ thống cho chạy tối đa hai camera cùng lúc (TV.1).

**Về độ trễ khi chiếu camera lên LED:** đường HDMI qua card thu rồi qua app luôn có trễ (chưa đo trên máy của bạn; TV.1 PR 2 sẽ đo từ ống kính tới LED). Nếu số đo vượt khoảng 100 ms thì hình người nói trên LED sẽ lệch miệng so với tiếng trong hội trường: vẫn hợp cho cảnh toàn, cảnh hội chúng, lễ báp-têm; cảnh cận người đang giảng thì nên cân nhắc. Với Zoom và bản ghi, độ trễ này không ai thấy.

## 4. Camera PTZ: ba lựa chọn

Điều chung: cả ba đều ra HDMI (và SDI), nên Hệ thống nhận hình qua card thu y như FX30, dùng được ngay khi TV.1 xong. Cả ba đều có VISCA qua mạng, là giao thức mà task đề xuất TV.4 sẽ dùng để gọi vị trí nhớ từ app.

Một phép tính để chọn: ở khoảng cách 10 m, muốn lấy bán thân người giảng (khung rộng khoảng 1,2 đến 1,5 m) cần zoom quang khoảng 12 lần trở lên. Zoom 5 lần ở 10 m chỉ thu hẹp tới khung rộng khoảng 3,3 m (cả bục giảng và hai bên), tính từ tiêu cự hãng công bố.

| | A. OBSBOT Tail 2 | B. PTZOptics Move SE 20X | C. AVKANS AV-CM20 |
| --- | --- | --- | --- |
| Giá | Khoảng 35 triệu đồng chưa VAT (giá một cửa hàng ở TP.HCM) | Khoảng 1.349 USD ở Mỹ; **chưa kiểm ở Việt Nam** | Khoảng 519 USD ở Mỹ; **chưa kiểm ở Việt Nam** |
| Cảm biến, độ phân giải | 1/1,5 inch, 4K 60 | Cỡ nhỏ (lớp 1/2,8 inch), 1080p 60 | Cỡ nhỏ, 1080p 60 |
| Zoom quang | 5 lần (tới 12 lần kiểu lai có cắt hình) | 20 lần | 20 lần |
| Cổng hình | HDMI 2.0, 3G-SDI, USB-C, mạng (NDI HX3, SRT, RTSP) | HDMI, 3G-SDI, USB, mạng (NDI HX là bản quyền thêm) | HDMI, 3G-SDI, USB 2.0, mạng (khoá NDI bán riêng) |
| Nguồn | PoE+ hoặc nguồn rời | PoE hoặc nguồn rời | PoE hoặc nguồn rời |
| Điều khiển | VISCA qua mạng và RS-232, app điện thoại, tự bám người | VISCA qua mạng, tự bám người, tài liệu lệnh công khai và đầy đủ | VISCA qua mạng, điều khiển hồng ngoại |
| Ưu | Hình đẹp nhất, gần chất FX30 nhất, tốt khi thiếu sáng; có hàng ở Việt Nam | Zoom đủ cho mọi khung ở 10 m; hãng chuyên camera PTZ cho Hội Thánh, tài liệu điều khiển rõ nên việc nối app ít rủi ro nhất | Rẻ nhất mà vẫn đủ zoom và VISCA |
| Khuyết | Zoom ngắn: ở 10 m không lấy được cận cảnh; đắt nhất | Cảm biến nhỏ: màu và độ nhiễu kém FX30 thấy rõ khi cắt qua lại; chỉ 1080p | Màu và thiếu sáng yếu nhất; hàng và bảo hành ở Việt Nam chưa rõ |
| Hợp khi | PTZ đặt gần sân khấu (dưới khoảng 5 m) hoặc chỉ cần cảnh toàn, cảnh hội chúng | PTZ đặt cùng chỗ FX30, cần cận cảnh người giảng | Cần góc phụ với chi phí thấp |

Ngoài ba máy trên, OBSBOT có bản **Tail 2 ADV zoom 21 lần** (giá hãng nêu khoảng 1.599 USD; tôi mới thấy ở trang của người bán, chưa có nguồn độc lập và chưa thấy giá ở Việt Nam). Nếu bản này có hàng thật thì đáng hỏi vì ghép được zoom dài với cảm biến lớn hơn nhóm B.

**Khuyến nghị:** FX30 giữ vai cảnh chính đẹp, cố định. Camera PTZ làm góc thứ hai linh hoạt, nên **ưu tiên zoom 20 lần (nhóm B)** nếu đặt cùng khoảng 10 m, vì camera PTZ mà không lấy được cận cảnh thì mất gần hết giá trị. Chỉ chọn Tail 2 khi bạn đặt được nó gần sân khấu. Trước khi mua nên biết hai điều: PTZ sẽ đặt cách bục giảng bao xa, và ngân sách khoảng bao nhiêu.

Chữ "webcam PTZ" loại nhỏ cắm USB (kiểu để bàn họp) không hợp: zoom ngắn, USB không đi nổi 10 m, thường không có VISCA qua mạng.

## 5. Phần mềm sẽ làm gì với camera PTZ

| Mức | Việc | Trạng thái |
| --- | --- | --- |
| 1 | Nhận hình PTZ qua HDMI + card thu như mọi camera; đặt làm "Camera chính" hoặc camera thứ hai; lên LED, lên Zoom kèm lời, vào bản ghi | Có sẵn khi TV.1, TV.2, TG.1 xong; không cần làm gì thêm cho PTZ |
| 2 | **TV.4 (đề xuất, chưa có đặc tả):** điều khiển từ app bằng VISCA qua mạng (gói UDP, không cần thư viện ngoài): lưu và gọi vị trí nhớ bằng nút trên màn điều khiển, bằng phím gán, remote web; gọi vị trí nhớ trong Hành động của mục và của trang ("vào mục Giảng thì camera về bục giảng") | Chờ Phuoc đồng ý và có camera thật để thử; ước lượng lõi 1,5 ngày, Mac 2 ngày, mẫu giao diện cần duyệt |
| 3 | Nhận hình qua mạng (NDI) thay cho HDMI | Không làm lúc này: cần thư viện ngoài chưa duyệt |

Trong lúc chưa có TV.4, camera PTZ vẫn điều khiển được bằng remote hồng ngoại đi kèm, app điện thoại của hãng hoặc trang web của camera.

## 6. Nguồn đã tra (2026-12-16)

- Sony, hướng dẫn ILME-FX30, "USB Streaming (movie)": <https://helpguide.sony.net/ilc/2220/v1/sr/contents/TP1000669419.html>
- Elgato Cam Link 4K, giá và thông số tại kyma.vn
- OBSBOT Tail 2, giá và thông số tại vinylsaigon.vn; thông số zoom, cổng, giao thức theo trang hãng OBSBOT
- PTZOptics Move SE 20X, AVKANS AV-CM20, OBSBOT Tail 2 ADV: giá ở Mỹ theo trang hãng và trang bán hàng; giá ở Việt Nam chưa kiểm

Thông số do hãng công bố, chưa có máy nào được thử với Hệ thống. Phép tính khung hình ở mục 4 là ước lượng từ tiêu cự hãng nêu.
