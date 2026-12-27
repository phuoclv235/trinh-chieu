import CoreModel
import Foundation

extension LibraryStore {
    /// Lưu Bảng bấm nhanh (TD.7): cập nhật bộ nhớ ngay, ghi `quick-board.json` sau 1 giây, nguyên tử. Không vào chỉ
    /// mục tìm kiếm. Khoá khi đang nhóm do giao diện chặn (ghim, gỡ, sắp lại), không chặn ở đây.
    public func save(_ board: QuickBoard) {
        guard board != quickBoard else { return }
        quickBoard = board
        scheduleQuickBoardWrite()
        emit(LibraryChange(reason: .saved))
    }

    func scheduleQuickBoardWrite() {
        quickBoardDirty = true
        quickBoardWrite?.cancel()
        let delay = configuration.writeDelay
        quickBoardWrite = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            self?.writeQuickBoardNow()
        }
    }

    /// Ghi bảng trong bộ nhớ ngoài luồng chính nếu có thay đổi chưa ghi; ghi lỗi thì đánh dấu lại để lần sau ghi.
    func writeQuickBoardNow() {
        quickBoardWrite?.cancel()
        quickBoardWrite = nil
        guard quickBoardDirty else { return }
        quickBoardDirty = false
        let path = LibraryLayout.quickBoardFileName
        let data: Data
        do {
            data = try DocumentCoding.encode(quickBoard)
        } catch {
            reportWriteFailure(path, error: error)
            return
        }
        writeData(data, to: path) { [weak self] in
            self?.quickBoardDirty = true
        }
    }

    /// `quick-board.json` đổi trên đĩa (đồng bộ iCloud Drive, Dropbox).
    ///
    /// - Trùng bản Hệ thống biết: bỏ qua.
    /// - Tệp bị xoá: bảng trống (trừ khi đang có thay đổi chưa ghi: ghi lại bản trong bộ nhớ).
    /// - Đang có thay đổi chưa ghi: giữ bản trong bộ nhớ, bản đĩa ghi thành `quick-board.conflict-<thời điểm>.json`.
    /// - Tệp hỏng: giữ bảng đang dùng, giữ bản đĩa dưới tên `.bak`, báo.
    func refreshQuickBoard() async {
        let path = LibraryLayout.quickBoardFileName
        // Xét lại sau mỗi lần chờ: thay đổi bạn làm trong lúc Hệ thống đọc đĩa không bị bản đĩa đè (dò lỗi 25/12, T25).
        var hasUnsaved: Bool { quickBoardDirty || inFlightPaths[path] != nil }
        let data: Data
        switch await readData(path) {
        case .data(let read):
            data = read
        case .missing:
            fingerprints[path] = nil
            if hasUnsaved {
                scheduleQuickBoardWrite()
            } else if !quickBoard.pinned.isEmpty {
                quickBoard = QuickBoard()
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
            keepQuickBoardConflict(data, now: now)
            return
        }
        let layout = self.layout
        let configuration = self.configuration
        let read = await Task.detached {
            LibraryLoader.readQuickBoard(path, layout: layout, configuration: configuration)
        }
        .value
        clearProblems(at: path, kinds: [.unreadable, .newerSchema])
        switch read {
        case .success(let board, let readFingerprint):
            if hasUnsaved {
                keepQuickBoardConflict(data, now: now)
                return
            }
            fingerprints[path] = readFingerprint
            if board != quickBoard {
                quickBoard = board
                emit(LibraryChange(reason: .reloaded))
            }
        case .failure(let problem):
            report(problem)
        }
    }

    private func keepQuickBoardConflict(_ data: Data, now: Date) {
        let stamp = FileTimestamp.string(from: now)
        var name = "quick-board.conflict-\(stamp).json"
        var attempt = 1
        while FileManager.default.fileExists(atPath: layout.url(name).path) {
            name = "quick-board.conflict-\(stamp)-\(attempt).json"
            attempt += 1
        }
        do {
            try AtomicFile.write(data, to: layout.url(name))
        } catch {
            reportWriteFailure(name, error: error)
        }
        report(LibraryLoader.conflictProblem(relativePath: name, now: now))
        scheduleQuickBoardWrite()
    }
}
