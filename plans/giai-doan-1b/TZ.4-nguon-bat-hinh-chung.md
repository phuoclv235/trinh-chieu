# TZ.4 Nguồn bắt hình chung

**Model:** Opus 5.5 · **Nguồn:** đề xuất 25 (`docs/de-xuat.md`), câu hỏi của Phuoc 2026-12-01 về "capture chiếu lên" · **Phụ thuộc:** TZ.3 PR 2 (PR #61) đã merge; T1.17 PR 3 cho thẻ trong khung Media (trước đó dùng danh sách tạm ở Cài đặt) · **Ước lượng:** PR 1 lõi 1 ngày, PR 2 Mac 2 đến 3 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 1, ngay sau TZ.3 PR 2) · **Chia PR:** hai PR. Không thêm thư viện (ScreenCaptureKit của Apple).

TZ.3 đưa được **một** cửa sổ Zoom lên màn. Task này mở rộng thành: bất kỳ cửa sổ hoặc màn hình nào (trình duyệt, Keynote, PowerPoint, ứng dụng nhận màn của máy khác) thành một Nguồn vào, đưa lên Nền hoặc Lớp phủ, hoặc đặt vào một vùng của Cảnh đầu ra, như mọi media khác.

## 1. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Tổng quát hoá Nguồn Zoom thành danh sách Nguồn vào do người dùng tạo, cùng một đường chụp và vẽ** | Dùng lại gần hết TZ.3 PR 2; Nguồn Zoom thành một nguồn dựng sẵn trong danh sách; mọi chỗ nhận Nguồn vào (ghim nền, vùng trong Cảnh đầu ra, TB.3 nhiều nguồn) tự dùng được | Phải giải bài toán nhận lại đúng cửa sổ sau khi ứng dụng kia đóng mở |
| B. Một nút "Chiếu màn hình này" bắt cả màn | 1 ngày | Lộ thanh thực đơn, thông báo, con trỏ; không cắt được; không dùng cho bố cục LED |
| C. Chờ giai đoạn 3 (làm cùng camera, NDI, card thu hình) | Làm một lần | Vài tháng vẫn phải đổi phần mềm khi cần chiếu thứ ngoài thư viện, trái yêu cầu của Phuoc |

**Chọn A.** Camera và card thu hình vẫn ở giai đoạn 3, nhưng sẽ là loại nguồn mới trong cùng danh sách này.

## 2. Quyết định thiết kế

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Loại nguồn | Cửa sổ (theo ứng dụng và tiêu đề), cả màn hình, một ứng dụng (mọi cửa sổ của nó) | Ba kiểu bộ lọc sẵn có của ScreenCaptureKit |
| Số nguồn chụp cùng lúc | Chỉ chụp nguồn **đang có mặt trong một cảnh** (đang lên màn hoặc đang xem trước); tối đa 2 nguồn chụp đồng thời, nguồn thứ ba báo "Đang dùng hết 2 nguồn bắt hình" | Mỗi luồng chụp tốn GPU và WindowServer; số đo TZ.1 cho thấy máy đã căng khi Zoom chia sẻ |
| Tần số chụp | 30 khung mỗi giây mặc định; chọn 15 hoặc 60 theo từng nguồn | Trang chiếu Keynote 15 là đủ; video trong trình duyệt cần 30 |
| Nhận lại cửa sổ | Lưu mã gói ứng dụng (`bundleIdentifier`), tiêu đề lần cuối và kích thước. Khi cần: khớp đúng tiêu đề, không có thì cửa sổ lớn nhất của ứng dụng đó, không có nữa thì nguồn ở trạng thái "chờ cửa sổ" và tự nối khi cửa sổ xuất hiện | Quy tắc 0b: rớt rồi có lại thì chạy tiếp, không bấm gì |
| Nguồn chưa sẵn sàng hoặc mất giữa chừng | Lớp giữ khung cuối tối đa 5 giây rồi trống (trong suốt); các lớp khác không đổi; cảnh báo ở màn điều khiển; có lại thì tự hiện | Cô lập lỗi; khác media tĩnh ở chỗ hình cũ để lâu sẽ gây hiểu lầm |
| Con trỏ chuột | Mặc định ẩn; bật theo từng nguồn | Chiếu Keynote không cần con trỏ, hướng dẫn phần mềm thì cần |
| Tiếng của nguồn | Không bắt tiếng trong task này | Tiếng ứng dụng thuộc lõi âm thanh giai đoạn 3; ghi rõ để người dùng không chờ |
| Không tự chụp chính Hệ thống | Loại cửa sổ của Hệ thống và Cửa sổ phát khỏi danh sách chọn; chụp cả màn hình thì loại trừ cửa sổ của Hệ thống khỏi bộ lọc | Tránh hiệu ứng gương vô hạn |
| Nội dung riêng tư | Chụp cả màn hình có nhãn cảnh báo "Mọi thứ trên màn này sẽ lên màn chiếu, kể cả thông báo" và không bao giờ là lựa chọn mặc định | Tin nhắn riêng hiện trên màn LED là sự cố thật |

## 3. PR 1 (Linux): lõi

Không sửa `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`: `InputSourceID`, `InputRef`, `setInputLive`, `LayerState.input` đã đủ. Phần thêm:

```swift
// CoreModel/Input/InputSource.swift (tệp mới)
public struct InputSource: Sendable, Hashable, Codable, Identifiable {
    public var id: InputSourceID                 // "zoom-window" giữ nguyên cho Nguồn Zoom; nguồn mới: "capture-<uuid>"
    public var name: String
    public var kind: Kind
    public var crop: UnitRect
    public var frameRate: Int                    // 15, 30, 60; giá trị khác kẹp về 30
    public var showsCursor: Bool
    public enum Kind: Sendable, Hashable, Codable {
        case window(bundleID: String, lastTitle: String, lastSize: PixelSize?)
        case application(bundleID: String)
        case display(stableID: String)           // định danh bền của màn hình, không phải số thứ tự
    }
}

public struct InputSourceList: Sendable, Hashable, Codable {   // lưu trong cài đặt ứng dụng, không trong thư viện
    public var sources: [InputSource]
    public static let maxSources = 12
    public mutating func upsert(_:), remove(_:), rename(_:to:)
}

// Chọn cửa sổ khớp nhất; hàm thuần, test được trên Linux
public struct WindowCandidate: Sendable, Hashable { public var bundleID: String; public var title: String; public var size: PixelSize; public var isOnScreen: Bool }
public enum WindowMatcher { public static func bestMatch(for kind: InputSource.Kind, among: [WindowCandidate]) -> WindowCandidate? }

// Nguồn nào cần chụp lúc này
public enum InputDemand { public static func required(program: RenderScene?, broadcast: RenderScene?, preview: RenderScene?, limit: Int) -> (active: [InputSourceID], denied: [InputSourceID]) }
```

- Vì sao lưu ở cài đặt ứng dụng chứ không ở thư viện: cửa sổ và màn hình là thứ của **máy này**, không đi theo thư viện sang máy khác. Cảnh đầu ra và trang trỏ tới `InputSourceID`; máy không có nguồn đó thì vùng trống kèm cảnh báo.
- `ShowContentProvider.inputRef(for:)` (đã có từ TZ.3) trả `InputRef` từ danh sách này.
- TD.8 (Kiểm tra trước buổi nhóm): thêm phép kiểm "nguồn vào được dùng trong chương trình hoặc Cảnh đầu ra mà không có trong danh sách" (mức Nên sửa), nếu TD.8 PR 1 đã merge; chưa thì ghi vào TD.8 PR 2.
- Test: khứ hồi JSON; JSON có `kind` lạ bị bỏ từng phần tử; `WindowMatcher` (đúng tiêu đề; tiêu đề đổi thì cửa sổ lớn nhất; ứng dụng chưa mở; hai cửa sổ cùng tiêu đề; cửa sổ thu nhỏ); `InputDemand` (không dùng thì không chụp; ba nguồn với giới hạn 2: hai nguồn ở cảnh đầu ra chính được ưu tiên hơn nguồn chỉ ở xem trước); trần 12 nguồn; chuỗi tiêu đề 10.000 ký tự và ký tự điều khiển không làm sập.
- `docs/thuat-ngu.md`: "Nguồn bắt hình | `InputSource` với `kind` `.window`, `.application`, `.display`". `.changes/tz4-loi-nguon-bat-hinh.md` (`minor`).

## 4. PR 2 (Mac): chụp và giao diện

- `WindowCaptureSource` của TZ.3 tổng quát hoá thành `ScreenCaptureSource` nhận `InputSource.Kind`: `SCContentFilter` cho cửa sổ, ứng dụng, màn hình (loại trừ cửa sổ của Hệ thống). Một `SCStream` mỗi nguồn đang cần theo `InputDemand`; nguồn thôi cần thì dừng luồng sau 2 giây (tránh bật tắt liên tục khi lướt qua các trang).
- **Độ bền (bắt buộc):** mọi lời gọi ScreenCaptureKit ở hàng đợi riêng có thời hạn 5 giây; `SCStream` báo lỗi hoặc dừng thì thử lại với nhịp lùi dần 1, 2, 5 giây rồi mỗi 5 giây, không bao giờ chặn luồng chính hay vòng dựng hình; ứng dụng nguồn thoát, cửa sổ đóng, màn hình bị rút: xử lý theo bảng mục 2 và tự nối lại khi có lại. Quyền Ghi màn hình bị thu hồi giữa chừng: nguồn về "chưa được phép" kèm nút mở Cài đặt hệ thống, Hệ thống không treo.
- Giao diện: nguồn hiện thành thẻ trong khung Media (bộ lọc "Nguồn vào", theo mẫu T1.17 đã duyệt), có hình xem trước sống ở 5 khung mỗi giây **chỉ khi khung Media đang hiện bộ lọc đó**. Thêm nguồn: bảng chọn của hệ thống (`SCContentSharingPicker`) nếu dùng được trên macOS 15, để người dùng chọn bằng giao diện quen thuộc của Apple; đặt tên, cắt (dùng lại công cụ cắt của TZ.3), tần số, con trỏ. Phần giao diện nào chưa có trong mẫu `design/` đã duyệt thì dựng mẫu trước và chờ Phuoc duyệt.
- Nguồn Zoom của TZ.3 chuyển vào danh sách này khi nâng cấp (giữ `id` `zoom-window`, vùng cắt đã lưu), bài trợ giúp Zoom không đổi.
- Đo và ghi vào mô tả PR: CPU, GPU, WindowServer và khung rớt của đầu ra chính khi chụp 1 và 2 nguồn 1080p ở 30 khung mỗi giây, có và không có Zoom đang họp. Vượt tiêu chí hai mức thì hạ mặc định xuống 15 khung mỗi giây và báo coordinator.

### Danh sách thử tay trên Mac

1. Thêm nguồn từ một cửa sổ Safari đang phát video, đưa lên Nền: hình chạy trên màn LED, chữ bài hát vẫn đổi trang bình thường.
2. Cắt bỏ thanh địa chỉ của Safari: màn LED chỉ còn nội dung trang.
3. Đóng cửa sổ Safari: sau 5 giây lớp trống, các lớp khác không đổi, có cảnh báo. Mở lại cùng trang: hình tự hiện, không bấm gì.
4. Thoát hẳn Safari rồi mở lại: như bước 3.
5. Thêm nguồn "cả màn hình" của màn điều khiển: có nhãn cảnh báo; hình trên LED không chứa cửa sổ của Hệ thống.
6. Dùng ba nguồn cùng lúc trong một Cảnh đầu ra: nguồn thứ ba báo đang dùng hết.
7. Tắt quyền Ghi màn hình trong Cài đặt hệ thống khi đang chụp: Hệ thống không treo, nguồn báo chưa được phép.
8. Keynote đang trình chiếu ở một cửa sổ: đưa lên Lớp phủ ở góc phải bằng vùng trong Cảnh đầu ra.
9. Khung rớt của đầu ra chính trong 2 phút có một nguồn 30 khung mỗi giây: ghi số.

## 5. Không làm trong task này

Camera, thẻ thu hình, NDI (giai đoạn 3); tiếng của ứng dụng nguồn; bắt màn của máy khác qua mạng (dùng ứng dụng nhận sẵn có rồi bắt cửa sổ của nó); khoá màu.
