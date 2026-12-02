# TP.6 Phụ đề gốc của Zoom

**Model:** Opus 5.5 · **Phụ thuộc:** TP.3a (đã merge), TP.3b PR 2 (dùng chung cách gọi mạng và máy chủ giả trong test) · **Ước lượng:** 2 ngày · **Chạy:** Linux · **Chia PR:** một PR lõi. Phần giao diện (ô dán mã, đèn trạng thái) thuộc TP.4. Không thêm thư viện.

Người dự họp trên Zoom bật nút "CC" của chính Zoom và thấy phụ đề dịch, không cần nhìn Cửa sổ phát. Zoom cho bên thứ ba gửi phụ đề vào cuộc họp qua một địa chỉ riêng của từng cuộc họp (chủ phòng bấm "Sao chép mã API" trong mục phụ đề của Zoom).

## 1. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Gửi từng dòng phụ đề đã chốt qua mã API phụ đề của Zoom** | Không cần SDK, không đăng ký ứng dụng với Zoom; người xem tự bật tắt, tự chỉnh cỡ chữ; chữ không bị nén như hình | Zoom chỉ nhận **một** dòng chữ chung cho cả phòng (một ngôn ngữ); dòng đã gửi không sửa được; chủ phòng phải dán mã mỗi cuộc họp (mã đổi theo cuộc họp) |
| B. Chỉ dùng phụ đề vẽ trên Cửa sổ phát (TP.5) | Không thêm việc; đúng kiểu chữ của ta | Che hình; người xem không tắt được; Zoom nén làm chữ nhỏ bị nhoè |
| C. Ứng dụng Zoom (Zoom Apps hoặc Meeting SDK) | Nhiều ngôn ngữ, sửa được dòng | Phải đăng ký và được Zoom duyệt, công lớn, lệ thuộc Zoom |

**Chọn A, chạy song song với B** (B là việc của TP.5). Người trực chọn bật một trong hai hoặc cả hai.

## 2. Quyết định thiết kế

1. **Ngôn ngữ gửi:** đúng ngôn ngữ đang đặt cho "Cửa sổ phát và Zoom" trong Cài đặt Phiên dịch (mẫu `design/settings-translation.html` đã có ô này). Không thêm cài đặt mới.
2. **Chỉ gửi dòng đã chốt** lấy từ `CaptionFrame` của ngôn ngữ đó; không gửi bản nháp. Mỗi `CaptionLine.id` gửi **đúng một lần**: nếu `DraftStabilizer` sửa lại cụm đó sau khi đã gửi thì bản sửa bị bỏ (Zoom không cho sửa). Chấp nhận, ghi vào bài trợ giúp.
3. **Dòng Kinh Thánh nguyên văn** (`origin` là Kinh Thánh) gửi như dòng thường, cắt theo giới hạn độ dài ở mục 3.
4. **Mã API là bí mật của cuộc họp:** chỉ giữ trong bộ nhớ của phiên, không ghi đĩa, không vào nhật ký, không vào thông báo lỗi (nhật ký chỉ ghi tên máy chủ). Tắt Hệ thống là mất; cuộc họp sau dán lại.
5. **Chỉ nhận địa chỉ của Zoom:** `https`, tên máy chủ kết thúc bằng `.zoom.us` hoặc `.zoomgov.com`, có tham số `id`. Thứ khác bị từ chối ngay khi dán, kèm lời báo rõ. Đây là chặn việc dán nhầm một địa chỉ lạ rồi gửi lời buổi nhóm ra đó.
6. **Lỗi của Zoom không được chạm phần còn lại:** bộ gửi chạy riêng, chỉ đọc khung phụ đề; hỏng thì phụ đề trên màn và trang điện thoại vẫn chạy.

## 3. Thiết kế

Trong target chứa phần mạng của `LiveCaption` (cùng chỗ với `ClaudeTranslator` của TP.3b PR 2):

```swift
public struct ZoomCaptionEndpoint: Sendable, Hashable {
    public init(pasted: String) throws(ZoomCaptionError)   // cắt khoảng trắng, kiểm theo quyết định 5
    public var host: String                                 // để hiển thị và ghi nhật ký
    func postURL(seq: Int, languageTag: String) -> URL      // thêm seq và lang vào địa chỉ đã dán
    func seqURL() -> URL                                    // địa chỉ hỏi số thứ tự cuối
}

public enum ZoomCaptionError: Error, Sendable, Hashable {
    case notAZoomAddress, malformed, rejected(status: Int), meetingEnded, network
}

public enum ZoomCaptionStatus: Sendable, Hashable {
    case idle                         // chưa dán mã
    case sending(sent: Int)           // đang chạy, số dòng đã gửi
    case retrying(since: Date)        // lỗi tạm, đang thử lại
    case stopped(ZoomCaptionError)    // dừng hẳn, cần người trực làm gì đó
}

public protocol HTTPPosting: Sendable {                     // nếu TP.3b PR 2 đã có giao thức tương đương thì dùng lại, không tạo cái thứ hai
    func send(_ request: URLRequest, timeout: TimeInterval) async throws -> (Data, Int)
}

public actor ZoomCaptionSender {
    public struct Limits: Sendable, Hashable {
        public var maxLineLength = 200        // ký tự; dòng dài hơn cắt ở ranh giới từ thành nhiều lần gửi
        public var minInterval = 0.3          // giây giữa hai lần gửi
        public var requestTimeout = 3.0
        public var maxQueue = 8               // quá thì bỏ dòng cũ nhất chưa gửi
        public var maxAge = 8.0               // dòng chờ lâu hơn thì bỏ: chữ trễ vô ích
        public var retryDelays = [0.5, 1, 2]  // rồi mỗi 5 giây
    }
    public init(http: any HTTPPosting, clock: any CaptionClock, limits: Limits = .init())
    public nonisolated let statuses: AsyncStream<ZoomCaptionStatus>
    public func setEndpoint(_ endpoint: ZoomCaptionEndpoint?)     // nil: dừng và xoá mã khỏi bộ nhớ
    public func setLanguage(_ language: CaptionLanguage)
    public func update(frame: CaptionFrame)                       // gọi mỗi khi phiên có khung mới
    public func reset()                                           // phiên Tắt: xoá hàng chờ, giữ mã
}
```

- **Giao thức của Zoom:** theo hiểu biết của tôi (**chưa đọc lại nguồn**): gửi `POST` tới địa chỉ đã dán, thêm `&seq=<số tăng dần>&lang=<mã, ví dụ en-US, vi-VN>`, thân là chữ thuần UTF-8 với `Content-Type: text/plain`; có một địa chỉ `/seq` trả số thứ tự cuối Zoom đã nhận. **Thread code phải đọc tài liệu hiện hành của Zoom về "third-party closed captioning API" trước khi viết** và ghi các điểm lệch vào mô tả PR. Nếu tài liệu khác hẳn mô tả này (ví dụ Zoom đã bỏ đường này), dừng và báo coordinator.
- **Số thứ tự:** lúc đặt mã, hỏi địa chỉ `seq` một lần để nối tiếp (trường hợp Hệ thống mở lại giữa cuộc họp); hỏi không được thì bắt đầu từ 1 theo đồng hồ (số giây kể từ nửa đêm nhân 10) để không lùi. Một lần gửi thất bại rồi thử lại dùng **cùng** số thứ tự.
- **Thử lại:** lỗi mạng, quá hạn, 5xx, 429: theo `retryDelays`, trạng thái `retrying`; dòng quá `maxAge` bị bỏ khi tới lượt. 400 với một dòng: bỏ dòng đó, đi tiếp. 401, 403, 404 hoặc Zoom báo cuộc họp đã kết thúc: `stopped`, **không gửi nữa** cho tới khi dán mã mới.
- **Mã ngôn ngữ:** bảng nhỏ `CaptionLanguage` sang mã Zoom nhận (`vi` thành `vi-VN`, `en` thành `en-US`); ngôn ngữ không có trong bảng thì không gửi tham số `lang`.
- **Riêng tư:** thân yêu cầu chỉ có chữ phụ đề. Không tên Hội Thánh, không thông tin máy. `docs/kien-truc.md` ghi thêm đường mạng ra `*.zoom.us`, chỉ khi người trực đã dán mã.
- **Nối với phiên:** tầng ứng dụng (TP.4) gọi `update(frame:)` cùng chỗ đang gọi `CaptionBroadcastHub.update(frame:)`. Trong PR này, thêm cờ `--zoom-url` cho công cụ `caption-replay` để người có cuộc họp Zoom thật tự thử bằng tay (địa chỉ lấy từ tham số dòng lệnh, không lưu).

## 4. Test (máy chủ giả trong tiến trình, không gọi Zoom thật trong CI)

- `ZoomCaptionEndpoint`: địa chỉ Zoom hợp lệ; `http`; máy chủ lạ; máy chủ giả dạng (`zoom.us.example.com`, `evilzoom.us`); thiếu `id`; chuỗi rỗng, 10.000 ký tự, có xuống dòng; địa chỉ đã có sẵn `seq` hoặc `lang` (ghi đè, không lặp tham số).
- Mỗi dòng gửi một lần dù khung lặp lại 100 lần; bản sửa của dòng đã gửi không gửi lại; đổi ngôn ngữ giữa chừng chỉ gửi dòng mới.
- Thứ tự và số thứ tự tăng đều; thử lại giữ nguyên số; nối tiếp từ số của địa chỉ `seq`.
- Dòng 600 ký tự cắt thành 3 lần gửi ở ranh giới từ; chữ tiếng Việt có dấu tổ hợp không bị cắt giữa ký tự.
- 500 liên tiếp rồi thành công; quá hạn; 429; 403 thì dừng hẳn và không còn yêu cầu nào sau đó (đếm); hàng chờ đầy bỏ dòng cũ; dòng quá tuổi bị bỏ.
- Mã API không xuất hiện trong bất kỳ chuỗi mô tả lỗi, trạng thái hay nhật ký nào (test dò chuỗi).
- 20 hạt giống khung ngẫu nhiên xen lỗi mạng ngẫu nhiên: không sập, không treo (mỗi test có thời hạn), sạch dưới Thread Sanitizer.

## 5. Tiêu chí nghiệm thu

1. Test mục 4 xanh ở `core` và `tsan`; độ phủ phần mới không dưới 90.
2. Bộ gửi hỏng hoặc Zoom không trả lời: `CaptionSession` và `CaptionBroadcastHub` không chậm đi (test đo: `update(frame:)` trả về dưới 1 ms khi máy chủ giả treo).
3. `docs/thuat-ngu.md`: "Phụ đề gốc của Zoom | `ZoomCaptionSender`". `plans/CHECKLIST.md`, `.changes/tp6-phu-de-goc-zoom.md` (`minor`).
4. Thử tay một lần với cuộc họp Zoom thật (Phuoc hoặc thread Mac, bằng `caption-replay --zoom-url`): dòng hiện trong nút CC của Zoom, đúng dấu tiếng Việt; ghi độ trễ quan sát được vào `docs/ket-qua-ban-thu-phien-dich.md`. Bước này không chặn merge PR lõi.

## 6. Không làm trong task này

Giao diện dán mã và đèn trạng thái (TP.4), nhiều ngôn ngữ cùng lúc trên Zoom, sửa dòng đã gửi, lấy mã tự động bằng tài khoản Zoom (cần đăng ký ứng dụng), phụ đề cho Meet và Teams, lưu bản chép lời.
