import CoreModel
import Foundation
import LibraryStore
import RenderEngine
import os

/// Ghi log của lõi (`LogSink`) vào nhật ký hệ thống (`Logger`), mục `<mã>.<tên>` (`docs/ban-do-ma.md` mục 3). Dòng
/// không ghi module thì vào mã `app`.
struct OSLogSink: LogSink {
    func log(_ entry: LogEntry) {
        let logger = Logger(entry.module ?? .app, entry.category)
        switch entry.level {
        case .debug:
            logger.debug("\(entry.message, privacy: .public)")
        case .info:
            logger.info("\(entry.message, privacy: .public)")
        case .warning:
            logger.warning("\(entry.message, privacy: .public)")
        case .error:
            logger.error("\(entry.message, privacy: .public)")
        }
    }
}

/// Tìm tệp media cho lõi dựng hình. Vòng vẽ gọi từ luồng riêng, nên giữ một bản sao bảng media sau khoá nhẹ;
/// luồng chính cập nhật bảng mỗi khi thư viện đổi.
///
/// Cũng giữ Lệch tiếng của từng clip (Phuoc 2026-12-30) để bộ phát dời rãnh tiếng khi mở clip.
final class LibraryMediaLocator: MediaAudioOffsetLocator {
    private let table = OSAllocatedUnfairLock<[MediaID: URL]>(initialState: [:])
    private let offsets = OSAllocatedUnfairLock<[MediaID: Int]>(initialState: [:])

    func url(for id: MediaID) -> URL? {
        table.withLock { $0[id] }
    }

    func audioOffsetMilliseconds(for id: MediaID) -> Int {
        offsets.withLock { $0[id] ?? 0 }
    }

    /// Trả `true` khi Lệch tiếng của media nào đó vừa đổi (clip đang mở cần dựng lại).
    @MainActor @discardableResult func update(from store: LibraryStore?) -> Bool {
        var next: [MediaID: URL] = [:]
        var nextOffsets: [MediaID: Int] = [:]
        if let store {
            for (id, info) in store.media {
                if let url = store.mediaURL(id) {
                    next[id] = url
                }
                let offset = info.effectiveAudioOffsetMilliseconds
                if offset != 0 { nextOffsets[id] = offset }
            }
        }
        let snapshot = next
        let offsetSnapshot = nextOffsets
        table.withLock { $0 = snapshot }
        return offsets.withLock { current in
            guard current != offsetSnapshot else { return false }
            current = offsetSnapshot
            return true
        }
    }
}

/// Nơi nhận cảnh của `ShowController`: đầu ra và bản xem trước đi thẳng vào hộp thư riêng của lõi dựng hình
/// (không chặn).
///
/// "Đổi đồng khung" (TM.7b): ``outputDelay`` trả mốc áp thì cảnh gửi máy con ngay (``onOutputs`` kèm mốc) còn đầu ra
/// của máy này đổi đúng mốc bằng một tác vụ luồng chính ngủ tới mốc (không chặn luồng chính, không đụng vòng dựng
/// hình). Cảnh tới trong lúc chờ thay cảnh đang chờ và giữ mốc cũ (như máy con, `NodeApplySchedule`). Cảnh áp ngay
/// (công tắc vừa tắt, máy con cuối vừa rời) làm tác vụ chờ cũ vô hiệu (bộ đếm thế hệ). Bản xem trước không hoãn.
@MainActor final class AppSceneSink: SceneSink {
    private let engine: RenderEngine
    /// Cảnh xem trước mới nhất (khi tập dượt, khác với cảnh trên đầu ra).
    private(set) var latestPreview: ScenePublication?
    /// Cảnh đầu ra chính, Cửa sổ phát và xem trước mới nhất: chọn Nguồn bắt hình cần chụp (TZ.4).
    var onScenes: ((RenderScene?, RenderScene?, RenderScene?) -> Void)?
    /// Cảnh vừa giao cho đầu ra, cho máy con (TM.5), kèm mốc áp khi "Đổi đồng khung" hoãn (TM.7b; `nil` là áp ngay).
    /// Đóng băng, tập dượt thì không gọi: máy con giữ hình như đầu ra.
    var onOutputs: ((ScenePublication, Date?) -> Void)?
    /// Mốc áp cho cảnh sắp giao cho đầu ra ("Đổi đồng khung", TM.7b), `nil` là áp ngay. `NodeBridge` đặt; không `await`.
    var outputDelay: (() -> Date?)?
    private var latestOutput: ScenePublication?
    /// Cảnh đang chờ mốc và tác vụ ngủ tới mốc; `generation` tăng mỗi lần tác vụ cũ thành vô hiệu.
    private var pendingOutput: ScenePublication?
    private var pendingTask: Task<Void, Never>?
    private var generation: UInt64 = 0

    init(engine: RenderEngine) {
        self.engine = engine
    }

    func publishToOutputs(_ publication: ScenePublication) {
        guard let applyAt = outputDelay?() else {
            // Như trước TM.7b; cảnh đang chờ (cũ hơn) không bao giờ ghi đè cảnh này.
            if pendingTask != nil || pendingOutput != nil {
                cancelPendingOutput()
            }
            applyToOutputs(publication)
            onOutputs?(publication, nil)
            return
        }
        onOutputs?(publication, applyAt)
        pendingOutput = publication
        guard pendingTask == nil else {
            // Đang chờ một mốc sớm hơn: cảnh mới lên ở mốc đó.
            return
        }
        generation &+= 1
        let ticket = generation
        let wait = applyAt.timeIntervalSinceNow
        pendingTask = Task { @MainActor [weak self] in
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait), tolerance: .milliseconds(1))
            }
            self?.firePendingOutput(ticket)
        }
    }

    /// Bản xem trước vẽ cảnh này, kể cả khi tập dượt hay đóng băng (đầu ra giữ hình cũ, xem trước đi theo thao tác).
    func publishToPreview(_ publication: ScenePublication) {
        latestPreview = publication
        engine.setPreviewScene(publication.program, for: .program)
        engine.setPreviewScene(publication.stage, for: .stage)
        // Ô Zoom nấc "Gửi đi" (T1.20): bản xem trước của Cửa sổ phát. Lớp xem trước chỉ dựng khi ô này mở lần đầu.
        engine.setPreviewScene(publication.broadcast, for: .broadcast)
        onScenes?(latestOutput?.program, latestOutput?.broadcast, publication.program)
    }

    private func applyToOutputs(_ publication: ScenePublication) {
        engine.setScene(publication.program, for: .program)
        engine.setScene(publication.broadcast, for: .broadcast)
        engine.setScene(publication.stage, for: .stage)
        latestOutput = publication
        onScenes?(publication.program, publication.broadcast, latestPreview?.program)
    }

    /// Tới mốc: đưa cảnh đang chờ vào đầu ra, trừ khi tác vụ đã vô hiệu (cảnh áp ngay tới sau).
    private func firePendingOutput(_ ticket: UInt64) {
        guard ticket == generation else {
            return
        }
        pendingTask = nil
        guard let publication = pendingOutput else {
            return
        }
        pendingOutput = nil
        applyToOutputs(publication)
    }

    private func cancelPendingOutput() {
        generation &+= 1
        pendingTask?.cancel()
        pendingTask = nil
        pendingOutput = nil
    }
}

/// `LibraryContentProvider` của `LibraryStore`. Tệp nào import SwiftUI hay AppKit thì tên này trùng với giao thức
/// `LibraryContentProvider` của Xcode (DeveloperToolsSupport), nên đặt bí danh ở tệp chỉ import gói lõi.
typealias LibraryProvider = LibraryContentProvider
