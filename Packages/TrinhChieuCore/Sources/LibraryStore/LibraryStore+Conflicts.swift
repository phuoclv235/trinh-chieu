import CoreModel
import Foundation

/// Một tệp `<uuid>.conflict-<thời điểm>[-n].json` chờ xử lý (TS.2).
public struct ConflictFile: Sendable, Hashable, Identifiable {
    /// Đường dẫn tương đối.
    public var id: String
    public var documentID: UUID
    public var kind: LibraryDocumentKind
    /// Từ tên tệp.
    public var detectedAt: Date?
    /// Tên bản trong thư viện; "(đã xoá)" khi không còn.
    public var title: String
    public var readable: Bool
    /// Lý do không đọc được.
    public var problem: String?
    /// Tệp dùng chung của thư viện (Bảng bấm nhanh, bố cục Sân khấu đã lưu) thay vì một tài liệu: khi đó `kind` và
    /// `documentID` không mang nghĩa (dò lỗi 25/12, T26).
    public var shared: SharedLibraryFile? = nil

    /// Xung đột của một bộ trình chiếu (so và gộp được từng phần).
    public var isPresentation: Bool { shared == nil && kind == .presentation }
}

/// Tệp dùng chung một bản cho cả thư viện, ghi ở gốc thư mục thư viện.
public enum SharedLibraryFile: String, Sendable, Hashable, CaseIterable {
    case quickBoard
    case stagePresets

    /// Phần đầu tên tệp: `quick-board.json`, tệp xung đột `quick-board.conflict-<thời điểm>[-n].json`.
    var stem: String {
        switch self {
        case .quickBoard: return "quick-board"
        case .stagePresets: return "stage-presets"
        }
    }

    /// Mã cố định chỉ để làm khoá, không trùng mã tài liệu nào (UUID ngẫu nhiên luôn có nhóm phiên bản khác 0).
    var placeholderID: UUID {
        switch self {
        case .quickBoard: return UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
        case .stagePresets: return UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))
        }
    }

    public var title: String {
        switch self {
        case .quickBoard: return UIText.t("Bảng bấm nhanh")
        case .stagePresets: return UIText.t("Bố cục Sân khấu đã lưu")
        }
    }
}

/// Cách xử lý một tệp xung đột.
public enum ConflictOutcome: Sendable {
    case keepMine
    case keepTheirs
    /// Chỉ cho bộ trình chiếu.
    case merged(Presentation)
}

extension LibraryStore {
    /// Trần đọc mỗi tệp xung đột.
    nonisolated static let conflictMaxBytes = 32 * 1_024 * 1_024

    /// Mã tài liệu và thời điểm phát hiện nếu tên đúng dạng `<uuid>.conflict-<yyyyMMdd'T'HHmmss'Z'>[-n].json`.
    /// Tên tệp là tệp xung đột của tài liệu, của Bảng bấm nhanh hay bố cục Sân khấu.
    nonisolated static func isConflictFileName(_ name: String) -> Bool {
        parseConflictName(name) != nil || parseSharedConflictName(name) != nil
    }

    nonisolated static func parseConflictName(_ name: String) -> (id: UUID, detectedAt: Date?)? {
        guard name.hasSuffix(".json") else { return nil }
        let base = name.dropLast(5)
        guard let marker = base.range(of: ".conflict-") else { return nil }
        guard let id = UUID(uuidString: String(base[..<marker.lowerBound])) else { return nil }
        guard let date = parseConflictStamp(base[marker.upperBound...]) else { return nil }
        return (id, date)
    }

    /// Tệp dùng chung và thời điểm nếu tên đúng dạng `quick-board.conflict-<yyyyMMdd'T'HHmmss'Z'>[-n].json` (T26).
    nonisolated static func parseSharedConflictName(_ name: String) -> (file: SharedLibraryFile, detectedAt: Date)? {
        guard name.hasSuffix(".json") else { return nil }
        let base = name.dropLast(5)
        for file in SharedLibraryFile.allCases {
            let prefix = file.stem + ".conflict-"
            guard base.hasPrefix(prefix), let date = parseConflictStamp(base.dropFirst(prefix.count)) else { continue }
            return (file, date)
        }
        return nil
    }

    /// `<yyyyMMdd'T'HHmmss'Z'>` rồi có thể thêm `-<số>`.
    private nonisolated static func parseConflictStamp(_ rest: Substring) -> Date? {
        let stamp = String(rest.prefix(16))
        guard let date = FileTimestamp.date(from: stamp) else { return nil }
        let suffix = rest.dropFirst(16)
        if !suffix.isEmpty {
            guard suffix.first == "-", suffix.count > 1, suffix.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber })
            else { return nil }
        }
        return date
    }

    /// Mọi tệp xung đột của mọi loại tài liệu, cũ nhất trước. Đọc và giải mã ở nền, có trần 32 MB mỗi tệp.
    public func conflictFiles() async -> [ConflictFile] {
        let root = layout.root
        let titles = documentTitles()
        let migrate = configuration.migrate
        let maxBytes = Self.conflictMaxBytes
        return await Task.detached(priority: .utility) { () -> [ConflictFile] in
            let reader = BoundedFileReader(maxBytes: maxBytes)
            var files: [ConflictFile] = []
            for kind in LibraryDocumentKind.allCases {
                let directory = root.appendingPathComponent(kind.directoryName)
                let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
                for name in names {
                    guard let parsed = Self.parseConflictName(name) else { continue }
                    var file = ConflictFile(
                        id: "\(kind.directoryName)/\(name)", documentID: parsed.id, kind: kind,
                        detectedAt: parsed.detectedAt, title: titles[parsed.id] ?? UIText.t("(đã xoá)"), readable: false
                    )
                    switch reader.readNow(directory.appendingPathComponent(name)) {
                    case .success(let data):
                        file.problem = Self.decodeProblem(data, kind: kind, id: parsed.id, migrate: migrate)
                        file.readable = file.problem == nil
                    case .failure(.tooLarge):
                        file.problem = UIText.t("Tệp quá lớn")
                    case .failure:
                        file.problem = UIText.t("Không đọc được tệp")
                    }
                    files.append(file)
                }
            }
            // Bảng bấm nhanh và bố cục Sân khấu: tệp xung đột nằm ở gốc thư viện (T26).
            let rootNames = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            for name in rootNames {
                guard let parsed = Self.parseSharedConflictName(name) else { continue }
                var file = ConflictFile(
                    id: name, documentID: parsed.file.placeholderID, kind: .presentation, detectedAt: parsed.detectedAt,
                    title: parsed.file.title, readable: false, shared: parsed.file)
                switch reader.readNow(root.appendingPathComponent(name)) {
                case .success(let data):
                    file.problem = Self.sharedDecodeProblem(data, file: parsed.file, migrate: migrate)
                    file.readable = file.problem == nil
                case .failure(.tooLarge):
                    file.problem = UIText.t("Tệp quá lớn")
                case .failure:
                    file.problem = UIText.t("Không đọc được tệp")
                }
                files.append(file)
            }
            return files.sorted { lhs, rhs in
                let left = lhs.detectedAt ?? .distantPast
                let right = rhs.detectedAt ?? .distantPast
                // Bỏ đuôi `.json` để `…Z` đứng trước `…Z-1`.
                return left == right ? lhs.id.dropLast(5) < rhs.id.dropLast(5) : left < right
            }
        }.value
    }

    /// Hai bản để so: bản trong thư viện (mã hoá từ bộ nhớ) và bản trong tệp xung đột. `theirs` nil khi tệp mất.
    public func loadConflict(_ file: ConflictFile) async -> (mine: Data?, theirs: Data?) {
        let mine: Data?
        switch file.shared {
        case .quickBoard: mine = try? DocumentCoding.encode(quickBoard)
        case .stagePresets: mine = try? DocumentCoding.encode(stagePresets)
        case nil: mine = try? encodeDocument(DocumentKey(file.kind, file.documentID))
        }
        let reader = BoundedFileReader(maxBytes: Self.conflictMaxBytes)
        guard case .success(let theirs) = await reader.read(layout.url(file.id)) else { return (mine, nil) }
        return (mine, theirs)
    }

    /// Hai bản bộ trình chiếu để so. `theirs` nil khi tệp xung đột hỏng hay không phải bộ trình chiếu.
    public func loadPresentationConflict(_ file: ConflictFile) async -> (mine: Presentation?, theirs: Presentation?) {
        let mine = presentations[file.documentID]
        guard file.kind == .presentation else { return (mine, nil) }
        let (_, data) = await loadConflict(file)
        guard let data else { return (mine, nil) }
        let migrate = configuration.migrate
        let theirs = await Task.detached(priority: .utility) {
            try? DocumentDecoding.decode(Presentation.self, from: data, kind: .presentation, migrate: migrate).value
        }.value
        guard let theirs, theirs.id == file.documentID else { return (mine, nil) }
        return (mine, theirs)
    }

    /// Áp dụng cách xử lý: lưu kết quả như một lần lưu thường (qua hàng ghi, chỉ mục cập nhật), chép bản đang có vào
    /// `.trash/` trước khi đè, chuyển tệp xung đột vào `.trash/`, gỡ dòng `loadProblems`. Bản trong thư viện đã bị xoá
    /// mà chọn bản kia: khôi phục với mã cũ. Tệp xung đột đã biến mất (máy kia dọn trước): coi là xong.
    ///
    /// `onAir`: tài liệu đang lên màn. Khi đó chỉ được giữ bản của bạn; đổi nội dung thì ném
    /// ``LibraryStoreError/documentOnAir(_:)`` để giao diện đưa bản gộp vào bản nháp.
    public func resolveConflict(_ file: ConflictFile, outcome: ConflictOutcome, onAir: Bool = false) async throws {
        let url = layout.url(file.id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            clearProblems(at: file.id, kinds: [.syncConflict])
            return
        }
        if let shared = file.shared {
            try await resolveSharedConflict(file, shared: shared, outcome: outcome)
            return
        }
        let key = DocumentKey(file.kind, file.documentID)
        switch outcome {
        case .keepMine:
            break
        case .keepTheirs:
            if onAir { throw LibraryStoreError.documentOnAir(file.documentID) }
            let (_, data) = await loadConflict(file)
            guard let data else {
                clearProblems(at: file.id, kinds: [.syncConflict])
                return
            }
            let migrate = configuration.migrate
            let problem = Self.decodeProblem(data, kind: file.kind, id: file.documentID, migrate: migrate)
            if let problem { throw LibraryStoreError.conflictUnreadable(problem) }
            try backupCurrent(key)
            try applyTheirs(data, kind: file.kind, migrate: migrate)
        case .merged(let presentation):
            guard file.kind == .presentation, presentation.id == file.documentID else {
                throw LibraryStoreError.conflictUnreadable(UIText.t("Bản gộp không khớp tài liệu"))
            }
            if onAir { throw LibraryStoreError.documentOnAir(file.documentID) }
            try backupCurrent(key)
            save(presentation)
        }
        try moveConflictToTrash(file)
        clearProblems(at: file.id, kinds: [.syncConflict])
    }

    /// Xung đột của Bảng bấm nhanh hay bố cục Sân khấu (T26). Giữ bản của bạn: chép tệp xung đột vào `.trash/`. Lấy
    /// bản kia: chép bản đang dùng vào `.trash/` rồi lưu bản kia như một lần lưu thường. Không có gộp từng phần.
    private func resolveSharedConflict(
        _ file: ConflictFile, shared: SharedLibraryFile, outcome: ConflictOutcome
    ) async throws {
        let (_, loaded) = await loadConflict(file)
        guard let data = loaded else {
            clearProblems(at: file.id, kinds: [.syncConflict])
            return
        }
        let migrate = configuration.migrate
        switch outcome {
        case .keepMine:
            break
        case .merged:
            throw LibraryStoreError.conflictUnreadable(UIText.t("Bản gộp không khớp tài liệu"))
        case .keepTheirs:
            if let problem = Self.sharedDecodeProblem(data, file: shared, migrate: migrate) {
                throw LibraryStoreError.conflictUnreadable(problem)
            }
            switch shared {
            case .quickBoard:
                let board = try DocumentDecoding.decode(
                    QuickBoard.self, from: data, kind: .quickBoard, migrate: migrate)
                try writeSharedToTrash(try DocumentCoding.encode(quickBoard), stem: shared.stem)
                save(board.value)
            case .stagePresets:
                let book = try DocumentDecoding.decode(
                    StagePresetBook.self, from: data, kind: .stagePresets, migrate: migrate)
                try writeSharedToTrash(try DocumentCoding.encode(stagePresets), stem: shared.stem)
                save(book.value)
            }
        }
        try writeSharedToTrash(data, stem: shared.stem + ".conflict")
        do {
            try FileManager.default.removeItem(at: layout.url(file.id))
        } catch {
            // Máy kia vừa dọn: không còn gì để bỏ.
            if FileManager.default.fileExists(atPath: layout.url(file.id).path) {
                throw LibraryStoreError.writeFailed(path: file.id, reason: "\(error)")
            }
        }
        clearProblems(at: file.id, kinds: [.syncConflict])
    }

    /// Ghi `data` vào `.trash/<stem>.<thời điểm>[-n].json`; dọn thùng rác tính hạn theo ngày sửa tệp.
    private func writeSharedToTrash(_ data: Data, stem: String) throws {
        let directory = layout.url(LibraryLayout.trashDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = FileTimestamp.string(from: configuration.now())
        var name = "\(stem).\(stamp).json"
        var attempt = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            name = "\(stem).\(stamp)-\(attempt).json"
            attempt += 1
        }
        try AtomicFile.write(data, to: directory.appendingPathComponent(name))
    }

    /// `nil` khi tệp xung đột dùng chung giải mã được; ngược lại là lý do tiếng Việt.
    nonisolated static func sharedDecodeProblem(
        _ data: Data, file: SharedLibraryFile,
        migrate: @Sendable (Data, DocumentKind) throws -> (Data, migratedFrom: Int?)
    ) -> String? {
        do {
            switch file {
            case .quickBoard:
                _ = try DocumentDecoding.decode(QuickBoard.self, from: data, kind: .quickBoard, migrate: migrate)
            case .stagePresets:
                _ = try DocumentDecoding.decode(StagePresetBook.self, from: data, kind: .stagePresets, migrate: migrate)
            }
            return nil
        } catch let error as DocumentError {
            if case .newerSchema = error { return UIText.t("Tệp tạo bởi bản mới hơn") }
            return UIText.t("Tệp hỏng hoặc không đúng định dạng")
        } catch {
            return UIText.t("Tệp hỏng hoặc không đúng định dạng")
        }
    }

    /// Chép bản đang có trong thư viện vào `.trash/` (giữ 30 ngày) trước khi đè.
    private func backupCurrent(_ key: DocumentKey) throws {
        guard let data = try encodeDocument(key) else { return }
        let directory = layout.url(LibraryLayout.trashDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try AtomicFile.write(data, to: directory.appendingPathComponent(trashName(for: key.id)))
    }

    private func moveConflictToTrash(_ file: ConflictFile) throws {
        let directory = layout.url(LibraryLayout.trashDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(trashName(for: file.documentID))
        do {
            try FileManager.default.moveItem(at: layout.url(file.id), to: destination)
        } catch {
            // Máy kia vừa dọn: không còn gì để chuyển.
            guard FileManager.default.fileExists(atPath: layout.url(file.id).path) else { return }
            throw LibraryStoreError.writeFailed(path: file.id, reason: "\(error)")
        }
    }

    private func trashName(for id: UUID) -> String {
        let directory = layout.url(LibraryLayout.trashDirectory)
        let now = configuration.now()
        var attempt = 0
        var name = TrashNaming.fileName(id: id, deletedAt: now, attempt: attempt)
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            attempt += 1
            name = TrashNaming.fileName(id: id, deletedAt: now, attempt: attempt)
        }
        return name
    }

    private func applyTheirs(
        _ data: Data, kind: LibraryDocumentKind,
        migrate: @Sendable (Data, DocumentKind) throws -> (Data, migratedFrom: Int?)
    ) throws {
        let documentKind = kind.documentKind
        switch kind {
        case .presentation:
            save(try DocumentDecoding.decode(Presentation.self, from: data, kind: documentKind, migrate: migrate).value)
        case .theme:
            save(try DocumentDecoding.decode(Theme.self, from: data, kind: documentKind, migrate: migrate).value)
        case .plan:
            save(try DocumentDecoding.decode(ServicePlan.self, from: data, kind: documentKind, migrate: migrate).value)
        case .look:
            save(try DocumentDecoding.decode(OutputLook.self, from: data, kind: documentKind, migrate: migrate).value)
        case .planTemplate:
            save(try DocumentDecoding.decode(PlanTemplate.self, from: data, kind: documentKind, migrate: migrate).value)
        case .macro:
            save(try DocumentDecoding.decode(Macro.self, from: data, kind: documentKind, migrate: migrate).value)
        case .mediaPlaylist:
            save(
                try DocumentDecoding.decode(MediaPlaylist.self, from: data, kind: documentKind, migrate: migrate).value)
        case .pageTiming:
            save(
                try DocumentDecoding.decode(PageTimingTrack.self, from: data, kind: documentKind, migrate: migrate)
                    .value)
        }
    }

    /// `nil` khi tệp giải mã được thành đúng loại và đúng mã; ngược lại là lý do tiếng Việt.
    nonisolated static func decodeProblem(
        _ data: Data, kind: LibraryDocumentKind, id: UUID,
        migrate: @Sendable (Data, DocumentKind) throws -> (Data, migratedFrom: Int?)
    ) -> String? {
        let documentKind = kind.documentKind
        func check<T: VersionedDocument & Identifiable>(_ type: T.Type) -> String? where T.ID == UUID {
            do {
                let value = try DocumentDecoding.decode(type, from: data, kind: documentKind, migrate: migrate).value
                return value.id == id ? nil : UIText.t("Mã trong tệp không khớp tên tệp")
            } catch let error as DocumentError {
                if case .newerSchema = error { return UIText.t("Tệp tạo bởi bản mới hơn") }
                return UIText.t("Tệp hỏng hoặc không đúng định dạng")
            } catch {
                return UIText.t("Tệp hỏng hoặc không đúng định dạng")
            }
        }
        switch kind {
        case .presentation: return check(Presentation.self)
        case .theme: return check(Theme.self)
        case .plan: return check(ServicePlan.self)
        case .look: return check(OutputLook.self)
        case .planTemplate: return check(PlanTemplate.self)
        case .macro: return check(Macro.self)
        case .mediaPlaylist: return check(MediaPlaylist.self)
        case .pageTiming: return check(PageTimingTrack.self)
        }
    }
}
