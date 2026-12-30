# LibraryStore: đọc ghi thư viện

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `lib`.

## Việc

Đọc ghi thư mục thư viện, theo dõi thay đổi tệp, thùng rác, gói mang đi, bản nháp khi sửa bộ đang lên màn (`DraftStore`), sổ trạng thái buổi nhóm để mở lại sau crash (`ShowJournal`), nhật ký sự cố (`IncidentLog`), Sổ sự kiện, số đo sức khoẻ và gói chẩn đoán của TR.9 (`Diagnostics/`), bảng lệnh (`Palette/`).

## Kiểu chính

`LibraryStore`, `LibraryLoader`, `LibraryContentProvider`, `DraftStore`, `ShowJournal`, `IncidentLog`, `EventJournalStore`, `DiagnosticBundleBuilder`, `AtomicFile`, `PaletteRanker`

## Tệp nguy hiểm

`LibraryFiles.swift` (ghi nguyên tử, sao lưu), `ShowJournal.swift` (khôi phục sau crash).

## Test

`Packages/TrinhChieuCore/Tests/LibraryStoreTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `BundleImportSummary.swift` | `BundleImportProgress`, `BundleImportOutcome`, `BundleImportSummary`: chữ và số của hộp Mở gói (G2): ba ô số, dòng sẽ thêm, mục trùng, media, Kinh Thánh thiếu, câu chân hộp và câu sau khi nhập; tiến độ, kết quả `importBundle`. |
| `DefaultThemes.swift` | `DefaultThemes`: Ba mẫu trình bày tạo sẵn cho thư viện mới, đọc từ `Resources/default-themes/*.json` (thứ tự theo tên tệp). |
| `Diagnostics/DailyJSONLFiles.swift` | `DailyJSONLFiles`: Một thư mục tệp JSON theo dòng, mỗi ngày một tệp `yyyy-MM-dd.jsonl` (Sổ sự kiện, số đo sức khoẻ của TR.9). |
| `Diagnostics/DiagnosticBundle.swift` | `DiagnosticBundle`, `DiagnosticBundleSources`, `DiagnosticBundleBuilder`: Gói chẩn đoán mới (TR.9 mục 2.3): dựng trong bộ nhớ để xem trước, rồi mới ghi ZIP. |
| `Diagnostics/EventJournalStore.swift` | `EventJournalStore`, `HealthLog`: Sổ sự kiện trên đĩa (TR.9 mục 3.2): `Diagnostics/su-kien/yyyy-MM-dd.jsonl`, giữ 14 ngày hoặc 20 MB. |
| `DraftStore.swift` | `EditingDraft`, `DraftHeader`, `DraftStatus`, `DraftStore`: Kho bản nháp: `<thư viện>/.cache/drafts/<mã bộ>.json`, mỗi bộ một tệp, ghi nguyên tử. |
| `FileWatching.swift` | `FileChangeEvent`, `FileWatching`, `NoFileWatching`, `ManualFileWatcher`: Theo dõi thay đổi trong thư mục thư viện do chương trình khác gây ra (iCloud Drive, Dropbox). |
| `IncidentLog.swift` | `IncidentLog`: Nhật ký sự cố cục bộ (TR.4 mục 2): mỗi sự cố một dòng JSON trong `incidents.jsonl`. |
| `LibraryContentProvider.swift` | `LibraryContentProvider`, `LiveTextStyle`, `CacheEntry`: Mẫu chữ khi chiếu (`liveTextStyle`) đổi kiểu ô lời chính khi dựng chuỗi. Nguồn nội dung thật cho `ShowController` và `SceneResolver`: đọc `LibraryStore` và các bản dịch Kinh Thánh đã mở. |
| `LibraryFiles.swift` | `LibraryLayout`, `FileTimestamp`, `Date` (mở rộng), `FileFingerprint`, `AtomicFile`, `WriteGate`, ...: Đường dẫn trong thư mục thư viện (`docs/dinh-dang-tep.md` mục 1). |
| `LibraryLoader.swift` | `LibraryLoader`, `TrashNaming`: Đọc toàn bộ thư mục thư viện ngoài luồng chính (quy tắc 1 của T1.3). |
| `LibraryModels.swift` | `LibraryDocumentKind`, `LoadProblem`, `LibraryChange`, `TrashTicket`, `ConflictResolution`, `PortableBundleKind`, ...: Loại tài liệu có mã UUID, mỗi tài liệu một tệp JSON trong thư mục riêng. |
| `LibraryStore+AttachedLook.swift` | `AttachedLookUsers`, `LibraryStore` (mở rộng): Nơi đang dùng một Cảnh làm Cảnh đi kèm (T1.31): tên bài, bộ trình chiếu và media, xếp theo tên. |
| `LibraryStore+Bundle.swift` | `LibraryStore` (mở rộng) |
| `LibraryStore+Conflicts.swift` | `ConflictFile`, `ConflictOutcome`, `LibraryStore` (mở rộng): Một tệp `<uuid>.conflict-<thời điểm>[-n].json` chờ xử lý (TS.2). |
| `LibraryStore+EverythingSearch.swift` | `LibraryStore` (mở rộng): Tìm mọi thứ (`⌘F`) trên chỉ mục của thư viện. |
| `LibraryStore+GeneratedBackground.swift` | `LibraryStore` (mở rộng): Nền chuyển động (N7, `plans/giai-doan-2/N7-nen-shader.md` mục 2.3): media loại video có tệp mô tả `media/<mã>.tcbg` thay cho tệp video. |
| `LibraryStore+Index.swift` | `IndexEntries`, `LibraryStore` (mở rộng): Dựng mục chỉ mục từ tài liệu (quy tắc 3 của T1.3). |
| `LibraryStore+Media.swift` | `LibraryStore` (mở rộng) |
| `LibraryStore+MediaPlaylists.swift` | `MediaPlaylistEntry`, `LibraryStore` (mở rộng): Một mục của danh sách phát như khung Media hiện (T1.21). |
| `LibraryStore+PageTiming.swift` | `LibraryStore` (mở rộng): lưu và tra Nhịp trang (`timings/`, TA.6); xoá bài thì nhịp vào thùng rác cùng (ở `LibraryStore+Trash.swift`). |
| `LibraryStore+QuickBoard.swift` | `LibraryStore` (mở rộng) |
| `LibraryStore+RelatedSearch.swift` | `LibraryStore` (mở rộng): `searchRelated`, nhóm "Gần nghĩa" (bài hát, câu Kinh Thánh) của Tìm mọi thứ (TA.5). |
| `LibraryStore+SemanticSearch.swift` | `EmbeddingRebuildReport`, `LibraryStore` (mở rộng): dựng kho vectơ phần chênh (`rebuildEmbeddings`, mẻ 64, dừng khi đang nhóm), nhóm "Gần nghĩa" trộn Tìm rộng với kho vectơ (`searchSemantic`) |
| `LibraryStore+ServiceLog.swift` | `ServiceLogState`, `LibraryStore` (mở rộng): Nhật ký buổi nhóm đang ghi. |
| `LibraryStore+ServiceLogHistory.swift` | `ServiceLogSummary`, `ServiceLogTrashTicket`, `LibraryStore` (mở rộng): Một buổi nhóm đã ghi trong `logs/` (TS.1), cho danh sách ở màn xem lại. |
| `LibraryStore+Settings.swift` | `LibraryStore` (mở rộng) |
| `LibraryStore+SlideEdit.swift` | `SlideEditOutcome`, `SlideEditError`, `LibraryStore` (mở rộng): Kết quả một lần sửa bài từ màn Trực tiếp (T1.29), giữ đủ để Hoàn tác. |
| `LibraryStore+StagePresets.swift` | `LibraryStore` (mở rộng) |
| `LibraryStore+Themes.swift` | `ThemeRemoval`, `ThemeUsage`, `LibraryStore` (mở rộng): thêm, sửa, xoá Mẫu trình bày (nhân bản, đổi tên, trả về bản dựng sẵn, đếm chỗ dùng, xoá có mẫu thay và Hoàn tác `restoreTheme`). |
| `LibraryStore+Trash.swift` | `LibraryStore` (mở rộng) |
| `LibraryStore+Watching.swift` | `FileRead`, `WatchedFile`, `LibraryStore` (mở rộng): Kết quả đọc một tệp khi có sự kiện thay đổi; đọc qua `watchReader` có hạn 5 giây, giải mã ở nền (`decodeInBackground`, T36). |
| `LibraryStore.swift` | `LibraryStore`, `DocumentKey`: Thư viện trên đĩa: nguồn sự thật duy nhất (`docs/dinh-dang-tep.md`). |
| `LockedValue.swift` | `LockedValue`: Giá trị có khoá, thay `Synchronization.Mutex` (TR.1). |
| `Maintenance/BundleBackupPolicy.swift` | `BundleBackupSettings`, `BundleBackupRecord`, `BundleBackupDecision`, `BundleBackupPolicy`: Chính sách thuần của Bản sao lưu chương trình (TS.4 mục 4): không đụng đĩa, mọi thời gian truyền vào. |
| `Maintenance/LibraryStore+BundleBackup.swift` | `LibraryStore` (mở rộng): Bản sao lưu chương trình (TS.4): dấu vân tay chương trình, ước lượng dung lượng, xuất an toàn qua `.partial`. |
| `Maintenance/LibraryStore+MediaRelink.swift` | `MediaRelinkReport`, `MediaRelinkError`, `LibraryStore` (mở rộng): Tìm lại tệp media bị thiếu (Phuoc 2026-12-30: "cho phép link lại tệp bị thiếu"). |
| `Maintenance/LibraryStore+MediaReplace.swift` | `MediaReplaceTicket`, `LibraryStore` (mở rộng): Thay một media bằng tệp khác nội dung (Phuoc 2026-12-30, phương án A: "Thay bằng tệp khác…"). |
| `Maintenance/LibraryStore+MediaTrash.swift` | `MediaTrashTicket`, `MediaCleanupError`, `LibraryStore` (mở rộng): Phiếu một lần dọn media (TS.3): đủ để ``LibraryStore/restoreMedia(_:)`` hoàn tác. |
| `Maintenance/MediaReferences.swift` | `MediaReference`, `MediaReferences`: Bộ gom mã media mà một tài liệu nhắc tới (TS.3 mục 3.1). |
| `Maintenance/MediaUsage.swift` | `MediaUsageReport`, `LibraryStore` (mở rộng): Kết quả quét media dùng ở đâu (TS.3 mục 3.2). |
| `Palette/PaletteModels.swift` | `PaletteGroup`, `PaletteCommandID`, `PaletteTarget`, `PaletteCommand`, `PaletteItem`, `PaletteScriptureContext`, ...: Nhóm kết quả của Bảng lệnh (đặc tả T1.10). |
| `Palette/PaletteRanker.swift` | `PaletteRanker`: Xếp hạng kết quả của Bảng lệnh (đặc tả T1.10 mục "Xếp hạng"). |
| `Palette/PaletteShortcuts.swift` | `PaletteShortcuts`: Chữ phím của các dòng lệnh Bảng lệnh đọc từ bảng phím đang dùng (giai đoạn 5, K3b), để đổi phím ở Cài đặt > Phím tắt thì Bảng lệnh hiện đúng phím mới. |
| `PortableBundle.swift` | `PortableBundleArchive`: Đọc ghi tệp ZIP của gói mang đi (`.tcbundle`, `docs/dinh-dang-tep.md` mục 7). |
| `SHA256.swift` | `StreamingSHA256`, `MediaHasher`, `Hasher256`: SHA-256 tính theo luồng, viết bằng Swift thuần để chạy được trên Linux (không có CryptoKit). |
| `Search/EverythingSearch.swift` | `EverythingSearch`: Dựng kết quả Tìm mọi thứ (`⌘F`) từ kết quả chỉ mục. |
| `Search/EverythingSearchModels.swift` | `EverythingGroup`, `EverythingColumn`, `EverythingTarget`, `EverythingRow`, `EverythingSection`, `EverythingResult`: Nhóm kết quả của Tìm mọi thứ (`⌘F`, đặc tả T1.25 mục 5 điểm 8). |
| `ShowJournal.swift` | `RecoveryDecision`, `ShowJournalWarning`, `ShowJournal`: Sổ trạng thái buổi nhóm (TR.2): giữ ảnh chụp mới nhất trên đĩa để mở lại sau crash, và dấu thoát sạch. |

<!-- /ban-do:tep -->
