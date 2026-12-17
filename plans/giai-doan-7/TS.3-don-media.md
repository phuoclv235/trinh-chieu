# TS.3 Dọn media không còn dùng

**Model:** Opus 5.5 · **Nguồn:** đề xuất 9 ở `docs/de-xuat.md` ("có bước xem trước và thùng rác 30 ngày"); Phuoc 2026-12-17 · **Phụ thuộc:** không · **Ước lượng:** PR 1 Linux 2 ngày; mẫu M2 (chung TS.2, TS.4); PR 2 Mac 1,5 ngày.

## 1. Mục tiêu và nguyên tắc

Liệt kê media không nơi nào trong thư viện dùng, cho người dùng xem trước rồi chuyển vào thùng rác. Thư viện có video thì đây là chỗ tốn đĩa nhất.

Bốn nguyên tắc, vì rủi ro chính là xoá nhầm:

1. **Không bao giờ xoá thẳng.** Chỉ chuyển vào `.trash/media/`, giữ 30 ngày (`LibraryStoreConfiguration.trashRetention`), hoàn tác được.
2. **Nghi ngờ thì coi là đang dùng.** Tài liệu không đọc được, tệp xung đột, bản nháp, tài liệu trong thùng rác đều được quét; tài liệu hỏng không quét được thì **dừng dọn** và báo, không đoán.
3. **Người dùng luôn xem trước** danh sách, dung lượng, ngày nhập; tự chọn bỏ dòng nào.
4. **Không chạy khi đang nhóm:** đang Khoá, đang có gì trên màn, hoặc đang tập dượt thì chỉ cho xem, không cho dọn.

## 2. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Kho media: `media/<id>.json` + `media/<id>.<đuôi>`, bộ đệm `.cache/media/` | `LibraryLayout`, `LibraryStore+Media.swift` |
| Thùng rác tài liệu, tự xoá sau `trashRetention` | `LibraryStore+Trash.swift`, `LibraryLoader.purgeTrash` |
| Gom media của một chương trình khi xuất gói | `LibraryStore+Bundle.swift` (gom một phần: mục media, nền, phần tử) |
| Tài liệu trong bộ nhớ | `LibraryStore.presentations`, `themes`, `plans`, `looks`, `planTemplates`, `macros`, `mediaPlaylists`, `quickBoard`, `stagePresets` |

Chưa có: xoá media (không có hàm nào), bộ quét tham chiếu đầy đủ.

## 3. PR 1 (Linux): lõi

Thư mục mới `LibraryStore/Maintenance/`.

### 3.1 Bộ gom tham chiếu (thuần)

`MediaReferences.swift`. Mỗi loại tài liệu một hàm thuần trả mọi `MediaID` nó nhắc tới. Đặt ở `LibraryStore` (không ở `CoreModel`) để không đụng tệp nguy hiểm `Document/*`.

```swift
public struct MediaReference: Sendable, Hashable {
    public enum Owner: String, Sendable, Codable, CaseIterable {
        case presentation, theme, plan, planTemplate, look, macro, mediaPlaylist, quickBoard, stagePreset
        case draft, trashedDocument, conflictFile, liveState, settings
    }
    public var owner: Owner
    public var documentID: UUID?
    public var title: String        // tên tài liệu, để hiện "Đang dùng ở: …"
}

public enum MediaReferences {
    public static func ids(in presentation: Presentation) -> Set<MediaID>
    public static func ids(in theme: Theme) -> Set<MediaID>
    public static func ids(in plan: ServicePlan) -> Set<MediaID>
    public static func ids(in template: PlanTemplate) -> Set<MediaID>
    public static func ids(in look: OutputLook) -> Set<MediaID>
    public static func ids(in macro: Macro) -> Set<MediaID>
    public static func ids(in playlist: MediaPlaylist) -> Set<MediaID>
    public static func ids(in board: QuickBoard) -> Set<MediaID>
    public static func ids(in actions: [SlideAction]) -> Set<MediaID>
    public static func ids(in state: ShowState) -> Set<MediaID>
}
```

Nơi phải quét (thread code đọc từng tệp ở `CoreModel/Document/` và tìm mọi trường kiểu `MediaID`; danh sách này là tối thiểu, thấy thêm thì thêm):

- `Slide.background.mediaID`; phần tử ảnh, video trong `Element.swift`; `Slide.actions` (`setLayerMedia`, `playAudio`, qua `runMacro` thì quét macro).
- `EndAction` có đích là media ("Phát tiếp…").
- `Theme` (nền của mẫu), `OutputLook` (lớp ảnh, logo).
- `ServicePlan` và `PlanTemplate`: `PlanMediaItem.mediaID`, `PlanItemAudio.mediaID`, `entryActions` của mọi loại mục.
- `MediaPlaylist` (media nằm trong danh sách phát có tên **tính là đang dùng**), `QuickBoard` (ô ghim).
- `ShowState` hiện tại (media đang trên lớp, hàng chờ âm thanh) và ảnh chụp trong `ShowJournal`.
- Cài đặt có trỏ media (tìm trong `LibraryStore+Settings.swift`, `ShowSettings`): vòng trước giờ nhóm, ảnh mặc định nếu có.

**Test chống sót:** một test dựng thư viện mẫu có media ở *mọi* nơi trên, mỗi nơi một mã riêng, và kiểm bộ quét thấy đủ. Thêm một test duyệt `SlideAction` bằng cách mã hoá từng trường hợp có `MediaID` thành JSON rồi kiểm chuỗi mã xuất hiện trong kết quả `ids(in:)`; ai thêm trường hợp mới có media mà quên bộ quét thì test này đỏ (ghi rõ trong chú thích test cách thêm).

### 3.2 Quét cả thư viện

`MediaUsage.swift`:

```swift
public struct MediaUsageReport: Sendable {
    public struct Candidate: Sendable, Hashable, Identifiable {
        public var id: MediaID
        public var name: String
        public var kind: MediaKind
        public var byteCount: Int64          // tệp gốc + bộ đệm
        public var importedAt: Date?
        public var protectedReason: String?  // khác nil thì hiện mờ, không chọn được: "Mới nhập 3 ngày trước"
    }
    public var unused: [Candidate]           // lớn nhất trước
    public var used: [MediaID: [MediaReference]]
    public var orphanFiles: [String]         // tệp trong media/ không có tệp .json đi kèm, và ngược lại
    public var blockedBy: [String]           // đường dẫn tài liệu không đọc được; không rỗng thì không cho dọn
    public var totalUnusedBytes: Int64
}

extension LibraryStore {
    /// Quét ở nền. `graceDays`: media nhập gần hơn số ngày này được bảo vệ.
    public func scanMediaUsage(graceDays: Int = 14, liveState: ShowState? = nil) async -> MediaUsageReport
}
```

Ngoài tài liệu trong bộ nhớ, quét thêm **trên đĩa, ở nền, đọc có trần** (`BoundedFileReader`, 16 MB mỗi tệp):

- `.trash/*.json` (tài liệu có thể khôi phục), `*.conflict-*.json` trong mọi thư mục tài liệu, `.cache/drafts/*.json`.
- Tệp nào không giải mã được: quét thô chuỗi JSON tìm mọi giá trị trông giống `MediaID` của thư viện này (so với tập mã đang có) và coi là đang dùng; nếu tệp không phải JSON thì thêm vào `blockedBy`.
- `loadProblems` hiện có loại "không đọc được tài liệu" thì các đường dẫn đó cũng vào `blockedBy`.

### 3.3 Thùng rác media

`LibraryStore+MediaTrash.swift`:

```swift
public struct MediaTrashTicket: Sendable, Hashable, Codable { public var folder: String; public var ids: [MediaID]; public var deletedAt: Date }

extension LibraryStore {
    /// Chuyển tệp gốc, tệp `.json` và bộ đệm của từng media vào `.trash/media/<mốc giờ>/`. Kiểm lại từng mã ngay trước
    /// khi chuyển (đã thành đang dùng thì bỏ qua). Lỗi giữa chừng: hoàn lại các media đã chuyển rồi ném lỗi.
    public func moveMediaToTrash(_ ids: [MediaID], liveState: ShowState?) async throws -> MediaTrashTicket
    public func restoreMedia(_ ticket: MediaTrashTicket) async throws
    public func trashedMedia() async -> [MediaTrashTicket]
}
```

- Chuyển bằng `FileManager.moveItem` trong cùng ổ (không chép); thư mục `.trash/media/` thêm vào `LibraryLayout` (tệp `LibraryFiles.swift` là tệp nguy hiểm của module: chỉ thêm hằng số, không đổi cái đã có).
- `LibraryLoader.purgeTrash` mở rộng: xoá thư mục con của `.trash/media/` cũ hơn `trashRetention`. Mốc giờ lấy từ tên thư mục, không từ ngày sửa tệp.
- Bộ theo dõi tệp (`FileWatching`) phải bỏ qua `.trash/media/` và không coi việc chuyển là "bị xoá từ ngoài" (dùng cơ chế `recentWrites`/`inFlightPaths` sẵn có hoặc tương đương).
- Phát `LibraryChange` với `mediaIDs` để giao diện cập nhật.
- Ghi `docs/dinh-dang-tep.md`: thư mục `.trash/media/`.

## 4. Hành vi biên

- Media bị tài liệu trong thùng rác tham chiếu: đang dùng, lý do "Một bộ trình chiếu trong thùng rác còn dùng".
- Hai media cùng nội dung (cùng băm) nhưng khác mã: coi là hai media riêng.
- Thư viện 0 media: báo cáo rỗng, không lỗi.
- Tệp gốc đã mất, còn `.json`: vào `orphanFiles`, đề nghị dọn phần còn lại.
- Đang có thay đổi chưa ghi (`dirty`): `flush()` trước khi quét.
- Thư viện trên ổ mạng chậm: quét huỷ được (`Task.isCancelled` giữa các tệp).

## 5. Test bắt buộc (PR 1)

1. Test chống sót ở mục 3.1 (thư viện mẫu có media ở mọi nơi).
2. Media chỉ nằm trong tài liệu thùng rác, bản nháp, tệp xung đột: không vào `unused`.
3. Tài liệu hỏng trong `presentations/`: `blockedBy` có đường dẫn; `moveMediaToTrash` từ chối.
4. Bảo vệ 14 ngày: media nhập hôm qua có `protectedReason`.
5. Chuyển rồi khôi phục: tệp, `.json`, bộ đệm về đúng chỗ, băm không đổi; `store.media` có lại.
6. Lỗi giữa chừng (thư mục đích chỉ đọc ở media thứ hai): media thứ nhất được hoàn lại.
7. Media thành "đang dùng" giữa lúc quét và lúc chuyển: bị bỏ qua, không lỗi.
8. Media đang trên màn (`liveState`): không dọn được.
9. `purgeTrash`: thư mục 31 ngày bị xoá, 29 ngày còn.
10. Bộ theo dõi tệp không phát "bị xoá từ ngoài" khi chuyển.
11. Hiệu năng (chỉ cảnh báo): 2 000 bộ trình chiếu, 3 000 media, quét dưới 1,5 giây.

Tệp media trong test là dữ liệu sinh (vài byte), không dùng ảnh, video thật.

## 6. PR 2 (Mac), gọn

Sau mẫu M2 (`design/library-care.html`):

- Thư viện › Bảo trì › "Dọn media": nút Quét, bảng (hình nhỏ, tên, loại, dung lượng, ngày nhập), ô chọn, tổng dung lượng sẽ giải phóng, nút "Chuyển vào thùng rác".
- Dòng được bảo vệ hiện mờ kèm lý do. `blockedBy` không rỗng: dải cảnh báo "Hệ thống chưa đọc được N tệp nên chưa thể dọn" kèm nút mở Xử lý xung đột hoặc Finder.
- Sau khi dọn: thông báo có nút Hoàn tác; mục "Media trong thùng rác" liệt kê các lần dọn, nút Khôi phục.
- Vô hiệu nút dọn khi đang Khoá, đang tập dượt hoặc có lớp nào đang lên màn.

### Danh sách thử tay

1. Nhập 3 ảnh, dùng 1 ảnh trong bài hát, chỉnh ngày máy hoặc hạ `graceDays` để thử: quét ra đúng 2 ảnh.
2. Ghim một ảnh vào Bảng bấm nhanh: quét lại, ảnh đó hết trong danh sách.
3. Dọn 2 ảnh: biến khỏi khung Media, dung lượng thư viện giảm.
4. Hoàn tác: 2 ảnh về lại, chiếu được.
5. Xoá bài hát có ảnh nền vào thùng rác rồi quét: ảnh nền vẫn được bảo vệ.
6. Đang chiếu một video, mở Dọn media: nút dọn bị khoá, đầu ra không giật.
7. Mở thư viện trên máy khác (iCloud Drive) sau khi dọn: không báo lỗi thiếu tệp cho media đã dọn.

## 7. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 11 nhóm test đạt, `docs/dinh-dang-tep.md` và bản đồ mã cập nhật, có `.changes/`. PR 2: bảy bước thử tay đạt.

## 8. Không làm

- Tự dọn theo lịch.
- Gộp media trùng nội dung.
- Dọn thư mục `bibles/`, `logs/`.
