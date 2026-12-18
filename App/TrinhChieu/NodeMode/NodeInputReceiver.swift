import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Metal
import NodeSync
import QuartzCore
import RenderEngine
import VideoToolbox
import os

/// Nhận Nguồn vào máy chủ chuyển tiếp (TM.9, máy con): ô Zoom, Sân khấu Zoom, camera, chụp cửa sổ. Mỗi nguồn vừa có
/// trong cảnh đang chiếu vừa có trong sự kiện `inputs` một luồng `GET /node/input/<id>` (``NodeInputLink``), giải nén
/// H.264 phần cứng thành texture Metal, đăng ký vào `InputFrameHub` của lõi dựng hình máy con bằng một
/// ``NodeInputFrameSource`` mang **đúng mã nguồn** của máy chủ: lõi dựng hình vẽ như nguồn tại chỗ (cắt, vùng nguồn,
/// bo góc, Sân khấu y như máy chủ). Chưa có khung thì mục bị bỏ qua (lớp dưới lộ ra, không tô đen); đứt luồng thì giữ
/// khung cuối, nối lại theo `NodeReconnectPolicy`. Mở, đóng theo ``NodeInputSubscriptions`` (lõi: đóng trễ 5 giây).
@MainActor final class NodeInputReceiver {
    let hub = InputFrameHub()
    /// Tập nguồn đang có hình đổi (cho `NodeClientEvent.inputsReceiving`).
    var onReceivingChange: ((Set<InputSourceID>) -> Void)?

    private var subscriptions = NodeInputSubscriptions()
    private var inputs = NodeInputs.none
    private var wanted: Set<InputSourceID> = []
    private var links: [InputSourceID: NodeInputLink] = [:]
    private var sources: [InputSourceID: NodeInputFrameSource] = [:]
    private var endpoint: NodeMasterEndpoint?
    private var token: String?
    private var receiving: Set<InputSourceID> = []
    private let http = NodeHTTP()
    private let device = MTLCreateSystemDefaultDevice()
    private let logger = Logger(.node, "InputReceiver")

    /// Máy chủ và mã thiết bị hiện tại. Đổi (máy chủ khác, mất mã) thì đóng hết luồng.
    func setMaster(_ next: NodeMasterEndpoint?, token nextToken: String?) {
        guard next != endpoint || nextToken != token else { return }
        endpoint = next
        token = nextToken
        closeAll()
        refresh()
    }

    /// Sự kiện `inputs` mới (rỗng khi bị thu hồi, máy chủ mở lại).
    func setInputs(_ next: NodeInputs) {
        inputs = next
        for item in next.items {
            hub.setAdjust(item.adjust, for: item.id)
        }
        refresh()
    }

    /// Nguồn các cảnh đang chiếu dùng (`NodeSceneGate.sceneInputs`).
    func setWanted(_ next: Set<InputSourceID>) {
        guard next != wanted else {
            return
        }
        wanted = next
        refresh()
    }

    /// Nhịp 1 giây: đóng trễ, cập nhật tập nguồn đang có hình.
    func tick() {
        refresh()
    }

    /// Đóng mọi luồng (rời máy chủ, thoát). Khung cuối bị gỡ khỏi lõi dựng hình.
    func closeAll() {
        for id in subscriptions.closeAll() {
            close(id)
        }
        noteReceiving()
    }

    func shutdown() {
        closeAll()
        http.invalidate()
    }

    private func refresh() {
        let available = endpoint != nil && token != nil ? inputs.ids : []
        let changes = subscriptions.update(wanted: wanted, available: available, now: NodeSession.now.uptime)
        for id in changes.close {
            close(id)
        }
        for id in changes.open {
            open(id)
        }
        noteReceiving()
    }

    private func open(_ id: InputSourceID) {
        guard let endpoint, let token, let device, links[id] == nil else { return }
        let source = sources[id] ?? NodeInputFrameSource(id: id)
        sources[id] = source
        guard let decoder = NodeInputDecoder(device: device, source: source) else {
            logger.warning("Không tạo được bộ giải nén cho nguồn \(id.rawValue, privacy: .public)")
            return
        }
        hub.register(source)
        let link = NodeInputLink(
            id: id, endpoint: endpoint, token: token, http: http, decoder: decoder, logger: logger)
        links[id] = link
        link.start()
        logger.info("Mở luồng nguồn \(id.rawValue, privacy: .public)")
    }

    private func close(_ id: InputSourceID) {
        links.removeValue(forKey: id)?.stop()
        // Cảnh không còn dùng nguồn (hay máy chủ thôi chuyển tiếp): gỡ khung cuối để lần sau không lộ hình cũ.
        hub.remove(id)
        sources[id] = nil
        logger.info("Đóng luồng nguồn \(id.rawValue, privacy: .public)")
    }

    private func noteReceiving() {
        let now = NodeSession.now.uptime
        let current = Set(sources.filter { $0.value.hasRecentFrame(now: now) }.keys)
        guard current != receiving else { return }
        receiving = current
        onReceivingChange?(current)
    }
}

/// Nguồn khung của một Nguồn vào chuyển tiếp trong `InputFrameHub` của máy con. Khung mới nhất giữ dưới khoá; lõi dựng
/// hình chỉ đọc (không chặn).
final class NodeInputFrameSource: InputFrameSource, @unchecked Sendable {
    let id: InputSourceID
    private let lock = NSLock()
    private var frame: InputFrame?
    private var lastFrameAt: TimeInterval?

    init(id: InputSourceID) {
        self.id = id
    }

    func latestFrame() -> InputFrame? {
        lock.withLock { frame }
    }

    func store(_ next: InputFrame, uptime: TimeInterval) {
        lock.withLock {
            frame = next
            lastFrameAt = uptime
        }
    }

    /// Có khung trong ``NodeInputStreamHealth/silenceLimit`` giây vừa qua.
    func hasRecentFrame(now: TimeInterval) -> Bool {
        lock.withLock { lastFrameAt.map { now - $0 <= NodeInputStreamHealth.silenceLimit } ?? false }
    }
}

/// Giải nén H.264 phần cứng một nguồn (TM.9). Chỉ dùng từ tác vụ của một ``NodeInputLink`` (tuần tự); giải nén đồng bộ
/// (gọi lại xong trước khi `decode` trả) nên không có trạng thái chia sẻ với luồng khác ngoài ``NodeInputFrameSource``.
final class NodeInputDecoder: @unchecked Sendable {
    private let source: NodeInputFrameSource
    private let cache: CVMetalTextureCache
    private var config: NodeInputConfig?
    private var format: CMVideoFormatDescription?
    private var session: VTDecompressionSession?
    /// Chờ khung khoá (mới mở, vừa đổi cấu hình, vừa lỗi): khung thường bị bỏ.
    private var waitingForKeyFrame = true

    init?(device: any MTLDevice, source: NodeInputFrameSource) {
        var created: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &created) == kCVReturnSuccess,
            let created
        else {
            return nil
        }
        cache = created
        self.source = source
    }

    deinit {
        reset()
    }

    /// Một bản ghi. `false` khi giải nén lỗi (bên gọi đếm bằng `NodeInputStreamHealth`).
    func handle(_ record: NodeInputRecord) -> Bool {
        switch record.type {
        case .config:
            guard let next = NodeInputConfig(payload: record.payload) else { return false }
            guard next != config || session == nil else { return true }
            reset()
            config = next
            return makeSession(next)
        case .frame:
            if waitingForKeyFrame {
                guard record.isKeyFrame else { return true }
            }
            guard session != nil, decode(record) else {
                waitingForKeyFrame = true
                return false
            }
            waitingForKeyFrame = false
            return true
        case .heartbeat, nil:
            return true
        }
    }

    /// Luồng nối lại: chờ cấu hình, khung khoá mới (khung cuối vẫn giữ ở nguồn).
    func reset() {
        if let session {
            VTDecompressionSessionInvalidate(session)
        }
        session = nil
        format = nil
        config = nil
        waitingForKeyFrame = true
    }

    private func makeSession(_ config: NodeInputConfig) -> Bool {
        let sets = config.parameterSets
        let buffers = sets.map { set -> UnsafeMutablePointer<UInt8> in
            let pointer = UnsafeMutablePointer<UInt8>.allocate(capacity: set.count)
            set.copyBytes(to: pointer, count: set.count)
            return pointer
        }
        defer {
            for buffer in buffers {
                buffer.deallocate()
            }
        }
        let pointers = buffers.map { UnsafePointer($0) }
        let sizes = sets.map(\.count)
        var created: CMFormatDescription?
        let status = pointers.withUnsafeBufferPointer { pointerBuffer -> OSStatus in
            sizes.withUnsafeBufferPointer { sizeBuffer -> OSStatus in
                guard let pointerBase = pointerBuffer.baseAddress, let sizeBase = sizeBuffer.baseAddress else {
                    return -1
                }
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault, parameterSetCount: sets.count, parameterSetPointers: pointerBase,
                    parameterSetSizes: sizeBase, nalUnitHeaderLength: 4, formatDescriptionOut: &created)
            }
        }
        guard status == noErr, let created else { return false }
        let specification: [String: Any] = [
            kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder as String: true
        ]
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        var decompression: VTDecompressionSession?
        let made = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault, formatDescription: created,
            decoderSpecification: specification as CFDictionary, imageBufferAttributes: attributes as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &decompression)
        guard made == noErr, let decompression else { return false }
        format = created
        session = decompression
        return true
    }

    private func decode(_ record: NodeInputRecord) -> Bool {
        guard let session, let format, !record.payload.isEmpty else { return false }
        let length = record.payload.count
        var block: CMBlockBuffer?
        guard
            CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: length,
                blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: length,
                flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
            let block
        else {
            return false
        }
        let copied = record.payload.withUnsafeBytes { bytes -> OSStatus in
            guard let base = bytes.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: base, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
        }
        guard copied == noErr else { return false }
        var timing = CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: CMTime(value: CMTimeValue(record.pts), timescale: 1000),
            decodeTimeStamp: .invalid)
        var sampleSize = length
        var sample: CMSampleBuffer?
        guard
            CMSampleBufferCreateReady(
                allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1,
                sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
                sampleSizeArray: &sampleSize, sampleBufferOut: &sample) == noErr,
            let sample
        else {
            return false
        }
        let decoded = DecodeFlag()
        // Không cờ giải nén bất đồng bộ: gọi lại xong trước khi hàm trả.
        let status = VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: sample, flags: [], infoFlagsOut: nil
        ) { [self] status, _, imageBuffer, _, _ in
            guard status == noErr, let imageBuffer else { return }
            decoded.set(store(imageBuffer))
        }
        return status == noErr && decoded.value
    }

    /// Kết quả của gọi lại giải nén (closure có thể là `@Sendable` nên không ghi thẳng vào biến cục bộ).
    private final class DecodeFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = false

        var value: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }

        func set(_ newValue: Bool) {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }

    private func store(_ pixelBuffer: CVPixelBuffer) -> Bool {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var wrapped: CVMetalTexture?
        guard
            CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &wrapped)
                == kCVReturnSuccess,
            let wrapped, let texture = CVMetalTextureGetTexture(wrapped)
        else {
            return false
        }
        source.store(
            InputFrame(texture: texture, timestamp: CACurrentMediaTime(), retain: wrapped),
            uptime: NodeSession.now.uptime)
        return true
    }
}

/// Một luồng `GET /node/input/<id>` (TM.9): tác vụ nền đọc khúc byte, tách bản ghi (``NodeInputRecordParser``, lõi),
/// giải nén. Im quá 10 giây (thời hạn của yêu cầu), luồng hỏng (bản ghi sai, giải nén lỗi 3 khung liền), đứt mạng:
/// đóng rồi nối lại theo `NodeReconnectPolicy`. `404` (máy chủ thôi chuyển tiếp): chờ sự kiện `inputs` mới, thử lại
/// chậm. `503`: chờ `Retry-After`. Không chạm luồng chính.
final class NodeInputLink: @unchecked Sendable {
    /// Trần byte đã nhận chưa xử lý (một khung khoá 720p dưới 1 MB).
    static let maxPending = 8 * 1024 * 1024
    /// `404` thì thử lại sau chừng này giây (sự kiện `inputs` thường đóng luồng trước).
    static let notRelayedRetry: TimeInterval = 5

    let id: InputSourceID
    private let endpoint: NodeMasterEndpoint
    private let token: String
    private let http: NodeHTTP
    private let decoder: NodeInputDecoder
    private let logger: Logger
    private let lock = NSLock()
    private var task: Task<Void, Never>?

    init(
        id: InputSourceID, endpoint: NodeMasterEndpoint, token: String, http: NodeHTTP, decoder: NodeInputDecoder,
        logger: Logger
    ) {
        self.id = id
        self.endpoint = endpoint
        self.token = token
        self.http = http
        self.decoder = decoder
        self.logger = logger
    }

    func start() {
        let running = Task.detached(priority: .userInitiated) { [self] in await run() }
        lock.withLock { task = running }
    }

    func stop() {
        let running = lock.withLock { task }
        running?.cancel()
    }

    private func run() async {
        var policy = NodeReconnectPolicy()
        while !Task.isCancelled {
            let wait = await session(&policy)
            guard !Task.isCancelled else { return }
            decoder.reset()
            try? await Task.sleep(nanoseconds: UInt64(max(min(wait, 120), 0.1) * 1_000_000_000))
        }
    }

    /// Một lượt nối. Trả số giây chờ trước lượt sau.
    private func session(_ policy: inout NodeReconnectPolicy) async -> TimeInterval {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let encoded = id.rawValue.addingPercentEncoding(withAllowedCharacters: allowed),
            let request = NodeHTTP.urlRequest(
                endpoint: endpoint, method: "GET", path: "/node/input/" + encoded,
                headers: ["Authorization": "Bearer " + token], body: "",
                timeout: NodeInputStreamHealth.silenceLimit)
        else {
            return NodeReconnectPolicy.steadyDelay
        }
        let exchange = http.open(request, maxPending: Self.maxPending)
        guard let response = await exchange.head() else {
            exchange.cancel()
            return policy.nextDelay()
        }
        switch response.statusCode {
        case 200:
            break
        case 404:
            exchange.cancel()
            return Self.notRelayedRetry
        case 503:
            exchange.cancel()
            let header = NodeHTTP.headers(of: response)["retry-after"].flatMap { TimeInterval($0) }
            return header ?? TimeInterval(NodeInputFanout.busyRetryAfter)
        default:
            exchange.cancel()
            return policy.nextDelay()
        }
        policy.reset()
        var parser = NodeInputRecordParser()
        var health = NodeInputStreamHealth(now: NodeSession.now.uptime)
        do {
            for try await chunk in exchange.body {
                exchange.consumed(chunk.count)
                let records = parser.feed(chunk)
                if parser.isBroken {
                    logger.warning("Luồng nguồn \(self.id.rawValue, privacy: .public) hỏng (bản ghi sai); nối lại")
                    break
                }
                var broken = false
                for record in records {
                    health.heard(now: NodeSession.now.uptime)
                    if health.decoded(ok: decoder.handle(record)) {
                        broken = true
                        break
                    }
                }
                if broken {
                    logger.warning("Giải nén nguồn \(self.id.rawValue, privacy: .public) lỗi 3 khung liền; nối lại")
                    break
                }
            }
        } catch {
            // Đứt mạng, hết thời hạn im lặng, quá trần byte: nối lại.
        }
        exchange.cancel()
        return policy.nextDelay()
    }
}
