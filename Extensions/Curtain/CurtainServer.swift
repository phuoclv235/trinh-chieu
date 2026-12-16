import CoreGraphics
import CurtainKit
import Foundation
import os

/// Ổ cắm, vùng nhớ chung và bản chụp hình của Màn chắn, chạy trên một hàng đợi nền riêng (TR.3 mục 1.2). Báo về luồng
/// chính qua `onEvent`. Mọi dữ liệu từ Hệ thống đều được kiểm biên trước khi dùng; dữ liệu hỏng chỉ làm bỏ tin đó.
///
/// Không chép khung mỗi lần nhận `frame`: vùng nhớ chung đã ánh xạ vẫn sống khi Hệ thống chết, nên chỉ chép (a) mỗi
/// `snapshotInterval` để cửa sổ giữ hình không cũ quá, (b) ngay khi mất kết nối. Ngăn đang chép luôn là ngăn đã công bố
/// và `copied` chỉ gửi sau khi chép xong, nên Hệ thống không bao giờ ghi vào ngăn đang bị đọc.
final class CurtainServer: @unchecked Sendable {
    enum Event: Sendable {
        case appConnected(crashLoopWindow: TimeInterval)
        case appSaidBye
        case connectionLost
        /// Danh sách màn đầu ra hiện tại (UUID màn).
        case displays([String])
        case image(displayUUID: String, ImageBox)
    }

    struct ImageBox: @unchecked Sendable {
        let image: CGImage
    }

    private struct OutputState {
        let output: CurtainOutput
        let memory: CurtainSharedMemory
        var published: (slot: Int, sequence: UInt64)?
        var snapshotSequence: UInt64 = 0
        var snapshotAt: TimeInterval = 0
    }

    static let snapshotInterval: TimeInterval = 1

    var onEvent: (@Sendable (Event) -> Void)?
    private let queue = DispatchQueue(label: "TrinhChieu.Curtain.Server", qos: .userInteractive)
    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu.Curtain", category: "Server")
    private let helperBuild: String
    private var listener: Int32 = -1
    private var listenSource: (any DispatchSourceRead)?
    private var connection: Int32 = -1
    private var connectionSource: (any DispatchSourceRead)?
    private var decoder = CurtainLineDecoder()
    private var helloed = false
    private var outputs: [String: OutputState] = [:]

    init(helperBuild: String) {
        self.helperBuild = helperBuild
    }

    /// `false` khi đã có Màn chắn khác đang nghe hoặc không mở được ổ cắm: bên gọi thoát.
    func start(path: String) -> Bool {
        guard let fd = CurtainSocket.listen(path: path) else { return false }
        listener = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptPending() }
        source.resume()
        listenSource = source
        logger.info("Màn chắn nghe ở \(path, privacy: .private)")
        return true
    }

    private func acceptPending() {
        while let fd = CurtainSocket.accept(listener: listener) {
            if connection >= 0 && helloed {
                // Một Hệ thống đang nối: không cho bên thứ hai chen vào.
                close(fd)
                continue
            }
            dropConnection(notify: false)
            connection = fd
            decoder = CurtainLineDecoder()
            helloed = false
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.readConnection() }
            source.resume()
            connectionSource = source
        }
    }

    private func readConnection() {
        guard connection >= 0 else { return }
        guard let bytes = CurtainSocket.read(from: connection) else {
            dropConnection(notify: true)
            return
        }
        for message in decoder.feed(bytes) {
            handle(message)
        }
    }

    private func handle(_ message: CurtainMessage) {
        switch message {
        case .hello(_, let build, let pid, let window):
            helloed = true
            send(.ready(protocolVersion: CurtainProtocol.version, helperBuild: helperBuild))
            logger.info("Hệ thống \(build, privacy: .public) (pid \(pid)) đã nối")
            onEvent?(.appConnected(crashLoopWindow: window))
        case .outputs(let list):
            guard helloed else { return }
            applyOutputs(list)
        case .frame(let outputID, let slot, let sequence):
            guard helloed, var state = outputs[outputID] else { return }
            state.published = (slot, sequence)
            let now = ProcessInfo.processInfo.systemUptime
            if now - state.snapshotAt >= Self.snapshotInterval {
                snapshot(&state, now: now)
            }
            outputs[outputID] = state
            send(.copied(outputID: outputID, sequence: sequence))
        case .bye:
            guard helloed else { return }
            onEvent?(.appSaidBye)
        case .ready, .copied:
            return
        }
    }

    private func applyOutputs(_ list: [CurtainOutput]) {
        var next: [String: OutputState] = [:]
        for output in list {
            if let existing = outputs[output.id], existing.output == output {
                next[output.id] = existing
                continue
            }
            guard
                let memory = CurtainSharedMemory.openReadOnly(
                    name: output.shmName, minimumByteCount: output.sharedMemoryByteCount)
            else {
                logger.warning("Không mở được vùng nhớ của đầu ra \(output.id, privacy: .public)")
                continue
            }
            // Bỏ tên ngay: Hệ thống sập cũng không để lại vùng nhớ mồ côi; hai bên vẫn giữ ánh xạ của mình.
            CurtainSharedMemory.unlink(name: output.shmName)
            next[output.id] = OutputState(output: output, memory: memory)
        }
        outputs = next
        onEvent?(.displays(next.values.map(\.output.displayUUID)))
    }

    /// Chép ngăn đã công bố sau cùng thành ảnh cho cửa sổ giữ hình.
    private func snapshot(_ state: inout OutputState, now: TimeInterval) {
        guard let published = state.published, published.sequence != state.snapshotSequence,
            let offset = state.output.offset(ofSlot: published.slot)
        else { return }
        let count = state.output.slotByteCount
        var data = Data(count: count)
        let copied = data.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return state.memory.copy(offset: offset, count: count, into: base)
        }
        state.snapshotSequence = published.sequence
        state.snapshotAt = now
        guard copied, let image = Self.makeImage(data, output: state.output) else { return }
        onEvent?(.image(displayUUID: state.output.displayUUID, ImageBox(image: image)))
    }

    private func dropConnection(notify: Bool) {
        connectionSource?.cancel()
        connectionSource = nil
        if connection >= 0 { close(connection) }
        connection = -1
        guard notify, helloed else {
            helloed = false
            return
        }
        helloed = false
        // Hệ thống chết: chép khung cuối của mọi đầu ra ngay (Hệ thống không còn ghi gì nữa).
        let now = ProcessInfo.processInfo.systemUptime
        for id in outputs.keys {
            guard var state = outputs[id] else { continue }
            snapshot(&state, now: now)
            outputs[id] = state
        }
        onEvent?(.connectionLost)
    }

    private func send(_ message: CurtainMessage) {
        guard connection >= 0, let line = message.encodedLine() else { return }
        if CurtainSocket.write(line, to: connection) == .closed {
            dropConnection(notify: true)
        }
    }

    static func makeImage(_ data: Data, output: CurtainOutput) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let info = CGBitmapInfo(
            rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(
            width: output.width, height: output.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: output.bytesPerRow, space: space, bitmapInfo: info, provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)
    }
}
