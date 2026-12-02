# TD.8 Kiểm tra trước buổi nhóm

**Model:** Opus 5.5 · **Nguồn:** ĐC8 (`docs/doi-chieu-tinh-nang.md` mục 4.1), đề xuất 13 (`docs/de-xuat.md`), quy tắc độ bền (`plans/do-ben/README.md` mục 5) · **Phụ thuộc:** không (PR 1); PR 2 cần mẫu `design/` được Phuoc duyệt · **Ước lượng:** PR 1 lõi 1,5 ngày, PR 2 Mac 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 4) · **Chia PR:** hai PR. Không đụng tệp nguy hiểm, không thêm thư viện.

Một nút: Hệ thống quét chương trình sắp chạy và máy, trả về một danh sách ngắn những thứ sẽ hỏng trong buổi nhóm, mỗi dòng có cách sửa. Mục đích là lỗi lộ ra tối thứ Bảy thay vì sáng Chúa Nhật.

## 1. Quyết định thiết kế

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Chạy khi nào | Khi bấm nút "Kiểm tra trước buổi nhóm"; tự chạy lặng lẽ khi nạp một chương trình (chỉ phần nội dung, không phần máy) | Phương án tự chạy liên tục: ưu là luôn mới, khuyết là tốn máy và làm người trực quen mắt bỏ qua. Chọn chạy theo yêu cầu cộng một lần khi nạp |
| Mức độ | Ba mức: **Chặn** (chắc chắn hỏng trên màn: media thiếu, bài bị xoá), **Nên sửa** (có thể xấu: phông thiếu sẽ thay phông, video không có codec giải bằng phần cứng), **Biết thôi** (tải máy, pin) | Danh sách ngắn, thứ nặng nhất lên đầu; ĐC8 dặn không thành bảng lỗi dài |
| Số dòng | Gộp theo loại: "3 mục thiếu media" là một dòng mở ra được | Người trực đọc trong 10 giây |
| Có tự sửa không | Không tự sửa. Mỗi dòng có một hành động: "Tới mục", "Chọn lại tệp", "Mở Cài đặt đầu ra" | Không đổi chương trình sau lưng người soạn |
| Có chặn chiếu không | Không bao giờ. Kết quả chỉ là thông tin | Giữa buổi nhóm, người trực quyết, không phải Hệ thống |
| Kiểm video kỹ tới đâu | Mở tệp và giải mã **khung đầu và một khung giữa** ở nền, có thời hạn 5 giây mỗi tệp; không giải mã cả tệp | Bắt được đa số tệp hỏng mà cả chương trình vẫn quét xong dưới 10 giây |

## 2. Các phép kiểm

| Nhóm | Phép kiểm | Mức | PR |
| --- | --- | --- | --- |
| Nội dung | Mục trỏ tới bài hát, bài trình chiếu, media, nhạc của mục không còn trong thư viện | Chặn | 1 |
| Nội dung | Mục Kinh Thánh: bản dịch chưa nhập; địa chỉ không phân giải được | Chặn | 1 |
| Nội dung | Bài không có trang nào; trang có ô chữ rỗng toàn bộ | Nên sửa | 1 |
| Nội dung | Mẫu, Cảnh đầu ra mà mục hoặc đầu ra đang trỏ tới không còn | Nên sửa | 1 |
| Nội dung | Tệp media có bản ghi nhưng tệp trên đĩa thiếu hoặc 0 byte (media liên kết từ NAS: ổ chưa gắn) | Chặn | 1 |
| Nội dung | Chữ tràn ô ở cỡ nhỏ nhất của tự co chữ | Nên sửa | 1 |
| Nội dung | Thời lượng dự kiến cộng lại vượt giờ kết thúc dự kiến (nếu chương trình có) | Biết thôi | 1 |
| Máy | Phông dùng trong chương trình không cài trên máy | Nên sửa | 2 |
| Máy | Video, ảnh, nhạc: mở và giải mã thử thất bại hoặc quá thời hạn; video không giải được bằng phần cứng; ảnh lớn hơn 8192 px | Chặn, Nên sửa | 2 |
| Máy | Đầu ra chưa gắn màn; màn đầu ra sai độ phân giải hoặc tần số so với Cài đặt; hai đầu ra cùng một màn | Chặn | 2 |
| Máy | Thiết bị phát âm thanh đã chọn không có mặt | Chặn | 2 |
| Máy | Phiên dịch được bật trong Cài đặt mà thiếu khoá API, không có mạng, hoặc micro đã chọn không có mặt | Chặn | 2 |
| Máy | Đĩa trống dưới 2 GB; máy đang nóng (`ProcessInfo.thermalState` từ `serious`); chạy pin; ứng dụng khác chiếm CPU trên 50% | Biết thôi | 2 |
| Máy | Quyền Ghi màn hình chưa cấp khi chương trình hoặc Cài đặt dùng Nguồn Zoom, nguồn bắt hình | Chặn | 2 |

Liên kết Slate hết hạn (có trong ĐC8) để tới khi có tích hợp Slate.

## 3. PR 1 (Linux): lõi

Tệp mới trong `CoreModel/Preflight/` (không sửa tệp nguy hiểm).

```swift
public struct PreflightFinding: Sendable, Hashable, Codable, Identifiable {
    public enum Severity: Int, Sendable, Codable, Comparable { case info, shouldFix, blocking }
    public enum Kind: String, Sendable, Codable { case missingDocument, missingMedia, missingMediaFile, missingTranslation,
        unresolvedReference, emptyPresentation, emptyTextBox, missingTheme, missingLook, textOverflow, overPlannedTime
        // PR 2 thêm: missingFont, undecodableMedia, softwareDecode, oversizedImage, outputUnassigned, outputModeMismatch,
        // audioDeviceMissing, captionSetupIncomplete, lowDisk, thermal, onBattery, busyCPU, screenRecordingDenied
    }
    public var id: String                 // ổn định: kind + mã đối tượng, để giao diện giữ trạng thái mở, đóng
    public var kind: Kind
    public var severity: Severity
    public var planItemID: UUID?          // để nút "Tới mục"
    public var subject: String            // tên bài, tên tệp: dữ liệu, không phải câu chữ giao diện
}

public struct PreflightReport: Sendable, Hashable, Codable {
    public var findings: [PreflightFinding]      // đã sắp: mức nặng trước, rồi theo thứ tự mục trong chương trình
    public var checkedAt: Date
    public var itemCount: Int
    public var worst: PreflightFinding.Severity?
    public func grouped() -> [PreflightGroup]    // gộp theo kind
}

public protocol PreflightCheck: Sendable {
    func run(plan: ServicePlan, provider: any ShowContentProvider) async -> [PreflightFinding]
}

public struct Preflight: Sendable {
    public init(checks: [any PreflightCheck], perCheckTimeout: Duration = .seconds(5))
    public func run(plan: ServicePlan, provider: any ShowContentProvider, now: Date) async -> PreflightReport
}
```

- Mỗi phép kiểm chạy trong một tác vụ con có thời hạn; quá hạn hoặc ném lỗi thì phép kiểm đó cho ra **một** dòng "Biết thôi: chưa kiểm được …" và các phép kiểm khác vẫn chạy (cô lập lỗi). `Preflight.run` không bao giờ ném.
- Không chạy trên `@MainActor`; `provider` đọc theo đúng quy ước luồng sẵn có của `ShowContentProvider` (nếu giao thức đó gắn `@MainActor` thì chụp dữ liệu cần thiết một lần rồi kiểm ở nền; ghi cách làm vào mô tả PR).
- Kiểm tràn chữ dùng lại bộ đo chữ thuần của lõi nếu có; nếu đo chữ chỉ có ở tầng Mac (Core Text) thì dời phép kiểm `textOverflow` sang PR 2 và ghi vào "Điểm lệch so với đặc tả".
- Câu chữ tiếng Việt cho từng `Kind` thuộc tầng App (PR 2), không nằm trong lõi.
- Test: mỗi `Kind` của PR 1 một chương trình mẫu sinh ra đúng một dòng; chương trình sạch cho báo cáo rỗng; thứ tự sắp xếp; gộp nhóm; một phép kiểm treo vô hạn và một phép kiểm ném lỗi không làm hỏng báo cáo và tổng thời gian không quá thời hạn cộng 1 giây; chương trình 200 mục quét dưới 200 ms (test hiệu năng chạy riêng); khứ hồi JSON; `id` ổn định qua hai lần chạy. Thêm vào bộ thử ngẫu nhiên TR.1: chương trình sinh ngẫu nhiên không làm `Preflight.run` sập.

### Tiêu chí nghiệm thu PR 1

1. `scripts/check.sh --quick` xanh với các test trên, sạch dưới Thread Sanitizer.
2. `docs/thuat-ngu.md` (chỉ thêm dòng): "Kiểm tra trước buổi nhóm | `Preflight`", "Điểm cần xem | `PreflightFinding`". `plans/CHECKLIST.md`, `.changes/td8-loi-kiem-tra-truoc-buoi-nhom.md` (`minor`).

## 4. PR 2 (Mac): phép kiểm máy và giao diện

- Các phép kiểm nhóm "Máy" ở bảng mục 2, mỗi cái là một `PreflightCheck` trong `TrinhChieuMedia` hoặc App. Giải mã thử chạy tuần tự từng tệp ở mức ưu tiên thấp, **không chạy khi đang có lớp nào trên màn** (đang chiếu thì chỉ chạy nhóm Nội dung và báo "phần máy sẽ kiểm khi màn trống"), để không gây rớt khung.
- Giao diện theo mẫu `design/` **phải được Phuoc duyệt trước** (thêm vào mẫu trang Trực tiếp: nút ở đầu khung chương trình, tấm kết quả, ba trạng thái: đang kiểm, sạch, có điểm cần xem). Đèn nhỏ cạnh tên chương trình theo mức nặng nhất của lần kiểm tự động.
- Đề xuất 13 phần "số khung rớt trên màn điều khiển trong lúc chạy" không thuộc task này: đã có chỉ báo khung hình ở T1.15 PR 2.

### Danh sách thử tay trên Mac

1. Chương trình sạch: bấm kiểm, dưới 10 giây báo "Sẵn sàng".
2. Xoá một tệp video khỏi thư mục thư viện bằng Finder: kiểm lại báo Chặn, bấm "Tới mục" nhảy đúng mục.
3. Thêm một tệp `.mp4` hỏng (đổi đuôi một tệp văn bản): báo không giải mã được, Hệ thống không treo.
4. Rút cáp màn LED: báo đầu ra chưa gắn màn. Cắm lại, kiểm lại: hết.
5. Dùng một phông không cài: báo Nên sửa, ghi tên phông và phông thay.
6. Đang chiếu video nền, bấm kiểm: chỉ nhóm Nội dung chạy, khung rớt không tăng.
7. Tắt mạng khi phiên dịch đang bật trong Cài đặt: báo Chặn cho phiên dịch.
8. Nạp một chương trình có mục trỏ tới bài đã xoá: đèn cạnh tên chương trình đỏ mà chưa cần bấm kiểm.

## 5. Không làm trong task này

Tự sửa, tự tải media thiếu, kiểm liên kết Slate, gửi báo cáo ra ngoài, lịch kiểm tự động theo giờ.
