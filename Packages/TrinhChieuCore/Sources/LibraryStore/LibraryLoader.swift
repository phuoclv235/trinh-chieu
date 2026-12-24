import CoreModel
import Foundation

/// Đọc toàn bộ thư mục thư viện ngoài luồng chính (quy tắc 1 của T1.3).
enum LibraryLoader {
    struct Snapshot: Sendable {
        var info: LibraryInfo
        var presentations: [UUID: Presentation] = [:]
        var themes: [UUID: Theme] = [:]
        var plans: [UUID: ServicePlan] = [:]
        var looks: [UUID: OutputLook] = [:]
        var planTemplates: [UUID: PlanTemplate] = [:]
        var macros: [UUID: Macro] = [:]
        var mediaPlaylists: [UUID: MediaPlaylist] = [:]
        var pageTimings: [UUID: PageTimingTrack] = [:]
        var quickBoard = QuickBoard()
        var stagePresets = StagePresetBook()
        var media: [MediaID: MediaAssetInfo] = [:]
        var generatedBackgrounds: [MediaID: GeneratedBackground] = [:]
        var fingerprints: [String: FileFingerprint] = [:]
        var problems: [LoadProblem] = []
        /// Tài liệu tạo khi mở (chuyển nhóm cũ) mà ghi lỗi: thư viện ghi lại sau khi mở.
        var unsaved: [DocumentKey] = []
    }

    private enum Outcome: Sendable {
        case presentation(Presentation, String, FileFingerprint)
        case theme(Theme, String, FileFingerprint)
        case plan(ServicePlan, String, FileFingerprint)
        case look(OutputLook, String, FileFingerprint)
        case planTemplate(PlanTemplate, String, FileFingerprint)
        case macro(Macro, String, FileFingerprint)
        case mediaPlaylist(MediaPlaylist, String, FileFingerprint)
        case pageTiming(PageTimingTrack, String, FileFingerprint)
        case media(MediaAssetInfo, String, FileFingerprint)
        case problem(LoadProblem)
    }

    private struct Job: Sendable {
        enum Target: Sendable {
            case document(LibraryDocumentKind, UUID)
            case media(MediaID)
        }

        var target: Target
        var relativePath: String
    }

    static func load(_ layout: LibraryLayout, configuration: LibraryStoreConfiguration) async throws -> Snapshot {
        let manager = FileManager.default
        // Thư viện có từ trước T1.21 chưa có thư mục danh sách phát: chuyển "Nhóm" cũ một lần sau khi đọc xong.
        let playlistsDirectoryName = LibraryDocumentKind.mediaPlaylist.directoryName
        let playlistsDirectory = layout.url(playlistsDirectoryName)
        let convertsGroups = !manager.fileExists(atPath: playlistsDirectory.path)
        for directory in layout.requiredDirectories where !(convertsGroups && directory == playlistsDirectoryName) {
            try manager.createDirectory(at: layout.url(directory), withIntermediateDirectories: true)
        }
        removeTemporaryFiles(layout)
        purgeTrash(layout, configuration: configuration)

        let now = configuration.now()
        var problems: [LoadProblem] = []
        let jobs = makeJobs(layout, problems: &problems, now: now)

        var snapshot = Snapshot(info: LibraryInfo(createdAt: now.wholeSeconds))
        snapshot.problems = problems
        let outcomes = await withTaskGroup(of: Outcome.self, returning: [Outcome].self) { group in
            for job in jobs {
                group.addTask { loadJob(job, layout: layout, configuration: configuration) }
            }
            var collected: [Outcome] = []
            collected.reserveCapacity(jobs.count)
            for await outcome in group {
                collected.append(outcome)
            }
            return collected
        }
        for outcome in outcomes {
            switch outcome {
            case .presentation(let value, let path, let fingerprint):
                snapshot.presentations[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .theme(let value, let path, let fingerprint):
                snapshot.themes[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .plan(let value, let path, let fingerprint):
                snapshot.plans[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .look(let value, let path, let fingerprint):
                snapshot.looks[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .planTemplate(let value, let path, let fingerprint):
                snapshot.planTemplates[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .macro(let value, let path, let fingerprint):
                snapshot.macros[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .mediaPlaylist(let value, let path, let fingerprint):
                snapshot.mediaPlaylists[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .pageTiming(let value, let path, let fingerprint):
                snapshot.pageTimings[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .media(let value, let path, let fingerprint):
                snapshot.media[value.id] = value
                snapshot.fingerprints[path] = fingerprint
            case .problem(let problem):
                snapshot.problems.append(problem)
            }
        }
        loadGeneratedBackgrounds(into: &snapshot, layout: layout)
        try loadLibraryInfo(into: &snapshot, layout: layout, configuration: configuration)
        loadQuickBoard(into: &snapshot, layout: layout, configuration: configuration)
        loadStagePresets(into: &snapshot, layout: layout, configuration: configuration)
        if convertsGroups {
            convertMediaGroups(into: &snapshot, layout: layout, configuration: configuration)
        }
        snapshot.problems.sort { $0.relativePath < $1.relativePath }
        return snapshot
    }

    /// Đọc thông số Nền chuyển động (N7). Tệp quá lớn, hỏng, thiếu: bỏ qua (lớp đó trống khi chiếu, có cảnh báo nhẹ ở
    /// lõi dựng hình), không chặn việc mở thư viện.
    static func loadGeneratedBackgrounds(into snapshot: inout Snapshot, layout: LibraryLayout) {
        for info in snapshot.media.values where info.isGeneratedBackground && info.origin.kind == .copied {
            let url = layout.url(LibraryLayout.mediaFilePath(info.id, fileExtension: info.fileExtension))
            guard let spec = LibraryStore.readGeneratedBackground(at: url) else { continue }
            snapshot.generatedBackgrounds[info.id] = spec
        }
    }

    // MARK: - Từng tệp

    private static func makeJobs(_ layout: LibraryLayout, problems: inout [LoadProblem], now: Date) -> [Job] {
        var jobs: [Job] = []
        for kind in LibraryDocumentKind.allCases {
            for name in fileNames(in: layout.url(kind.directoryName)) {
                let path = "\(kind.directoryName)/\(name)"
                if let id = LibraryLayout.documentID(fileName: name) {
                    jobs.append(Job(target: .document(kind, id), relativePath: path))
                } else if name.contains(".conflict-"), name.hasSuffix(".json") {
                    problems.append(conflictProblem(relativePath: path, now: now))
                }
            }
        }
        for name in fileNames(in: layout.url(LibraryLayout.mediaDirectory)) {
            if let id = LibraryLayout.mediaID(infoFileName: name) {
                jobs.append(Job(target: .media(id), relativePath: "\(LibraryLayout.mediaDirectory)/\(name)"))
            }
        }
        return jobs
    }

    static func conflictProblem(relativePath: String, now: Date) -> LoadProblem {
        let message =
            UIText.s("Tệp %@ là bản trên đĩa bị đổi ngoài Hệ thống khi bạn còn thay đổi chưa ghi. ", "\(relativePath)")
            + UIText.t("Hệ thống giữ bản của bạn; mở tệp này nếu cần lấy lại nội dung.")
        return LoadProblem(kind: .syncConflict, relativePath: relativePath, message: message, occurredAt: now)
    }

    private static func loadJob(_ job: Job, layout: LibraryLayout, configuration: LibraryStoreConfiguration)
        -> Outcome
    {
        let now = configuration.now()
        let path = job.relativePath
        do {
            switch job.target {
            case .document(let kind, let id):
                switch kind {
                case .presentation:
                    let loaded = try readDocument(Presentation.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    return .presentation(loaded.value, path, loaded.fingerprint)
                case .theme:
                    let loaded = try readDocument(Theme.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    return .theme(loaded.value, path, loaded.fingerprint)
                case .plan:
                    let loaded = try readDocument(ServicePlan.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    return .plan(loaded.value, path, loaded.fingerprint)
                case .look:
                    let loaded = try readDocument(OutputLook.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    // Dấu vân tay giữ của bản trên đĩa: bản sửa chỉ ghi lại khi bạn lưu cảnh này.
                    let repaired = LibraryStore.libraryLook(loaded.value)
                    LibraryStore.logLookFixes(repaired.fixes, path: path, log: configuration.log)
                    return .look(repaired.look, path, loaded.fingerprint)
                case .planTemplate:
                    let loaded = try readDocument(PlanTemplate.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    return .planTemplate(loaded.value, path, loaded.fingerprint)
                case .macro:
                    let loaded = try readDocument(Macro.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    return .macro(loaded.value, path, loaded.fingerprint)
                case .mediaPlaylist:
                    let loaded = try readDocument(MediaPlaylist.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    logDroppedPlaylistItems(loaded.value, path: path, layout: layout, log: configuration.log)
                    return .mediaPlaylist(loaded.value, path, loaded.fingerprint)
                case .pageTiming:
                    let loaded = try readDocument(PageTimingTrack.self, path, kind, layout, configuration)
                    guard loaded.value.id == id else { return idMismatch(path, now: now) }
                    return .pageTiming(loaded.value, path, loaded.fingerprint)
                }
            case .media(let id):
                let loaded = try readFile(MediaAssetInfo.self, path, .media, layout, configuration)
                guard loaded.value.id == id else { return idMismatch(path, now: now) }
                return .media(loaded.value, path, loaded.fingerprint)
            }
        } catch {
            return .problem(DocumentDecoding.problem(for: error, relativePath: path, at: now))
        }
    }

    private static func readDocument<Value: VersionedDocument>(
        _ type: Value.Type, _ path: String, _ kind: LibraryDocumentKind, _ layout: LibraryLayout,
        _ configuration: LibraryStoreConfiguration
    ) throws -> (value: Value, fingerprint: FileFingerprint) {
        try readFile(type, path, kind.documentKind, layout, configuration)
    }

    /// Đọc, chuyển đổi nếu cần (ghi `.bak` trước khi ghi đè), giải mã.
    static func readFile<Value: VersionedDocument>(
        _ type: Value.Type, _ path: String, _ kind: DocumentKind, _ layout: LibraryLayout,
        _ configuration: LibraryStoreConfiguration
    ) throws -> (value: Value, fingerprint: FileFingerprint) {
        let url = layout.url(path)
        let data = try Data(contentsOf: url)
        let decoded = try DocumentDecoding.decode(type, from: data, kind: kind, migrate: configuration.migrate)
        guard decoded.migratedFrom != nil else {
            return (decoded.value, FileFingerprint(data))
        }
        try writeBackup(of: data, for: url, now: configuration.now())
        try AtomicFile.write(decoded.data, to: url)
        configuration.log.log(
            .info, "Đã chuyển đổi \(path) lên định dạng hiện tại", category: "LibraryStore", module: .lib)
        return (decoded.value, FileFingerprint(decoded.data))
    }

    /// Bản sao tệp cũ trước khi chuyển đổi: `<tên>.bak`; nếu đã có thì `<tên>.<thời điểm>.bak`. Trả tên tệp sao.
    @discardableResult
    static func writeBackup(of data: Data, for url: URL, now: Date) throws -> String {
        let directory = url.deletingLastPathComponent()
        var backup = directory.appendingPathComponent(url.lastPathComponent + ".bak")
        if FileManager.default.fileExists(atPath: backup.path) {
            let stamp = FileTimestamp.string(from: now)
            backup = directory.appendingPathComponent(url.lastPathComponent + ".\(stamp).bak")
        }
        try AtomicFile.write(data, to: backup)
        return backup.lastPathComponent
    }

    private static func idMismatch(_ path: String, now: Date) -> Outcome {
        let message = UIText.s("Tệp %@ có mã bên trong không khớp tên tệp nên Hệ thống bỏ qua.", "\(path)")
        return .problem(LoadProblem(kind: .idMismatch, relativePath: path, message: message, occurredAt: now))
    }

    // MARK: - library.json

    private static func loadLibraryInfo(
        into snapshot: inout Snapshot, layout: LibraryLayout, configuration: LibraryStoreConfiguration
    ) throws {
        let path = LibraryLayout.libraryFileName
        let now = configuration.now()
        if FileManager.default.fileExists(atPath: layout.url(path).path) {
            do {
                snapshot.info = try readFile(LibraryInfo.self, path, .library, layout, configuration).value
                return
            } catch {
                // Không ghi đè library.json hỏng: dùng thông tin tạm trong bộ nhớ, báo để bạn xử lý.
                snapshot.problems.append(DocumentDecoding.problem(for: error, relativePath: path, at: now))
                snapshot.info = LibraryInfo(createdAt: now.wholeSeconds)
                return
            }
        }
        // Thư viện mới (hoặc mất library.json): tạo thông tin, thêm mẫu tạo sẵn nếu chưa có mẫu nào.
        var info = LibraryInfo(createdAt: now.wholeSeconds)
        if snapshot.themes.isEmpty {
            let themes = configuration.makeInitialThemes()
            for theme in themes {
                let themePath = LibraryLayout.documentPath(.theme, theme.id)
                let data = try DocumentCoding.encode(theme)
                try AtomicFile.write(data, to: layout.url(themePath))
                snapshot.themes[theme.id] = theme
                snapshot.fingerprints[themePath] = FileFingerprint(data)
            }
            info.defaultThemeID = themes.first?.id
            let scripture = themes.first { $0.id == DefaultThemes.scriptureID }
            info.defaultScriptureThemeID = scripture?.id ?? themes.first?.id
        }
        let data = try DocumentCoding.encode(info)
        try AtomicFile.write(data, to: layout.url(path))
        snapshot.info = info
    }

    // MARK: - media-playlists/

    /// Mục bị bỏ khi đọc (trùng, hỏng, quá ``MediaPlaylist/maxItems``) ghi cảnh báo vào log; tệp gốc chỉ bị thay khi
    /// bạn lưu danh sách.
    private static func logDroppedPlaylistItems(
        _ playlist: MediaPlaylist, path: String, layout: LibraryLayout, log: any LogSink
    ) {
        let stored = (try? Data(contentsOf: layout.url(path))).map(MediaPlaylist.storedItemCount(in:)) ?? 0
        let dropped = stored - playlist.items.count
        guard dropped > 0 else { return }
        let limit = MediaPlaylist.maxItems
        log.log(
            .warning, "Danh sách phát \(path): bỏ \(dropped) mục không đọc được, trùng hoặc quá \(limit) mục.",
            category: "LibraryStore", module: .lib)
    }

    /// Thư mục tạm khi chuyển Nhóm cũ: ghi đủ tệp ở đây rồi mới đổi tên thành `media-playlists/`.
    static let convertingPlaylistsDirectory = ".media-playlists.converting"

    /// Chuyển "Nhóm" cũ (thẻ của media, T1.17) thành danh sách phát cùng tên (T1.21). Chỉ ghi tệp mới, không đè
    /// tệp nào (thẻ trong `media/<mã>.json` giữ nguyên) nên không cần `.bak`.
    ///
    /// `media-playlists/` chỉ xuất hiện khi bước chuyển đã xong: tệp ghi vào thư mục tạm rồi đổi tên cả thư mục một
    /// lần. Mở bị ngắt giữa chừng (sập, mất điện) thì lần mở sau chưa thấy thư mục và chuyển lại; mã tất định nên kết
    /// quả y như lần đầu. Ghi lỗi thì vẫn tạo `media-playlists/`, báo, giữ danh sách trong bộ nhớ và thư viện thử ghi
    /// lại sau khi mở.
    private static func convertMediaGroups(
        into snapshot: inout Snapshot, layout: LibraryLayout, configuration: LibraryStoreConfiguration
    ) {
        let manager = FileManager.default
        let finalName = LibraryDocumentKind.mediaPlaylist.directoryName
        let final = layout.url(finalName)
        let staging = layout.url(convertingPlaylistsDirectory)
        try? manager.removeItem(at: staging)
        let playlists = MediaPlaylist.migratingGroups(snapshot.media.values, libraryID: snapshot.info.id)
        var encoded: [(MediaPlaylist, Data)] = []
        do {
            for playlist in playlists {
                encoded.append((playlist, try DocumentCoding.encode(playlist)))
            }
            if !encoded.isEmpty {
                try manager.createDirectory(at: staging, withIntermediateDirectories: true)
                for (playlist, data) in encoded {
                    try AtomicFile.write(data, to: staging.appendingPathComponent("\(playlist.id.uuidString).json"))
                }
                try AtomicFile.rename(staging, to: final)
            } else {
                try manager.createDirectory(at: final, withIntermediateDirectories: true)
            }
            for (playlist, data) in encoded {
                let path = LibraryLayout.documentPath(.mediaPlaylist, playlist.id)
                snapshot.mediaPlaylists[playlist.id] = playlist
                snapshot.fingerprints[path] = FileFingerprint(data)
            }
        } catch {
            try? manager.removeItem(at: staging)
            try? manager.createDirectory(at: final, withIntermediateDirectories: true)
            let message = LibraryStoreError.writeFailed(path: finalName, reason: String(describing: error)).message
            let now = configuration.now()
            snapshot.problems.append(
                LoadProblem(kind: .writeFailed, relativePath: finalName, message: message, occurredAt: now))
            for playlist in playlists {
                snapshot.mediaPlaylists[playlist.id] = playlist
                snapshot.unsaved.append(DocumentKey(.mediaPlaylist, playlist.id))
            }
        }
        guard !playlists.isEmpty else { return }
        configuration.log.log(
            .info, "Đã chuyển \(playlists.count) nhóm media thành danh sách phát", category: "LibraryStore",
            module: .lib)
    }

    // MARK: - quick-board.json

    /// Bảng bấm nhanh (TD.7). Chưa có tệp: bảng rỗng, không tạo tệp. Tệp hỏng, cụt, 0 byte, định dạng mới hơn: bảng
    /// rỗng, giữ bản trên đĩa dưới tên `.bak` (lần lưu sau mới ghi đè), báo trong ``LibraryStore/loadProblems``.
    private static func loadQuickBoard(
        into snapshot: inout Snapshot, layout: LibraryLayout, configuration: LibraryStoreConfiguration
    ) {
        let path = LibraryLayout.quickBoardFileName
        guard FileManager.default.fileExists(atPath: layout.url(path).path) else { return }
        switch readQuickBoard(path, layout: layout, configuration: configuration) {
        case .success(let board, let fingerprint):
            snapshot.quickBoard = board
            snapshot.fingerprints[path] = fingerprint
        case .failure(let problem):
            snapshot.problems.append(problem)
        }
    }

    enum QuickBoardRead: Sendable {
        case success(QuickBoard, FileFingerprint)
        case failure(LoadProblem)
    }

    /// Đọc `quick-board.json`; ô bị bỏ (đích lạ, trùng, quá 27) ghi cảnh báo vào log. Lỗi: giữ bản `.bak`.
    static func readQuickBoard(_ path: String, layout: LibraryLayout, configuration: LibraryStoreConfiguration)
        -> QuickBoardRead
    {
        let url = layout.url(path)
        let now = configuration.now()
        do {
            let loaded = try readFile(QuickBoard.self, path, .quickBoard, layout, configuration)
            let stored = (try? Data(contentsOf: url)).map(QuickBoard.storedItemCount(in:)) ?? 0
            let dropped = stored - loaded.value.pinned.count
            if dropped > 0 {
                let limit = QuickBoard.maxPinned
                let message = UIText.s(
                    "Bảng bấm nhanh: bỏ %@ ô không đọc được, trùng hoặc quá %@ ô.", "\(dropped)", "\(limit)")
                configuration.log.log(.warning, message, category: "LibraryStore", module: .lib)
            }
            return .success(loaded.value, loaded.fingerprint)
        } catch {
            var problem = DocumentDecoding.problem(for: error, relativePath: path, at: now)
            let reason =
                problem.kind == .newerSchema
                ? UIText.t("do phiên bản Hệ thống mới hơn tạo") : UIText.t("không đọc được")
            problem.message = UIText.s("Bảng bấm nhanh (%@) %@ nên Hệ thống dùng bảng trống.", "\(path)", "\(reason)")
            if let data = try? Data(contentsOf: url), let name = try? writeBackup(of: data, for: url, now: now) {
                problem.message += UIText.s(" Bản trên đĩa được giữ ở %@.", "\(name)")
            }
            configuration.log.log(.warning, problem.message, category: "LibraryStore", module: .lib)
            return .failure(problem)
        }
    }

    // MARK: - stage-presets.json

    /// Bố cục sân khấu đã lưu (TZ.10). Chưa có tệp: sổ rỗng, không tạo tệp. Tệp hỏng, cụt, 0 byte, định dạng mới hơn:
    /// sổ rỗng, giữ bản trên đĩa dưới tên `.bak` (lần lưu sau mới ghi đè), báo trong ``LibraryStore/loadProblems``.
    private static func loadStagePresets(
        into snapshot: inout Snapshot, layout: LibraryLayout, configuration: LibraryStoreConfiguration
    ) {
        let path = LibraryLayout.stagePresetsFileName
        guard FileManager.default.fileExists(atPath: layout.url(path).path) else { return }
        switch readStagePresets(path, layout: layout, configuration: configuration) {
        case .success(let book, let fingerprint):
            snapshot.stagePresets = book
            snapshot.fingerprints[path] = fingerprint
        case .failure(let problem):
            snapshot.problems.append(problem)
        }
    }

    enum StagePresetsRead: Sendable {
        case success(StagePresetBook, FileFingerprint)
        case failure(LoadProblem)
    }

    /// Đọc `stage-presets.json`; bố cục hỏng bị bỏ từng cái (giải mã khoan dung). Lỗi cả tệp: giữ bản `.bak`.
    static func readStagePresets(_ path: String, layout: LibraryLayout, configuration: LibraryStoreConfiguration)
        -> StagePresetsRead
    {
        let url = layout.url(path)
        let now = configuration.now()
        do {
            let loaded = try readFile(StagePresetBook.self, path, .stagePresets, layout, configuration)
            return .success(loaded.value, loaded.fingerprint)
        } catch {
            var problem = DocumentDecoding.problem(for: error, relativePath: path, at: now)
            let reason =
                problem.kind == .newerSchema
                ? UIText.t("do phiên bản Hệ thống mới hơn tạo") : UIText.t("không đọc được")
            problem.message = UIText.s(
                "Bố cục sân khấu đã lưu (%@) %@ nên Hệ thống dùng danh sách trống.", "\(path)", "\(reason)")
            if let data = try? Data(contentsOf: url), let name = try? writeBackup(of: data, for: url, now: now) {
                problem.message += UIText.s(" Bản trên đĩa được giữ ở %@.", "\(name)")
            }
            configuration.log.log(.warning, problem.message, category: "LibraryStore", module: .lib)
            return .failure(problem)
        }
    }

    // MARK: - Dọn dẹp

    static func fileNames(in directory: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    /// Xoá tệp `.tmp` còn sót do lần ghi bị ngắt; tệp gốc chưa bị đụng tới nên vẫn nguyên vẹn.
    private static func removeTemporaryFiles(_ layout: LibraryLayout) {
        let others = [LibraryLayout.mediaDirectory, LibraryLayout.logsDirectory, LibraryLayout.trashDirectory]
        let directories = [""] + LibraryDocumentKind.allCases.map(\.directoryName) + others
        for directory in directories {
            let url = directory.isEmpty ? layout.root : layout.url(directory)
            for name in fileNames(in: url) where name.hasSuffix(".tmp") {
                try? FileManager.default.removeItem(at: url.appendingPathComponent(name))
            }
        }
    }

    /// Xoá hẳn tệp trong `.trash/` cũ hơn thời gian giữ (mặc định 30 ngày).
    private static func purgeTrash(_ layout: LibraryLayout, configuration: LibraryStoreConfiguration) {
        let directory = layout.url(LibraryLayout.trashDirectory)
        let cutoff = configuration.now().addingTimeInterval(-configuration.trashRetention)
        // Thùng rác media (TS.3): xoá theo từng lần dọn, mốc giờ trong tên thư mục.
        LibraryStore.purgeMediaTrash(
            root: layout.root, now: configuration.now(), retention: configuration.trashRetention)
        for name in fileNames(in: directory) where name != "media" {
            let url = directory.appendingPathComponent(name)
            let deletedAt = TrashNaming.deletedAt(fileName: name) ?? modificationDate(of: url)
            if let deletedAt, deletedAt < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private static func modificationDate(of url: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date
    }
}

/// Tên tệp trong thùng rác: `<uuid>.<thời điểm>.json`, thêm `-<n>` sau thời điểm nếu trùng.
enum TrashNaming {
    static func fileName(id: UUID, deletedAt: Date, attempt: Int) -> String {
        let stamp = FileTimestamp.string(from: deletedAt)
        return attempt == 0 ? "\(id.uuidString).\(stamp).json" : "\(id.uuidString).\(stamp)-\(attempt).json"
    }

    static func deletedAt(fileName: String) -> Date? {
        let parts = fileName.split(separator: ".")
        guard parts.count == 3, parts[2] == "json", UUID(uuidString: String(parts[0])) != nil else { return nil }
        let stamp = parts[1].split(separator: "-").first.map(String.init) ?? ""
        return FileTimestamp.date(from: stamp)
    }
}
