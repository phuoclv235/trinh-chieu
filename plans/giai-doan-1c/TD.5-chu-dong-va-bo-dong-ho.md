# TD.5 Chữ động và bộ đồng hồ

**Model:** Opus 5.5 · **Nguồn:** ĐC5 (`docs/doi-chieu-tinh-nang.md` mục 4.1) · **Phụ thuộc:** TR.1 (bộ thử lệnh); chạy nối tiếp với các task sửa `ShowCommand.swift`, `ShowState.swift` · **Ước lượng:** PR 1 lõi 2,5 ngày, PR 2 Mac 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 4) · **Chia PR:** hai PR. Là nền cho TD.6 (Vòng trước giờ nhóm) và màn hình nhắc.

Một ô chữ bất kỳ, trên trang chiếu, lớp phủ hay màn hình nhắc, chứa được giá trị sống: giờ hiện tại, đếm ngược tới giờ nhóm, đồng hồ bấm cho bài giảng, thời gian video còn lại, tên mục kế tiếp.

## 1. Phương án đặt giá trị sống vào ô chữ

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Thẻ nằm ngay trong chuỗi chữ của ô chữ**, dạng `{{clock}}`; trình soạn hiện thành viên thuốc có tên tiếng Việt | **Không đổi định dạng tệp**; trộn được với chữ thường ("Bắt đầu sau {{countdown}}"); dùng được ở mọi ô chữ, mọi mẫu; bản cũ mở tệp mới chỉ thấy thẻ dạng chữ | Phải xử lý chữ `{{` thật (hiếm); gõ sai tên thẻ thì hiện nguyên văn |
| B. Loại phần tử mới "đồng hồ" trong `Element.swift` | Kiểu dữ liệu chặt | Đổi định dạng tệp (tệp nguy hiểm, migration); không trộn được với chữ; mỗi loại giá trị thêm một lần đổi |
| C. Chỉ làm đồng hồ cố định trên màn hình nhắc | Rẻ | Không đạt ĐC5; không có đếm ngược trên màn LED |

**Chọn A.**

## 2. Danh sách thẻ

Tên thẻ là ASCII, cố định, không dịch (hợp đồng trong tệp). Tên hiện trên giao diện ở cột hai.

| Thẻ | Tên trên giao diện | Ví dụ | Đổi mỗi |
| --- | --- | --- | --- |
| `{{clock}}`, `{{clock:HH:mm:ss}}` | Giờ hiện tại | 09:27 | phút hoặc giây |
| `{{date}}` | Ngày | Chúa Nhật, 06/12/2026 | ngày |
| `{{countdown}}` | Đếm ngược tới giờ nhóm (`plannedStart` của chương trình đang chạy) | 04:12 | giây |
| `{{timer:1}}` đến `{{timer:4}}` | Đồng hồ 1 đến 4 | 24:59 | giây |
| `{{video}}` | Video còn lại (video nền hoặc video trong trang đang phát) | 01:07 | giây |
| `{{audio}}` | Nhạc còn lại (lớp Âm thanh) | 02:40 | giây |
| `{{item}}`, `{{next}}` | Mục đang chiếu, mục kế tiếp | Thánh ca 12 | khi đổi mục |
| `{{ref}}` | Địa chỉ câu đang chiếu | Giăng 3:16 | khi đổi trang |
| `{{slide}}` | Trang trên tổng số | 3/7 | khi đổi trang |

Quy tắc hiển thị: thời lượng từ 1 giờ trở lên ghi `H:MM:SS`, dưới thì `MM:SS`; đếm ngược hết thì dừng ở `00:00`; đồng hồ đếm ngược quá giờ ghi dấu trừ (`-01:20`) vì diễn giả cần biết đã quá bao lâu. Giá trị chưa có (không có video, chương trình không có giờ bắt đầu) hiện chuỗi rỗng, không hiện tên thẻ. Thẻ lạ giữ nguyên văn. `\{{` là hai dấu ngoặc thật.

## 3. Đồng hồ (tệp nguy hiểm, chạy nối tiếp)

```swift
// ShowCommand: thêm case, không đổi case cũ
case setTimer(Int, TimerSetup)        // khe 1...4; đặt kiểu và thời lượng, về trạng thái dừng ở đầu
case startTimer(Int)
case pauseTimer(Int)
case resetTimer(Int)

// ShowState
public var timers: [Int: TimerState]  // chỉ chứa khe đã đặt

public enum TimerSetup: Sendable, Hashable, Codable {
    case countdown(duration: Double)          // giây, kẹp 1...86400
    case countdownTo(hour: Int, minute: Int)  // giờ trong ngày, theo múi giờ của máy
    case countUp
}
public struct TimerState: Sendable, Hashable, Codable {
    public var setup: TimerSetup
    public var startedAt: Date?               // nil: đang dừng
    public var accumulated: Double            // giây đã chạy trước lần chạy này
    public func value(at now: Date) -> Double // giây còn lại (có thể âm) hoặc giây đã đếm
}
```

- Không lưu giá trị đang chạy theo từng giây trong trạng thái: chỉ lưu mốc, giá trị tính từ `now`. Nhờ vậy khôi phục sau crash (TR.2) cho đồng hồ chạy đúng mà không cần làm gì thêm; thêm `timers` vào danh sách "khôi phục" của `ShowSnapshot`.
- `clearAll` và `clearLayer` không đụng đồng hồ. Đóng băng: đồng hồ vẫn chạy, hình trên đầu ra đứng (đúng nghĩa đóng băng). Tập dượt: lệnh đồng hồ vẫn nhận (đồng hồ là công cụ của người trực).
- Khe ngoài 1 đến 4 hoặc tham số không hữu hạn: `.ignored(.notFound)`; thêm case vào bộ sinh lệnh của TR.1.

## 4. PR 1 (Linux): lõi

- `DynamicText` (tệp mới `CoreModel/Show/DynamicText.swift`): `parse(_ text: String) -> [Segment]` (chữ thường hoặc thẻ), `resolve(_:context:) -> String`, `refreshInterval(_:) -> RefreshInterval?` (`.second`, `.minute`, hoặc `nil` nếu chuỗi không có thẻ đổi theo thời gian). `DynamicContext` gói: `now`, múi giờ, `ShowState`, thời lượng media đang phát (do `ShowContentProvider` hoặc bộ phát báo về; chưa có thì giá trị rỗng).
- `SceneResolver`: áp `DynamicText.resolve` cho mọi ô chữ khi dựng cảnh, ở cả ba cảnh (đầu ra chính, Cửa sổ phát, màn hình nhắc). Đồng hồ màn hình nhắc hiện có chuyển sang dùng `{{clock}}` qua cùng đường, bỏ mã riêng.
- **Nhịp:** `ShowController.tick` đã có. Chỉ dựng lại cảnh khi cảnh đang lên có thẻ đổi theo thời gian **và** chuỗi kết quả thật sự khác lần trước (so chuỗi, không so thời gian). Cảnh không có thẻ: không thêm việc gì mỗi nhịp (giữ tiêu chí CPU cảnh tĩnh, T1.16).
- **Chữ số đều:** ô chữ có thẻ thời gian phải dùng chữ số rộng bằng nhau để chữ không nhảy ngang mỗi giây. Dùng lại cách màn hình nhắc đang làm (`SceneResolver` dòng "phông hệ thống với chữ số đều") nếu áp được cho phông bất kỳ; nếu cần thêm trường vào `ResolvedTextStyle` (`RenderScene.swift`, tệp nguy hiểm) thì thêm trường tuỳ chọn `tabularDigits: Bool` mặc định `false`, ghi rõ trong mô tả PR.
- Chuyển cảnh: lần dựng lại chỉ vì đồng hồ nhảy số luôn là `.cut`, không mờ chéo.
- Test: bảng thẻ ở mục 2 (mỗi thẻ: có giá trị, không có giá trị, định dạng qua mốc 1 giờ, âm); thẻ lạ, thẻ hở ngoặc, `\{{`, chuỗi 100.000 ký tự toàn `{`: không sập, tuyến tính (quy tắc độ bền); đồng hồ: chạy, dừng, chạy tiếp, đặt lại, đếm ngược tới giờ đã qua trong ngày, đổi múi giờ, đồng hồ hệ thống lùi; không dựng lại khi chuỗi không đổi (đếm số lần `sink` được gọi trong 60 nhịp với `{{clock}}` dạng phút: đúng 1 hoặc 2 lần); ảnh chụp cảnh hiện có không đổi; JSON cũ không có `timers` vẫn đọc; khứ hồi qua `ShowSnapshot`.
- `docs/thuat-ngu.md`: "Chữ động | `DynamicText`", "Đồng hồ | `TimerState`". `docs/dinh-dang-tep.md`: mục "Thẻ chữ động" (bảng mục 2 là hợp đồng). `.changes/td5-loi-chu-dong.md` (`minor`).

## 5. PR 2 (Mac): giao diện (cần mẫu `design/` được Phuoc duyệt)

- Trình soạn: nút "Chèn giá trị" trong thanh công cụ ô chữ, danh sách theo cột "Tên trên giao diện"; thẻ hiện thành viên thuốc, xoá bằng một lần Backspace.
- Cột phải chế độ Trực tiếp: khối "Đồng hồ" bốn khe, mỗi khe có giá trị lớn, Chạy hoặc Dừng, Đặt lại, và ô đặt nhanh (5, 10, 15, 30, 45 phút; "tới giờ…"). Phím: xét trong mẫu.
- Bộ phát báo thời lượng còn lại của video và nhạc vào `DynamicContext` mỗi giây, ngoài luồng chính.
- Đo: một trang có `{{clock:HH:mm:ss}}` trên nền video, 10 phút: khung rớt không xấu hơn trang không có thẻ; CPU cảnh tĩnh có đồng hồ giây tăng không quá 1 điểm phần trăm.

### Danh sách thử tay trên Mac

1. Thêm "Bắt đầu sau {{countdown}}" vào một trang thông báo, đặt giờ nhóm sau 5 phút: số đếm lùi từng giây, chữ không nhảy ngang.
2. Đặt Đồng hồ 1 đếm ngược 1 phút, đưa `{{timer:1}}` lên màn hình nhắc, Chạy: về `00:00` rồi sang số âm.
3. Dừng, Chạy tiếp, Đặt lại: đúng giá trị.
4. Phát video nền 30 giây có `{{video}}` trên lớp phủ: đếm đúng, hết video thì trống.
5. Sang mục khác: `{{item}}`, `{{next}}` trên màn hình nhắc đổi theo.
6. Bật Đóng băng: đồng hồ trên đầu ra đứng, trên màn điều khiển vẫn chạy.
7. Buộc thoát khi Đồng hồ 1 đang chạy, mở lại: đồng hồ tiếp tục đúng giờ (sau TR.2).
8. Gõ `{{khong-co}}` vào ô chữ: hiện nguyên văn, không lỗi.

## 6. Không làm trong task này

Thẻ thời tiết, thẻ lấy dữ liệu từ mạng, định dạng ngày tuỳ ý, đồng hồ kim, tự làm việc gì khi đồng hồ về 0 (thuộc TD.4 Hành động theo trang và TD.6).
