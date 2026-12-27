import CoreModel
import Foundation

extension LibraryStore {
    /// Lưu cả danh sách Bố cục sân khấu (TZ.10): cập nhật bộ nhớ ngay, ghi `stage-presets.json` sau 1 giây, nguyên tử.
    /// Không vào chỉ mục tìm kiếm, không đi theo gói mang đi.
    public func save(_ book: StagePresetBook) {
        guard book != stagePresets else { return }
        stagePresets = book
        scheduleStagePresetsWrite()
        emit(LibraryChange(reason: .saved))
    }

    /// Thêm mới hoặc thay bố cục cùng mã. Đủ ``StagePresetBook/maxPresets`` thì không thêm và trả `false`.
    @discardableResult
    public func saveStagePreset(_ preset: StagePreset) -> Bool {
        var book = stagePresets
        guard book.save(preset) else { return false }
        save(book)
        return true
    }

    public func removeStagePreset(_ id: UUID) {
        var book = stagePresets
        book.remove(id)
        save(book)
    }

    func scheduleStagePresetsWrite() {
        stagePresetsDirty = true
        stagePresetsWrite?.cancel()
        let delay = configuration.writeDelay
        stagePresetsWrite = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            self?.writeStagePresetsNow()
        }
    }

    /// Ghi danh sách trong bộ nhớ ngoài luồng chính nếu có thay đổi chưa ghi; ghi lỗi thì đánh dấu lại để lần sau ghi.
    func writeStagePresetsNow() {
        stagePresetsWrite?.cancel()
        stagePresetsWrite = nil
        guard stagePresetsDirty else { return }
        stagePresetsDirty = false
        let path = LibraryLayout.stagePresetsFileName
        let data: Data
        do {
            data = try DocumentCoding.encode(stagePresets)
        } catch {
            reportWriteFailure(path, error: error)
            return
        }
        writeData(data, to: path) { [weak self] in
            self?.stagePresetsDirty = true
        }
    }

    /// `stage-presets.json` đổi trên đĩa (đồng bộ iCloud Drive, Dropbox). Cách xử lý giống Bảng bấm nhanh:
    ///
    /// - Trùng bản Hệ thống biết: bỏ qua.
    /// - Tệp bị xoá: danh sách trống (trừ khi đang có thay đổi chưa ghi: ghi lại bản trong bộ nhớ).
    /// - Đang có thay đổi chưa ghi: giữ bản trong bộ nhớ, bản đĩa ghi thành `stage-presets.conflict-<thời điểm>.json`.
    /// - Tệp hỏng: giữ danh sách đang dùng, giữ bản đĩa dưới tên `.bak`, báo.
    func refreshStagePresets() async {
        let path = LibraryLayout.stagePresetsFileName
        // Xét lại sau mỗi lần chờ: thay đổi bạn làm trong lúc Hệ thống đọc đĩa không bị bản đĩa đè (dò lỗi 25/12, T25).
        var hasUnsaved: Bool { stagePresetsDirty || inFlightPaths[path] != nil }
        let data: Data
        switch await readData(path) {
        case .data(let read):
            data = read
        case .missing:
            fingerprints[path] = nil
            if hasUnsaved {
                scheduleStagePresetsWrite()
            } else if !stagePresets.presets.isEmpty {
                stagePresets = StagePresetBook()
                emit(LibraryChange(reason: .removedExternally))
            }
            return
        case .unreadable:
            return
        }
        let fingerprint = FileFingerprint(data)
        guard !isKnownContent(fingerprint, at: path) else { return }
        let now = configuration.now()
        if hasUnsaved {
            keepStagePresetsConflict(data, now: now)
            return
        }
        let layout = self.layout
        let configuration = self.configuration
        let read = await Task.detached {
            LibraryLoader.readStagePresets(path, layout: layout, configuration: configuration)
        }
        .value
        clearProblems(at: path, kinds: [.unreadable, .newerSchema])
        switch read {
        case .success(let book, let readFingerprint):
            if hasUnsaved {
                keepStagePresetsConflict(data, now: now)
                return
            }
            fingerprints[path] = readFingerprint
            if book != stagePresets {
                stagePresets = book
                emit(LibraryChange(reason: .reloaded))
            }
        case .failure(let problem):
            report(problem)
        }
    }

    private func keepStagePresetsConflict(_ data: Data, now: Date) {
        let stamp = FileTimestamp.string(from: now)
        var name = "stage-presets.conflict-\(stamp).json"
        var attempt = 1
        while FileManager.default.fileExists(atPath: layout.url(name).path) {
            name = "stage-presets.conflict-\(stamp)-\(attempt).json"
            attempt += 1
        }
        do {
            try AtomicFile.write(data, to: layout.url(name))
        } catch {
            reportWriteFailure(name, error: error)
        }
        report(LibraryLoader.conflictProblem(relativePath: name, now: now))
        scheduleStagePresetsWrite()
    }
}
