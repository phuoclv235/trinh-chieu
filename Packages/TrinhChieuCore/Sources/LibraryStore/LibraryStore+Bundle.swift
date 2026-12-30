import CoreModel
import Foundation

extension LibraryStore {
    /// Tài liệu và media một gói cần chứa.
    struct BundleSelection {
        var plans: [ServicePlan] = []
        var presentations: [Presentation] = []
        var themes: [Theme] = []
        var looks: [OutputLook] = []
        var pageTimings: [PageTimingTrack] = []
        var media: [MediaAssetInfo] = []
        var translations: Set<String> = []
    }

    // MARK: - Xuất

    /// Xuất gói mang đi cho một chương trình: chương trình, mọi bộ trình chiếu nó dùng, mọi mẫu trình bày và media
    /// được tham chiếu, cùng mọi cảnh đầu ra tự tạo của thư viện (để máy nhận dựng màn LED như máy này). Không gói
    /// bản dịch Kinh Thánh (chỉ ghi mã bản dịch vào `manifest.json`).
    public func exportBundle(planID: UUID, to destination: URL) async throws {
        guard let plan = plans[planID] else { throw LibraryStoreError.documentNotFound(planID) }
        try await writeBundle(planSelection(plan), kind: .plan, rootIDs: [planID], to: destination)
    }

    /// Tài liệu và media gói của một chương trình cần chứa.
    func planSelection(_ plan: ServicePlan) -> BundleSelection {
        var presentationIDs: [UUID] = []
        var themeIDs: [UUID] = []
        var mediaIDs: [MediaID] = []
        var translations: Set<String> = []
        for item in plan.items {
            switch item {
            case .presentation(let entry):
                presentationIDs.append(entry.presentationID)
                themeIDs.append(contentsOf: entry.themeID.map { [$0] } ?? [])
            case .scripture(let entry):
                translations.insert(entry.translation)
                themeIDs.append(contentsOf: entry.themeID.map { [$0] } ?? [])
            case .media(let entry):
                mediaIDs.append(entry.mediaID)
            case .header, .note:
                break
            }
        }
        var selection = collect(presentationIDs: presentationIDs, themeIDs: themeIDs, mediaIDs: mediaIDs)
        selection.plans = [plan]
        selection.looks = looks.values.sorted { $0.id.uuidString < $1.id.uuidString }
        selection.translations = translations
        // Media chương trình và Cảnh đầu ra dùng ngoài mục Media: nhạc của mục, hành động khi vào mục, ảnh trong cảnh
        // (dò lỗi 25/12, T2). Dò cả tài liệu như Dọn media để không sót trường mới thêm về sau.
        var extra = MediaReferences.ids(in: plan)
        for look in selection.looks { extra.formUnion(MediaReferences.ids(in: look)) }
        appendMedia(extra, to: &selection)
        return selection
    }

    /// Thêm media `ids` (đã có trong thư viện, chưa có trong gói) vào gói theo thứ tự mã, để gói ghi ra luôn giống nhau.
    private func appendMedia(_ ids: Set<MediaID>, to selection: inout BundleSelection) {
        var present = Set(selection.media.map(\.id))
        for id in ids.sorted() where present.insert(id).inserted {
            if let info = media[id] { selection.media.append(info) }
        }
    }

    /// Xuất gói mang đi cho các bộ trình chiếu, kèm mẫu trình bày và media chúng dùng.
    public func exportBundle(presentationIDs: [UUID], to destination: URL) async throws {
        for id in presentationIDs where presentations[id] == nil {
            throw LibraryStoreError.documentNotFound(id)
        }
        let selection = collect(presentationIDs: presentationIDs, themeIDs: [], mediaIDs: [])
        try await writeBundle(selection, kind: .presentation, rootIDs: presentationIDs, to: destination)
    }

    /// Gom bộ trình chiếu, mẫu và media được tham chiếu. Mã không còn trong thư viện thì bỏ qua (mục chương trình
    /// tương ứng hiện "Không tìm thấy" ở máy nhận như ở máy này).
    func collect(presentationIDs: [UUID], themeIDs: [UUID], mediaIDs: [MediaID]) -> BundleSelection {
        var selection = BundleSelection()
        var seenPresentations: Set<UUID> = []
        var themeOrder: [UUID] = themeIDs
        var mediaOrder: [MediaID] = mediaIDs
        for id in presentationIDs where seenPresentations.insert(id).inserted {
            guard let presentation = presentations[id] else { continue }
            selection.presentations.append(presentation)
            themeOrder.append(contentsOf: presentation.themeID.map { [$0] } ?? [])
            mediaOrder.append(contentsOf: Self.mediaReferences(in: presentation))
            for track in pageTimings(for: id) {
                selection.pageTimings.append(track)
                mediaOrder.append(track.mediaID)
            }
        }
        var seenThemes: Set<UUID> = []
        for id in themeOrder where seenThemes.insert(id).inserted {
            guard let theme = themes[id] else { continue }
            selection.themes.append(theme)
            mediaOrder.append(contentsOf: theme.background.mediaID.map { [$0] } ?? [])
        }
        var seenMedia: Set<MediaID> = []
        for id in mediaOrder where seenMedia.insert(id).inserted {
            if let info = media[id] {
                selection.media.append(info)
            }
        }
        // Cảnh đi kèm (T1.31) của bài và media đi cùng gói, để máy nhận dựng đúng Cảnh.
        let attached = selection.presentations.compactMap(\.lookID) + selection.media.compactMap(\.lookID)
        selection.looks = Set(attached).compactMap { looks[$0] }.sorted { $0.id.uuidString < $1.id.uuidString }
        // Media trong hành động của trang, nhạc của nhịp trang, ảnh trong mẫu ngoài nền... mà `mediaReferences(in:)`
        // không liệt kê (dò lỗi 25/12, T2).
        var extra: Set<MediaID> = []
        for presentation in selection.presentations { extra.formUnion(MediaReferences.ids(in: presentation)) }
        for theme in selection.themes { extra.formUnion(MediaReferences.ids(in: theme)) }
        for look in selection.looks { extra.formUnion(MediaReferences.ids(in: look)) }
        for track in selection.pageTimings { extra.formUnion(MediaReferences.ids(in: track)) }
        appendMedia(extra, to: &selection)
        return selection
    }

    /// Mọi media một bộ trình chiếu dùng: nền trang, ảnh, video.
    public static func mediaReferences(in presentation: Presentation) -> [MediaID] {
        var ids: [MediaID] = []
        for group in presentation.groups {
            for slide in group.slides {
                if let id = slide.background.mediaID, slide.background.kind == .media {
                    ids.append(id)
                }
                for element in slide.elements {
                    switch element {
                    case .image(let image):
                        ids.append(image.mediaID)
                    case .video(let video):
                        ids.append(video.mediaID)
                    case .text, .shape:
                        break
                    }
                }
            }
        }
        return ids
    }

    /// Ghi gói. `allowMissingMedia`: media chép mà tệp đã mất thì bỏ qua và trả mã của nó (Bản sao lưu, TS.4) thay vì
    /// ném lỗi.
    @discardableResult
    func writeBundle(
        _ selection: BundleSelection, kind: PortableBundleKind, rootIDs: [UUID], to destination: URL,
        allowMissingMedia: Bool = false
    ) async throws -> [MediaID] {
        var missing: [MediaID] = []
        var documents: [String: Data] = [:]
        for plan in selection.plans {
            documents[LibraryLayout.documentPath(.plan, plan.id)] = try DocumentCoding.encode(plan)
        }
        for presentation in selection.presentations {
            let path = LibraryLayout.documentPath(.presentation, presentation.id)
            documents[path] = try DocumentCoding.encode(presentation)
        }
        for theme in selection.themes {
            documents[LibraryLayout.documentPath(.theme, theme.id)] = try DocumentCoding.encode(theme)
        }
        for look in selection.looks {
            documents[LibraryLayout.documentPath(.look, look.id)] = try DocumentCoding.encode(look)
        }
        for track in selection.pageTimings {
            documents[LibraryLayout.documentPath(.pageTiming, track.id)] = try DocumentCoding.encode(track)
        }
        var mediaFiles: [PortableBundleArchive.MediaFile] = []
        for info in selection.media {
            if info.origin.kind == .copied {
                let path = LibraryLayout.mediaFilePath(info.id, fileExtension: info.fileExtension)
                guard mediaFileExists(info) else {
                    guard allowMissingMedia else { throw LibraryStoreError.mediaFileMissing(info.id) }
                    missing.append(info.id)
                    continue
                }
                mediaFiles.append(PortableBundleArchive.MediaFile(path: path, source: layout.url(path)))
            }
            documents[LibraryLayout.mediaInfoPath(info.id)] = try DocumentCoding.encode(info)
        }
        let manifest = PortableBundleManifest(
            kind: kind, createdAt: configuration.now().wholeSeconds, rootIDs: rootIDs,
            files: (Array(documents.keys) + mediaFiles.map(\.path)).sorted(),
            bibleTranslations: selection.translations.sorted())
        try await Task.detached {
            try PortableBundleArchive.write(
                manifest: manifest, documents: documents, mediaFiles: mediaFiles, to: destination)
        }
        .value
        return missing
    }

    // MARK: - Mở

    /// Liệt kê nội dung gói và đối chiếu với thư viện: tài liệu trùng mã khác nội dung (cần chọn cách xử lý),
    /// trùng mã giống hệt (bỏ qua), media đã có, bản dịch Kinh Thánh còn thiếu.
    public func inspectBundle(at url: URL) async throws -> BundleInspection {
        let contents = try await readBundle(at: url)
        return inspection(of: contents)
    }

    /// Đọc gói (tài liệu và thông tin media), chưa đối chiếu với thư viện. Dùng cho kiểm Bản sao lưu.
    func readBundleContents(at url: URL) async throws -> PortableBundleArchive.Contents {
        try await readBundle(at: url)
    }

    private func readBundle(at url: URL) async throws -> PortableBundleArchive.Contents {
        let migrate = configuration.migrate
        return try await Task.detached { try PortableBundleArchive.read(from: url, migrate: migrate) }.value
    }

    private func inspection(of contents: PortableBundleArchive.Contents) -> BundleInspection {
        var conflicts: [BundleConflict] = []
        var unchanged: Set<UUID> = []
        func compare(_ id: UUID, kind: LibraryDocumentKind, same: Bool?, bundleTitle: String, libraryTitle: String?) {
            guard let same, let libraryTitle else { return }
            if same {
                unchanged.insert(id)
            } else {
                conflicts.append(
                    BundleConflict(id: id, kind: kind, bundleTitle: bundleTitle, libraryTitle: libraryTitle))
            }
        }
        for plan in contents.plans {
            let existing = plans[plan.id]
            compare(
                plan.id, kind: .plan, same: existing.map { $0 == plan }, bundleTitle: plan.title,
                libraryTitle: existing?.title)
        }
        for presentation in contents.presentations {
            let existing = presentations[presentation.id]
            compare(
                presentation.id, kind: .presentation, same: existing.map { $0 == presentation },
                bundleTitle: presentation.title, libraryTitle: existing?.title)
        }
        for theme in contents.themes {
            let existing = themes[theme.id]
            compare(
                theme.id, kind: .theme, same: existing.map { $0 == theme }, bundleTitle: theme.name,
                libraryTitle: existing?.name)
        }
        for look in contents.looks {
            let existing = looks[look.id]
            compare(
                look.id, kind: .look, same: existing.map { $0 == look }, bundleTitle: look.name,
                libraryTitle: existing?.name)
        }
        let existingMedia = Set(contents.media.map(\.id).filter { id in media[id].map { mediaIsUsable($0) } ?? false })
        let missing = contents.manifest.bibleTranslations.filter { code in
            !LibraryLayout.isValidTranslationCode(code)
                || !FileManager.default.fileExists(atPath: layout.url(LibraryLayout.biblePath(translation: code)).path)
        }
        return BundleInspection(
            manifest: contents.manifest, plans: contents.plans, presentations: contents.presentations,
            themes: contents.themes, looks: contents.looks, media: contents.media, conflicts: conflicts,
            unchangedIDs: unchanged, existingMediaIDs: existingMedia, missingTranslations: missing)
    }

    private func mediaIsUsable(_ info: MediaAssetInfo) -> Bool {
        info.origin.kind == .linked || mediaFileExists(info)
    }

    /// Nhập gói vào thư viện. Media đã có (cùng SHA-256) bị bỏ qua; tài liệu trùng mã giống hệt bị bỏ qua; tài liệu
    /// trùng mã khác nội dung làm theo `resolutions` (thiếu thì ném ``LibraryStoreError/unresolvedConflicts(_:)``,
    /// chưa nhập gì).
    ///
    /// "Giữ cả hai" cấp mã mới cho bản trong gói và sửa mọi tham chiếu tới nó trong gói (chương trình trỏ tới bộ
    /// trình chiếu, bộ trình chiếu trỏ tới mẫu). "Thay bản trong thư viện" chuyển bản cũ vào thùng rác trước.
    ///
    /// `progress` được gọi trên luồng chính sau mỗi tệp media chép xong (hộp Mở gói, G2); trả về những gì đã đổi.
    /// Huỷ `Task` đang gọi trong lúc chép media thì ném `CancellationError` và thư viện không đổi gì.
    @discardableResult
    public func importBundle(
        at url: URL, resolutions: [UUID: ConflictResolution], progress: ((BundleImportProgress) -> Void)? = nil
    ) async throws -> BundleImportOutcome {
        let contents = try await readBundle(at: url)
        let inspection = inspection(of: contents)
        let unresolved = inspection.conflicts.map(\.id).filter { resolutions[$0] == nil }
        guard unresolved.isEmpty else { throw LibraryStoreError.unresolvedConflicts(unresolved) }

        var remap: [UUID: UUID] = [:]
        var replaced: [UUID] = []
        for conflict in inspection.conflicts {
            switch resolutions[conflict.id] {
            case .keepBoth:
                remap[conflict.id] = UUID()
            case .replace:
                replaced.append(conflict.id)
            case .skip, nil:
                break
            }
        }
        let skipped = inspection.unchangedIDs.union(
            inspection.conflicts.filter { resolutions[$0.id] == .skip }.map(\.id))

        let copiedMedia = try await importBundleMedia(
            contents, existing: inspection.existingMediaIDs, looks: remap, bundleURL: url, progress: progress)
        // Nhịp trang của bản bị thay: giữ lại cho bản mới khi gói không mang nhịp cho bài đó (dò lỗi 25/12, T19).
        let bundleTimed = Set(contents.pageTimings.map(\.presentationID))
        let keptTimings = replaced.filter { !bundleTimed.contains($0) }.flatMap { pageTimings(for: $0) }
        if !replaced.isEmpty {
            _ = try moveToTrash(replaced)
        }

        let copySuffix = UIText.t(" (bản sao)")
        var imported: Set<UUID> = []
        for var theme in contents.themes where !skipped.contains(theme.id) {
            if let newID = remap[theme.id] {
                theme.id = newID
                theme.name += copySuffix
            }
            try await importDocument(DocumentKey(.theme, theme.id), data: DocumentCoding.encode(theme))
            themes[theme.id] = theme
            indexUpsert([IndexEntries.entry(for: theme)])
            imported.insert(theme.id)
        }
        for var look in contents.looks where !skipped.contains(look.id) {
            if let newID = remap[look.id] {
                look.id = newID
                look.name += copySuffix
            }
            try await importDocument(DocumentKey(.look, look.id), data: DocumentCoding.encode(look))
            looks[look.id] = look
            imported.insert(look.id)
        }
        for var presentation in contents.presentations where !skipped.contains(presentation.id) {
            if let newID = remap[presentation.id] {
                presentation.id = newID
                presentation.title += copySuffix
            }
            if let themeID = presentation.themeID, let newID = remap[themeID] {
                presentation.themeID = newID
            }
            presentation.lookID = presentation.lookID.map { remap[$0] ?? $0 }
            Self.remapLooks(in: &presentation, using: remap)
            let key = DocumentKey(.presentation, presentation.id)
            try await importDocument(key, data: DocumentCoding.encode(presentation))
            presentations[presentation.id] = presentation
            indexUpsert([IndexEntries.entry(for: presentation)])
            imported.insert(presentation.id)
        }
        for var track in keptTimings where presentations[track.presentationID] != nil {
            track.id = UUID()
            try await importDocument(DocumentKey(.pageTiming, track.id), data: DocumentCoding.encode(track))
            pageTimings[track.id] = track
            imported.insert(track.id)
        }
        for var track in contents.pageTimings {
            // Nhịp đi theo bộ trình chiếu của nó: bộ không có trong thư viện sau khi nhập thì bỏ nhịp. Bộ bị "Bỏ qua"
            // thì bỏ cả nhịp của nó (T20).
            if skipped.contains(track.presentationID), remap[track.presentationID] == nil,
                inspection.conflicts.contains(where: { $0.id == track.presentationID })
            {
                continue
            }
            if let newID = remap[track.presentationID] { track.presentationID = newID }
            guard presentations[track.presentationID] != nil else { continue }
            if let existing = pageTimings[track.id] {
                if existing == track { continue }
                track.id = UUID()
            }
            // Đã có nhịp cùng nội dung cho bài này (lần nhập trước cấp mã mới): không thêm bản trùng (T20).
            let candidate = track
            if pageTimings.values.contains(where: { existing in
                var same = existing
                same.id = candidate.id
                return same == candidate
            }) {
                continue
            }
            try await importDocument(DocumentKey(.pageTiming, track.id), data: DocumentCoding.encode(track))
            pageTimings[track.id] = track
            imported.insert(track.id)
        }
        for var plan in contents.plans where !skipped.contains(plan.id) {
            if let newID = remap[plan.id] {
                plan.id = newID
                plan.title += copySuffix
            }
            plan.items = plan.items.map { Self.remapReferences(in: $0, using: remap) }
            try await importDocument(DocumentKey(.plan, plan.id), data: DocumentCoding.encode(plan))
            plans[plan.id] = plan
            indexUpsert([IndexEntries.entry(for: plan)])
            imported.insert(plan.id)
        }
        if !imported.isEmpty {
            emit(LibraryChange(reason: .imported, documentIDs: imported))
        }
        let rootPlanID = contents.manifest.kind == .plan ? contents.manifest.rootIDs.first.map { remap[$0] ?? $0 } : nil
        return BundleImportOutcome(
            importedIDs: imported, copies: remap, replacedIDs: Set(replaced),
            skippedIDs: Set(inspection.conflicts.filter { resolutions[$0.id] == .skip }.map(\.id)),
            unchangedCount: inspection.unchangedIDs.count, copiedMediaCount: copiedMedia,
            planID: rootPlanID.flatMap { plans[$0] == nil ? nil : $0 })
    }

    private func importDocument(_ key: DocumentKey, data: Data) async throws {
        pendingWrites[key]?.cancel()
        pendingWrites[key] = nil
        dirty.remove(key)
        try await writeDataNow(data, to: key.relativePath)
    }

    /// Chép media chưa có; trả số tệp đã chép.
    ///
    /// Hai bước để dừng hay lỗi giữa chừng không để lại gì (G2, nút Dừng): mọi tệp giải nén ra tệp tạm trước (xét huỷ
    /// sau mỗi tệp; tệp đang giải nén chạy cho xong); đủ cả mới đổi tên vào `media/` và ghi thông tin. Huỷ hay lỗi ở
    /// bước một thì xoá tệp tạm và ném lỗi, thư viện không đổi.
    private func importBundleMedia(
        _ contents: PortableBundleArchive.Contents, existing: Set<MediaID>, looks remap: [UUID: UUID], bundleURL: URL,
        progress: ((BundleImportProgress) -> Void)?
    ) async throws -> Int {
        let copies = contents.media.filter {
            !existing.contains($0.id) && $0.origin.kind == .copied && contents.mediaEntries[$0.id] != nil
        }
        var report = BundleImportProgress(
            copiedFiles: 0, totalFiles: copies.count, copiedBytes: 0,
            totalBytes: copies.reduce(0) { $0 + max(0, $1.byteCount ?? 0) })
        progress?(report)
        var staged: [(info: MediaAssetInfo, temporary: URL)] = []
        func discard() {
            for item in staged { try? FileManager.default.removeItem(at: item.temporary) }
        }
        do {
            for info in copies {
                try Task.checkCancellation()
                guard let entryPath = contents.mediaEntries[info.id] else { continue }
                let temporary = layout.url(LibraryLayout.mediaDirectory)
                    .appendingPathComponent(".import-\(UUID().uuidString).tmp")
                staged.append((info, temporary))
                let id = info.id
                let generated = info.isGeneratedBackground
                let expected = info.byteCount
                try await Task.detached {
                    try PortableBundleArchive.extractMedia(
                        id, path: entryPath, generatedBackground: generated, expectedBytes: expected, from: bundleURL,
                        to: temporary)
                }
                .value
                report.copiedFiles += 1
                report.copiedBytes += max(0, info.byteCount ?? 0)
                progress?(report)
            }
            try Task.checkCancellation()
        } catch {
            discard()
            throw error
        }
        // Bước hai: không xét huỷ nữa, đổi tên chạy rất nhanh.
        for item in staged {
            let destination = layout.url(
                LibraryLayout.mediaFilePath(item.info.id, fileExtension: item.info.fileExtension))
            try AtomicFile.rename(item.temporary, to: destination)
        }
        for var info in contents.media where !existing.contains(info.id) {
            info.lookID = info.lookID.map { remap[$0] ?? $0 }
            try await addMediaInfo(info)
            // Nền chuyển động trong gói: nạp thông số ngay, không đợi lần mở app sau (T12).
            await reloadGeneratedBackground(info.id)
        }
        return report.copiedFiles
    }

    /// Hành động "Đổi Cảnh" trỏ sang bản sao khi Cảnh được "Giữ cả hai" (dò lỗi 25/12, T7: trước đây vẫn trỏ Cảnh cũ
    /// của máy nhận nên màn LED dựng khác máy gửi).
    private static func remapLooks(_ actions: [SlideAction], using remap: [UUID: UUID]) -> [SlideAction] {
        actions.map { action in
            if case .setLook(let target, let lookID) = action, let newID = remap[lookID] {
                return .setLook(target, lookID: newID)
            }
            return action
        }
    }

    private static func remapLooks(in presentation: inout Presentation, using remap: [UUID: UUID]) {
        for groupIndex in presentation.groups.indices {
            for slideIndex in presentation.groups[groupIndex].slides.indices {
                let actions = presentation.groups[groupIndex].slides[slideIndex].actions
                let mapped = remapLooks(actions, using: remap)
                if mapped != actions {
                    presentation.groups[groupIndex].slides[slideIndex].setActions(mapped)
                }
            }
        }
    }

    private static func remapReferences(in item: ServicePlanItem, using remap: [UUID: UUID]) -> ServicePlanItem {
        var item = item
        if let lookID = item.lookID, let newID = remap[lookID] {
            item.lookID = newID
        }
        let actions = item.entryActions
        let mapped = remapLooks(actions, using: remap)
        if mapped != actions {
            item.entryActions = mapped
        }
        switch item {
        case .presentation(var entry):
            entry.presentationID = remap[entry.presentationID] ?? entry.presentationID
            entry.themeID = entry.themeID.map { remap[$0] ?? $0 }
            return .presentation(entry)
        case .scripture(var entry):
            entry.themeID = entry.themeID.map { remap[$0] ?? $0 }
            return .scripture(entry)
        case .header, .media, .note:
            return item
        }
    }
}
