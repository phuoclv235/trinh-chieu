# LED nâng cao và điều khiển ngoài: thứ tự tổng cho N7, N3, N11, N8

Lập bằng Fable 5.2 ngày 2026-12-17. Phuoc hỏi "Theo lộ trình ban đầu & nâng cao thì sao" rồi dặn "Ok. Làm hết, nhanh". Tệp này gom thứ tự làm, danh sách mẫu cần duyệt một lần và các câu hỏi. Đặc tả từng mảng:

| Mảng | Đặc tả | Khuyến nghị chính | Ngày (Linux + Mac) |
| --- | --- | --- | --- |
| **N7** Nền chuyển động (ĐC9) | [N7-nen-shader.md](N7-nen-shader.md) | Nền chuyển động là một media có tệp mô tả `.tcbg`, phát ra như video nền: không sửa `RenderScene`, dùng lại toàn bộ khung Media; mặc định đứng yên trên hình gửi Zoom | 1 + 3 |
| **N3a** Chỉnh hình nguồn (TV.3, ĐC11) | [../giai-doan-3/N3-chinh-hinh-nguon-va-moc-video.md](../giai-doan-3/N3-chinh-hinh-nguon-va-moc-video.md) phần A | Lưu trên `InputSource`, áp lúc bộ trộn vẽ ô nguồn vào (không thêm lượt vẽ, dùng cho mọi loại nguồn); Đo trễ và Trễ tiếng tách thành TV.3b chờ card thu | 1 + 2,5 |
| **N3b** Mốc trên video (ĐC10) | Cùng tệp, phần B | Mốc lưu theo clip, chạy trong `ShowController` bằng lệnh có sẵn; không thêm lệnh, không sửa `ShowState` | 1,5 + 1,5 |
| **N11** MIDI, OSC, Stream Deck, ĐC14 | [../giai-doan-5/N11-midi-osc-stream-deck.md](../giai-doan-5/N11-midi-osc-stream-deck.md) | Thêm loại nút vào `ControlTrigger` (một bảng gán chung); OSC theo bảng địa chỉ cố định; Stream Deck qua Bitfocus Companion; sự kiện ra bằng SSE và OSC (chưa làm WebSocket); gửi lệnh ra thiết bị là một Hành động mới, có OSC và PJLink | 4 + 6,5 |
| **N8** Kéo góc và mặt nạ | [N8-keo-goc-mat-na.md](N8-keo-goc-mat-na.md) | Lượt vẽ cuối theo từng màn, cài đặt theo máy, chỉ bốn góc, che mép, ô che; ưu tiên thấp, làm sau cùng | 1 + 3,5 |

Tổng khoảng 8,5 ngày Linux, 17 ngày Mac, 2 ngày làm mẫu. Số ngày là ước lượng, không phải số đo.

## 1. Điểm chung của cả bốn mảng

- **Không mảng nào sửa `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`.** Tệp nguy hiểm bị chạm chỉ theo kiểu cộng thêm: `Document/MediaAssetInfo.swift` (trường `cues`, N3b), `Document/SlideAction.swift` (case `sendDeviceCommand`, N11), `docs/thuat-ngu.md` (thêm dòng). Không mảng nào cần bước chuyển đổi tệp hay `.bak`.
- Không thêm thư viện ngoài. CoreMIDI, Network, CryptoKit là khung của macOS.
- Mỗi mảng có phần lõi Linux code được ngay, không chờ mẫu. Phần Mac không có màn mới (bộ vẽ, dịch vụ, lượt vẽ) cũng không chờ mẫu; chỉ PR giao diện chờ.
- Không chạm việc của thread khác: mã bắt hình camera (`CameraCapture*`, `App/Inputs` tới khi TV.1 PR 3 merge), máy con 2b, đèn TL (`Lighting`, `LightingIO`), trang phụ đề điện thoại.
- Mỗi PR giữ bản đồ mã (`scripts/ban-do.py --sync`), thêm dòng tra theo triệu chứng cho module mới (`ControlLink`, `App/TrinhChieu/Control/`, bộ vẽ nền chuyển động, kéo góc), thêm tệp `.changes/`, cập nhật `plans/CHECKLIST.md`.

## 2. Thứ tự làm với một chuỗi code

Nguyên tắc: làm mẫu trước tiên để bạn duyệt trong lúc chuỗi code làm lõi Linux; lõi Linux đi một mạch; rồi phần Mac theo thứ tự giá trị (N7 thấy được ngay, N8 cuối).

| # | PR | Chạy | Cần mẫu | Ngày | Ghi chú |
| --- | --- | --- | --- | --- | --- |
| 0 | **M-N** Mẫu gom (mục 3) | Mẫu | | 2 | Làm đầu tiên, hoặc song song bằng chuỗi thứ hai nếu còn chỗ. Bạn duyệt một lần |
| 1 | N7.1 Lõi Nền chuyển động | Linux | Không | 1 | |
| 2 | N3a.1 Lõi Chỉnh hình nguồn, `AudioDelayLine` | Linux | Không | 1 | Báo thread camera vì thêm một trường vào `InputSource` |
| 3 | N3b.1 Lõi Mốc trên video | Linux | Không | 1,5 | Sửa `Document/*`: nối tiếp, không song song với PR khác sửa `MediaAssetInfo` |
| 4 | N11.1 Lõi nút vào (MIDI, OSC, bảng gán) | Linux | Không | 2 | |
| 5 | N11.2 Lõi ra (sự kiện, thiết bị ngoài, PJLink, `/api/v1`) | Linux | Không | 2 | Sửa `SlideAction.swift`: sau N3b.1 |
| 6 | N8.1 Lõi Kéo góc | Linux | Không | 1 | |
| 7 | N7.2 Bộ vẽ và 6 nền dựng sẵn | Mac | Không | 1,5 | Người trực dùng được Nền chuyển động từ đây |
| 8 | N7.3 Trình sửa Nền chuyển động | Mac | Có | 1,5 | |
| 9 | N3a.2 Bộ trộn áp Chỉnh hình | Mac | Không | 1 | |
| 10 | N3a.3 Giao diện Chỉnh hình | Mac | Có | 1,5 | Sau khi TV.1 PR 3 (thread camera) merge |
| 11 | N3b.2 Giao diện Mốc | Mac | Có | 1,5 | |
| 12 | N11.3 Dịch vụ MIDI và OSC vào | Mac | Không | 2 | Bật bằng tham số gỡ lỗi, chưa có giao diện |
| 13 | N11.4 Gán nút và Cài đặt thiết bị điều khiển | Mac | Có | 2 | |
| 14 | N11.5 Gửi lệnh ra thiết bị, phát sự kiện | Mac | Có | 2 | |
| 15 | N11.6 Hướng dẫn Stream Deck qua Companion | Sonnet 5.5 | Không | 0,5 | |
| 16 | N8.2 Lượt vẽ Kéo góc và mặt nạ | Mac | Không | 1,5 | Sau N6 PR 2 (ảnh thử) |
| 17 | N8.3 Giao diện Kéo góc | Mac | Có | 2 | |

Ghi chú về thứ tự:

- Nếu muốn thấy kết quả trên LED sớm hơn 7 ngày, đưa bước 7 (N7.2) lên ngay sau bước 1. Đổi lại chuỗi phải chuyển Linux sang Mac rồi quay lại.
- Nếu mẫu chưa được duyệt khi tới bước 8: bỏ qua các bước "Có", làm hết các bước Mac "Không" (9, 12, 16) trước, rồi quay lại.
- Nếu có chuỗi code thứ hai: chuỗi Linux đi 1 đến 6, chuỗi Mac bắt đầu bước 7 ngay khi N7.1 merge. Hai chuỗi không chạm chung tệp nào, trừ bảng `plans/CHECKLIST.md`.
- TV.3b (Đo trễ, nối Trễ tiếng) không nằm trong bảng: chờ card thu và TG.1 PR 2.

## 3. Mẫu cần duyệt (gom một PR mẫu, một lần duyệt)

Mọi mẫu: cửa sổ 1280, 1512, 1920; chỉ giao diện tối; dùng `tokens.css`, `ui.css` sẵn có, không thêm màu hay cỡ chữ mới; ảnh chụp vào `design/screenshots/`; ghi chú vào `design/README.md`.

| Tệp | Mới hay bổ sung | Màn và trạng thái | Mở khoá PR |
| --- | --- | --- | --- |
| `design/generated-backgrounds.html` | Mới | Thẻ Nền chuyển động trong ngăn Nền; hộp sửa (bốn kiểu, bộ màu, Tốc độ, Độ tối, Hạt mịn, Đứng yên trên hình gửi Zoom, Lấy màu theo Mẫu trình bày, cảnh báo chữ khó đọc); đang lên LED; nền dựng sẵn; tệp hỏng | N7.3 |
| `design/input-sources.html` | Bổ sung | Mục "Chỉnh hình" trong hộp Thiết lập nguồn (5 thanh trượt, Xoay 180 độ, Lấy trắng, So với gốc, Về mặc định, Chép sang nguồn khác); ô Trễ tiếng và nút Đo trễ ở trạng thái chưa dùng được | N3a.3 (và TV.3b sau này) |
| `design/clip-seek.html` | Bổ sung | Vạch mốc trên dải tua (chưa tới, đã chạy, di chuột); bảng "Mốc của clip" (rỗng, có mốc, mốc hỏng); "Thêm mốc tại đây" | N3b.2 |
| `design/settings-shortcuts.html` | Bổ sung | Ô nút cạnh ô phím; đang chờ nhấn nút; đã gán; trùng nút; thiết bị vắng | N11.4 |
| `design/settings-control-devices.html` | Mới | Thiết bị điều khiển (bàn MIDI, OSC, mã cho bộ điều khiển); Thiết bị ngoài (danh sách, thêm, Gửi thử, Nhận sự kiện) | N11.4, N11.5 |
| `design/service-flow.html` | Bổ sung | "Gửi lệnh ra thiết bị" trong menu thêm hành động; hộp chọn thiết bị và lệnh; hành động hỏng | N11.5 |
| `design/settings-outputs.html` | Bổ sung | Nút và bảng "Kéo góc và mặt nạ" (mặc định, đang kéo, có che mép và ô che, giá trị được sửa lại, hộp hỏi khi đang chiếu); nhãn "Kéo góc" trên ô xem trước | N8.3 |

## 4. Câu hỏi cho Phuoc (không chặn việc; chưa trả lời thì theo mặc định)

| # | Mảng | Câu hỏi | Mặc định nếu chưa trả lời |
| --- | --- | --- | --- |
| 1 | N7 | Bốn kiểu nền (Chuyển màu chậm, Vầng sáng, Vân lụa, Bụi sáng) và 6 bộ màu dựng sẵn đủ chưa? | Làm đúng bốn kiểu, bạn xem trên LED rồi chỉnh |
| 2 | N7 | Nền chuyển động đứng yên trên hình gửi Zoom để chữ nét và nhẹ máy? | Có, tắt được theo từng nền |
| 3 | N3a | Đo trễ và Trễ tiếng chờ có card thu? | Chờ; làm sẵn lõi `AudioDelayLine` |
| 4 | N3b | Mốc lưu theo clip hay theo mục chương trình? | Theo clip |
| 5 | N3b | Có cần mốc hiện chữ thẳng lên LED không? | Không; lời nhắn chỉ lên màn hình nhắc, việc khác đi qua Thao tác nhanh |
| 6 | N11 | Bạn có hoặc định mua: Stream Deck, bàn MIDI, máy chiếu hỗ trợ PJLink? | Làm khung chung; thử bằng Wing (MIDI qua USB, OSC) và công cụ giả lập; PJLink ghi "chưa thử máy thật" |
| 7 | N11 | Stream Deck đi qua Bitfocus Companion? | Có |
| 8 | N11 | Có phần mềm nào cần WebSocket không? | Không; dùng SSE và OSC |
| 9 | N11 | Thiết bị ngoài lưu theo máy hay theo thư viện? | Theo máy, mang đi bằng `.tccfg` |
| 10 | N11 | Nút MIDI gán được mọi hành động như bàn phím? | Có |
| 11 | N8 | Có máy chiếu đặt lệch cắm thành đầu ra riêng không? | Coi là chưa có; N8 làm cuối. Nếu trả lời "không có": chỉ làm che mép, để kéo bốn góc lại |
| 12 | N8 | Xem trước của màn đang kéo góc hiện hình vuông kèm nhãn "Kéo góc"? | Có |

## 5. Việc cho coordinator khi nhận tệp này

1. Chép hai lời Phuoc ngày 2026-12-17 ("Theo lộ trình ban đầu & nâng cao thì sao", "Ok. Làm hết, nhanh") nguyên văn vào `plans/CHECKLIST.md` mục 1, cột "Đã đưa vào" trỏ tới tệp này.
2. Sửa `plans/CHECKLIST.md` mục 4.5 và 4.7: N7, N3, N11, N8 rời khỏi K4, K5, K6 và "Ngoài lộ trình", thành một chặng mới theo bảng ở mục 2; dòng TV.3 trỏ tới đặc tả N3 phần A và ghi TV.3b tách riêng; mục 6 dòng 4 (giả định về thiết bị cho ĐC14) trỏ tới câu hỏi 6.
3. Thêm 12 câu ở mục 4 vào `plans/CHECKLIST.md` mục 7 "Việc đang chờ Phuoc".
4. Giao PR M-N (mẫu) trước tiên; giao chuỗi code bước 1 đến 6.
5. Báo thread camera: N3a.1 thêm trường `adjust` vào `InputSource`; N3a.3 chờ TV.1 PR 3.
6. Khi mở TL.11 (bàn gạt MIDI cho đèn) về sau: dùng lại `ControlLink` và bảng gán của N11, không làm bảng gán thứ hai.
