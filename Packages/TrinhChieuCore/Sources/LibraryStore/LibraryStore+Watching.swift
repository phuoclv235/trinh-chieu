import CoreModel
import Foundation

/// Kết quả đọc một tệp khi có sự kiện thay đổi.
enum FileRead: Sendable {
    case data(Data)
    /// Tệp không còn.
    case missing
    /// Tệp còn nhưng chưa đọc được.
    case unreadable
}

/// Tệp trong thư viện mà việc theo dõi thay đổi quan tâm.
enum WatchedFile: Hashable, Sendable {
    case document(DocumentKey)
    case mediaInfo(MediaID)
    /// Thư mục cần quét lại: một loại tài liệu, hoặc `nil` là thư mục media.
    case directory(LibraryDocumentKind?)
    /// `quick-board.json` ở gốc thư viện (TD.7).
    case quickBoard
    /// `stage-presets.json` ở gốc thư viện (TZ.10).
    case stagePresets
    /// Tệp nội dung `media/<mã>.<đuôi>` (không phải `.json`): chỉ quên lần kiểm tệp có (dò lỗi 25/12, T11).
    case mediaFile(MediaID)
}

extension LibraryStore {
    func startWatching() {
        let stream = fileWatcher.changes(in: root)
        watchTask = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                await self.handle(event)
                self.processedFileEvents += 1
                self.resumeFileEventWaiters()
            }
        }
    }

    /// Theo dõi lại thư mục thư viện từ đầu rồi quét lại cả thư viện. Gọi khi ổ chứa thư viện vừa gắn lại: luồng
    /// theo dõi cũ (FSEvents) gắn với ổ đã tháo nên không còn báo gì (dò lỗi 25/12, thử T3 thật trên Mac Studio).
    /// Bản trong bộ nhớ chỉ đổi theo tệp đọc được, như mọi lần quét lại.
    public func restartWatching() async {
        guard watchTask != nil else { return }
        watchTask?.cancel()
        startWatching()
        await handle(FileChangeEvent(urls: [], rescanAll: true))
    }

    /// Chờ tới khi đã xử lý xong `count` sự kiện từ lúc mở thư viện. Dùng cho test.
    func waitForFileEvents(count: Int) async {
        guard processedFileEvents < count else { return }
        await withCheckedContinuation { continuation in
            fileEventWaiters.append((count, continuation))
        }
    }

    private func resumeFileEventWaiters() {
        let ready = fileEventWaiters.filter { $0.count <= processedFileEvents }
        fileEventWaiters.removeAll { $0.count <= processedFileEvents }
        for waiter in ready {
            waiter.continuation.resume()
        }
    }

    // MARK: - Xử lý sự kiện

    func handle(_ event: FileChangeEvent) async {
        if event.rescanAll || event.urls.contains(where: { Self.isConflictFileName($0.lastPathComponent) }) {
            conflictRevision &+= 1
        }
        var targets: [WatchedFile] = []
        if event.rescanAll {
            // Ổ tháo, gắn lại hay mất sự kiện: lần kiểm tệp media đã nhớ không còn đúng.
            forgetMediaPresence()
            let rootFiles: [WatchedFile] = [.directory(nil), .quickBoard, .stagePresets]
            targets = LibraryDocumentKind.allCases.map { WatchedFile.directory($0) } + rootFiles
        } else {
            for url in event.urls {
                if let target = classify(url), !targets.contains(target) {
                    targets.append(target)
                }
            }
        }
        for target in targets {
            switch target {
            case .document(let key):
                await refreshDocument(key)
            case .mediaInfo(let id):
                await refreshMediaInfo(id)
            case .directory(let kind):
                await rescan(kind)
            case .quickBoard:
                await refreshQuickBoard()
            case .stagePresets:
                await refreshStagePresets()
            case .mediaFile(let id):
                // Tệp nhớ là có vừa đổi (xoá, thay): màn điều khiển kiểm lại. Tệp `.tcbg` tới hay đổi qua đồng bộ: đọc
                // lại thông số Nền chuyển động (T12).
                let forgot = forgetMediaPresence(id)
                let reloaded = await reloadGeneratedBackground(id)
                if forgot || reloaded {
                    emit(LibraryChange(reason: .reloaded, mediaIDs: [id]))
                }
            }
        }
    }

    /// Phân loại đường dẫn theo cấu trúc thư viện. Tệp tạm, `.bak`, `.conflict-`, thùng rác, bộ đệm: bỏ qua.
    func classify(_ url: URL) -> WatchedFile? {
        let rootComponents = Self.pathComponents(root)
        let components = Self.pathComponents(url)
        guard components.count > rootComponents.count, Array(components.prefix(rootComponents.count)) == rootComponents
        else { return nil }
        let relative = Array(components.dropFirst(rootComponents.count))
        if relative == [LibraryLayout.quickBoardFileName] {
            return .quickBoard
        }
        if relative == [LibraryLayout.stagePresetsFileName] {
            return .stagePresets
        }
        let directory = relative[0]
        let kind = LibraryDocumentKind.allCases.first { $0.directoryName == directory }
        guard kind != nil || directory == LibraryLayout.mediaDirectory else { return nil }
        guard relative.count == 2 else {
            return relative.count == 1 ? .directory(kind) : nil
        }
        if let kind {
            return LibraryLayout.documentID(fileName: relative[1]).map { .document(DocumentKey(kind, $0)) }
        }
        if let id = LibraryLayout.mediaID(infoFileName: relative[1]) {
            return .mediaInfo(id)
        }
        return Self.mediaID(contentFileName: relative[1]).map { .mediaFile($0) }
    }

    /// Mã media của tệp nội dung `media/<mã>.<đuôi>`; tệp tạm, ẩn hay không có đuôi thì `nil`.
    static func mediaID(contentFileName name: String) -> MediaID? {
        guard !name.hasPrefix("."), !name.hasSuffix(".tmp"), let dot = name.firstIndex(of: "."), dot != name.startIndex
        else { return nil }
        return MediaID(String(name[..<dot]))
    }

    /// Thành phần đường dẫn sau khi giải liên kết mềm (trên Mac `/var` là `/private/var`). Giải ở thư mục cha vì
    /// tệp vừa bị xoá không còn để giải.
    private static func pathComponents(_ url: URL) -> [String] {
        let standardized = url.standardizedFileURL
        let parent = standardized.deletingLastPathComponent().resolvingSymlinksInPath()
        return parent.appendingPathComponent(standardized.lastPathComponent).pathComponents
    }

    /// Bộ đọc tệp tài liệu khi theo dõi thư mục (T36): ở nền, có thời hạn 5 giây và trần 256 MB. Ổ NAS treo không giữ
    /// việc theo dõi mãi; ổ đã có một lần đọc kẹt thì các lần sau trả ngay.
    nonisolated static let watchReader = BoundedFileReader(maxBytes: 256 * 1_024 * 1_024)

    /// Hỏi tệp còn không khi đọc lỗi, cũng có thời hạn: `1` tệp còn, `0` tệp mất mà thư mục chứa còn, `2` cả thư mục
    /// chứa mất (ổ rớt).
    nonisolated static let presenceProbe = BoundedFileReader(maxBytes: 1) { url in
        if FileManager.default.fileExists(atPath: url.path) { return Data([1]) }
        var isDirectory: ObjCBool = false
        let parent = url.deletingLastPathComponent().path
        let parentExists = FileManager.default.fileExists(atPath: parent, isDirectory: &isDirectory)
        return Data([parentExists && isDirectory.boolValue ? 0 : 2])
    }

    /// Đọc tệp ngoài luồng chính, có thời hạn (T36).
    ///
    /// - Đọc được: `.data`.
    /// - Ổ không trả lời, tệp quá lớn: `.unreadable`, chờ sự kiện sau (không coi là đã xoá).
    /// - Đọc lỗi mà tệp vẫn còn (đang đồng bộ, bị khoá tạm): `.unreadable`.
    /// - Cả thư mục chứa cũng mất: ổ ngoài hay NAS rớt, không phải người dùng xoá tệp; giữ bản trong bộ nhớ, ổ có lại
    ///   thì sự kiện sau đọc tiếp (TR.6; dò lỗi 25/12, T3: thư viện trong bộ nhớ bị xoá trắng): `.unreadable`.
    /// - Tệp mất mà thư mục còn: `.missing`.
    func readData(_ path: String) async -> FileRead {
        let url = layout.url(path)
        switch await Self.watchReader.read(url) {
        case .success(let data):
            return .data(data)
        case .failure(.timedOut), .failure(.volumeUnresponsive), .failure(.tooLarge):
            return .unreadable
        case .failure(.unreadable):
            break
        }
        switch await Self.presenceProbe.read(url) {
        case .success(let answer) where answer.first == 0:
            return .missing
        case .success, .failure:
            return .unreadable
        }
    }

    /// Giải mã ở nền (T36): tệp lớn hay bước chuyển đổi chậm không chiếm luồng chính.
    private func decodeInBackground<Value: VersionedDocument>(
        _ type: Value.Type, _ data: Data, kind: DocumentKind
    ) async throws -> Value {
        let migrate = configuration.migrate
        return try await Task.detached(priority: .userInitiated) {
            try DocumentDecoding.decode(type, from: data, kind: kind, migrate: migrate).value
        }
        .value
    }

    /// Một tệp tài liệu đổi trên đĩa (quy tắc 4 của T1.3).
    ///
    /// - Nội dung trùng bản Hệ thống biết (do chính Hệ thống ghi) hoặc trùng bản trong bộ nhớ: bỏ qua.
    /// - Tài liệu không có thay đổi chưa ghi: nạp lại, cập nhật chỉ mục, phát ``LibraryChange``.
    /// - Tài liệu đang có thay đổi chưa ghi: giữ bản trong bộ nhớ, ghi bản đĩa thành
    ///   `<uuid>.conflict-<thời điểm>.json`, báo trong ``loadProblems``, rồi ghi lại bản trong bộ nhớ.
    func refreshDocument(_ key: DocumentKey) async {
        let path = key.relativePath
        let data: Data
        switch await readData(path) {
        case .data(let read):
            data = read
        case .missing:
            documentRemovedExternally(key)
            return
        case .unreadable:
            return
        }
        let fingerprint = FileFingerprint(data)
        guard !isKnownContent(fingerprint, at: path) else { return }
        let now = configuration.now()
        var changed = false
        do {
            switch key.kind {
            case .presentation:
                let decoded = try await decode(Presentation.self, data, kind: key.kind)
                guard decoded.id == key.id else { return }
                if presentations[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    presentations[key.id] = decoded
                    indexUpsert([IndexEntries.entry(for: decoded)])
                    changed = true
                }
            case .theme:
                let decoded = try await decode(Theme.self, data, kind: key.kind)
                guard decoded.id == key.id else { return }
                if themes[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    themes[key.id] = decoded
                    indexUpsert([IndexEntries.entry(for: decoded)])
                    changed = true
                }
            case .plan:
                let decoded = try await decode(ServicePlan.self, data, kind: key.kind)
                guard decoded.id == key.id else { return }
                if plans[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    plans[key.id] = decoded
                    indexUpsert([IndexEntries.entry(for: decoded)])
                    changed = true
                }
            case .look:
                let raw = try await decode(OutputLook.self, data, kind: key.kind)
                guard raw.id == key.id else { return }
                let (decoded, fixes) = Self.libraryLook(raw)
                if looks[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    Self.logLookFixes(fixes, path: path, log: configuration.log)
                    looks[key.id] = decoded
                    changed = true
                }
            case .planTemplate:
                let decoded = try await decode(PlanTemplate.self, data, kind: key.kind)
                guard decoded.id == key.id else { return }
                if planTemplates[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    planTemplates[key.id] = decoded
                    changed = true
                }
            case .macro:
                let decoded = try await decode(Macro.self, data, kind: key.kind)
                guard decoded.id == key.id else { return }
                if macros[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    macros[key.id] = decoded
                    changed = true
                }
            case .mediaPlaylist:
                let decoded = try await decode(MediaPlaylist.self, data, kind: key.kind)
                guard decoded.id == key.id else { return }
                if mediaPlaylists[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    mediaPlaylists[key.id] = decoded
                    changed = true
                }
            case .pageTiming:
                let decoded = try await decode(PageTimingTrack.self, data, kind: key.kind)
                guard decoded.id == key.id else { return }
                if pageTimings[key.id] != decoded {
                    guard !hasUnsavedChanges(key) else { return keepConflict(key, data: data, now: now) }
                    pageTimings[key.id] = decoded
                    changed = true
                }
            }
        } catch {
            clearProblems(at: path, kinds: [.unreadable, .newerSchema])
            report(DocumentDecoding.problem(for: error, relativePath: path, at: now))
            return
        }
        fingerprints[path] = fingerprint
        clearProblems(at: path, kinds: [.unreadable, .newerSchema])
        if changed {
            emit(LibraryChange(reason: .reloaded, documentIDs: [key.id]))
        }
    }

    /// Nội dung trùng bản Hệ thống đã đọc hoặc vừa tự ghi.
    func isKnownContent(_ fingerprint: FileFingerprint, at path: String) -> Bool {
        fingerprints[path] == fingerprint || recentWrites[path]?.contains(fingerprint) == true
    }

    private func decode<Value: VersionedDocument>(_ type: Value.Type, _ data: Data, kind: LibraryDocumentKind)
        async throws -> Value
    {
        try await decodeInBackground(type, data, kind: kind.documentKind)
    }

    func hasUnsavedChanges(_ key: DocumentKey) -> Bool {
        dirty.contains(key) || inFlightPaths[key.relativePath] != nil
    }

    private func keepConflict(_ key: DocumentKey, data: Data, now: Date) {
        let fingerprint = FileFingerprint(data)
        guard keptConflicts[key.relativePath] != fingerprint else {
            // Sự kiện lặp cho cùng nội dung đã cất: chỉ cần ghi lại bản trong bộ nhớ.
            scheduleWrite(key)
            return
        }
        keptConflicts[key.relativePath] = fingerprint
        let directory = key.kind.directoryName
        var name = "\(key.id.uuidString).conflict-\(FileTimestamp.string(from: now)).json"
        var attempt = 1
        while FileManager.default.fileExists(atPath: layout.url("\(directory)/\(name)").path) {
            name = "\(key.id.uuidString).conflict-\(FileTimestamp.string(from: now))-\(attempt).json"
            attempt += 1
        }
        let conflictPath = "\(directory)/\(name)"
        do {
            try AtomicFile.write(data, to: layout.url(conflictPath))
        } catch {
            reportWriteFailure(conflictPath, error: error)
        }
        report(LibraryLoader.conflictProblem(relativePath: conflictPath, now: now))
        // Bản trong bộ nhớ thắng: ghi lại để thay bản đĩa vừa bị đổi.
        scheduleWrite(key)
    }

    private func documentRemovedExternally(_ key: DocumentKey) {
        let path = key.relativePath
        // Tệp hỏng đã dời đi hay xoá: hết báo ngay, kể cả tệp chưa từng nạp được (Mac Studio thử PR 687: còn báo tới
        // khi mở lại app).
        clearProblems(at: path, kinds: [.unreadable, .newerSchema])
        guard fingerprints[path] != nil || documentKind(of: key.id) != nil else { return }
        fingerprints[path] = nil
        // Quên cả các bản tự ghi gần đây: tệp được đưa lại đúng nội dung cũ (Put Back của Finder, dịch vụ đồng bộ tải
        // lại) phải được nạp lại, không bị coi là "bản Hệ thống vừa ghi" (dò lỗi 25/12, T4).
        recentWrites[path] = nil
        if hasUnsavedChanges(key) {
            // Còn thay đổi chưa ghi: giữ bản trong bộ nhớ, ghi lại tệp.
            scheduleWrite(key)
            return
        }
        switch key.kind {
        case .presentation:
            presentations[key.id] = nil
        case .theme:
            themes[key.id] = nil
        case .plan:
            plans[key.id] = nil
        case .look:
            looks[key.id] = nil
        case .planTemplate:
            planTemplates[key.id] = nil
        case .macro:
            macros[key.id] = nil
        case .mediaPlaylist:
            mediaPlaylists[key.id] = nil
        case .pageTiming:
            pageTimings[key.id] = nil
        }
        indexRemove([key.id.uuidString])
        emit(LibraryChange(reason: .removedExternally, documentIDs: [key.id]))
    }

    func refreshMediaInfo(_ id: MediaID) async {
        let path = LibraryLayout.mediaInfoPath(id)
        let data: Data
        switch await readData(path) {
        case .data(let read):
            data = read
        case .unreadable:
            return
        case .missing:
            clearProblems(at: path, kinds: [.unreadable, .newerSchema])
            guard media[id] != nil else { return }
            media[id] = nil
            generatedBackgrounds[id] = nil
            fingerprints[path] = nil
            recentWrites[path] = nil
            indexRemove([id.rawValue])
            emit(LibraryChange(reason: .removedExternally, mediaIDs: [id]))
            return
        }
        let fingerprint = FileFingerprint(data)
        guard !isKnownContent(fingerprint, at: path) else { return }
        let now = configuration.now()
        do {
            let decoded = try await decodeInBackground(MediaAssetInfo.self, data, kind: .media)
            guard decoded.id == id else { return }
            fingerprints[path] = fingerprint
            clearProblems(at: path, kinds: [.unreadable, .newerSchema])
            guard media[id] != decoded else { return }
            media[id] = decoded
            // Nền chuyển động tới qua đồng bộ (thông tin tới sau tệp `.tcbg`): nạp thông số (T12).
            await reloadGeneratedBackground(id)
            indexUpsert([IndexEntries.entry(for: decoded)])
            emit(LibraryChange(reason: .reloaded, mediaIDs: [id]))
        } catch {
            clearProblems(at: path, kinds: [.unreadable, .newerSchema])
            report(DocumentDecoding.problem(for: error, relativePath: path, at: now))
        }
    }

    /// Quét lại một thư mục: mọi tệp có trên đĩa, cộng mọi tài liệu trong bộ nhớ mà tệp đã mất.
    func rescan(_ kind: LibraryDocumentKind?) async {
        if let kind {
            let directory = layout.url(kind.directoryName)
            let names = await Task.detached { LibraryLoader.fileNames(in: directory) }.value
            var ids = Set(names.compactMap(LibraryLayout.documentID(fileName:)))
            // Cả tệp đang bị báo hỏng (chưa nạp được): tệp đã mất thì lượt xét dưới xoá dòng báo.
            let prefix = kind.directoryName + "/"
            for problem in loadProblems where problem.relativePath.hasPrefix(prefix) {
                let name = String(problem.relativePath.dropFirst(prefix.count))
                if let id = LibraryLayout.documentID(fileName: name) { ids.insert(id) }
            }
            switch kind {
            case .presentation:
                ids.formUnion(presentations.keys)
            case .theme:
                ids.formUnion(themes.keys)
            case .plan:
                ids.formUnion(plans.keys)
            case .look:
                ids.formUnion(looks.keys)
            case .planTemplate:
                ids.formUnion(planTemplates.keys)
            case .macro:
                ids.formUnion(macros.keys)
            case .mediaPlaylist:
                ids.formUnion(mediaPlaylists.keys)
            case .pageTiming:
                ids.formUnion(pageTimings.keys)
            }
            for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
                await refreshDocument(DocumentKey(kind, id))
            }
        } else {
            forgetMediaPresence()
            let directory = layout.url(LibraryLayout.mediaDirectory)
            let names = await Task.detached { LibraryLoader.fileNames(in: directory) }.value
            var ids = Set(names.compactMap(LibraryLayout.mediaID(infoFileName:)))
            ids.formUnion(media.keys)
            for id in ids.sorted() {
                await refreshMediaInfo(id)
            }
        }
    }
}
