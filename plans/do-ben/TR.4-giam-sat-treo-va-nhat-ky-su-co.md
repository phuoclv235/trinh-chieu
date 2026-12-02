# TR.4 Giám sát treo và nhật ký sự cố cục bộ

**Model:** Opus 5.5 · **Nguồn:** `plans/do-ben/README.md` mục 3; lời Phuoc 2026-12-01: "chạy mượt, chống treo, crash" · **Phụ thuộc:** TR.1, TR.2 PR 1 (cờ thoát sạch của `ShowJournal`) · **Ước lượng:** PR 1 lõi 1 ngày rưỡi, PR 2 Mac 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac · **Chia PR:** hai PR. Không đụng tệp nguy hiểm, không thêm thư viện (MetricKit là của Apple).

Mục tiêu: khi Hệ thống đứng hình dù chỉ một phần mười giây, ta **biết** được (lúc nào, bao lâu, đang làm gì) mà không cần Phuoc nhớ lại và kể. Mọi thứ lưu trên máy, **không gửi đi đâu**. Task này không sửa nguyên nhân treo; nó cho số liệu để các task khác sửa đúng chỗ.

## 1. Phương án

### 1.1 Cách phát hiện luồng chính bị nghẽn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Luồng canh gửi "nhịp" vào luồng chính mỗi 50 ms rồi đo thời gian trả lời | Dễ viết | Đánh thức luồng chính 20 lần mỗi giây kể cả khi đứng yên: đi ngược T1.16 (CPU cảnh tĩnh) |
| **B. Gắn bộ quan sát vào vòng chạy của luồng chính (`CFRunLoopObserver`): ghi mốc lúc bắt đầu xử lý và lúc về nghỉ; luồng canh chỉ đọc hai mốc đó** | Luồng chính không bị đánh thức thêm lần nào; chi phí mỗi vòng là hai lần ghi số nguyên tử | Chỉ thấy việc chạy trong vòng chạy chính (đủ cho ứng dụng AppKit) |
| C. Chỉ dùng MetricKit | Không viết gì nhiều, có ngăn xếp | Báo cáo tới trễ (thường lần mở sau hoặc hôm sau), không biết lúc đó đang chiếu gì |

**Chọn B để biết ngay và biết ngữ cảnh, cộng C để có ngăn xếp.**

### 1.2 Lấy "đang làm gì" lúc nghẽn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Luồng canh tạm dừng luồng chính và tự dò ngăn xếp (Mach `thread_suspend`) | Có ngăn xếp tức thì | Mã mức thấp, dễ tự gây treo hoặc sập đúng lúc đang gặp sự cố; đi ngược mục tiêu |
| **B. Dấu việc: các việc nặng trên luồng chính tự đặt một nhãn ("mở thư viện", "lưu bài hát", "nhập tệp"); luồng canh đọc nhãn đang mở, kèm 20 lệnh gần nhất** | An toàn tuyệt đối, đọc được ngay bằng tiếng Việt | Việc nào chưa gắn nhãn thì chỉ ghi "không rõ"; phải gắn dần |
| C. Ngăn xếp từ MetricKit (`MXHangDiagnostic`) | Chính xác tới hàm | Tới trễ |

**Chọn B cộng C.** Nghẽn có nhãn "không rõ" lặp lại là tín hiệu cần gắn thêm nhãn.

### 1.3 Phím chiếu khẩn khi giao diện nghẽn (README mục 3 yêu cầu xét)

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Bắt phím ở luồng riêng (`CGEventTap` hoặc IOHID) để `F1`, sang trang chạy được cả khi luồng chính đứng | Bấm được trong lúc treo | Cần quyền "Giám sát đầu vào" của macOS (bắt phím toàn hệ thống: nặng về riêng tư, dễ bị từ chối); `ShowController` đang gắn với luồng chính nên phải viết đường lệnh thứ hai chạy song song, tức thêm một chỗ có thể sai trong phần lõi |
| **B. Không làm lúc này. Giữ luồng chính không bao giờ nghẽn (quy tắc mục 5), đầu ra đã chạy ở luồng riêng nên hình không đứng; dùng số liệu của chính task này để quyết sau** | Không thêm quyền, không thêm đường lệnh thứ hai | Nếu luồng chính nghẽn thật thì phím phải chờ hết nghẽn |

**Chọn B.** Điều kiện mở lại: nhật ký sự cố của hai buổi nhóm thật có nghẽn trên 1 giây trong lúc đang chiếu. Khi đó viết đặc tả riêng.

## 2. PR 1 (Linux): lõi thuần

Trong `CoreModel/Diagnostics/` (kiểu dữ liệu, bộ phát hiện) và `LibraryStore` (ghi tệp).

```swift
public enum IncidentKind: String, Sendable, Codable {
    case hitch          // luồng chính nghẽn từ 100 ms tới dưới 2 giây
    case stall          // luồng chính nghẽn từ 2 giây
    case renderStall    // một đầu ra không ra khung mới quá 500 ms khi đang cần vẽ
    case uncleanExit    // lần chạy trước không thoát sạch (crash, buộc thoát, mất điện)
    case crashReport    // MetricKit báo crash
    case hangReport     // MetricKit báo treo
}

public struct IncidentRecord: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var kind: IncidentKind
    public var startedAt: Date
    public var duration: Double?            // giây
    public var activity: String?            // nhãn việc đang mở, nil là không rõ
    public var recentCommands: [String]     // tối đa 20 tên loại lệnh, mới nhất ở cuối
    public var mode: String?                // "live", "editor", "rehearsal"
    public var isShowing: Bool              // có đầu ra đang chiếu nội dung
    public var appVersion: String
    public var osVersion: String
    public var attachment: String?          // tên tệp MetricKit kèm theo, nếu có
    public var count: Int                   // số lần gộp (xem giới hạn tần suất)
}
```

- **Riêng tư (bắt buộc):** bản ghi **không** chứa lời bài hát, câu Kinh Thánh, tên bài, tên tệp, đường dẫn, tên Hội Thánh, lời phiên dịch. `recentCommands` chỉ là tên loại lệnh (`goLive`, `next`, `clearLayer`), không có tham số. Có test dò: chạy một phiên với nội dung mang chuỗi đánh dấu, tệp nhật ký không chứa chuỗi đó.
- `StallDetector` (kiểu giá trị, không đồng hồ thật): `mutating func observe(busySince: TimeInterval?, now: TimeInterval) -> [StallEvent]` với ngưỡng trong `Limits` (`hitch` 0,1, `stall` 2,0, `renderStall` 0,5). Phát `began` một lần khi vượt 2 giây (để ghi **ngay trong lúc còn treo**, phòng khi không bao giờ hết) và `ended(duration)` khi hết. Nghẽn 100 ms tới 2 giây chỉ ghi khi hết.
- **Giới hạn tần suất:** `hitch` cùng nhãn việc trong 10 giây gộp vào một bản ghi (`count` tăng, `duration` giữ giá trị lớn nhất); tối đa 200 bản ghi mỗi lần chạy, sau đó chỉ ghi `stall` trở lên. Nhật ký không được tự trở thành nguồn gây khựng.
- `CommandBreadcrumbs`: bộ đệm vòng 20 tên lệnh, ghi không cấp phát bộ nhớ trên đường nóng; `ShowController` gọi qua một giao thức `CommandObserving` tuỳ chọn (mặc định không có, không đổi hành vi, không đụng tệp nguy hiểm).
- `ActivityMarker`: `begin(_ name: StaticString) -> Token`, `end(Token)`; lồng nhau được, đọc từ luồng khác an toàn. Chỉ nhận `StaticString` để không ai lỡ đưa nội dung người dùng vào.
- `IncidentLog` (trong `LibraryStore`, thư mục `diagnostics/` cạnh thư mục thiết lập của ứng dụng, **không** nằm trong thư viện để không theo gói mang đi):
  - Mỗi bản ghi một dòng JSON trong `incidents.jsonl`; ghi nối thêm ở hàng đợi nền, không bao giờ trên luồng gọi; xoay tệp khi quá 1 MB, giữ 3 tệp; bỏ bản ghi quá 60 ngày khi mở.
  - Đọc khoan dung: dòng hỏng, cụt, tệp 0 byte, tệp là thư mục, không có quyền ghi, đĩa đầy: không ném lỗi ra ngoài, không sập, mất bản ghi đó là hết.
  - `summary(since:) -> IncidentSummary` (số lượng theo loại, lần nặng nhất, nhãn việc hay gặp nhất) cho thông báo lúc mở.
  - `exportBundle(to:)`: gom `incidents*.jsonl` và các tệp MetricKit thành một tệp ZIP (dùng bộ ZIP sẵn có của gói mang đi) để **người dùng tự tay** gửi cho người phát triển khi muốn.
- Test: ngưỡng đúng biên (99, 100, 1999, 2000 ms); treo không bao giờ hết vẫn có bản ghi `began`; gộp tần suất; trần 200; xoay tệp; toàn bộ biến thể tệp hỏng của `CorruptCorpus` (khi TR.6 PR 1 đã có, nếu chưa thì tự tạo 6 biến thể); 8 luồng ghi đồng thời sạch dưới Thread Sanitizer; test riêng tư ở trên; đo: `ActivityMarker.begin/end` và ghi `CommandBreadcrumbs` dưới 200 ns mỗi lần ở p95 (tách bước đo hiệu năng như quy ước).

## 3. PR 2 (Mac): gắn vào ứng dụng

- `MainThreadWatchdog`: `CFRunLoopObserver` trên vòng chạy chính (các chế độ thường dùng, gồm cả lúc kéo chuột và lúc mở menu) ghi mốc bận và rảnh bằng số nguyên tử; một luồng canh ưu tiên thấp thức mỗi 50 ms, đưa mốc vào `StallDetector`, ghi `IncidentLog`. Máy ngủ rồi thức và lúc trình gỡ lỗi dừng chương trình không tính là nghẽn (so đồng hồ liên tục với đồng hồ thức; chênh thì bỏ mẫu).
- **Vòng dựng hình:** mỗi đầu ra đã có bộ đếm khung; luồng canh đọc mốc khung cuối, đầu ra đang cần vẽ mà quá 500 ms không có khung thì ghi `renderStall` và báo `SourceHealth`. Không thêm khoá nào vào vòng dựng hình.
- **Gắn nhãn việc** cho các việc đồng bộ còn lại trên luồng chính (rà bằng tìm kiếm mã): mở và lập chỉ mục thư viện, lưu tài liệu, nhập tệp, dựng danh sách thẻ trang lớn, mở Cài đặt, áp Cảnh đầu ra. Danh sách đã gắn ghi trong mô tả PR.
- **MetricKit:** đăng ký nhận `MXDiagnosticPayload` (crash, treo, CPU, ghi đĩa); lưu JSON gốc vào `diagnostics/metrickit/` (giữ 20 tệp mới nhất) và thêm một `IncidentRecord` tóm tắt. Thread code kiểm tài liệu hiện hành của Apple về MetricKit trên macOS 15 trước khi viết; phần nào macOS không cấp thì ghi vào điểm lệch, không tự viết bộ bắt crash thay thế.
- **Thoát không sạch:** lúc mở, cờ của `ShowJournal` (TR.2) cho biết lần trước không thoát sạch thì ghi `uncleanExit` kèm 20 lệnh cuối lấy từ sổ.
- **Báo cho người trực** (chỉ dùng thành phần cảnh báo sẵn có của `WarningCenter`, không thêm màn hình mới):
  - Lúc mở, nếu lần chạy trước có `stall`, `renderStall`, `uncleanExit` hoặc `crashReport`: một cảnh báo nhẹ, ví dụ "Lần chạy trước Hệ thống bị đứng 3 giây lúc 10:42 khi đang lưu bài hát." kèm nút "Mở thư mục chẩn đoán". Tự tắt khi bấm đóng; không hiện lại cho cùng sự cố.
  - **Trong lúc đang chiếu không hiện gì** vì sự cố `hitch`; `stall` vừa hết thì hiện một cảnh báo nhẹ sau khi luồng chính chạy lại.
  - Trình đơn Trợ giúp: "Mở thư mục chẩn đoán" và "Xuất gói chẩn đoán…". Chữ ở cả hai chỗ ghi rõ "Dữ liệu này chỉ nằm trên máy của bạn."
- **Lệnh thử ẩn** (chỉ bản dựng thử, bật bằng biến môi trường): chặn luồng chính N giây, để nghiệm thu.
- **Chi phí:** đo trước và sau trên MacBook với cảnh tĩnh: CPU của Hệ thống tăng không quá 0,1 điểm phần trăm, không có lần đánh thức luồng chính nào thêm (ghi số vào mô tả PR, dùng cho T1.16).

### Danh sách thử tay trên Mac

1. Đang chiếu bài hát có video nền, chạy lệnh thử chặn luồng chính 3 giây: màn LED vẫn chạy video không khựng; hết 3 giây có cảnh báo nhẹ; tệp nhật ký có một dòng `stall` khoảng 3 giây.
2. Chặn 300 ms năm lần liên tiếp: nhật ký có **một** dòng `hitch` với `count` là 5, màn điều khiển không hiện gì.
3. Buộc thoát (`⌥⌘Esc`) khi đang chiếu, mở lại: cảnh báo "lần chạy trước không thoát sạch", nút mở đúng thư mục.
4. Gập máy cho ngủ 1 phút rồi mở: không có bản ghi nghẽn giả.
5. Mở một thư viện lớn: nếu có nghẽn thì nhãn là "mở thư viện", không phải "không rõ".
6. "Xuất gói chẩn đoán…": ra một tệp ZIP; mở ra không thấy lời bài hát, tên bài hay tên tệp media nào.
7. Đổi quyền thư mục chẩn đoán thành chỉ đọc rồi lặp bước 1: Hệ thống không sập, không khựng thêm.
8. Rút mạng suốt các bước trên: mọi thứ như cũ (không có gì cần mạng).

## 4. Tiêu chí nghiệm thu

1. Test PR 1 xanh ở `core` và `tsan`; độ phủ phần mới không dưới 90.
2. Tám bước thử tay đạt; tiêu chí chính của README: chặn luồng chính 3 giây, đầu ra không rớt khung (số khung rớt đo bằng bộ đếm sẵn có ghi vào mô tả PR), sự cố được ghi.
3. Không có đường mạng nào được thêm; `docs/kien-truc.md` ghi mục "Chẩn đoán cục bộ" nêu rõ dữ liệu gì được ghi và không ghi.
4. `docs/thuat-ngu.md`: "Nhật ký sự cố | `IncidentLog`". `plans/CHECKLIST.md`, `.changes/tr4-giam-sat-treo.md` (`minor`).

## 5. Không làm trong task này

Gửi chẩn đoán về máy chủ, bắt phím ở luồng riêng (mục 1.3), tự dò ngăn xếp luồng khác, màn hình xem nhật ký trong ứng dụng (cần mẫu `design/`), tự khởi động lại khi treo (thuộc TR.3 nếu Phuoc chọn), sửa các chỗ gây nghẽn tìm được (mỗi chỗ thành một dòng ở `plans/feedback-queue.md` hoặc một task riêng).
