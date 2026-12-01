# TD.2 Khoá khi đang nhóm

**Model:** Opus 5.5 · **Nguồn:** ĐC6 (`docs/doi-chieu-tinh-nang.md` mục 4.1) · **Phụ thuộc:** T1.15 PR 1 (cùng sửa `ShowCommand.swift`, `ShowState.swift`; chạy nối tiếp) · **Ước lượng:** 1 đến 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 2) · **Chia PR:** hai PR

Một công tắc: khi bật, người trực không thể lỡ tay phá chương trình giữa buổi; mọi thao tác chiếu vẫn như thường.

## Quyết định thiết kế

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Trạng thái khoá nằm ở đâu | Trong `ShowState`, đổi bằng `ShowCommand` | Remote (giai đoạn 5) và nút trình chiếu (2b) cùng thấy; Nhật ký buổi nhóm ghi được lúc khoá, mở |
| Khoá chặn gì | Xoá mục, đổi thứ tự mục, sửa mục của **chương trình đang chạy** (`activePlanID`); xoá tài liệu đang nằm trong chương trình đó; đổi chương trình đang chạy (`loadPlan`) | Đúng phạm vi ĐC6 |
| Khoá không chặn gì | Mọi lệnh chiếu và xoá lớp; **thêm mục vào chương trình** (bài hát bất chợt là nhu cầu thật); sửa lời ở Cửa sổ Soạn thảo (đã an toàn nhờ sửa nháp rồi Áp dụng, T1.14); chương trình khác chương trình đang chạy | Khoá để chống lỡ tay, không để cản việc cứu tình huống. Giả định của tôi: nếu Phuoc muốn chặn cả thêm mục thì đổi một dòng trong `EditGuard` |
| Mặc định | Tắt. Không nhớ qua lần khởi động | Người quen tay không bị vướng (ĐC6) |
| Nhắc bật | Khi tới giờ `plannedStart` của chương trình đang chạy (đúng ngày) mà chưa khoá: hiện một lời nhắc, không tự khoá | Không tự đổi trạng thái sau lưng người điều khiển |

## PR 1 (Linux): lõi

### 1. Lệnh và trạng thái (tệp nguy hiểm)

```swift
// ShowCommand
/// Bật, tắt Khoá khi đang nhóm.
case setLocked(Bool)              // JSON: {"type":"setLocked","enabled":true}

// ShowState
public var isLocked: Bool         // mặc định false

// IgnoreReason
case locked
```

- `loadPlan` khi `isLocked` và `planID` khác `activePlanID`: `.ignored(.locked)`.
- Các lệnh khác không đổi hành vi. `setLocked` chạy được cả khi đóng băng hoặc tập dượt.
- Ghi Nhật ký buổi nhóm.

### 2. `CoreModel/Editing/EditGuard.swift`

Quy tắc thành một kiểu thuần để tầng App chỉ việc hỏi, và để test trên Linux:

```swift
public enum GuardedEdit: Sendable, Equatable {
    case removePlanItem(planID: UUID)
    case movePlanItem(planID: UUID)
    case editPlanItem(planID: UUID)        // đổi thời lượng, đổi bài, đổi mẫu trình bày của mục
    case addPlanItem(planID: UUID)
    case renamePlan(planID: UUID)
    case trashDocument(id: UUID)           // bộ trình chiếu, mẫu trình bày, chương trình, Cảnh đầu ra
}

public enum EditVerdict: Sendable, Equatable {
    case allowed
    case blockedByLock
}

extension ShowState {
    /// `provider` dùng để biết tài liệu có nằm trong chương trình đang chạy không.
    public func verdict(for edit: GuardedEdit, provider: any ShowContentProvider) -> EditVerdict
}
```

- Chỉ chặn khi `isLocked` và việc sửa đụng chương trình đang chạy: ba loại `remove`, `move`, `edit` với `planID == activePlanID`; `renamePlan` của chương trình đang chạy; `trashDocument` khi `id` là chương trình đang chạy hoặc là tài liệu mà một mục của chương trình đó trỏ tới (bộ trình chiếu, mẫu trình bày của mục).
- `addPlanItem`: luôn `allowed`.
- Không có `activePlanID`: mọi thứ `allowed` (khoá chỉ có nghĩa khi có chương trình đang chạy), trừ `loadPlan` như mục 1.
- Nếu `ShowContentProvider` chưa có cách lấy danh sách mục của một chương trình theo mã thì dùng hàm sẵn có gần nhất; cần thêm hàm vào giao thức thì thêm với cài đặt mặc định, không đổi các test hiện có.

### 3. Lời nhắc bật khoá

```swift
public enum LockReminder {
    /// `true` khi nên hiện lời nhắc: có chương trình đang chạy, ngày của nó là hôm nay, đã tới hoặc qua
    /// `plannedStart` chưa quá 10 phút, chưa khoá, và lời nhắc cho chương trình này chưa bị bỏ qua.
    public static func shouldPrompt(
        now: Date, calendar: Calendar, plan: ServicePlan?, isLocked: Bool, dismissedPlanIDs: Set<UUID>
    ) -> Bool
}
```

### 4. Thuật ngữ

`docs/thuat-ngu.md` (tệp nguy hiểm): thêm "Chặn sửa chương trình đang chạy | Khoá khi đang nhóm | `isLocked`, `setLocked` | Lock, Show mode".

### Tiêu chí nghiệm thu PR 1

1. Test: khứ hồi JSON của lệnh; `loadPlan` bị chặn khi khoá; bảng quyết định của `verdict` cho mọi loại `GuardedEdit` ở ba trạng thái (không khoá, khoá và đúng chương trình đang chạy, khoá và chương trình khác); `trashDocument` với bộ trình chiếu nằm trong và ngoài chương trình đang chạy; `shouldPrompt` ở các mốc trước giờ, đúng giờ, quá 10 phút, khác ngày, đã bỏ qua.
2. `scripts/check.sh --quick` xanh; ảnh chụp cảnh hiện có không đổi.
3. Cập nhật `plans/CHECKLIST.md`.

## PR 2 (Mac): giao diện

Cần mẫu `design/` được Phuoc duyệt trước: vị trí công tắc trên thanh công cụ chế độ Trực tiếp và dáng lời nhắc.

- Công tắc "Khoá khi đang nhóm" trên thanh công cụ, phím `⌘L`. Khi bật: biểu tượng khoá đổi trạng thái, tay nắm kéo của mục chương trình ẩn, các mục menu bị chặn mờ đi kèm chú thích "Đang khoá".
- Mọi nơi sửa chương trình (`PlanCommands`, kéo thả, phím `⌫`, menu chuột phải, lệnh xoá ở thư viện của T1.15) hỏi `verdict` trước. Bị chặn thì rung nhẹ biểu tượng khoá và hiện một dòng "Đang khoá khi đang nhóm. Bấm ⌘L để mở khoá", không hộp thoại.
- Lời nhắc theo `LockReminder`: một dải nhỏ không che lưới trang, hai nút "Khoá" và "Bỏ qua", tự ẩn sau 20 giây.
- Bảng lệnh ⌘K: lệnh "Khoá khi đang nhóm" và "Mở khoá".

### Danh sách thử tay trên Mac

1. Bật khoá: kéo mục chương trình không được, `⌫` trên mục không xoá.
2. Vẫn chiếu, sang trang, xoá lớp bằng F1 đến F4 bình thường.
3. Thêm một bài hát vào chương trình khi đang khoá: được.
4. Thử xoá bài hát đang nằm trong chương trình (thư viện): bị chặn, có dòng giải thích.
5. Mở Cửa sổ Soạn thảo sửa lời rồi Áp dụng: được.
6. Đặt giờ bắt đầu của chương trình là 1 phút nữa, chờ: lời nhắc hiện, bấm "Khoá".
7. `⌘L` mở khoá: mọi thao tác sửa trở lại.
