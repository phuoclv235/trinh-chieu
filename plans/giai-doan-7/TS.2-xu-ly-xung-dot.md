# TS.2 Màn Xử lý xung đột

**Model:** Opus 5.5 · **Nguồn:** đề xuất 8 ở `docs/de-xuat.md`; Phuoc 2026-12-17 · **Phụ thuộc:** T1.3 (giữ tệp `.conflict-`, đã có) · **Ước lượng:** PR 1 Linux 2 ngày; mẫu M2 (chung); PR 2 Mac 2 ngày.

## 1. Mục tiêu

Khi hai máy cùng sửa một bộ trình chiếu qua iCloud Drive hay Dropbox, T1.3 đã giữ đủ hai bản: bản trong bộ nhớ thắng và được ghi lại, bản từ máy kia nằm ở `<uuid>.conflict-<mốc giờ>.json`, kèm một dòng trong `loadProblems` (`LoadProblem.Kind.syncConflict`). Hiện người dùng chỉ thấy cảnh báo, không có cách xem và chọn. Task này cho họ so hai bản cạnh nhau và chọn giữ gì **theo từng đoạn** (Câu 1, Điệp khúc…).

## 2. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Tạo tệp xung đột, tên `<uuid>.conflict-<yyyyMMdd'T'HHmmss'Z'>[-n].json` | `LibraryStore+Watching.swift` (`keepConflict`) |
| Báo khi nạp thư viện | `LibraryLoader.conflictProblem`, `LoadProblem` |
| Giải mã có migration | `DocumentDecoding.decode` |
| Lời một trang thành chữ | `LyricsText.slideText` (`Importers`), `Slide.primaryText` (`CoreModel/Editing/SlideText.swift`) |
| Quy tắc sửa bộ đang lên màn | `EditGuard`, `DraftStore` |

## 3. Phạm vi

- **Bộ trình chiếu:** so và gộp theo đoạn.
- **Loại khác** (mẫu trình bày, chương trình, chương trình mẫu, Cảnh đầu ra, Thao tác nhanh, danh sách phát): chỉ chọn cả bản. Màn hiện ngày sửa, tóm tắt khác biệt (số mục, tên).

## 4. PR 1 (Linux): lõi

### 4.1 So và gộp (thuần)

Tệp mới `CoreModel/Editing/PresentationDiff.swift`. Không sửa `Document/*`.

```swift
public struct PresentationComparison: Sendable, Hashable {
    public enum Side: String, Sendable, Codable { case mine, theirs }
    public enum State: String, Sendable { case same, changed, onlyMine, onlyTheirs }

    public struct Section: Sendable, Hashable, Identifiable {
        public var id: UUID                 // mã nhóm (SlideGroup.id); nhóm chỉ có ở một bên dùng mã của bên đó
        public var label: GroupLabel
        public var state: State
        public var mineLines: [String]      // lời từng trang nối bằng dòng trống; rỗng khi không có
        public var theirsLines: [String]
        public var nonTextChanged: Bool     // nền, vị trí, hành động khác nhau dù chữ giống
    }
    public struct Field: Sendable, Hashable, Identifiable {   // tên bài, số, tác giả, khoá nhạc, mẫu trình bày, thứ tự
        public var id: String
        public var name: String             // tên tiếng Việt để hiện
        public var mine: String
        public var theirs: String
    }
    public var sections: [Section]          // theo thứ tự của bản mine, nhóm chỉ có ở theirs chèn sau nhóm đứng trước nó
    public var fields: [Field]              // chỉ các trường khác nhau
    public var isIdentical: Bool
}

public struct ConflictChoices: Sendable, Hashable {
    public var sections: [UUID: PresentationComparison.Side]   // thiếu: giữ mine
    public var fields: [String: PresentationComparison.Side]
    public var keepBothForChanged: Bool                        // đoạn "changed": giữ cả hai, bản theirs thành nhóm mới ngay sau
}

public enum PresentationDiff {
    public static func compare(mine: Presentation, theirs: Presentation) -> PresentationComparison
    /// Bản gộp giữ `mine.id`, `createdAt`; `modifiedAt = now`. Nhóm lấy từ theirs được cấp mã trang mới nếu trùng mã với
    /// trang đang có. Thứ tự hát (arrangements) lấy theo lựa chọn trường "thứ tự"; mã nhóm không còn tồn tại bị gỡ khỏi
    /// mọi thứ tự.
    public static func merge(mine: Presentation, theirs: Presentation, choices: ConflictChoices, now: Date) -> Presentation
}
```

Ghép nhóm giữa hai bản: (1) cùng `SlideGroup.id`; (2) còn lại, cùng nhãn (`kind`, `number`, `custom`) và chữ đã gộp dấu (`VietText.foldLoose`) trùng; (3) còn lại là `onlyMine`, `onlyTheirs`. "Chữ giống" so sau khi cắt khoảng trắng cuối dòng và gộp dòng trống thừa.

Bất biến phải có test: `merge` với mọi lựa chọn là `mine` cho lại đúng `mine` (trừ `modifiedAt`); mọi lựa chọn là `theirs` cho nội dung của `theirs` với `id` của `mine`; kết quả luôn mã hoá và giải mã lại được; không có hai trang hay hai nhóm trùng mã.

### 4.2 Kho

Tệp mới `LibraryStore/LibraryStore+Conflicts.swift`:

```swift
public struct ConflictFile: Sendable, Hashable, Identifiable {
    public var id: String               // đường dẫn tương đối
    public var documentID: UUID
    public var kind: LibraryDocumentKind
    public var detectedAt: Date?        // từ tên tệp
    public var title: String            // tên bản trong thư viện; "(đã xoá)" khi không còn
    public var readable: Bool
}

public enum ConflictOutcome: Sendable {
    case keepMine
    case keepTheirs
    case merged(Presentation)           // chỉ cho bộ trình chiếu
}

extension LibraryStore {
    /// Quét mọi thư mục tài liệu ở nền, cũ nhất trước.
    public func conflictFiles() async -> [ConflictFile]
    /// Hai bản để so. `theirs` nil khi tệp xung đột hỏng (khi đó chỉ được chọn keepMine hoặc bỏ qua).
    public func loadConflict(_ file: ConflictFile) async -> (mine: Data?, theirs: Data?)
    public func loadPresentationConflict(_ file: ConflictFile) async -> (mine: Presentation?, theirs: Presentation?)
    /// Áp dụng: lưu kết quả như một lần `save` thường (qua hàng ghi, chỉ mục cập nhật), chuyển tệp xung đột vào
    /// `.trash/` (giữ 30 ngày), gỡ dòng `loadProblems` tương ứng. Bản trong thư viện đã bị xoá mà chọn keepTheirs:
    /// khôi phục thành tài liệu mới với mã cũ.
    public func resolveConflict(_ file: ConflictFile, outcome: ConflictOutcome) async throws
}
```

- Trước khi ghi đè bản trong thư viện bằng `keepTheirs` hoặc `merged`: chép bản hiện tại vào `.trash/` (một bản sao lưu, theo quy tắc CLAUDE.md mục 3 về giữ bản cũ).
- Nhiều tệp xung đột cho cùng một tài liệu: xử lý từng tệp, cũ trước; sau mỗi lần, "bản của bạn" là kết quả lần trước.
- Bộ đang lên màn: `resolveConflict` không tự đổi nội dung đang chiếu. Lõi trả lỗi `LibraryStoreError` mới (ví dụ `.documentOnAir(UUID)`) khi bên gọi báo tài liệu đang lên màn; PR 2 khi đó đưa bản gộp vào đường bản nháp của T1.14 ("Áp dụng" khi người trực sẵn sàng). Thread code xem `EditGuard`/`OnAir` để dùng đúng hàm kiểm sẵn có, không viết lại.

## 5. Độ bền và hành vi biên

- Tệp xung đột hỏng, rỗng, sai loại: `readable = false`; vẫn hiện, cho "Bỏ tệp này" (vào thùng rác).
- Tệp xung đột giống hệt bản hiện tại (`isIdentical`): màn đề nghị dọn luôn, một lần bấm.
- Tệp xung đột ở phiên bản lược đồ cũ: đi qua migration như mọi tệp; lược đồ mới hơn app: `readable = false`, lý do "Tệp tạo bởi bản mới hơn".
- Tệp biến mất giữa chừng (máy kia dọn trước): `resolveConflict` coi là xong, không lỗi.
- Đọc có trần 32 MB mỗi tệp.

## 6. Test bắt buộc (PR 1)

1. Hai bản sửa hai đoạn khác nhau: hai `changed`, còn lại `same`; gộp lấy mỗi bên một đoạn ra đủ cả hai phần sửa.
2. Một bên thêm đoạn, bên kia xoá đoạn: `onlyTheirs`, `onlyMine`; chọn từng bên ra đúng.
3. Đổi nhãn mà giữ chữ; đổi chữ mà giữ mã: ghép đúng theo quy tắc 1 rồi 2.
4. `keepBothForChanged`: nhóm mới có mã mới, không trùng mã trang.
5. Ba bất biến ở mục 4.1, chạy trên 200 cặp sinh ngẫu nhiên có hạt giống.
6. Thứ tự hát trỏ tới nhóm bị bỏ: được gỡ, bộ vẫn hợp lệ.
7. `conflictFiles` nhận đúng tên có hậu tố `-1`, bỏ qua tệp tên gần giống; đủ mọi loại tài liệu.
8. `resolveConflict`: tệp xung đột vào thùng rác, `loadProblems` bớt một dòng, chỉ mục tìm thấy lời mới, bản cũ có trong thùng rác.
9. Tệp xung đột hỏng (`CorruptCorpus`), rỗng, lược đồ tương lai: không sập, `readable = false`.
10. Tệp biến mất trước khi áp dụng: không lỗi.
11. Hiệu năng (chỉ cảnh báo): so hai bộ 200 trang dưới 20 ms.

## 7. PR 2 (Mac), gọn

Sau mẫu M2:

- Cảnh báo xung đột hiện có (ở `WarningCenter` hay danh sách vấn đề của Thư viện) thêm nút "Xem và chọn".
- Màn hai cột "Bản của bạn" | "Bản từ máy khác" (kèm giờ phát hiện), từng đoạn một hàng, chữ khác được tô; mỗi hàng ba lựa chọn: Giữ của bạn, Lấy của máy khác, Giữ cả hai. Phần trường (tên, số, tác giả) ở đầu.
- Nút tắt: "Giữ hết của bạn", "Lấy hết của máy khác". Nút chính "Áp dụng" (không dùng chữ OK).
- Loại tài liệu khác: hai thẻ tóm tắt và hai nút chọn cả bản.
- Bộ đang lên màn: Áp dụng thành bản nháp theo T1.14, có dòng giải thích.

### Danh sách thử tay

1. Tạo xung đột thật: mở cùng thư viện iCloud Drive trên hai máy (hoặc sửa tệp JSON bằng tay khi app còn thay đổi chưa ghi): cảnh báo xuất hiện, có nút "Xem và chọn".
2. Hai máy sửa hai đoạn khác nhau: màn tô đúng hai đoạn; lấy mỗi bên một đoạn, Áp dụng: bài có đủ hai phần sửa.
3. "Giữ cả hai" một đoạn: bài có thêm một nhóm ngay sau.
4. Sau Áp dụng: cảnh báo mất, tệp `.conflict-` không còn trong thư mục, có trong thùng rác.
5. Làm hỏng tệp xung đột: màn báo không đọc được, cho bỏ tệp.
6. Xung đột trên bài đang chiếu: LED không đổi cho tới khi bấm Áp dụng bản nháp.
7. Xung đột của một chương trình: chọn cả bản hoạt động.

## 8. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 11 nhóm test đạt, bản đồ mã và `.changes/`. PR 2: bảy bước thử tay đạt ở ba cỡ cửa sổ.

## 9. Không làm

- Gộp ba bên (không có bản gốc chung để so).
- So theo từng chữ trong dòng (chỉ tô dòng khác).
- Tự gộp không hỏi.
