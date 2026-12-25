import CurtainKit
import Foundation
import os

/// Ổ cắm từ Hệ thống tới Màn chắn (TR.3 PR 2), chạy trên một hàng đợi nền riêng. Không bao giờ chặn luồng chính hay
/// vòng vẽ: nối, chờ `ready`, đọc `copied` đều ở hàng đợi này; ghi không chặn, bộ đệm đầy thì bỏ tin.
final class CurtainConnection: @unchecked Sendable {
    enum Event: Sendable {
        case ready
        case copied(outputID: String, sequence: UInt64)
        /// Một đầu ra chụp được khung khác cỡ vùng nhớ: cấp lại.
        case sizeChanged
        /// Mất Màn chắn (chết, không trả lời, sai phiên bản không thay được).
        case lost
    }

    let bundleID: String
    var onEvent: (@Sendable (Event) -> Void)?

    static let connectTimeout: TimeInterval = 5
    static let readyTimeout: TimeInterval = 3

    private let queue = DispatchQueue(label: "TrinhChieu.Curtain.Connection", qos: .userInitiated)
    private let logger = Logger(.output, "CurtainConnection")
    private let readyFlag = OSAllocatedUnfairLock(initialState: false)
    /// Chỉ `queue` đọc ghi các trường dưới.
    private var fd: Int32 = -1
    private var source: (any DispatchSourceRead)?
    private var decoder = CurtainLineDecoder()
    private var attempt: UInt64 = 0

    init(bundleID: String) {
        self.bundleID = bundleID
    }

    var isReady: Bool { readyFlag.withLock { $0 } }

    var socketPath: String? {
        CurtainNames.socketPath(directory: FileManager.default.temporaryDirectory.path, bundleID: bundleID)
    }

    /// Nối (mở Màn chắn bằng `launch` nếu chưa có ai nghe) rồi chào. Kết quả báo qua `onEvent`.
    func start(hello: CurtainMessage, launch: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            guard fd < 0 else { return }
            guard let path = socketPath else {
                logger.error("Đường dẫn ổ cắm Màn chắn quá dài: tắt Màn chắn")
                onEvent?(.lost)
                return
            }
            attempt &+= 1
            connect(
                path: path, hello: hello, launch: launch, launched: false,
                deadline: Date().addingTimeInterval(
                    Self.connectTimeout), attempt: attempt)
        }
    }

    private func connect(
        path: String, hello: CurtainMessage, launch: @escaping @Sendable () -> Void, launched: Bool, deadline: Date,
        attempt: UInt64
    ) {
        guard attempt == self.attempt, fd < 0 else { return }
        if let socket = CurtainSocket.connect(path: path) {
            open(socket)
            send(hello)
            let wait = self.attempt
            queue.asyncAfter(deadline: .now() + Self.readyTimeout) { [self] in
                guard wait == self.attempt, fd >= 0, !isReady else { return }
                logger.error("Màn chắn không trả lời ready")
                close(notify: true)
            }
            return
        }
        if !launched { launch() }
        guard Date() < deadline else {
            logger.error("Không nối được Màn chắn sau \(Self.connectTimeout) giây")
            onEvent?(.lost)
            return
        }
        queue.asyncAfter(deadline: .now() + 0.1) { [self] in
            connect(path: path, hello: hello, launch: launch, launched: true, deadline: deadline, attempt: attempt)
        }
    }

    private func open(_ socket: Int32) {
        fd = socket
        decoder = CurtainLineDecoder()
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.resume()
        self.source = source
    }

    private func readAvailable() {
        guard fd >= 0 else { return }
        guard let bytes = CurtainSocket.read(from: fd) else {
            logger.warning("Màn chắn đóng kết nối")
            close(notify: true)
            return
        }
        for message in decoder.feed(bytes) {
            switch message {
            case .ready(let version, let build):
                guard version == CurtainProtocol.version else {
                    // Màn chắn của bản trước còn chạy sau khi cập nhật: mời nó thoát; lần nối sau mở bản mới.
                    logger.notice("Màn chắn khác phiên bản (\(build, privacy: .public)): thay bản mới")
                    // Z9: ghi ngay trên hàng đợi này; `send` xếp hàng nên chạy sau `close` và gói bye không bao giờ đi.
                    if let line = CurtainMessage.bye.encodedLine() { _ = CurtainSocket.write(line, to: fd) }
                    close(notify: true)
                    return
                }
                readyFlag.withLock { $0 = true }
                onEvent?(.ready)
            case .copied(let outputID, let sequence):
                onEvent?(.copied(outputID: outputID, sequence: sequence))
            case .hello, .outputs, .frame, .bye:
                continue
            }
        }
    }

    /// Gửi một tin (luồng bất kỳ). Bộ đệm đầy thì bỏ: tin `frame` sau sẽ thay.
    func send(_ message: CurtainMessage) {
        queue.async { [self] in
            guard fd >= 0, let line = message.encodedLine() else { return }
            if CurtainSocket.write(line, to: fd) == .closed {
                close(notify: true)
            }
        }
    }

    func reportSizeChange() {
        onEvent?(.sizeChanged)
    }

    /// Ngắt. `sayBye`: báo thoát sạch để Màn chắn không mở lại Hệ thống. Chờ tối đa 1 giây cho tin `bye` đi.
    func stop(sayBye: Bool) {
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in
            attempt &+= 1
            if sayBye, fd >= 0, let line = CurtainMessage.bye.encodedLine() {
                _ = CurtainSocket.write(line, to: fd)
            }
            close(notify: false)
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }

    private func close(notify: Bool) {
        source?.cancel()
        source = nil
        if fd >= 0 { Darwin.close(fd) }
        fd = -1
        readyFlag.withLock { $0 = false }
        if notify { onEvent?(.lost) }
    }
}
