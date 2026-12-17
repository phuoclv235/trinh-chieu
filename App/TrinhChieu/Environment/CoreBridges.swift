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
final class LibraryMediaLocator: MediaLocator {
    private let table = OSAllocatedUnfairLock<[MediaID: URL]>(initialState: [:])

    func url(for id: MediaID) -> URL? {
        table.withLock { $0[id] }
    }

    @MainActor func update(from store: LibraryStore?) {
        var next: [MediaID: URL] = [:]
        if let store {
            for id in store.media.keys {
                if let url = store.mediaURL(id) {
                    next[id] = url
                }
            }
        }
        let snapshot = next
        table.withLock { $0 = snapshot }
    }
}

/// Nơi nhận cảnh của `ShowController`: đầu ra và bản xem trước đi thẳng vào hộp thư riêng của lõi dựng hình
/// (không chặn).
@MainActor final class AppSceneSink: SceneSink {
    private let engine: RenderEngine
    /// Cảnh xem trước mới nhất (khi tập dượt, khác với cảnh trên đầu ra).
    private(set) var latestPreview: ScenePublication?
    /// Cảnh đầu ra chính, Cửa sổ phát và xem trước mới nhất: chọn Nguồn bắt hình cần chụp (TZ.4).
    var onScenes: ((RenderScene?, RenderScene?, RenderScene?) -> Void)?
    /// Cảnh vừa giao cho đầu ra, cho máy con (TM.5). Đóng băng, tập dượt thì không gọi: máy con giữ hình như đầu ra.
    var onOutputs: ((ScenePublication) -> Void)?
    private var latestOutput: ScenePublication?

    init(engine: RenderEngine) {
        self.engine = engine
    }

    func publishToOutputs(_ publication: ScenePublication) {
        engine.setScene(publication.program, for: .program)
        engine.setScene(publication.broadcast, for: .broadcast)
        engine.setScene(publication.stage, for: .stage)
        latestOutput = publication
        onScenes?(publication.program, publication.broadcast, latestPreview?.program)
        onOutputs?(publication)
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
}

/// `LibraryContentProvider` của `LibraryStore`. Tệp nào import SwiftUI hay AppKit thì tên này trùng với giao thức
/// `LibraryContentProvider` của Xcode (DeveloperToolsSupport), nên đặt bí danh ở tệp chỉ import gói lõi.
typealias LibraryProvider = LibraryContentProvider
