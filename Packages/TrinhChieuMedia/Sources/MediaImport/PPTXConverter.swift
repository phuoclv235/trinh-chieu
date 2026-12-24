import AppKit
import CoreModel
import Foundation

/// Lỗi chuyển PPTX sang PDF. Thông báo tiếng Việt có tên tệp.
public enum PPTXConvertError: Error, Sendable, Equatable, LocalizedError, CustomStringConvertible {
    /// Máy không có Keynote, PowerPoint hay LibreOffice.
    case noConverter(filename: String)
    /// Người dùng từ chối quyền điều khiển app (Tự động hoá).
    case permissionDenied(filename: String, app: String)
    /// Quá thời hạn.
    case timedOut(filename: String, app: String)
    /// App chuyển đổi báo lỗi hoặc không ra tệp PDF.
    case failed(filename: String, app: String, detail: String)

    public var message: String {
        switch self {
        case .noConverter(let filename):
            return UIText.s(
                "Hệ thống chưa giữ nguyên hình được tệp %@: máy cần Keynote (miễn phí trên App Store) hoặc ",
                "\(filename)")
                + UIText.t("PowerPoint. Bạn có thể chọn \"Lấy lời thành bài hát\".")
        case .permissionDenied(let filename, let app):
            return UIText.s(
                "Hệ thống chưa được phép điều khiển %@ để chuyển tệp %@. Bạn bật ở Cài đặt hệ thống › ", "\(app)",
                "\(filename)")
                + UIText.t("Quyền riêng tư và bảo mật › Tự động hoá, hoặc chọn \"Lấy lời thành bài hát\".")
        case .timedOut(let filename, let app):
            return UIText.s("%@ chuyển tệp %@ quá lâu (hơn 2 phút), Hệ thống đã dừng.", "\(app)", "\(filename)")
        case .failed(let filename, let app, let detail):
            let tail = detail.isEmpty ? "" : " (\(detail))"
            return UIText.s("%@ không chuyển được tệp %@%@.", "\(app)", "\(filename)", "\(tail)")
        }
    }

    public var errorDescription: String? { message }
    public var description: String { message }
}

/// Chuyển PPTX thành PDF nhờ app có trên máy (TN.1 mục 4, chế độ "Giữ nguyên hình"). Chạy app chuyển đổi ở tiến trình
/// con `osascript` hoặc `soffice` có thời hạn; hết hạn thì dừng tiến trình con, không chạm luồng chính.
public struct PPTXConverter: Sendable {
    /// App dùng để chuyển.
    public enum Tool: Sendable, Equatable {
        case keynote(bundleID: String)
        case powerPoint
        case libreOffice(executable: URL)

        /// Tên hiện cho người dùng.
        public var displayName: String {
            switch self {
            case .keynote: return "Keynote"
            case .powerPoint: return "PowerPoint"
            case .libreOffice: return "LibreOffice"
            }
        }
    }

    public static let powerPointBundleID = "com.microsoft.Powerpoint"
    public static let keynoteBundleIDs = ["com.apple.Keynote", "com.apple.iWork.Keynote"]
    public static let libreOfficeBundleID = "org.libreoffice.script"
    public static let defaultTimeout: Duration = .seconds(120)

    public var tool: Tool
    public var timeout: Duration

    public init(tool: Tool, timeout: Duration = defaultTimeout) {
        self.tool = tool
        self.timeout = timeout
    }

    /// App chuyển đổi có trên máy, theo thứ tự Keynote (xuất PDF ra mọi thư mục, không bị hộp cát chặn), PowerPoint
    /// (đúng phông nhất nhưng hộp cát chỉ cho ghi vào thư mục riêng của nó), LibreOffice (không cần quyền).
    public static func available() -> PPTXConverter? {
        let workspace = NSWorkspace.shared
        for id in keynoteBundleIDs where workspace.urlForApplication(withBundleIdentifier: id) != nil {
            return PPTXConverter(tool: .keynote(bundleID: id))
        }
        if workspace.urlForApplication(withBundleIdentifier: powerPointBundleID) != nil {
            return PPTXConverter(tool: .powerPoint)
        }
        if let app = workspace.urlForApplication(withBundleIdentifier: libreOfficeBundleID) {
            let soffice = app.appendingPathComponent("Contents/MacOS/soffice")
            if FileManager.default.isExecutableFile(atPath: soffice.path) {
                return PPTXConverter(tool: .libreOffice(executable: soffice))
            }
        }
        return nil
    }

    /// Chuyển `url` thành một tệp PDF trong `directory` (tạo nếu chưa có). Trả đường dẫn PDF.
    public func convertToPDF(_ url: URL, into directory: URL) async throws -> URL {
        let filename = url.lastPathComponent
        let app = tool.displayName
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".pdf")
        try? FileManager.default.removeItem(at: output)
        let result: ProcessResult
        switch tool {
        case .keynote(let bundleID):
            result = try await Self.run(
                URL(fileURLWithPath: "/usr/bin/osascript"),
                arguments: ["-e", Self.keynoteScript(bundleID: bundleID), url.path, output.path], timeout: timeout)
        case .powerPoint:
            // PowerPoint nằm trong hộp cát: ghi vào thư mục riêng của nó rồi chuyển ra.
            let folder = "Library/Containers/\(Self.powerPointBundleID)/Data/Documents"
            let container = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
            let staged = container.appendingPathComponent("trinhchieu-\(UUID().uuidString).pdf")
            defer { try? FileManager.default.removeItem(at: staged) }
            result = try await Self.run(
                URL(fileURLWithPath: "/usr/bin/osascript"),
                arguments: ["-e", Self.powerPointScript, url.path, staged.path], timeout: timeout)
            if result.status == 0, FileManager.default.fileExists(atPath: staged.path) {
                try? FileManager.default.moveItem(at: staged, to: output)
            }
        case .libreOffice(let executable):
            result = try await Self.run(
                executable,
                arguments: ["--headless", "--convert-to", "pdf", "--outdir", directory.path, url.path],
                timeout: timeout)
        }
        if result.timedOut {
            throw PPTXConvertError.timedOut(filename: filename, app: app)
        }
        // -1743: người dùng không cho phép gửi Apple Event (errAEEventNotPermitted).
        if result.output.contains("-1743") || result.output.lowercased().contains("not authorized") {
            throw PPTXConvertError.permissionDenied(filename: filename, app: app)
        }
        guard result.status == 0, FileManager.default.fileExists(atPath: output.path) else {
            let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
            throw PPTXConvertError.failed(filename: filename, app: app, detail: String(detail))
        }
        return output
    }

    // MARK: - Kịch bản

    /// Mở, xuất PDF (kể cả trang ẩn để ghép đúng số trang), đóng không lưu; Keynote do Hệ thống mở thì thoát lại.
    static func keynoteScript(bundleID: String) -> String {
        """
        on run argv
            set inputPath to item 1 of argv
            set outputPath to item 2 of argv
            set wasRunning to application id "\(bundleID)" is running
            tell application id "\(bundleID)"
                set theDoc to open (POSIX file inputPath)
                export theDoc to (POSIX file outputPath) as PDF ¬
                    with properties {PDF image quality:Best, skipped slides:true}
                close theDoc saving no
                if not wasRunning then quit
            end tell
        end run
        """
    }

    static let powerPointScript = """
        on run argv
            set inputPath to item 1 of argv
            set outputPath to item 2 of argv
            set wasRunning to application id "com.microsoft.Powerpoint" is running
            tell application id "com.microsoft.Powerpoint"
                open (POSIX file inputPath)
                set thePresentation to active presentation
                save thePresentation in (POSIX file outputPath) as save as PDF
                close thePresentation saving no
                if not wasRunning then quit
            end tell
        end run
        """

    // MARK: - Tiến trình con có thời hạn

    struct ProcessResult: Sendable {
        var status: Int32
        var output: String
        var timedOut: Bool
    }

    static func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let box = ProcessHandle(process)
        let gate = ResumeOnce()
        return try await withCheckedThrowingContinuation { continuation in
            gate.set(continuation)
            process.terminationHandler = { finished in
                // Đọc lại đường ống từ chính tiến trình đã xong (không bắt biến không Sendable).
                let reader = (finished.standardOutput as? Pipe)?.fileHandleForReading
                let data = (try? reader?.readToEnd()) ?? Data()
                let result = ProcessResult(
                    status: finished.terminationStatus, output: String(decoding: data, as: UTF8.self),
                    timedOut: false)
                gate.resume(.success(result))
            }
            do {
                try process.run()
            } catch {
                gate.resume(.failure(error))
                return
            }
            Task.detached {
                try? await Task.sleep(for: timeout)
                if box.terminateIfRunning() {
                    gate.resume(.success(ProcessResult(status: -1, output: "", timedOut: true)))
                }
            }
        }
    }
}

/// Giữ tiến trình con để dừng khi quá hạn từ một tác vụ khác.
private final class ProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process

    init(_ process: Process) {
        self.process = process
    }

    /// Dừng tiến trình nếu còn chạy; trả `true` khi đã dừng nó.
    func terminateIfRunning() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard process.isRunning else { return false }
        process.terminate()
        return true
    }
}

/// Trả kết quả đúng một lần (tiến trình xong hoặc hết hạn, cái nào trước).
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<PPTXConverter.ProcessResult, any Error>?

    func set(_ continuation: CheckedContinuation<PPTXConverter.ProcessResult, any Error>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ result: Result<PPTXConverter.ProcessResult, any Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}
