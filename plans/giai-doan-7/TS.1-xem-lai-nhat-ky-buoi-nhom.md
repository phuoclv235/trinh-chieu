# TS.1 Xem lại Nhật ký buổi nhóm

**Model:** Opus 5.5 · **Nguồn:** đề xuất 2 ở `docs/de-xuat.md` (phần ghi xong ở T1.3, màn xem lại chưa làm); Phuoc 2026-12-17 "Ok. Làm hết, nhanh" · **Phụ thuộc:** không · **Ước lượng:** PR 1 Linux 1,5 ngày; mẫu M1 nửa ngày; PR 2 Mac 1,5 ngày · **Chia PR:** PR 1 lõi (Linux, code ngay), PR 2 màn xem lại (Mac, sau khi Phuoc duyệt `design/service-log.html`).

PR 1 không đổi định dạng tệp, không đụng tệp nguy hiểm, không thêm thư viện.

## 1. Mục tiêu

Sau buổi nhóm, người phụ trách mở một buổi đã qua và thấy:

1. **Dòng thời gian:** mục nào lên màn lúc nào, kéo dài bao lâu, lệch bao nhiêu so với thời lượng dự kiến.
2. **Bài hát đã dùng:** tên, số, tập thánh ca, số CCLI, số lần; xuất CSV để báo cáo bản quyền hoặc lưu sổ.
3. **Mốc chương** cho bản ghi hình (dán vào mô tả YouTube), cùng định dạng với `RecordingChapterLog.render`.
4. Sự cố trong buổi: video hỏng (`mediaEnd` có `failed`), thời gian đóng băng, thời gian màn trống.

## 2. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Mô hình và 19 loại sự kiện | `CoreModel/Show/ServiceLog.swift` (`ServiceLog`, `ServiceLogEvent`, `ServiceLogEventType`) |
| Ghi tệp `logs/<yyyy-mm-dd>-<uuid>.json` | `LibraryStore+ServiceLog.swift` (`beginServiceLog`, `currentServiceLog`) |
| Định dạng | `docs/dinh-dang-tep.md` mục 8 |
| Mốc chương theo mục | `CoreModel/Recording/RecordingChapterLog.swift` |
| Đọc tệp có trần | `CoreModel/Resilience/BoundedFileReader.swift` |

Còn thiếu: liệt kê và đọc lại tệp nhật ký cũ (hiện `LibraryStore` chỉ giữ nhật ký đang ghi), báo cáo, xuất.

## 3. PR 1 (Linux): lõi báo cáo

### 3.1 Báo cáo thuần

Tệp mới `CoreModel/Show/ServiceLogReport.swift`. Kiểu giá trị, đồng bộ, không ném lỗi, không đọc đĩa.

```swift
/// Tên và thông tin cần cho báo cáo; LibraryStore điền, test truyền tay. Thiếu thì báo cáo hiện "Không còn trong thư viện".
public struct ServiceLogCatalog: Sendable {
    public var presentationTitle: @Sendable (UUID) -> String?
    public var song: @Sendable (UUID) -> SongInfo?
    public var mediaName: @Sendable (MediaID) -> String?
    public init(...)
    public static let empty: ServiceLogCatalog
}

public struct ServiceLogReport: Sendable, Hashable {
    public struct Segment: Sendable, Hashable, Identifiable {
        public var id: Int                      // thứ tự trong buổi
        public var itemID: UUID?                // mục chương trình; nil khi chiếu ngoài chương trình
        public var presentationID: UUID?
        public var title: String
        public var kind: Kind                   // song, scripture, generic, media, input, unknown
        public var startedAt: Date
        public var endedAt: Date                // lúc mục khác lên, xoá lớp Trang chiếu, xoá tất cả, hoặc hết nhật ký
        public var slideChanges: Int
        public var plannedDuration: Double?     // từ ServicePlan nếu còn
        public var drift: Double?               // thời lượng thật trừ dự kiến
    }
    public struct SongUse: Sendable, Hashable { public var presentationID: UUID; public var title: String; public var info: SongInfo?; public var count: Int; public var firstAt: Date }
    public struct Incident: Sendable, Hashable { public var at: Date; public var kind: IncidentKind; public var detail: String }

    public var startedAt: Date
    public var endedAt: Date
    public var planTitle: String?
    public var segments: [Segment]
    public var songs: [SongUse]
    public var incidents: [Incident]
    public var blankSeconds: Double             // lớp Trang chiếu trống giữa hai mục
    public var frozenSeconds: Double
    public var captionSeconds: Double           // captionsStart tới captionsStop, trừ lúc captionsPause
    public var rehearsal: Bool                  // có sự kiện rehearsal bật

    public static func build(_ log: ServiceLog, plan: ServicePlan?, catalog: ServiceLogCatalog) -> ServiceLogReport
}
```

Quy tắc dựng:

- Một **đoạn** (`Segment`) bắt đầu ở `goLive` có `itemID` hoặc `presentationID` khác đoạn đang mở, kết thúc khi đoạn kế bắt đầu, khi `clearLayer` lớp `slide`, `clearAll`, hoặc sự kiện cuối. `goLive` cùng mục chỉ tăng `slideChanges`.
- Sự kiện `fromSlide == true` (hành động theo trang) không mở đoạn mới.
- Hai đoạn liền nhau cùng `itemID` cách nhau dưới 5 giây (xoá rồi chiếu lại) gộp làm một.
- `SongUse` chỉ tính đoạn có bộ trình chiếu loại `song` và dài từ 20 giây (bấm nhầm không tính).
- Nhật ký rỗng: báo cáo rỗng, `startedAt == endedAt == log.startedAt`.
- Mốc giờ lùi (đồng hồ máy bị chỉnh): sắp lại theo `at` ổn định; thời lượng âm kẹp về 0.
- Sự kiện có loại lạ đã bị bộ giải mã bỏ; báo cáo không giả định đủ cặp bật, tắt (thiếu `captionsStop` thì tính tới cuối nhật ký).

### 3.2 Xuất

Cùng tệp hoặc `ServiceLogExport.swift`:

```swift
public enum ServiceLogExport {
    /// Bản tóm tắt tiếng Việt: tên buổi, giờ, bảng mục (giờ lên, thời lượng, lệch), bài hát, sự cố.
    public static func text(_ report: ServiceLogReport, timeZone: TimeZone) -> String
    /// CSV bài hát đã dùng: Ngày;Tên;Số;Tập;Tác giả;CCLI;Số lần. UTF-8 có BOM, phân cách dấu phẩy, trường có dấu phẩy, nháy kép, xuống dòng được bọc nháy kép.
    public static func songsCSV(_ report: ServiceLogReport, timeZone: TimeZone) -> String
    /// "0:00 Tên mục" mỗi dòng, mốc đầu luôn 0:00, bỏ mốc cách mốc trước dưới 10 giây (như RecordingChapterLog.minimumGap).
    /// `origin` là lúc bản ghi hình bắt đầu; mục trước `origin` bị bỏ.
    public static func chapters(_ report: ServiceLogReport, origin: Date) -> String
}
```

Ô CSV bắt đầu bằng `=`, `+`, `-`, `@` được thêm dấu nháy đơn phía trước (chống chèn công thức khi mở bằng bảng tính).

### 3.3 Liệt kê và đọc nhật ký cũ

Tệp mới `LibraryStore/LibraryStore+ServiceLogHistory.swift`:

```swift
public struct ServiceLogSummary: Sendable, Hashable, Identifiable {
    public var id: String                 // tên tệp không đuôi
    public var relativePath: String
    public var startedAt: Date?           // nil khi không đọc được
    public var planID: UUID?
    public var eventCount: Int
    public var byteCount: Int
    public var problem: String?           // câu tiếng Việt khi tệp hỏng; buổi vẫn hiện trong danh sách
}

extension LibraryStore {
    /// Quét `logs/` ở nền, mới nhất trước. Không ném: tệp hỏng thành dòng có `problem`.
    public func serviceLogSummaries(limit: Int = 200) async -> [ServiceLogSummary]
    /// Đọc một nhật ký; nil khi tệp mất hoặc hỏng.
    public func loadServiceLog(_ summary: ServiceLogSummary) async -> ServiceLog?
    /// Báo cáo với tên lấy từ thư viện hiện tại.
    public func serviceLogReport(for log: ServiceLog) -> ServiceLogReport
    /// Chuyển tệp nhật ký vào `.trash/` (giữ 30 ngày như tài liệu khác).
    public func trashServiceLog(_ summary: ServiceLogSummary) throws
}
```

- Đọc qua `BoundedFileReader`, trần 8 MB mỗi tệp; vượt trần thì `problem = "Tệp nhật ký quá lớn"`.
- Quét chạy trong `Task.detached`, không giữ luồng chính; thư mục `logs/` thiếu thì trả rỗng.
- Nhật ký đang ghi cũng hiện (đọc từ `currentServiceLog`, không đọc tệp đang ghi dở).
- Tệp tên lạ trong `logs/` (không khớp `<yyyy-mm-dd>-<uuid>.json`) vẫn thử đọc; không phải JSON thì bỏ qua lặng lẽ.

## 4. Test bắt buộc (PR 1)

`CoreModelTests/ServiceLogReportTests.swift`, `LibraryStoreTests/ServiceLogHistoryTests.swift`:

1. Buổi mẫu dựng tay (3 bài hát, 1 đoạn Kinh Thánh, 1 video hỏng): đoạn, thời lượng, lệch giờ, bài hát, sự cố đúng từng số.
2. Xoá rồi chiếu lại trong 5 giây gộp một đoạn; cách 6 giây thành hai đoạn.
3. Sự kiện `fromSlide` không mở đoạn; `goLive` cùng mục tăng `slideChanges`.
4. Thiếu `captionsStop`, thiếu `freeze` tắt: tính tới cuối, không âm.
5. Mốc giờ lùi, hai sự kiện cùng mốc: không sập, thời lượng không âm.
6. Bộ trình chiếu đã xoá khỏi thư viện: tên "Không còn trong thư viện", vẫn tính đoạn.
7. CSV: tên có dấu phẩy, nháy kép, xuống dòng, bắt đầu bằng `=`; đọc lại bằng bộ tách CSV trong test ra đúng.
8. Mốc chương: mốc đầu 0:00, bỏ mốc gần, buổi dài trên 1 giờ ra `1:02:03`.
9. Tệp hỏng (dùng `CorruptCorpus`): cắt cụt, rỗng, không phải JSON, 9 MB: danh sách vẫn đủ dòng, có `problem`, không sập.
10. Hiệu năng (chỉ cảnh báo như các test hiệu năng khác của gói): nhật ký 5 000 sự kiện dựng báo cáo dưới 50 ms; quét 200 tệp dưới 1 giây.

Mẫu test dùng tên bài và tên người tự đặt, không lấy từ buổi nhóm thật.

## 5. PR 2 (Mac): màn xem lại

Sau khi Phuoc duyệt `design/service-log.html` (M1). Gọn:

- Mục "Nhật ký buổi nhóm" trong Thư viện (chỗ đặt theo mẫu): danh sách buổi bên trái, bên phải là dòng thời gian, bảng bài hát, sự cố.
- Nút "Xuất…": Tóm tắt (`.txt`), Bài hát đã dùng (`.csv`), Mốc chương (chép vào bộ nhớ tạm), và "Bản chép buổi nhóm" khi có tệp của TA.3 cùng ngày.
- Mốc chương lấy `origin` từ bản ghi hình cùng buổi nếu có (sổ ghi của TG.1), không có thì từ sự kiện đầu.
- Bấm một đoạn mở bộ trình chiếu tương ứng trong Thư viện.
- Đọc và dựng báo cáo ở nền; danh sách hiện ngay, chi tiết hiện khi xong.

### Danh sách thử tay

1. Chạy một buổi thử 5 mục, thoát app, mở lại: buổi vừa rồi đứng đầu danh sách.
2. Dòng thời gian khớp thứ tự và giờ đã bấm (sai số dưới 1 giây).
3. Mục có thời lượng dự kiến hiện lệch giờ đúng dấu.
4. Xuất CSV, mở bằng Numbers: tiếng Việt đúng dấu, đủ cột.
5. Chép mốc chương, dán vào ghi chú: dòng đầu `0:00`.
6. Sửa hỏng một tệp trong `logs/` bằng tay: danh sách vẫn mở, dòng đó báo "Không đọc được".
7. Xoá một buổi: vào thùng rác, hoàn tác được.
8. Mở màn này khi đang chiếu: đầu ra không giật (xem số khung rớt).

## 6. Tiêu chí xong

- PR 1: `scripts/check.sh --quick` xanh; 10 nhóm test trên đạt; `scripts/ban-do.py --check` xanh; có tệp `.changes/`.
- PR 2: tám bước thử tay đạt trên Mac ở 1280, 1512, 1920.

## 7. Giả định tôi tự quyết

- Bài hát dưới 20 giây không tính là "đã dùng" (hằng số `minimumSongSeconds`).
- Buổi tập dượt (`rehearsal`) vẫn hiện trong danh sách, có nhãn, và mặc định không tính vào CSV bài hát khi xuất nhiều buổi.
- Chưa làm báo cáo gộp nhiều buổi theo tháng; để sau khi có nhu cầu.
