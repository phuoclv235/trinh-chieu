# TD.1 Chương trình mẫu

**Model:** Opus 5.5 · **Nguồn:** ĐC4 (`docs/doi-chieu-tinh-nang.md` mục 4.1) · **Phụ thuộc:** không · **Ước lượng:** 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 2) · **Chia PR:** hai PR

Lưu khung của một buổi nhóm (tiêu đề phần, thời lượng dự kiến, mục cố định) để mỗi tuần tạo chương trình mới từ khung trong vài giây.

PR 1 thêm tệp mới trong `CoreModel/Document/` (nhóm tệp nguy hiểm vì là định dạng tệp): **không chạy song song** với TD.4.

## Phương án lưu

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Loại tài liệu riêng `PlanTemplate`, thư mục `plan-templates/`** | Không đổi `ServicePlan` (không cần migration); danh sách chương trình không lẫn mẫu; mẫu không có ngày nên không phải bịa giá trị | Thêm một loại tài liệu vào `LibraryStore` |
| B. Thêm cờ `isTemplate` vào `ServicePlan` | Ít mã hơn | Đổi định dạng tệp nguy hiểm, cần migration; mọi nơi liệt kê chương trình phải lọc; trường `date` vô nghĩa với mẫu |

**Làm A.**

## PR 1 (Linux): lõi

### 1. `CoreModel/Document/PlanTemplate.swift`

```swift
public struct PlanTemplate: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int          // 1
    public var id: UUID
    public var name: String                // "Chúa Nhật thường"
    /// Giờ bắt đầu dự kiến dạng `HH:mm`, chép sang chương trình mới.
    public var plannedStart: String?
    public var items: [ServicePlanItem]
}

extension PlanTemplate {
    /// Mẫu từ một chương trình có sẵn. `keepContent == false`: chỉ giữ tiêu đề phần và ghi chú (kèm thời lượng);
    /// bài hát, Kinh Thánh, media bị thay bằng ghi chú giữ chỗ mang cùng thời lượng ("Bài hát", "Kinh Thánh", "Video").
    public init(from plan: ServicePlan, name: String, keepContent: Bool, id: UUID = UUID())

    /// Chương trình mới từ mẫu. Mọi mục nhận mã mới (`makeID`), thứ tự và thời lượng giữ nguyên.
    public func makePlan(title: String, date: String, makeID: () -> UUID = UUID.init) -> ServicePlan

    /// Ba mẫu dựng sẵn, mã cố định băm từ `plan-template:builtin:<tên>`; nằm trong mã, không ghi ra đĩa.
    public static var builtIns: [PlanTemplate] { get }
}
```

- Mẫu dựng sẵn chỉ gồm tiêu đề phần và ghi chú giữ chỗ, dùng từ ngữ Tin Lành:
  - **Chúa Nhật thường:** Chào mừng (3 phút), Ca ngợi và thờ phượng (20), Cầu nguyện (5), Đọc Kinh Thánh (3), Dâng hiến (5), Giảng luận (35), Đáp ứng (5), Thông báo (5), Chúc phước (2).
  - **Tiệc Thánh:** như trên, thêm phần Tiệc Thánh (15) sau Giảng luận.
  - **Giáng Sinh:** Chào mừng (5), Thánh ca Giáng Sinh (25), Đọc Kinh Thánh (5), Tiết mục đặc biệt (20), Sứ điệp Giáng Sinh (25), Mời gọi (5), Chúc phước (2).
  - Thời lượng là giá trị khởi đầu của tôi, người dùng sửa được sau khi "Lưu thành mẫu"; không coi là quy định.
- Đăng ký loại tài liệu `planTemplate` với `DocumentMigration` (`schemaVersion` 1, tệp mới, không cần migration). Ghi mục mới vào `docs/dinh-dang-tep.md` (sơ đồ thư mục và một mục mô tả), theo cách mục 10 mô tả `looks/`.
- Quy tắc tên chương trình mặc định khi tạo từ mẫu: `"<tên mẫu> <dd/MM/yyyy>"`. Ngày mặc định: Chúa Nhật gần nhất tính từ hôm nay (hôm nay là Chúa Nhật thì là hôm nay). Viết thành hàm thuần `PlanTemplate.defaultDate(from: Date, calendar: Calendar) -> String` để test được.

### 2. `LibraryStore`

- Đọc, ghi, theo dõi, xoá vào thùng rác `plan-templates/<uuid>.json` như `looks/` (TB.1 PR 2): `DocumentKind.planTemplate`, `planTemplates: [UUID: PlanTemplate]`, `save(_ template:)`, đi qua `moveToTrash`/`restore` sẵn có.
- Không vào chỉ mục tìm kiếm.
- Gói mang đi: gói `plan` **không** mang mẫu (mẫu là của thư viện, không phải của một buổi). Có test khẳng định.
- Mẫu tham chiếu bộ trình chiếu hay media đã bị xoá: `makePlan` vẫn tạo mục; mục hiện "Không tìm thấy" như chương trình thường (hành vi sẵn có).

### 3. Thuật ngữ

`docs/thuat-ngu.md` (tệp nguy hiểm): thêm "Khung của một buổi nhóm để tạo chương trình mới | Chương trình mẫu | `PlanTemplate` | Template, bản mẫu". Không nhầm với "Mẫu trình bày" (`Theme`).

### Tiêu chí nghiệm thu PR 1

1. Test: khứ hồi JSON; `init(from:keepContent:)` hai chế độ; `makePlan` cho mã mục mới và không trùng nhau, giữ thứ tự và thời lượng; `defaultDate` cho bảy ngày trong tuần; mẫu dựng sẵn có mã ổn định giữa hai lần chạy; `LibraryStore` ghi, đọc lại, xoá, khôi phục; gói mang đi không chứa mẫu.
2. `scripts/check.sh --quick` xanh. Không sửa `ServicePlan.swift`.
3. Cập nhật `plans/CHECKLIST.md`.

## PR 2 (Mac): giao diện

Cần mẫu `design/` được Phuoc duyệt trước (thêm vào mẫu chế độ Trực tiếp: menu "Chương trình mới" có danh sách mẫu, và mục "Lưu thành mẫu"). Làm mẫu trong PR riêng nếu thread Mac chưa mở.

- Nút tạo chương trình mới mở danh sách: "Chương trình trống", ba mẫu dựng sẵn, các mẫu của thư viện. Chọn mẫu thì tạo chương trình với tên và ngày mặc định, tên ở trạng thái đang sửa để gõ đè.
- Menu của chương trình: "Lưu thành mẫu…" hỏi tên và một lựa chọn "Giữ cả bài hát và Kinh Thánh" (mặc định tắt).
- Quản lý mẫu (đổi tên, xoá vào thùng rác) trong cùng danh sách bằng menu chuột phải. Mẫu dựng sẵn không xoá được.
- Bảng lệnh ⌘K: lệnh "Chương trình mới từ mẫu <tên>".

### Danh sách thử tay trên Mac

1. Tạo chương trình từ "Chúa Nhật thường": đủ 9 phần, tổng thời lượng dự kiến đúng.
2. Thêm hai bài hát, "Lưu thành mẫu" không giữ nội dung: mẫu có ghi chú giữ chỗ.
3. Lưu lại với "Giữ cả bài hát": mẫu có bài hát.
4. Tạo chương trình từ mẫu vừa lưu, chiếu thử một mục.
5. Xoá mẫu rồi hoàn tác.
6. ⌘K gõ "mau": thấy lệnh tạo từ mẫu.
