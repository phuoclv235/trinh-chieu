# TV.4 Điều khiển camera PTZ từ Hệ thống

Fable 5.2 lập, 24/12/2026, thread "Làm tiếp các tính năng nâng cao". Mục thứ ba của gói A (`plans/CHECKLIST.md` mục 4.11; Phuoc chọn gói A 24/12 20:03 giờ VN). **Phuoc "Triển khai" 24/12 20:13 giờ VN: lõi và bộ giả lập (PR 1) được code;** phần Mac (PR 3) chờ Phuoc duyệt mẫu (mục 10). Phuoc chưa mua camera PTZ (lời 16/12), nên đợt này làm lõi, bộ giả lập và giao diện; thử trên camera thật khi có máy.

Kết luận: camera PTZ là một loại **thiết bị ngoài** mới (`ExternalDevice.Link.visca`) trong đường "Gửi lệnh ra thiết bị" sẵn có (N11.5, cùng chỗ với máy chiếu PJLink và grandMA2). Lệnh chính là **gọi vị trí nhớ** bằng nút, bằng Hành động của mục và của trang, bằng Stream Deck. Giao thức VISCA qua mạng tự viết ở lõi (`ControlLink/VISCACodec`), không thêm thư viện.

## 1. Bối cảnh và mục tiêu

- Phuoc 16/12: "Tôi cũng định trang bị webcam ptz, chưa biết nên loại nào". `plans/giai-doan-3/thiet-bi-camera.md` đã khuyên điều kiện mua: có VISCA qua mạng; ba lựa chọn OBSBOT Tail 2, PTZOptics Move SE 20X, AVKANS AV-CM20.
- Dùng ở buổi nhóm: một người điều khiển cả trang chiếu lẫn camera. Vào mục "Giảng" thì camera tự về khung bục giảng; vào "Thờ phượng" thì về cảnh toàn; không ai phải cầm bàn điều khiển camera.
- Hình của camera PTZ đã vào Hệ thống qua card thu như mọi camera (TV.1). TV.4 chỉ lo phần **điều khiển**.

Ứng dụng tham khảo: Bitfocus Companion (mô-đun VISCA, nút gọi vị trí nhớ), ProPresenter (hành động gửi lệnh camera theo trang), vMix (PTZ theo đầu vào, hình thu nhỏ của từng vị trí). Lấy của vMix ý hình thu nhỏ cho từng vị trí nhớ.

| Tiêu chí | Ngưỡng |
| --- | --- |
| Bấm nút vị trí nhớ | Lệnh rời máy dưới 50 ms; giao diện không bao giờ chờ camera |
| Camera tắt, rút dây mạng, sai địa chỉ | Một cảnh báo nhẹ, hạn 2 giây mỗi lệnh; trang chiếu, LED, Zoom không bị ảnh hưởng |
| Camera cắm lại | Lệnh kế tiếp chạy được ngay, không phải khởi động lại hay bấm nối lại |
| Vào mục có hành động camera khi camera vắng | Mục vẫn vào bình thường, hành động camera bị bỏ qua kèm cảnh báo |
| Không có camera PTZ nào trong Cài đặt | Không mở cổng mạng, không tốn gì |

## 2. Giao thức: có hai kiểu VISCA qua mạng

Tra tài liệu 24/12 (mục 12) cho thấy các hãng không giống nhau, nên bộ mã phải hỗ trợ cả hai và cho chọn theo thiết bị:

| Kiểu | Khung tin | Cổng thường gặp | Hãng |
| --- | --- | --- | --- |
| **Có đầu 8 byte** (kiểu Sony) | 2 byte loại tin, 2 byte độ dài, 4 byte số thứ tự, rồi lệnh VISCA kết thúc `FF` | UDP 52381 | Sony, OBSBOT |
| **Thô** | Chỉ lệnh VISCA kết thúc `FF` | TCP 5678 hoặc UDP 1259 | PTZOptics và các máy cùng nền (Minrray, ZowieTek, nhiều máy giá rẻ) |

Lệnh dùng trong TV.4 (dạng chuẩn VISCA; **phải đối chiếu lại với bảng lệnh của đúng model khi có camera**, ghi "Cần xác nhận" tới lúc đó):

| Việc | Lệnh |
| --- | --- |
| Gọi vị trí nhớ `pp` | `81 01 04 3F 02 pp FF` |
| Lưu vị trí nhớ `pp` | `81 01 04 3F 01 pp FF` |
| Về giữa | `81 01 06 04 FF` |
| Quay, ngẩng (tốc độ `VV`, `WW`; hướng) và dừng | `81 01 06 01 VV WW 0x 0y FF`; dừng là `03 03` |
| Thu, phóng (tốc độ `p`) và dừng | `81 01 04 07 2p FF`, `3p`, `00` |
| Trả lời | `z0 4y FF` đã nhận, `z0 5y FF` xong, `z0 6y ee FF` lỗi |

Khác biệt đã biết giữa các hãng (ghi để khỏi coi là lỗi của mình): PTZOptics chỉ báo "xong" khi đã tới vị trí nhớ; OBSBOT báo "xong" ngay; một số máy bỏ qua lệnh bật tắt nguồn. Vì vậy Hệ thống **không chờ "xong"** để làm việc kế tiếp, chỉ dùng "đã nhận" trong hạn 2 giây để biết camera còn sống.

## 3. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. VISCA qua mạng, tự viết bộ mã ở lõi** (khuyến nghị) | Không thư viện; test được trên Linux bằng bộ giả lập; cả ba camera đã khuyên đều có | Phải xử lý hai kiểu khung tin |
| B. Gọi HTTP CGI riêng từng hãng (PTZOptics `ptzctrl.cgi`) | Dễ gọi | Mỗi hãng một kiểu, OBSBOT không có; mật khẩu đi qua HTTP thường |
| C. Chỉ gửi OSC hay MIDI cho Companion làm cầu | Đã có sẵn từ N11 | Phải chạy thêm Companion trên máy trình chiếu; thêm một chỗ hỏng |
| D. NDI PTZ, ONVIF | Chuẩn rộng | NDI cần SDK chưa duyệt; ONVIF nặng (SOAP), ít camera Hội Thánh bật sẵn |

Chọn A. C vẫn dùng được ngay hôm nay cho ai đã có Companion, không cần làm gì thêm.

## 4. Mô hình (lõi, Linux)

- `ExternalDevice.Link` thêm `case visca(host: String, port: UInt16, transport: VISCATransport, framing: VISCAFraming)`; `VISCATransport` là `.udp`, `.tcp`; `VISCAFraming` là `.sonyHeader`, `.raw`. Ba cấu hình chọn sẵn theo hãng ở giao diện (Sony và OBSBOT; PTZOptics TCP; PTZOptics UDP), có "Tự nhập".
- `DeviceCommand` thêm `case visca(VISCACommand)`; `VISCACommand`: `.recallPreset(Int)`, `.savePreset(Int)`, `.home`, `.move(pan:tilt:)` (tốc độ có dấu, 0 là dừng), `.zoom(speed:)`, `.stop`. Số vị trí nhớ 0 đến 127, kẹp ở lõi. Đọc khoan dung: bản cũ gặp loại lạ bỏ qua riêng lệnh đó (kiểm cách `DeviceCommand` đọc hiện nay, sửa nếu đang làm hỏng cả danh sách, có test).
- `ControlLink/VISCACodec`: `encode(_:framing:sequence:) -> [UInt8]`, `decodeReply(_:framing:) -> VISCAReply` (`.ack`, `.completion`, `.error(code)`, `.unknown`), không bao giờ ném lỗi làm dừng chương trình với dữ liệu rác (test với khung cụt, thiếu `FF`, độ dài sai, 10.000 khung ngẫu nhiên).
- `PTZPreset` lưu theo thiết bị trong cài đặt ứng dụng: số, tên ("Bục giảng", "Toàn cảnh", "Ban hát"), hình thu nhỏ (tên tệp ảnh trong thư mục dữ liệu của app, chụp từ Nguồn vào gắn với camera này). `ExternalDevice` thêm trường tuỳ chọn `inputSourceID` để biết camera PTZ này ứng với Nguồn vào nào.
- Hành động của mục, của trang (TD.4, TD.9) và Thao tác nhanh: dùng lại loại hành động "Gửi lệnh ra thiết bị" sẵn có; bảng chọn thêm nhánh "Camera ▸ tên camera ▸ vị trí nhớ". Không thêm loại hành động mới, không đổi định dạng tệp ngoài một `case` cộng thêm của `DeviceCommand` (kiểm `SlideAction.swift` có nằm trong `Document/*` nguy hiểm không; có thì theo quy tắc sao lưu và đọc khoan dung của CLAUDE.md mục 3).
- Kiểm tra trước buổi nhóm (TD.8): chương trình có hành động camera mà camera không trả lời trong 2 giây thì báo.
- `tools` (Linux): bộ giả lập `visca-sim` nghe UDP hoặc TCP, trả "đã nhận" và "xong" theo từng kiểu hãng (kể cả kiểu trả chậm của PTZOptics), in lệnh nhận được. Dùng cho test tự động và cho Mac thử tay khi chưa có camera.

## 5. Phần Mac

- Bộ gửi trong `App/TrinhChieu/Control/` cạnh bộ gửi PJLink: `Network.framework`, hàng đợi riêng, hạn 2 giây, không nối sẵn khi chưa có lệnh; UDP không giữ kết nối; TCP nối khi cần, đứt thì lệnh kế tự nối lại (đúng quy tắc "rớt thiết bị ngoại vi thì gắn vào chạy tiếp liền").
- Lệnh giữ nút để quay, phóng: nhả nút luôn gửi `stop`; mất tiêu điểm cửa sổ, app vào nền hay 5 giây không có sự kiện cũng gửi `stop` (chống camera quay mãi).
- Số thứ tự của kiểu có đầu 8 byte tăng theo từng thiết bị; lỗi "sai số thứ tự" thì gửi lệnh đặt lại số thứ tự rồi gửi lại một lần.

## 6. Bảo mật

- VISCA không có mật khẩu hay mã hoá: chỉ nhận địa chỉ mạng nội bộ (cùng luật với PJLink ở N11.5); không gửi ra Internet.
- Điều khiển từ remote web, OSC, Kết nối Claude: gọi vị trí nhớ xếp vào nhóm "việc an toàn" như chuyển trang; **lưu vị trí nhớ** và quay tay chỉ làm được ở máy điều khiển.
- Không ghi địa chỉ camera vào nhật ký gửi đi hay gói mang đi; Xuất cấu hình có mang theo như các thiết bị ngoài khác.

## 7. Giao diện (cần mẫu `design/ptz.html`, Phuoc duyệt trước khi code)

1. Cài đặt › Thiết bị: thêm loại "Camera PTZ" (tên, địa chỉ, hãng chọn sẵn, Nguồn vào tương ứng, nút "Thử kết nối").
2. Thẻ camera ở ngăn Nguồn vào: khi camera có PTZ, hiện một hàng **vị trí nhớ** dưới thẻ (hình thu nhỏ và tên, tối đa 6, còn lại trong "Thêm…"); bấm là camera chuyển. Vị trí đang dùng có viền cam đất.
3. Bảng "Điều khiển camera" (mở từ thẻ): ô xem lớn, bốn mũi tên và hai nút thu, phóng (giữ để chạy), thanh tốc độ, "Lưu vào vị trí…" (hỏi tên, tự chụp hình thu nhỏ), "Về giữa".
4. Bảng hành động của mục, của trang: nhánh Camera như mục 4.
5. Trạng thái camera không trả lời.

Hai phương án cho hàng vị trí nhớ sẽ đặt cạnh nhau trong mẫu: (a) ngay dưới thẻ camera (đề xuất, một lần bấm), (b) chỉ trong bảng Điều khiển camera và Bảng bấm nhanh (gọn hơn, hai lần bấm).

## 8. Chia PR

| PR | Nội dung | Nơi chạy | Ước lượng |
| --- | --- | --- | --- |
| PR 1 | Lõi: `VISCACodec`, `VISCACommand`, `Link.visca`, `PTZPreset`, đọc khoan dung, `visca-sim`, thuật ngữ, test | Linux | 1,5 ngày |
| PR 2 | Mẫu `design/ptz.html` và artifact | Linux | 0,5 ngày |
| PR 3 | Bộ gửi Mac, Cài đặt › Thiết bị, hàng vị trí nhớ, bảng Điều khiển camera, hành động, kiểm tra trước buổi nhóm, bài Hướng dẫn | Mac | 3 ngày |
| PR 4 | Thử trên camera thật, sửa theo bảng lệnh của model, ghi kết quả vào mục 11 | Mac + camera | Khi Phuoc có camera |

PR 1 và PR 2 làm ngay được. PR 3 thử tay bằng `visca-sim`. Ước lượng là phỏng đoán theo N11.5 (PJLink) và TL.13 (Telnet grandMA2).

## 9. Giả định (tự quyết, đổi được)

1. Tối đa 4 camera PTZ.
2. Không làm tự bám người, không đọc vị trí hiện tại của camera về (chỉ gửi lệnh).
3. Hình thu nhỏ vị trí nhớ chụp lúc lưu, không tự cập nhật.
4. Lấy nét, phơi sáng, cân trắng của camera chỉnh trên chính camera, không qua Hệ thống.

## 10. Cần Phuoc chốt

1. Duyệt mẫu `design/ptz.html` (dựng xong 24/12, artifact https://claude.ai/artifact/7RUN2g3BQ9nZQiURVp4pdA; kiểm ở 1280, 1512, 1920 không tràn, không cắt chữ), chọn (a) hay (b) cho hàng vị trí nhớ. **Phuoc duyệt 24/12 23:40 giờ VN, chọn (a).**
2. Khi chọn mua camera: báo model để đối chiếu bảng lệnh (mục 2) trước PR 4.

## 11. Kết quả thử trên camera thật

Chưa có camera.

## 12. Nguồn tham khảo (tra 24/12/2026)

- Khác biệt VISCA giữa PTZOptics và OBSBOT (khung thô và khung có đầu 8 byte, cổng 52381, cách báo "xong"): https://codeblog.jonskeet.uk/2023/11/25/variations-in-the-visca-protocol/
- PTZOptics, cổng TCP 5678 và UDP 1259: https://docs.ptzoptics.com/articles/miscellaneous/misc-cameras/an-introduction-to-ip-control-&-scripting-for-ptzoptics-cameras

## 13. Bản đồ mã và thuật ngữ (làm ở PR 1, PR 3)

- `docs/thuat-ngu.md`: "Camera PTZ" (`ExternalDevice` với `link` `.visca`), "Vị trí nhớ" (`PTZPreset`; tránh "preset" trên giao diện tiếng Việt).
- `docs/ban-do-ma.md`: dòng tra "Camera PTZ không quay, gọi vị trí nhớ không ăn, quay mãi không dừng" trỏ `Packages/TrinhChieuCore/Sources/ControlLink/VISCACodec.swift` và bộ gửi ở `App/TrinhChieu/Control/`; mã nhật ký theo module điều khiển ngoài hiện có.
