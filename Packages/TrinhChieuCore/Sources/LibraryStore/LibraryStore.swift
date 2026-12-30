import CoreModel
import Foundation
import LibraryIndex
import Observation

/// Thư viện trên đĩa: nguồn sự thật duy nhất (`docs/dinh-dang-tep.md`).
///
/// Giữ toàn bộ tài liệu trong bộ nhớ để `ShowController` đọc đồng bộ trên luồng chính. Đọc, ghi, băm, nén chạy ngoài
/// luồng chính. Mỗi lần lưu cập nhật bộ nhớ và chỉ mục ngay, còn ghi đĩa hoãn 1 giây theo từng tài liệu; lần lưu mới
/// huỷ lần ghi hoãn trước của cùng tài liệu. Ghi luôn nguyên tử (`.tmp` rồi đổi tên).
@MainActor @Observable public final class LibraryStore {
    /// Thư mục gốc của thư viện.
    public let root: URL
    public internal(set) var info: LibraryInfo
    public internal(set) var presentations: [UUID: Presentation]
    public internal(set) var themes: [UUID: Theme]
    public internal(set) var plans: [UUID: ServicePlan]
    /// Cảnh đầu ra tự tạo (`looks/`), đã sửa cho đúng ràng buộc khi đọc. Bố cục dựng sẵn không nằm ở đây.
    public internal(set) var looks: [UUID: OutputLook]
    /// Chương trình mẫu của thư viện (`plan-templates/`, TD.1). Mẫu dựng sẵn (`PlanTemplate.builtIns`) không nằm ở đây.
    public internal(set) var planTemplates: [UUID: PlanTemplate]
    /// Thao tác nhanh của thư viện (`macros/`, TD.4).
    public internal(set) var macros: [UUID: Macro]
    /// Danh sách phát của khung Media (`media-playlists/`, T1.21).
    public internal(set) var mediaPlaylists: [UUID: MediaPlaylist]
    /// Nhịp trang (TA.6), theo mã nhịp.
    public internal(set) var pageTimings: [UUID: PageTimingTrack]
    /// Bảng bấm nhanh của thư viện (`quick-board.json`, TD.7). Chưa có tệp hoặc tệp hỏng: bảng rỗng.
    public internal(set) var quickBoard: QuickBoard
    /// Bố cục sân khấu đã lưu (`stage-presets.json`, TZ.10). Chưa có tệp hoặc tệp hỏng: danh sách trống.
    public internal(set) var stagePresets: StagePresetBook
    public internal(set) var media: [MediaID: MediaAssetInfo]
    /// Thông số Nền chuyển động (N7) đã đọc từ `media/<mã>.tcbg`. Tệp hỏng hoặc thiếu thì không có mục: lớp đó trống.
    public internal(set) var generatedBackgrounds: [MediaID: GeneratedBackground]
    /// Tệp hỏng, tệp từ phiên bản mới hơn, xung đột đồng bộ, lỗi ghi. Hiện trên giao diện.
    public internal(set) var loadProblems: [LoadProblem]
    /// `true` khi chỉ mục đang được dựng hoặc đồng bộ ở nền; tìm kiếm vẫn chạy, kết quả có thể chưa đủ.
    public internal(set) var isIndexing = false

    @ObservationIgnored let layout: LibraryLayout
    @ObservationIgnored let configuration: LibraryStoreConfiguration
    @ObservationIgnored let index: LibraryIndex
    @ObservationIgnored let gate = WriteGate()
    @ObservationIgnored let fileWatcher: any FileWatching

    /// Tài liệu có thay đổi chưa ghi xuống đĩa.
    @ObservationIgnored var dirty: Set<DocumentKey> = []
    /// Lần ghi đang hoãn, theo tài liệu.
    @ObservationIgnored var pendingWrites: [DocumentKey: Task<Void, Never>] = [:]
    /// Lần ghi đang chạy ngoài luồng chính, chờ trong `flush()`.
    @ObservationIgnored var inFlightWrites: [UUID: Task<Void, Never>] = [:]
    /// Số lần ghi đang chạy theo đường dẫn.
    @ObservationIgnored var inFlightPaths: [String: Int] = [:]
    /// Dấu vân tay nội dung trên đĩa mà Hệ thống biết (đọc lúc mở hoặc tự ghi).
    @ObservationIgnored var fingerprints: [String: FileFingerprint]
    /// Vài lần ghi gần nhất theo đường dẫn: sự kiện theo dõi đến trễ của chính các lần ghi này không bị coi là
    /// thay đổi ngoài Hệ thống.
    @ObservationIgnored var recentWrites: [String: [FileFingerprint]] = [:]
    /// Nội dung ngoài đã cất thành tệp `.conflict-` gần nhất theo đường dẫn: FSEvents báo nhiều lần cho cùng một thay
    /// đổi thì chỉ cất một tệp, một cảnh báo (dò lỗi 25/12, T13).
    @ObservationIgnored var keptConflicts: [String: FileFingerprint] = [:]
    @ObservationIgnored var continuations: [UUID: AsyncStream<LibraryChange>.Continuation] = [:]
    /// Chỉ cho test (TS.3): trả `true` thì lần chuyển media này vào thùng rác báo lỗi, để thử hoàn lại giữa chừng.
    @ObservationIgnored var mediaTrashFault: ((MediaID) -> Bool)?
    /// Chuỗi việc cập nhật chỉ mục, chạy tuần tự theo thứ tự gửi.
    @ObservationIgnored var indexChain: Task<Void, Never>?
    /// Tệp media đã kiểm là có trên đĩa (``mediaURL(_:)``); thiếu mục là chưa kiểm.
    @ObservationIgnored var mediaPresence: [MediaID: Bool] = [:]
    @ObservationIgnored var watchTask: Task<Void, Never>?
    @ObservationIgnored var processedFileEvents = 0
    /// Tăng mỗi khi tệp xung đột trong thư viện có thể đã đổi (tới, đổi, xoá, hay quét lại cả thư viện). Ô Xung đột
    /// đang mở theo dõi số này để đọc lại danh sách (thử tay PR 557 trên Mac Studio 26/12).
    public internal(set) var conflictRevision = 0
    @ObservationIgnored var fileEventWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    @ObservationIgnored var serviceLog: ServiceLogState?
    @ObservationIgnored var serviceLogTask: Task<Void, Never>?
    /// Bảng bấm nhanh có thay đổi chưa ghi.
    @ObservationIgnored var quickBoardDirty = false
    @ObservationIgnored var quickBoardWrite: Task<Void, Never>?
    /// Bố cục sân khấu có thay đổi chưa ghi.
    @ObservationIgnored var stagePresetsDirty = false
    @ObservationIgnored var stagePresetsWrite: Task<Void, Never>?

    private init(
        layout: LibraryLayout, snapshot: LibraryLoader.Snapshot, index: LibraryIndex, fileWatcher: any FileWatching,
        configuration: LibraryStoreConfiguration
    ) {
        self.root = layout.root
        self.layout = layout
        self.configuration = configuration
        self.index = index
        self.fileWatcher = fileWatcher
        self.info = snapshot.info
        self.presentations = snapshot.presentations
        self.themes = snapshot.themes
        self.plans = snapshot.plans
        self.looks = snapshot.looks
        self.planTemplates = snapshot.planTemplates
        self.macros = snapshot.macros
        self.mediaPlaylists = snapshot.mediaPlaylists
        self.pageTimings = snapshot.pageTimings
        self.quickBoard = snapshot.quickBoard
        self.stagePresets = snapshot.stagePresets
        self.media = snapshot.media
        self.generatedBackgrounds = snapshot.generatedBackgrounds
        self.loadProblems = snapshot.problems
        self.fingerprints = snapshot.fingerprints
    }

    /// Mở thư viện tại `root`; thư mục trống thì tạo cấu trúc mới với mẫu tạo sẵn.
    ///
    /// Tệp lỗi đưa vào ``loadProblems``, không chặn việc mở. Chỉ mục được đối chiếu và cập nhật ở nền
    /// (``isIndexing``); tìm kiếm dùng được ngay và đủ dần.
    public static func open(
        at root: URL, fileWatcher: any FileWatching, configuration: LibraryStoreConfiguration = .init()
    ) async throws -> LibraryStore {
        let layout = LibraryLayout(root: root)
        let snapshot = try await Task.detached {
            try await LibraryLoader.load(layout, configuration: configuration)
        }
        .value
        let index = try await Task.detached {
            try LibraryIndex(databaseURL: layout.url(LibraryLayout.indexPath))
        }
        .value
        let presence = await Task.detached { LibraryStore.presentMedia(snapshot.media, layout: layout) }.value
        let store = LibraryStore(
            layout: layout, snapshot: snapshot, index: index, fileWatcher: fileWatcher, configuration: configuration)
        store.mediaPresence = presence
        for key in snapshot.unsaved {
            store.scheduleWrite(key)
        }
        store.startIndexSynchronization()
        store.startWatching()
        return store
    }

    // MARK: - Lưu

    /// Lưu bộ trình chiếu: cập nhật bộ nhớ và chỉ mục ngay, đặt `modifiedAt` là bây giờ, ghi đĩa sau 1 giây.
    public func save(_ presentation: Presentation) {
        var presentation = presentation
        presentation.modifiedAt = configuration.now().wholeSeconds
        presentation.createdAt = presentation.createdAt.wholeSeconds
        presentations[presentation.id] = presentation
        didChange(DocumentKey(.presentation, presentation.id), entry: IndexEntries.entry(for: presentation))
    }

    /// Lưu mẫu trình bày: cập nhật bộ nhớ và chỉ mục ngay, ghi đĩa sau 1 giây.
    public func save(_ theme: Theme) {
        themes[theme.id] = theme
        didChange(DocumentKey(.theme, theme.id), entry: IndexEntries.entry(for: theme))
    }

    /// Lưu chương trình buổi nhóm: cập nhật bộ nhớ và chỉ mục ngay, ghi đĩa sau 1 giây.
    public func save(_ plan: ServicePlan) {
        plans[plan.id] = plan
        didChange(DocumentKey(.plan, plan.id), entry: IndexEntries.entry(for: plan))
    }

    /// Lưu chương trình mẫu: cập nhật bộ nhớ ngay, ghi đĩa sau 1 giây. Mẫu không vào chỉ mục tìm kiếm. Mã trùng mẫu
    /// dựng sẵn thì bỏ qua (mẫu dựng sẵn không sửa; "Lưu thành mẫu" tạo mẫu mới).
    public func save(_ template: PlanTemplate) {
        guard !PlanTemplate.isBuiltIn(template.id) else { return }
        planTemplates[template.id] = template
        scheduleWrite(DocumentKey(.planTemplate, template.id))
        emit(LibraryChange(reason: .saved, documentIDs: [template.id]))
    }

    /// Lưu Thao tác nhanh: cập nhật bộ nhớ ngay, ghi đĩa sau 1 giây. Không vào chỉ mục tìm kiếm.
    public func save(_ macro: Macro) {
        macros[macro.id] = macro
        scheduleWrite(DocumentKey(.macro, macro.id))
        emit(LibraryChange(reason: .saved, documentIDs: [macro.id]))
    }

    /// Lưu cảnh đầu ra tự tạo: sửa cho đúng ràng buộc, cập nhật bộ nhớ ngay, ghi đĩa sau 1 giây. Cảnh đầu ra không
    /// vào chỉ mục tìm kiếm. Mã trùng bố cục dựng sẵn thì bỏ qua (bố cục dựng sẵn không sửa, chỉ nhân bản).
    public func save(_ look: OutputLook) {
        guard OutputLook.BuiltIn.allCases.allSatisfy({ $0.id != look.id }) else { return }
        let repaired = Self.libraryLook(look).look
        looks[repaired.id] = repaired
        scheduleWrite(DocumentKey(.look, repaired.id))
        emit(LibraryChange(reason: .saved, documentIDs: [repaired.id]))
    }

    /// Cảnh đầu ra như thư viện giữ: đã sửa ràng buộc (``OutputLook/repaired()``) và không mang cờ dựng sẵn.
    nonisolated static func libraryLook(_ look: OutputLook) -> (look: OutputLook, fixes: [String]) {
        var (repaired, fixes) = look.repaired()
        if repaired.builtIn {
            repaired.builtIn = false
            fixes.append(UIText.t("Cảnh trong thư viện không thể là bố cục dựng sẵn, đã bỏ cờ dựng sẵn."))
        }
        return (repaired, fixes)
    }

    /// Ghi log những điều đã sửa khi đọc một cảnh đầu ra (không từ chối tệp).
    nonisolated static func logLookFixes(_ fixes: [String], path: String, log: any LogSink) {
        guard !fixes.isEmpty else { return }
        log.log(
            .warning, "Đã sửa \(path) khi đọc: \(fixes.joined(separator: " "))", category: "LibraryStore", module: .lib)
    }

    private func didChange(_ key: DocumentKey, entry: IndexEntry) {
        scheduleWrite(key)
        enqueueIndex { try await $0.upsert([entry]) }
        emit(LibraryChange(reason: .saved, documentIDs: [key.id]))
    }

    /// Ghi ngay mọi thay đổi đang hoãn (tài liệu và nhật ký buổi nhóm) và chờ ghi xong. Gọi khi thoát ứng dụng.
    public func flush() async {
        for task in pendingWrites.values {
            task.cancel()
        }
        pendingWrites.removeAll()
        for key in dirty.sorted(by: { $0.relativePath < $1.relativePath }) {
            writeNow(key)
        }
        writeQuickBoardNow()
        writeStagePresetsNow()
        writeServiceLogNow()
        while let (id, task) = inFlightWrites.first {
            await task.value
            inFlightWrites[id] = nil
        }
    }

    /// Ghi mọi thứ, ngừng theo dõi thư mục, chờ chỉ mục xong và đóng các luồng ``changes``.
    public func close() async {
        await flush()
        watchTask?.cancel()
        watchTask = nil
        serviceLogTask?.cancel()
        serviceLogTask = nil
        await waitForIndexing()
        for continuation in continuations.values {
            continuation.finish()
        }
        continuations.removeAll()
    }

    // MARK: - Thay đổi và vấn đề

    /// Mỗi lần đọc trả một luồng mới nhận mọi thay đổi từ lúc đó (cho `ShowController.contentDidChange` và
    /// giao diện). Luồng kết thúc khi ``close()``.
    public var changes: AsyncStream<LibraryChange> {
        let (stream, continuation) = AsyncStream.makeStream(of: LibraryChange.self)
        let key = UUID()
        continuations[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.continuations[key] = nil
            }
        }
        return stream
    }

    func emit(_ change: LibraryChange) {
        for continuation in continuations.values {
            continuation.yield(change)
        }
    }

    /// Bỏ một vấn đề khỏi danh sách sau khi bạn đã xem.
    public func dismissProblem(_ id: LoadProblem.ID) {
        loadProblems.removeAll { $0.id == id }
    }

    func report(_ problem: LoadProblem) {
        loadProblems.append(problem)
        configuration.log.log(.warning, problem.message, category: "LibraryStore", module: .lib)
    }

    func clearProblems(at path: String, kinds: Set<LoadProblem.Kind>) {
        loadProblems.removeAll { $0.relativePath == path && kinds.contains($0.kind) }
    }

    // MARK: - Ghi đĩa

    func scheduleWrite(_ key: DocumentKey) {
        dirty.insert(key)
        pendingWrites[key]?.cancel()
        let delay = configuration.writeDelay
        pendingWrites[key] = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            self?.writeNow(key)
        }
    }

    /// Mã hoá bản trong bộ nhớ và ghi ngoài luồng chính. Không còn trong bộ nhớ (đã xoá) thì bỏ.
    func writeNow(_ key: DocumentKey) {
        pendingWrites[key]?.cancel()
        pendingWrites[key] = nil
        guard dirty.remove(key) != nil else { return }
        let data: Data
        do {
            guard let encoded = try encodeDocument(key) else { return }
            data = encoded
        } catch {
            reportWriteFailure(key.relativePath, error: error)
            return
        }
        writeData(data, to: key.relativePath) { [weak self] in
            _ = self?.dirty.insert(key)
        }
    }

    func encodeDocument(_ key: DocumentKey) throws -> Data? {
        switch key.kind {
        case .presentation:
            return try presentations[key.id].map { try DocumentCoding.encode($0) }
        case .theme:
            return try themes[key.id].map { try DocumentCoding.encode($0) }
        case .plan:
            return try plans[key.id].map { try DocumentCoding.encode($0) }
        case .look:
            return try looks[key.id].map { try DocumentCoding.encode($0) }
        case .planTemplate:
            return try planTemplates[key.id].map { try DocumentCoding.encode($0) }
        case .macro:
            return try macros[key.id].map { try DocumentCoding.encode($0) }
        case .mediaPlaylist:
            return try mediaPlaylists[key.id].map { try DocumentCoding.encode($0) }
        case .pageTiming:
            return try pageTimings[key.id].map { try DocumentCoding.encode($0) }
        }
    }

    /// Ghi `data` vào `path` ngoài luồng chính, theo thứ tự thế hệ của ``WriteGate``.
    /// `onFailure` chạy trên luồng chính khi ghi lỗi (ví dụ đánh dấu lại tài liệu chưa ghi).
    func writeData(_ data: Data, to path: String, onFailure: @escaping @MainActor () -> Void = {}) {
        remember(FileFingerprint(data), at: path)
        writeData(encoding: { data }, to: path, onFailure: onFailure)
    }

    /// Như ``writeData(_:to:onFailure:)`` nhưng mã hoá ngoài luồng chính: tệp lớn ghi lại cả tệp (nhật ký buổi nhóm)
    /// không làm đứng luồng chính lúc mã hoá (dò lỗi 25/12, T11: 20.000 sự kiện mất 159 ms mỗi lần). Thế hệ vẫn cấp
    /// trên luồng chính nên thứ tự ghi giữ đúng thứ tự gọi. Không ghi nhận dấu vân tay: chỉ dùng cho tệp mà việc theo
    /// dõi thư mục không đọc lại.
    func writeData(
        encoding encode: @escaping @Sendable () throws -> Data, to path: String,
        onFailure: @escaping @MainActor () -> Void = {}
    ) {
        let generation = gate.reserve(path)
        inFlightPaths[path, default: 0] += 1
        let url = layout.url(path)
        let gate = self.gate
        let writer = Task.detached { () -> (any Error)? in
            do {
                _ = try gate.perform(path, generation: generation) {
                    try AtomicFile.write(try encode(), to: url)
                }
                return nil
            } catch {
                return error
            }
        }
        let id = UUID()
        inFlightWrites[id] = Task { [weak self] in
            let failure = await writer.value
            guard let self else { return }
            self.inFlightWrites[id] = nil
            self.inFlightPaths[path, default: 1] -= 1
            if self.inFlightPaths[path] == 0 {
                self.inFlightPaths[path] = nil
            }
            if let failure {
                self.reportWriteFailure(path, error: failure)
                onFailure()
            } else {
                self.clearProblems(at: path, kinds: [.writeFailed])
            }
        }
    }

    /// Ghi ngay và chờ ghi xong; lỗi thì ném ra. Dùng cho media và gói mang đi.
    func writeDataNow(_ data: Data, to path: String) async throws {
        let generation = gate.reserve(path)
        remember(FileFingerprint(data), at: path)
        let url = layout.url(path)
        let gate = self.gate
        try await Task.detached {
            _ = try gate.perform(path, generation: generation) {
                try AtomicFile.write(data, to: url)
            }
        }
        .value
    }

    /// Ghi nhận nội dung Hệ thống vừa ghi xuống `path`.
    func remember(_ fingerprint: FileFingerprint, at path: String) {
        var recent = recentWrites[path] ?? []
        // Giữ cả bản đang có trên đĩa (đã đọc lúc mở): sự kiện tệp tới trong lúc lần ghi đầu của phiên còn dở vẫn thấy
        // nội dung cũ, nhận ra là bản đã biết chứ không coi là máy khác sửa (dò lỗi 25/12, T22: tệp xung đột giả).
        if let previous = fingerprints[path], previous != fingerprint, !recent.contains(previous) {
            recent.append(previous)
        }
        fingerprints[path] = fingerprint
        recent.append(fingerprint)
        recentWrites[path] = Array(recent.suffix(4))
    }

    func reportWriteFailure(_ path: String, error: any Error) {
        clearProblems(at: path, kinds: [.writeFailed])
        let message = LibraryStoreError.writeFailed(path: path, reason: String(describing: error)).message
        report(LoadProblem(kind: .writeFailed, relativePath: path, message: message, occurredAt: configuration.now()))
    }

    /// Tài liệu theo mã, bất kể loại.
    func documentKind(of id: UUID) -> LibraryDocumentKind? {
        if presentations[id] != nil {
            return .presentation
        }
        if themes[id] != nil {
            return .theme
        }
        if plans[id] != nil {
            return .plan
        }
        if looks[id] != nil {
            return .look
        }
        if planTemplates[id] != nil {
            return .planTemplate
        }
        if macros[id] != nil {
            return .macro
        }
        if mediaPlaylists[id] != nil {
            return .mediaPlaylist
        }
        if pageTimings[id] != nil {
            return .pageTiming
        }
        return nil
    }
}

/// Khoá một tài liệu: loại và mã.
struct DocumentKey: Hashable, Sendable {
    var kind: LibraryDocumentKind
    var id: UUID

    init(_ kind: LibraryDocumentKind, _ id: UUID) {
        self.kind = kind
        self.id = id
    }

    var relativePath: String {
        LibraryLayout.documentPath(kind, id)
    }
}
