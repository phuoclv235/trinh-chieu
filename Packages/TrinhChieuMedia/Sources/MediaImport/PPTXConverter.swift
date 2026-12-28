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
        // -1743: người dùng không cho phép gửi Apple Event (errAEEventNotPermitted). Chỉ xét khi chạy hỏng và theo
        // đúng dạng mã lỗi "(-1743)": tên tệp có "-1743" không làm lần chuyển thành công bị báo lỗi quyền (M23).
        if result.status != 0, Self.isAutomationDenied(result.output) {
            throw PPTXConvertError.permissionDenied(filename: filename, app: app)
        }
        guard result.status == 0, FileManager.default.fileExists(atPath: output.path) else {
            let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
            throw PPTXConvertError.failed(filename: filename, app: app, detail: String(detail))
        }
        return output
    }

    static func isAutomationDenied(_ output: String) -> Bool {
        output.contains("(-1743)") || output.lowercased().contains("not authorized to send apple events")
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

    /// Tìm đúng bài vừa mở theo đường dẫn, không lấy "active presentation" (có thể là bài bạn đang soạn dở); bài đã
    /// mở sẵn từ trước thì không đóng (dò lỗi 25/12, M11).
    static let powerPointScript = """
        on run argv
            set inputPath to item 1 of argv
            set outputPath to item 2 of argv
            set inputHFS to (POSIX file inputPath) as text
            set wasRunning to application id "com.microsoft.Powerpoint" is running
            tell application id "com.microsoft.Powerpoint"
                set wasOpen to false
                if wasRunning then
                    repeat with p in presentations
                        set n to full name of p
                        if n is inputPath or n is inputHFS then set wasOpen to true
                    end repeat
                end if
                open (POSIX file inputPath)
                set thePresentation to missing value
                repeat with p in presentations
                    set n to full name of p
                    if n is inputPath or n is inputHFS then set thePresentation to contents of p
                end repeat
                if thePresentation is missing value then error "presentation not found" number 1
                save thePresentation in (POSIX file outputPath) as save as PDF
                if not wasOpen then close thePresentation saving no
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

    /// Chạy tiến trình con có thời hạn. Đọc đường ống trong lúc chạy (công cụ in quá 64 KB không bị kẹt chờ người đọc
    /// tới hết hạn), giữ tối đa ``outputLimit`` byte; tác vụ bị huỷ thì dừng tiến trình (dò lỗi 25/12, M24).
    static func run(_ executable: URL, arguments: [String], timeout: Duration) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let box = ProcessHandle(process)
        let gate = ResumeOnce()
        let join = ProcessJoin(limit: outputLimit)
        let reader = pipe.fileHandleForReading
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                gate.set(continuation)
                // Kết quả chỉ trả khi tiến trình đã thoát VÀ đã đọc ống tới hết (CI-62): trước đây trả ngay lúc thoát,
                // trong khi bộ đọc còn giữ phần chữ vừa lấy ra khỏi ống, nên có lần chữ in ra rỗng.
                process.terminationHandler = { finished in
                    if let result = join.exited(finished.terminationStatus) {
                        gate.resume(.success(result))
                        return
                    }
                    // Tiến trình cháu còn giữ đầu ghi thì ống không bao giờ hết: chờ thêm ``drainGrace`` rồi trả phần
                    // chữ đã đọc được, không treo.
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + PPTXConverter.drainGrace) {
                        gate.resume(.success(join.partial()))
                    }
                }
                do {
                    try process.run()
                } catch {
                    gate.resume(.failure(error))
                    return
                }
                // Một bộ đọc duy nhất, chạy nền, đọc tới khi hết ống (công cụ in quá 64 KB không bị kẹt chờ người đọc).
                // Lỗi đọc thì coi như hết ống: chỉ mất phần chữ báo lỗi, không treo.
                DispatchQueue.global(qos: .utility).async {
                    // `read(2)` trả ngay phần đang có (CI-62: `FileHandle.read(upToCount:)` chờ đủ số byte hoặc hết
                    // ống, nên chữ kẹt trong lần đọc đang chặn khi tiến trình cháu còn giữ ống). Lỗi đọc thì dừng.
                    let descriptor = reader.fileDescriptor
                    var chunk = [UInt8](repeating: 0, count: 64 * 1024)
                    while true {
                        let count = chunk.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
                        if count > 0 {
                            join.append(Data(chunk[0..<count]))
                        } else if count < 0 && errno == EINTR {
                            continue
                        } else {
                            break
                        }
                    }
                    withExtendedLifetime(reader) {}
                    if let result = join.drained() {
                        gate.resume(.success(result))
                    }
                }
                Task.detached {
                    try? await Task.sleep(for: timeout)
                    if box.terminateIfRunning() {
                        gate.resume(.success(ProcessResult(status: -1, output: "", timedOut: true)))
                    }
                }
            }
        } onCancel: {
            if box.terminateIfRunning() {
                gate.resume(.failure(CancellationError()))
            }
        }
    }

    /// Thời gian chờ đọc nốt ống sau khi tiến trình đã thoát.
    static let drainGrace: TimeInterval = 2

    /// Số byte đầu ra giữ lại để báo lỗi.
    static let outputLimit = 256 * 1024
}

/// Gom đầu ra tiến trình con (có trần) và chờ đủ hai việc: tiến trình thoát, ống đọc tới hết. Việc nào xong sau thì
/// trả kết quả.
private final class ProcessJoin: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let limit: Int
    private var status: Int32?
    private var isDrained = false

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        let room = limit - buffer.count
        guard room > 0 else { return }
        buffer.append(chunk.prefix(room))
    }

    /// Tiến trình đã thoát; trả kết quả nếu ống cũng đã đọc xong.
    func exited(_ code: Int32) -> PPTXConverter.ProcessResult? {
        lock.lock()
        defer { lock.unlock() }
        status = code
        return resultIfDone()
    }

    /// Ống đã đọc tới hết; trả kết quả nếu tiến trình cũng đã thoát.
    func drained() -> PPTXConverter.ProcessResult? {
        lock.lock()
        defer { lock.unlock() }
        isDrained = true
        return resultIfDone()
    }

    /// Kết quả với phần chữ đã đọc được, dù ống chưa hết (tiến trình đã thoát quá ``PPTXConverter/drainGrace``).
    func partial() -> PPTXConverter.ProcessResult {
        lock.lock()
        defer { lock.unlock() }
        return PPTXConverter.ProcessResult(
            status: status ?? -1, output: String(decoding: buffer, as: UTF8.self), timedOut: false)
    }

    private func resultIfDone() -> PPTXConverter.ProcessResult? {
        guard isDrained, let status else { return nil }
        return PPTXConverter.ProcessResult(
            status: status, output: String(decoding: buffer, as: UTF8.self), timedOut: false)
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
