import AppKit
import CoreModel
import CurtainKit
import LibraryStore
import Metal
import RenderEngine
import os

/// Phía Hệ thống của Màn chắn (TR.3 PR 2): mở tiến trình phụ `TrinhChieuCurtain`, nói chuyện qua ổ cắm Unix, cấp vùng
/// nhớ chung hai ngăn cho mỗi đầu ra màn hình và giao khung chụp từ vòng vẽ.
///
/// Màn chắn hỏng không được làm hỏng buổi nhóm: mọi việc ở hàng đợi nền, ghi ổ cắm không chặn (đầy thì bỏ tin `frame`),
/// Màn chắn chết thì mở lại sau 1, 2, 5 giây, quá ba lần chỉ còn một cảnh báo nhẹ.
@MainActor
final class CurtainClient {
    struct Display: Equatable, Sendable {
        let id: OutputID
        let displayUUID: String
        let width: Int
        let height: Int
    }

    /// Lời báo cho thanh cảnh báo; `nil` là ổn.
    var onProblem: ((String?) -> Void)?

    private let logger = Logger(.output, "Curtain")
    private let connection: CurtainConnection
    private weak var engine: RenderEngine?
    private var taps: [OutputID: CurtainTap] = [:]
    private var wanted: [Display] = []
    private var generation = UInt32.random(in: 1...0xFFFF)
    private var enabled = false
    private var restartAttempts = 0
    private var restartTask: Task<Void, Never>?
    static let restartDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(5)]

    init() {
        connection = CurtainConnection(bundleID: Bundle.main.bundleIdentifier ?? "app.trinhchieu.TrinhChieu")
        connection.onEvent = { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
    }

    /// Màn chắn tắt sẵn ở bản Debug (dừng trong Xcode không được tự mở lại), trừ khi đặt `TC_CURTAIN=1`.
    static var allowedInThisBuild: Bool {
        // `TC_CURTAIN=0`: tắt cho lần đo hay lần thử cần app chết hẳn (kịch bản đo CPU, T1.16).
        if ProcessInfo.processInfo.environment["TC_CURTAIN"] == "0" { return false }
        #if DEBUG
            return ProcessInfo.processInfo.environment["TC_CURTAIN"] == "1"
        #else
            return true
        #endif
    }

    /// Lần mở này do Màn chắn mở lại sau khi Hệ thống sập (tham số `-TCRelaunchedByCurtain 1`).
    static var relaunchedByCurtain: Bool {
        UserDefaults.standard.bool(forKey: "TCRelaunchedByCurtain")
    }

    /// Màn chắn đang nối và có cửa sổ cho các đầu ra: thoát mà không gửi `bye` thì nó giữ khung cuối rồi mở lại Hệ thống
    /// (TM.11, nhận điều khiển).
    var isHolding: Bool { enabled && connection.isReady && !taps.isEmpty }

    /// Bật, tắt theo Cài đặt. Tắt: gửi `bye` để Màn chắn thoát, gỡ mọi bộ chụp.
    func setEnabled(_ value: Bool, engine: RenderEngine) {
        self.engine = engine
        let value = value && Self.allowedInThisBuild
        guard value != enabled else { return }
        enabled = value
        if value {
            restartAttempts = 0
            connect()
        } else {
            restartTask?.cancel()
            removeAllTaps()
            connection.stop(sayBye: true)
            onProblem?(nil)
        }
    }

    /// Đầu ra màn hình đang gắn (gọi sau mỗi lần `OutputRouter` tính lại).
    func update(displays: [Display]) {
        guard displays != wanted else { return }
        wanted = displays
        guard enabled, connection.isReady else { return }
        rebuildTaps()
    }

    /// Thoát sạch (⌘Q, cập nhật): Màn chắn đóng cửa sổ, không mở lại.
    func shutdown() {
        restartTask?.cancel()
        removeAllTaps()
        connection.stop(sayBye: true)
    }

    // MARK: - Kết nối

    private func connect() {
        guard enabled else { return }
        guard let helper = Self.helperURL else {
            logger.error("Không thấy TrinhChieuCurtain.app trong gói")
            onProblem?(Self.notRunningMessage)
            return
        }
        connection.start(
            hello: .hello(
                protocolVersion: CurtainProtocol.version,
                appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                pid: ProcessInfo.processInfo.processIdentifier, crashLoopWindow: ShowJournal.crashLoopWindow),
            launch: { Self.launchHelper(at: helper) })
    }

    private func handle(_ event: CurtainConnection.Event) {
        guard enabled else { return }
        switch event {
        case .ready:
            // Z10: chỉ xoá số lần mở lại khi màn chắn chạy vững (xem `.lost`); sập ngay sau khi nối vẫn được đếm.
            readyAt = Date()
            onProblem?(nil)
            logger.info("Màn chắn sẵn sàng")
            rebuildTaps()
        case .copied(let outputID, let sequence):
            taps.values.first { $0.output.id == outputID }?.markCopied(through: sequence)
        case .sizeChanged:
            rebuildTaps()
        case .lost:
            removeAllTaps()
            if let readyAt, Date().timeIntervalSince(readyAt) >= Self.stableSeconds { restartAttempts = 0 }
            readyAt = nil
            scheduleRestart()
        }
    }

    /// Màn chắn chạy được bấy nhiêu giây mới coi là vững.
    static let stableSeconds: TimeInterval = 30
    private var readyAt: Date?

    private func scheduleRestart() {
        restartTask?.cancel()
        guard restartAttempts < Self.restartDelays.count else {
            logger.error("Màn chắn không chạy sau \(Self.restartDelays.count) lần mở lại")
            onProblem?(Self.notRunningMessage)
            return
        }
        let delay = Self.restartDelays[restartAttempts]
        restartAttempts += 1
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    static let notRunningMessage =
        String(localized: "Màn chắn không chạy: nếu Hệ thống dừng đột ngột, màn đầu ra sẽ không giữ được hình.")

    // MARK: - Bộ chụp

    /// Cấp lại vùng nhớ cho mọi đầu ra (vùng mới, tên mới) rồi gửi `outputs`. Gọi khi Màn chắn mới nối vào, khi danh
    /// sách đầu ra hay cỡ của chúng đổi.
    private func rebuildTaps() {
        guard let engine else { return }
        var next: [OutputID: CurtainTap] = [:]
        for (index, display) in wanted.enumerated() {
            let old = taps[display.id]
            if let old, old.display == display, !old.needsRebuild {
                next[display.id] = old
                continue
            }
            // Khung thật khác cỡ đã tính (làm tròn, đổi độ phân giải): theo cỡ khung thật.
            let size = old.flatMap { $0.display == display ? $0.observedSize : nil } ?? (display.width, display.height)
            generation &+= 1
            let bytesPerRow = Self.alignedBytesPerRow(width: size.0)
            let output = CurtainOutput(
                id: display.id.rawValue, displayUUID: display.displayUUID, width: size.0,
                height: size.1, bytesPerRow: bytesPerRow,
                shmName: CurtainNames.shmName(
                    bundleID: connection.bundleID, outputIndex: index, generation: generation))
            guard let buffer = CurtainOutputBuffer(output: output) else {
                logger.error("Không cấp được vùng nhớ Màn chắn cho \(display.id.rawValue, privacy: .public)")
                continue
            }
            next[display.id] = CurtainTap(display: display, buffer: buffer, connection: connection)
        }
        for (id, tap) in taps where next[id] !== tap {
            engine.setFrameTap(nil, for: id)
            tap.retire()
        }
        taps = next
        connection.send(.outputs(next.values.map(\.output)))
        for (id, tap) in next {
            engine.setFrameTap(tap, for: id)
        }
    }

    private func removeAllTaps() {
        for (id, tap) in taps {
            engine?.setFrameTap(nil, for: id)
            tap.retire()
        }
        taps.removeAll()
    }

    static func alignedBytesPerRow(width: Int) -> Int {
        (width * 4 + 255) / 256 * 256
    }

    // MARK: - Gói

    static var helperURL: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/TrinhChieuCurtain.app")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    nonisolated private static func launchHelper(at url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
    }
}

/// Bộ chụp của một đầu ra: nhịp chụp, chép texture vào ngăn rảnh, gửi `frame`. Luồng vẽ chỉ chạm khoá nhỏ `state`;
/// việc chép 33 MB (4K) chạy ở hàng đợi riêng của bộ chụp.
final class CurtainTap: OutputFrameTap, @unchecked Sendable {
    let display: CurtainClient.Display
    let output: CurtainOutput
    private let buffer: CurtainOutputBuffer
    private let connection: CurtainConnection
    private let copyQueue = DispatchQueue(label: "TrinhChieu.Curtain.Copy", qos: .utility)

    private struct State {
        var pacer = CurtainCapturePacer()
        var slotFree = true
        var retired = false
        var needsRebuild = false
        var observedSize: (Int, Int)?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    /// Chỉ `copyQueue` và hàng đợi ổ cắm chạm `buffer`, qua khoá này.
    private let bufferLock = OSAllocatedUnfairLock()

    init(display: CurtainClient.Display, buffer: CurtainOutputBuffer, connection: CurtainConnection) {
        self.display = display
        self.buffer = buffer
        output = buffer.output
        self.connection = connection
    }

    var needsRebuild: Bool { state.withLock { $0.needsRebuild } }
    /// Cỡ khung thật khi khác cỡ vùng nhớ.
    var observedSize: (Int, Int)? { state.withLock { $0.observedSize } }

    func shouldCapture(settled: Bool, busy: Bool, now: CFTimeInterval) -> Bool {
        state.withLock { state in
            guard !state.retired, !state.needsRebuild else { return false }
            return state.pacer.shouldCapture(settled: settled, busy: busy || !state.slotFree, now: now)
        }
    }

    func captured(_ texture: any MTLTexture, done: @escaping @Sendable () -> Void) {
        let box = UncheckedSendableBox(texture)
        copyQueue.async { [self] in
            defer { done() }
            let texture = box.value
            guard texture.width == output.width, texture.height == output.height else {
                // Màn đổi độ phân giải: xin cấp lại vùng nhớ đúng cỡ.
                let size = (texture.width, texture.height)
                state.withLock { state in
                    state.needsRebuild = true
                    state.observedSize = size
                }
                connection.reportSizeChange()
                return
            }
            let message: CurtainMessage? = bufferLock.withLock {
                guard let target = buffer.beginWrite() else { return nil }
                // Đọc qua hộp: khoá nhận closure `@Sendable`, `any MTLTexture` không Sendable.
                box.value.getBytes(
                    target.bytes, bytesPerRow: output.bytesPerRow,
                    from: MTLRegionMake2D(0, 0, output.width, output.height), mipmapLevel: 0)
                return buffer.finishWrite(slot: target.slot)
            }
            refreshSlotFree()
            if let message, !state.withLock({ $0.retired }) {
                connection.send(message)
            }
        }
    }

    /// Z25: gọi từ luồng chính; xếp vào `copyQueue` để không phải chờ khoá trong lúc đang chép một khung 4K.
    func markCopied(through sequence: UInt64) {
        copyQueue.async { [self] in
            bufferLock.withLock { buffer.markCopied(through: sequence) }
            refreshSlotFree()
        }
    }

    /// Bỏ: không chụp nữa, bỏ tên vùng nhớ (Màn chắn đã ánh xạ thì vẫn giữ được hình).
    func retire() {
        state.withLock { $0.retired = true }
        buffer.unlink()
    }

    private func refreshSlotFree() {
        let free = bufferLock.withLock { buffer.beginWrite() != nil }
        state.withLock { $0.slotFree = free }
    }
}
