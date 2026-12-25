import CoreModel
import Foundation
import Synchronization
import Testing

@testable import TrinhChieu

/// Hộp gom phát hiện từ luồng canh.
final class WatchdogFindings: Sendable {
    let items = Mutex<[WatchdogFinding]>([])

    var kinds: [IncidentKind] { items.withLock { $0.map(\.kind) } }
}

/// Chặn luồng đang chạy (ở đây là luồng chính) một khoảng, giả lập nghẽn.
/// Hàm đồng bộ vì `Thread.sleep` không được gọi thẳng trong ngữ cảnh async.
private func blockCurrentThread(seconds: TimeInterval) {
    Thread.sleep(forTimeInterval: seconds)
}

/// TR.4 PR 2: bộ canh luồng chính gắn vào vòng chạy thật, lời báo lên thanh cảnh báo sẵn có.
@Suite("Giám sát treo (TR.4)", .serialized)
@MainActor struct DiagnosticsTests {
    @Test("Chặn luồng chính 400 ms: bộ canh ghi một hitch khoảng 400 ms")
    func detectsHitch() async throws {
        let findings = WatchdogFindings()
        let watchdog = MainThreadWatchdog(
            onFinding: { finding, _ in findings.items.withLock { $0.append(finding) } }, onIdleFlush: {})
        watchdog.start()
        defer { watchdog.stop() }
        // Cho vòng chạy chính chạy vài nhịp trước, để bộ canh có mẫu nghỉ.
        try await Task.sleep(for: .milliseconds(200))
        blockCurrentThread(seconds: 0.4)
        var waited = 0
        while !findings.kinds.contains(.hitch), waited < 50 {
            try await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        let hitch = try #require(findings.items.withLock { $0.first { $0.kind == .hitch } })
        let duration = try #require(hitch.duration)
        #expect(duration >= 0.35 && duration < 1.5)
    }

    @Test("Luồng chính rảnh: không có phát hiện nào")
    func quietWhenIdle() async throws {
        let findings = WatchdogFindings()
        let watchdog = MainThreadWatchdog(
            onFinding: { finding, _ in findings.items.withLock { $0.append(finding) } }, onIdleFlush: {})
        watchdog.start()
        try await Task.sleep(for: .milliseconds(600))
        watchdog.stop()
        #expect(!findings.kinds.contains(.stall))
    }

    @Test("Lời báo sự cố lên thanh cảnh báo, kèm nút mở thư mục chẩn đoán; bấm đóng thì tắt")
    func noticeIsDismissable() {
        let center = WarningCenter()
        let folder = URL(fileURLWithPath: "/tmp/chan-doan")
        center.reportDiagnostic("Hệ thống vừa bị đứng 3 giây; nay đã chạy lại.", folder: folder)
        #expect(center.diagnosticNotice?.folder == folder)
        let warning = AppWarning(
            id: .diagnostics, message: center.diagnosticNotice?.message ?? "", remedy: .openDiagnostics(folder))
        center.dismiss(warning, library: nil)
        #expect(center.diagnosticNotice == nil)
    }

    @Test("G17: ẩn cảnh báo mất hình Zoom chỉ cho lần mất này; hình về rồi mất lại thì báo lại")
    func zoomLostShowsAgain() {
        let center = WarningCenter()
        let warning = AppWarning(id: .zoomLost, message: "Mất hình Zoom", remedy: nil)
        center.dismiss(warning, library: nil)
        #expect(center.hidesZoomLost)
        center.noteZoomPicture(lost: true)
        #expect(center.hidesZoomLost)
        center.noteZoomPicture(lost: false)
        #expect(!center.hidesZoomLost)
    }

    @Test("Ngữ cảnh ghi kèm: chế độ, tập dượt, đang chiếu")
    func context() {
        let context = DiagnosticsContext()
        #expect(context.modeName == nil)
        context.set(mode: .editor)
        #expect(context.modeName == "editor")
        context.set(rehearsal: true, showing: true)
        #expect(context.modeName == "rehearsal")
        #expect(context.isShowing)
    }
}
