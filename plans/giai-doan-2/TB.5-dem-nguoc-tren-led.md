# TB.5 Đếm ngược trên màn LED

**Lập kế hoạch:** Fable 5.2 (2026-12-18) · **Code:** Opus 5.5 · **Nguồn:** Phuoc 2026-12-18 "Bổ sung thêm chức năng countdown trên màn LED, có thể tùy chỉnh kích thước, font, animate" · **Phụ thuộc:** TD.5 (Đồng hồ, đã merge), TB.4 (phần khuất dưới LED, đã merge) · **Mẫu:** `design/countdown-led.html` (**Phuoc duyệt phương án B và mẫu 2026-12-18**) · **Chia PR:** 1 lõi (Linux), 2 Mac, 3 gắn vào dòng chảy.

## 1. Hiện trạng

| Đã có | Ở đâu | Thiếu gì so với yêu cầu |
| --- | --- | --- |
| Bốn khe Đồng hồ (đếm ngược, đếm ngược tới giờ, đếm lên), khôi phục sau crash | `CoreModel/Show/ShowTimers.swift`, `App/TrinhChieu/Live/TimersPanel.swift` | Chỉ hiện ở màn điều khiển và màn hình nhắc |
| Thẻ `{{timer:1}}` đến `{{timer:4}}`, `{{countdown}}` gõ vào ô chữ của trang | `CoreModel/Show/DynamicText.swift` | Lên LED được nhưng dính vào một trang: đổi trang là mất; không có chuyển động (mỗi giây cắt cứng); phải vào trình soạn mới đổi phông, cỡ |
| Đồng hồ góc của Vòng trước giờ nhóm | `CoreModel/Editing/PreServiceLoop.swift` | Một kiểu cố định |
| Lớp phủ Core Animation của phụ đề | `RenderEngine.overlayHosts(for:)` | Không lên Cửa sổ phát, hình gửi Zoom, bản ghi, máy con |

Kết luận: phần đếm giờ đã đủ. Việc còn lại là một **khối đếm ngược riêng trên LED**, bật tắt một nút, có kiểu chữ và chuyển động riêng.

## 2. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Trang đếm ngược mẫu: nút tạo sẵn một trang có `{{timer:N}}` | Một PR nhỏ, không đụng tệp nguy hiểm | Đổi trang là mất đồng hồ; không có chuyển động; chỉnh phông, cỡ phải vào trình soạn |
| **B. Khối đếm ngược riêng, vẽ trong vòng Metal** (khuyến nghị) | Một nút "Lên LED" cho mỗi khe Đồng hồ; nằm trên trang, video; đổi trang vẫn còn; có kiểu (phông, cỡ, màu, vị trí) và chuyển động; vì nằm trong `RenderScene` nên xem trước, LED, hình gửi Zoom, bản ghi, máy con đều giống nhau | Thêm trường vào ba tệp nguy hiểm (`ShowCommand`, `ShowState`, `RenderScene`), đều là thêm tuỳ chọn; lõi dựng hình phải biết chuyển động theo lớp |
| C. B cộng vùng "Đồng hồ" trong trình soạn bố cục LED (mỗi Cảnh đầu ra đặt một chỗ riêng) | Đặt chính xác theo từng bố cục | Đổi định dạng tệp bố cục (migration, `.bak`), thêm một mẫu, lâu hơn; lưới neo 3 x 3 của B đã đủ cho phần lớn buổi nhóm |

**Chọn B.** A vẫn dùng được như cũ (thẻ trong ô chữ). C để sau, ghi ở `docs/de-xuat.md`.

Không dùng lớp phủ Core Animation như phụ đề: lớp đó không lên Cửa sổ phát, hình gửi Zoom, bản ghi và máy con.

## 3. Hành vi

- Mỗi khe Đồng hồ có nút **Lên LED**. Cùng lúc chỉ một khe ở trên LED. Bật khe khác thì khe cũ xuống.
- Khối nằm trên Trang chiếu, Zoom, Clip, Lớp phủ; dưới phụ đề, thông báo, mặt nạ.
- Lên đầu ra chính, ô xem trước, Cửa sổ phát và hình gửi Zoom, bản ghi, máy con. Không lên màn hình nhắc (đã có ô đếm ngược riêng).
- Đổi trang, đổi nền, đổi Cảnh đầu ra: khối giữ nguyên. `clearAll` (F1) gỡ khối khỏi LED, Đồng hồ vẫn chạy. `clearLayer` không đụng.
- Đóng băng: khối đứng cùng hình. Tập dượt: chỉ lên xem trước.
- Đồng hồ đếm lên cũng lên được (không có 10 giây cuối, không có "khi hết giờ").
- Khôi phục sau crash: khối trở lại đúng khe, đúng kiểu.

### Kiểu đếm ngược (`CountdownStyle`)

| Trường | Giá trị | Mặc định |
| --- | --- | --- |
| `name` | Tên kiểu | "Giữa màn" |
| `fontFamily`, `fontWeight` | Mọi phông đã cài; 200, 400, 600, 800 | Phông hệ thống, 600 |
| `size` | 5 đến 60, phần trăm chiều cao khung vẽ | 34 |
| `color` | RGBA | Trắng |
| `label` | Dòng chữ trên số, tối đa 60 ký tự, rỗng thì không hiện | "Buổi nhóm bắt đầu sau" |
| `box` | `none`, `glass`, `solid` | `none` |
| `anchor` | 9 điểm neo | Giữa |
| `tick` | Số đổi: `cut`, `fade`, `roll`, `pop` | `roll` |
| `show` | Hiện, ẩn: `fade`, `zoom`, `rise` | `zoom` |
| `lastSeconds` | 10 giây cuối: `none`, `beat`, `big` | `beat` |
| `warnColor` | Vàng ở 1 phút cuối | Bật |
| `end` | Khi hết giờ: `hide`, `hold`, `text(String)`, `overrun` | `hide` |

Ba kiểu dựng sẵn: Giữa màn (34%, không nền), Góc (9%, phải trên, kính mờ, không dòng chữ), Dải dưới (12%, giữa dưới, kính mờ). Người dùng sửa, nhân bản, xoá được; luôn còn ít nhất một kiểu.

Vị trí: neo tính trong **Vùng xem chính** (`ViewingArea`, TB.4), nên hàng dưới tự nằm trên phần khuất của LED; lề 3,2% bề rộng. Chữ số rộng đều (`tabularDigits`), mỗi ký tự một ô cố định để số không nhảy ngang.

Lưu: `ShowSettings.countdownStyles` và kiểu đã chọn của từng khe, theo máy, có trong `.tccfg`, cùng cách với `StageDisplayOptions` (PR 258). Không đổi định dạng tệp buổi nhóm.

## 4. PR 1: lõi (Linux)

Tệp mới `CoreModel/Show/LedCountdown.swift`; sửa `ShowCommand.swift`, `ShowState.swift`, `RenderScene.swift` (tệp nguy hiểm, chạy nối tiếp với task khác đang sửa các tệp này), `SceneResolver+Layers.swift`, `ShowController.swift`, `ShowSnapshot.swift`.

```swift
// LedCountdown.swift
public struct CountdownStyle: Sendable, Hashable, Codable, Identifiable { … }   // bảng mục 3; giải mã khoan dung: thiếu trường thì mặc định
public struct LedCountdown: Sendable, Hashable, Codable {                      // trong ShowState
    public var slot: Int            // 1...4
    public var styleID: UUID
    public var finishedText: Bool   // đã hết giờ, đang hiện dòng chữ của `end: .text`
}
public enum LedCountdownLayout { static func layers(…) -> [RenderLayer] }      // thuần, không I/O

// ShowCommand: thêm case
case setLedCountdown(slot: Int?, style: UUID?)   // slot nil: gỡ khỏi LED

// RenderScene.swift: thêm trường tuỳ chọn, nil thì không ghi ra JSON
public struct LayerMotion: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable { case dissolve, roll, pop, zoom, rise }
    public var kind: Kind
    public var duration: Double     // giây, kẹp 0...1
}
// RenderLayer
public var motion: LayerMotion?    // cách lớp này hiện, ẩn và đổi nội dung; nil: theo chuyển cảnh của cảnh như trước
```

- **Dựng lớp:** mỗi ký tự (số, dấu hai chấm, dấu trừ) một `RenderLayer` kiểu `.overlay` có `key` cố định theo vị trí ô (UUID dựng từ không gian tên cố định và chỉ số ô), `contentID` dựng từ ký tự và mã băm của kiểu. Ô nào đổi số thì chỉ lớp của ô đó đổi `contentID`, lõi dựng hình chạy `motion` cho riêng ô đó. Dòng chữ và nền chữ là hai lớp riêng, `motion` theo `show`. Tối đa 10 ô số (`-H:MM:SS`).
- **10 giây cuối:** `beat`: mọi ô đổi `contentID` mỗi giây với `motion.pop` 0,42 giây. `big`: chỉ còn số giây, cỡ 62% chiều cao, giữa Vùng xem chính, không dòng chữ, không nền, `motion.pop` 0,3 giây.
- **Màu:** quá giờ thì đỏ; `warnColor` và còn từ 60 giây trở xuống thì vàng (đồng hồ đặt dưới 60 giây thì vàng từ 10 giây); còn lại theo `color`.
- **Khi hết giờ** (trong `ShowController.tick`, lúc giá trị đi qua 0): `hide` gỡ khối; `hold` dừng Đồng hồ ở 0; `text` dừng Đồng hồ, khối đổi thành dòng chữ cỡ 34% của `size` (kẹp 4 đến 11% chiều cao), tự xuống dòng trong 84% bề rộng; `overrun` đếm âm.
- **Nhịp:** dùng `tick` sẵn có của TD.5; chỉ dựng lại cảnh khi chuỗi số đổi. Lần dựng lại vì đồng hồ nhảy số giữ `transition: .cut` cho cả cảnh, chuyển động chỉ đến từ `motion` của lớp.
- **Bộ giải mã cũ** gặp `motion` thì bỏ qua (trường tuỳ chọn). Máy con bản cũ hơn vẫn hiện số, không chuyển động.
- Phông không còn trên máy: lõi dựng hình rơi về phông hệ thống, không báo lỗi lên đầu ra; bảng kiểu hiện cảnh báo nhẹ.
- Lệnh sai (khe ngoài 1 đến 4, khe chưa đặt, kiểu không có): `.ignored(.notFound)`. Thêm case vào bộ sinh lệnh TR.1.

**Test (Swift Testing, Linux):** bố trí 9 neo trên khung 1920x1080 và 3840x2160 có và không có phần khuất (hàng dưới không chạm phần khuất); chỉ ô đổi số mới đổi `contentID` (59 → 58 đổi 1 ô, 10:00 → 09:59 đổi 4 ô); qua mốc 1 giờ và sang số âm đổi số ô không sập; bốn kiểu `end`; `big` ở giây 10 đến 1; khôi phục từ `ShowSnapshot`; giải mã `CountdownStyle` thiếu trường, cỡ ngoài khoảng (kẹp), dòng chữ 10.000 ký tự (cắt 60); cảnh có `motion` giải mã được bằng cấu trúc cũ không có trường này; `clearAll` gỡ khối mà Đồng hồ vẫn chạy; 60 nhịp với đồng hồ đang dừng: `sink` không bị gọi thêm. Ảnh chụp cảnh cho ba kiểu dựng sẵn.

Tài liệu cùng PR: `docs/thuat-ngu.md` ("Khối đếm ngược trên LED | Đếm ngược trên LED | `LedCountdown`, `CountdownStyle`"), `docs/ban-do-ma.md` (dòng tra "Đếm ngược trên LED không hiện, sai chỗ, không chuyển động"), `scripts/ban-do.py --sync`, `.changes/tb5-loi-dem-nguoc-led.md` (`minor`).

## 5. PR 2: Mac (sau khi mẫu được duyệt)

- **Lõi dựng hình:** bộ trộn đọc `RenderLayer.motion`. Lớp có `key` đổi `contentID`, mới xuất hiện hoặc biến mất thì chạy chuyển động theo `kind`: `dissolve` (mờ chéo), `roll` (số cũ trượt lên ra, số mới trượt lên vào, cắt trong khung ô), `pop` (số mới từ 132% về 100%, mờ vào), `zoom` (82% lên 100%, mờ vào; ẩn thì ngược lại), `rise` (trượt lên 18% chiều cao khối, mờ vào). Đường cong `cubic-bezier(0.2, 0.8, 0.2, 1)`. Không cấp phát mỗi khung; ô số dùng bộ đệm chữ sẵn có (mười chữ số một kiểu chỉ dựng một lần).
- **Nền "Kính mờ":** làm mờ hình phía dưới khối. Nếu bộ trộn chưa có đường làm mờ phần hình bên dưới một lớp thì PR này dùng nền tối 46% không mờ và ghi "lệch mẫu" trong mô tả PR, phần mờ thành PR riêng.
- **Giao diện:** trong khối Đồng hồ, mỗi khe thêm nút "Lên LED" (cam đất khi đang lên) và nút bánh răng mở bảng "Kiểu đếm ngược" (danh sách kiểu, các điều khiển như mẫu, ô xem trước dùng đúng lõi dựng hình). Nút Đồng hồ trên thanh công cụ có đèn cam khi khối đang trên LED.
- **Phím và lệnh:** `⌃⌘D` bật tắt khối cho khe đang chọn (gán lại được ở Cài đặt › Phím tắt; kiểm trùng bằng `KeyBindingResolver` trước khi chốt). `⌘K`: "Đếm ngược lên LED: Đồng hồ N", "Gỡ đếm ngược khỏi LED".
- **Độ bền:** mở danh sách phông ở nền; phông hỏng không làm treo bảng; không `try!`, không ép mở.
- **Đo:** khối `roll` trên nền video 4K 10 phút: khung rớt không xấu hơn không có khối; CPU cảnh tĩnh có khối tăng không quá 1 điểm phần trăm.

### Danh sách thử tay trên Mac

1. Đặt Đồng hồ 1 đếm ngược 5 phút, bấm Lên LED: khối hiện giữa LED và ô xem trước, giống nhau.
2. Bấm Chạy: số cuộn từng giây, chỉ ô đổi mới chuyển động, chữ không nhảy ngang.
3. Đổi trang, đổi nền, phát clip: khối vẫn ở trên.
4. Mở bảng Kiểu, đổi phông, cỡ, màu, neo, nền chữ: LED đổi ngay.
5. Chọn neo hàng dưới khi Cài đặt có phần khuất 0,5 m: khối nằm trên phần khuất.
6. Đặt 15 giây, "Số lớn", Chạy: 10 giây cuối chỉ còn số to giữa màn; hết giờ khối tự ẩn.
7. Đổi "Khi hết giờ" lần lượt Giữ 00:00, Hiện dòng chữ, Đếm âm: đúng từng kiểu.
8. Bật Cửa sổ phát (hình gửi Zoom): có khối, chuyển động như LED.
9. Buộc thoát khi khối đang lên, mở lại: khối trở lại, giờ đúng.
10. F1: khối xuống, Đồng hồ ở màn điều khiển vẫn chạy.

## 6. PR 3: gắn vào dòng chảy (sau PR 2)

- Hành động theo trang và theo mục: "Đếm ngược lên LED (Đồng hồ N, kiểu …)", "Gỡ đếm ngược khỏi LED"; `restoreOnLeave` trả lại như trước.
- Vòng trước giờ nhóm: thay đồng hồ góc cố định bằng khối này với kiểu Góc (giữ `{{countdown}}` cho tệp cũ).
- Remote web: nút bật tắt khối. Bảng bấm nhanh: ô "Đếm ngược LED".

## 7. Không làm trong task này

Vùng "Đồng hồ" trong trình soạn bố cục (phương án C); đồng hồ kim, vòng tròn tiến độ; tiếng chuông khi hết giờ; hai khối cùng lúc; chuyển động lật 3D.

## 8. Đã chốt

Phuoc duyệt phương án B và mẫu như đang có ngày 2026-12-18 ("duyệt"). Mặc định khi hết giờ theo mẫu: tự ẩn khỏi LED. Thời lượng chuyển động theo mẫu: số đổi Mờ 0,42 giây, Cuộn 0,46 giây (trượt 105% chiều cao ô), Nảy 0,42 giây (từ 150%); hiện 0,52 giây, ẩn 0,38 giây; nhịp đập 110% về 100% trong 0,42 giây. Các số này thay cho số ở mục 4 và 5 khi lệch nhau.
