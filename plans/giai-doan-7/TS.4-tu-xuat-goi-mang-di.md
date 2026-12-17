# TS.4 Tự xuất gói mang đi (Bản sao lưu chương trình)

**Model:** Opus 5.5 · **Nguồn:** đề xuất 10 ở `docs/de-xuat.md` ("mỗi tối thứ Bảy… cho bật tắt trong Cài đặt"); Phuoc 2026-12-17 · **Phụ thuộc:** gói mang đi (T1.3, đã có) · **Ước lượng:** PR 1 Linux 1,5 ngày; mẫu M2 (chung); PR 2 Mac 1,5 ngày.

## 1. Mục tiêu

Sáng Chúa Nhật, nếu máy chiếu hỏng, người trực cắm ổ ngoài (hoặc mở NAS) vào máy khác và có ngay một tệp `.tcbundle` đủ media của chương trình hôm đó. Không ai phải nhớ xuất.

## 2. Cái đã có

`LibraryStore.exportBundle(planID:to:)`, `inspectBundle(at:)` (`LibraryStore+Bundle.swift`), `PortableBundleArchive`; `ServicePlan.date` (`yyyy-MM-dd`), `plannedStart` (`HH:mm`).

Còn thiếu: quyết định *khi nào*, *chương trình nào*, *đặt tên gì*, *xoá bản cũ nào*, và phần chạy nền trên Mac.

## 3. Quyết định

Theo lịch cộng xuất lại khi chương trình đổi sau lịch (README mục 3). Mặc định **tắt** tới khi người dùng chọn thư mục. Không xuất khi đang nhóm.

## 4. PR 1 (Linux): chính sách thuần

Tệp mới `LibraryStore/Maintenance/BundleBackupPolicy.swift`. Kiểu giá trị, không đụng đĩa, mọi thời gian truyền vào (test được tất định).

```swift
public struct BundleBackupSettings: Sendable, Hashable, Codable {
    public var enabled = false
    public var weekday = 7                 // 1 = Chúa Nhật … 7 = thứ Bảy (như Calendar)
    public var time = "20:00"              // HH:mm giờ máy
    public var keep = 4                    // số bản giữ lại, kẹp 1...52
    public var idleMinutes = 10            // rảnh bấy lâu mới xuất lại khi chương trình đổi
    public init() {}
    // init(from:) khoan dung: thiếu khoá dùng mặc định, giá trị ngoài dải kẹp lại, giờ sai dạng về "20:00"
}

public struct BundleBackupRecord: Sendable, Hashable, Codable {
    public var planID: UUID
    public var planFingerprint: String     // băm nội dung chương trình và mốc sửa của các tài liệu nó dùng
    public var fileName: String
    public var finishedAt: Date
    public var byteCount: Int64
}

public enum BundleBackupDecision: Sendable, Hashable {
    case notDue(next: Date?)               // chưa tới lịch; `next` là lần kế
    case noPlan                            // không có chương trình nào từ hôm nay trở đi
    case waitIdle(until: Date)
    case busy                              // đang nhóm
    case run(planID: UUID, fileName: String, reason: Reason)
    public enum Reason: String, Sendable { case scheduled, missedSchedule, planChanged, manual }
}

public struct BundleBackupPolicy: Sendable {
    public var settings: BundleBackupSettings
    public var calendar: Calendar          // truyền vào để test múi giờ

    /// Chương trình cần sao lưu: `date` gần nhất không trước hôm nay; trùng ngày thì `plannedStart` sớm nhất, rồi tên.
    public func targetPlan(in plans: [ServicePlan], today: Date) -> ServicePlan?

    public func decide(
        now: Date, plans: [ServicePlan], fingerprint: (ServicePlan) -> String, last: BundleBackupRecord?,
        isLive: Bool, lastUserActivity: Date
    ) -> BundleBackupDecision

    /// "2026-12-20 Buoi-nhom-sang (sao lưu).tcbundle": ngày của chương trình + tên đã làm sạch + nhãn cố định.
    public func fileName(for plan: ServicePlan) -> String

    /// Tệp nên xoá sau khi bản mới ghi xong: chỉ tệp có nhãn "(sao lưu).tcbundle" do Hệ thống đặt; giữ `keep` bản
    /// mới nhất theo ngày trong tên; không bao giờ trả tệp vừa ghi.
    public func filesToPrune(existing: [String], justWritten: String) -> [String]

    /// Đủ chỗ khi trống >= ước lượng × 1,1 + 200 MB.
    public static func hasRoom(estimatedBytes: Int64, freeBytes: Int64) -> Bool
}
```

Quy tắc `decide`:

1. `enabled == false`: `.notDue(next: nil)`. `isLive`: `.busy`.
2. Mốc lịch tuần này = `weekday` + `time` gần nhất không sau `now`. Chưa có bản nào sau mốc đó: `.run(reason: .scheduled)` nếu `now` cách mốc dưới 1 giờ, ngược lại `.missedSchedule` (mở app sáng Chúa Nhật).
3. Đã có bản sau mốc nhưng `fingerprint` của chương trình đích khác `last.planFingerprint`, hoặc chương trình đích là chương trình khác: chờ rảnh `idleMinutes` rồi `.run(reason: .planChanged)`.
4. Chương trình đích có `date` đã qua hơn 1 ngày so với mốc lịch kế: không xuất (không sao lưu chương trình cũ).
5. Đổi giờ mùa hè, đồng hồ máy lùi: không xuất hai lần cho cùng mốc (so `last.finishedAt` với mốc, không đếm khoảng cách).

Làm sạch tên: bỏ `/ \ : * ? " < > |` và ký tự điều khiển, gộp khoảng trắng, chuẩn hoá NFC (giữ dấu tiếng Việt), cắt để cả tên không quá 120 byte UTF-8, tên rỗng thì "Chuong-trinh".

Thêm vào `LibraryStore`:

```swift
extension LibraryStore {
    public func backupFingerprint(of plan: ServicePlan) -> String        // băm ổn định: nội dung plan + modifiedAt các bộ, mẫu, media nó dùng
    public func estimatedBundleBytes(planID: UUID) -> Int64              // tổng dung lượng media + 1 MB
    /// Xuất an toàn: ghi vào `<tên>.partial`, kiểm bằng `inspectBundle`, đổi tên, rồi mới trả. Lỗi thì xoá tệp dở.
    public func exportBackup(planID: UUID, to folder: URL, fileName: String) async throws -> BundleBackupRecord
}
```

Sổ `BundleBackupRecord` lưu ở cài đặt máy (PR 2), không trong thư viện: thư mục đích là của từng máy.

## 5. Độ bền

- Thư mục đích không có (ổ ngoài chưa cắm, NAS chưa nối): không lỗi ồn ào; trạng thái "Chưa thấy thư mục sao lưu", thử lại khi ổ xuất hiện và mỗi 15 phút.
- Không đủ chỗ: không ghi, cảnh báo nhẹ, không xoá bản cũ để lấy chỗ (bản cũ còn giá trị hơn bản mới chưa có).
- Xuất chạy ở nền, ưu tiên thấp; huỷ ngay khi buổi nhóm bắt đầu (`isLive` thành `true`), tệp `.partial` bị xoá.
- Media của chương trình bị thiếu: vẫn xuất phần có, bản ghi kèm danh sách thiếu, cảnh báo ở màn điều khiển và ở Kiểm tra trước buổi nhóm.
- Chỉ xoá tệp mang nhãn của Hệ thống; tệp khác trong thư mục không bao giờ bị đụng.

## 6. Test bắt buộc (PR 1)

1. `targetPlan`: hôm nay thứ Sáu có chương trình Chúa Nhật và thứ Tư tuần sau: chọn Chúa Nhật; hôm nay Chúa Nhật: chọn hôm nay; không có: nil.
2. `decide` qua một tuần mô phỏng (mỗi 5 phút): đúng một lần `.scheduled` lúc 20:00 thứ Bảy.
3. Máy tắt tối thứ Bảy, mở 07:30 Chúa Nhật: `.missedSchedule`.
4. Sửa chương trình 21:00 thứ Bảy: `.waitIdle` rồi `.planChanged` sau 10 phút rảnh; đang gõ liên tục thì chưa chạy.
5. `isLive`: luôn `.busy`.
6. Đổi múi giờ, đồng hồ lùi 1 giờ: không chạy hai lần.
7. Tên tệp: tên có `/`, dấu tiếng Việt, 300 ký tự, rỗng.
8. `filesToPrune`: giữ đúng `keep`; không đụng tệp không có nhãn; không trả tệp vừa ghi; tên có ngày sai dạng bị bỏ qua.
9. `exportBackup` vào thư mục tạm: tệp cuối đọc lại được bằng `inspectBundle`; thư mục chỉ đọc thì ném lỗi và không để lại `.partial`.
10. Cài đặt giải mã khoan dung: JSON thiếu khoá, `keep = 0`, `time = "25:99"`.
11. `backupFingerprint` đổi khi sửa một bài trong chương trình, không đổi khi sửa bài khác.

## 7. PR 2 (Mac), gọn

Sau mẫu M2:

- `BackupScheduler` (`@MainActor`, trong `App/`): gọi `decide` mỗi phút bằng `Timer` dung sai lớn, và khi app mở, khi ổ gắn vào (`NSWorkspace.didMountNotification`), khi chương trình được lưu. Xuất bằng `Task` ưu tiên `.utility`.
- Thư mục đích lưu bằng dấu trang có phạm vi bảo mật (security-scoped bookmark) trong cài đặt máy; dấu trang hỏng thì yêu cầu chọn lại.
- Cài đặt › Sao lưu: công tắc, thư mục, ngày và giờ, số bản giữ, "Sao lưu ngay", dòng trạng thái ("Bản gần nhất: … · 1,2 GB").
- `WarningCenter`: cảnh báo nhẹ khi quá 24 giờ sau lịch mà chưa có bản.
- Kiểm tra trước buổi nhóm (TD.8): thêm phép kiểm "Bản sao lưu chương trình hôm nay" mức Nên sửa (thêm trường vào `PreflightMachineFacts`, lõi nhỏ đi cùng PR này).

### Danh sách thử tay

1. Bật sao lưu, chọn thư mục trên ổ ngoài, đặt giờ 2 phút tới: tệp xuất hiện đúng giờ, tên có ngày của chương trình.
2. Mở tệp trên máy khác (hoặc thư viện trống): nhập được, chiếu được có media.
3. Sửa một bài trong chương trình, để yên 10 phút: tệp được ghi lại, sổ đổi giờ.
4. Rút ổ ngoài: trạng thái "Chưa thấy thư mục sao lưu", không hộp thoại. Cắm lại: tự sao lưu.
5. Đang chiếu (có trang trên LED) lúc tới giờ: không xuất; xoá hết lớp thì xuất.
6. Chạy 5 lần với `keep = 4`: còn 4 tệp; tệp lạ đặt cùng thư mục còn nguyên.
7. Ổ đích đầy: cảnh báo nhẹ, bản cũ còn.
8. Trong lúc đang xuất bản có video lớn, bấm chiếu một trang: đầu ra không giật.

## 8. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 11 nhóm test đạt, bản đồ mã và `.changes/`. PR 2: tám bước thử tay đạt.

## 9. Không làm

- Sao lưu cả thư viện (đã có Time Machine, iCloud Drive).
- Đẩy lên dịch vụ đám mây.
- Tự khôi phục từ bản sao lưu.
