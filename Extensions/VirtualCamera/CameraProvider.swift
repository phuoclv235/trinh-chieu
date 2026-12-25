import CoreMedia
import CoreMediaIO
import CoreVideo
import Foundation
import IOKit.audio
import VideoToolbox
import os

private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu.Camera", category: "Camera")

/// Nhà cung cấp camera ảo: một thiết bị "Hệ thống: Camera ảo".
final class CameraProviderSource: NSObject, CMIOExtensionProviderSource, @unchecked Sendable {
    private(set) var provider: CMIOExtensionProvider!
    private var deviceSource: CameraDeviceSource?

    init(clientQueue: DispatchQueue?) {
        super.init()
        provider = CMIOExtensionProvider(source: self, clientQueue: clientQueue)
        let device = CameraDeviceSource()
        deviceSource = device
        do {
            try provider.addDevice(device.device)
        } catch {
            // Không thêm được thiết bị: camera không hiện trong phần mềm họp, tiện ích không sập.
            logger.error("Không thêm được thiết bị camera ảo: \(String(describing: error), privacy: .public)")
        }
    }

    func connect(to client: CMIOExtensionClient) throws {}

    func disconnect(from client: CMIOExtensionClient) {}

    var availableProperties: Set<CMIOExtensionProperty> {
        [.providerManufacturer]
    }

    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
        -> CMIOExtensionProviderProperties
    {
        let result = CMIOExtensionProviderProperties(dictionary: [:])
        if properties.contains(.providerManufacturer) {
            result.manufacturer = VirtualCameraIdentity.manufacturer
        }
        return result
    }

    func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {}
}

/// Thiết bị camera ảo: một luồng phát (phần mềm họp đọc) và một luồng nhận (ứng dụng chủ đẩy khung vào).
///
/// Mọi trạng thái chỉ đọc ghi trên `queue`. Luồng phát chạy theo nhịp hẹn giờ riêng 30 lần mỗi giây: có khung tươi
/// của ứng dụng thì phát khung đó, không thì phát khung chờ. Vì vậy phần mềm họp luôn nhận đủ khung đều đặn, kể cả khi
/// ứng dụng tắt hay treo.
final class CameraDeviceSource: NSObject, CMIOExtensionDeviceSource, @unchecked Sendable {
    private(set) var device: CMIOExtensionDevice!
    private var source: CameraStreamSource!
    private var sink: CameraStreamSource!

    private let queue = DispatchQueue(label: "app.trinhchieu.camera.device", qos: .userInteractive)
    private var timer: (any DispatchSourceTimer)?
    private var sourceRunning = false
    private var sinkRunning = false
    private var sinkClient: CMIOExtensionClient?
    private var latest: CVPixelBuffer?
    private var feed = VirtualCameraFeed()
    private var placeholders: [Int32: CVPixelBuffer] = [:]
    /// Pool đệm thu nhỏ theo chiều cao: mỗi khung một đệm mới, không ghi đè đệm phần mềm họp còn đang đọc.
    private var scaledPools: [Int32: CVPixelBufferPool] = [:]
    private var transfer: VTPixelTransferSession?
    private var formatDescriptions: [CMVideoFormatDescription] = []
    private var sequence: UInt64 = 0
    private static let clientsProperty = CMIOExtensionProperty(rawValue: VirtualCameraIdentity.clientsPropertyName)

    override init() {
        super.init()
        formatDescriptions = VirtualCameraIdentity.sizes.compactMap { size in
            var description: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreate(
                allocator: kCFAllocatorDefault, codecType: kCVPixelFormatType_32BGRA, width: size.width,
                height: size.height, extensions: nil, formatDescriptionOut: &description)
            return description
        }
        let frameDuration = CMTime(value: 1, timescale: VirtualCameraIdentity.frameRate)
        let formats = formatDescriptions.map {
            CMIOExtensionStreamFormat(
                formatDescription: $0, maxFrameDuration: frameDuration, minFrameDuration: frameDuration,
                validFrameDurations: nil)
        }
        device = CMIOExtensionDevice(
            localizedName: VirtualCameraIdentity.deviceName, deviceID: VirtualCameraIdentity.deviceID,
            legacyDeviceID: VirtualCameraIdentity.deviceID.uuidString, source: self)
        source = CameraStreamSource(
            name: VirtualCameraIdentity.deviceName, streamID: VirtualCameraIdentity.sourceStreamID,
            direction: .source, formats: formats, device: self)
        sink = CameraStreamSource(
            name: VirtualCameraIdentity.deviceName + " (nhận)", streamID: VirtualCameraIdentity.sinkStreamID,
            direction: .sink, formats: formats, device: self)
        do {
            try device.addStream(source.stream)
            try device.addStream(sink.stream)
        } catch {
            logger.error("Không thêm được luồng: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - CMIOExtensionDeviceSource

    var availableProperties: Set<CMIOExtensionProperty> {
        [.deviceTransportType, .deviceModel, Self.clientsProperty]
    }

    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
        -> CMIOExtensionDeviceProperties
    {
        let result = CMIOExtensionDeviceProperties(dictionary: [:])
        if properties.contains(.deviceTransportType) {
            result.transportType = kIOAudioDeviceTransportTypeVirtual
        }
        if properties.contains(.deviceModel) {
            result.model = VirtualCameraIdentity.deviceName
        }
        if properties.contains(Self.clientsProperty) {
            let clients = queue.sync { sourceRunning ? 1 : 0 }
            result.setPropertyState(
                CMIOExtensionPropertyState(value: String(clients) as NSString), forProperty: Self.clientsProperty)
        }
        return result
    }

    func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {}

    // MARK: - Luồng

    func authorizeSink(_ client: CMIOExtensionClient) {
        queue.sync { sinkClient = client }
    }

    func streamStarted(_ direction: CMIOExtensionStream.Direction) {
        queue.async { [self] in
            if direction == .sink {
                sinkRunning = true
                feed = VirtualCameraFeed()
            } else {
                sourceRunning = true
            }
            updateTimer()
            logger.info("Bắt đầu luồng \(direction == .sink ? "nhận" : "phát", privacy: .public)")
        }
    }

    func streamStopped(_ direction: CMIOExtensionStream.Direction) {
        queue.async { [self] in
            if direction == .sink {
                sinkRunning = false
                sinkClient = nil
                latest = nil
                feed = VirtualCameraFeed()
            } else {
                sourceRunning = false
            }
            updateTimer()
            logger.info("Dừng luồng \(direction == .sink ? "nhận" : "phát", privacy: .public)")
        }
    }

    /// Chạy nhịp khi có luồng nào đang chạy; không ai dùng thì dừng hẳn.
    private func updateTimer() {
        let needed = sourceRunning || sinkRunning
        if needed, timer == nil {
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            timer.schedule(
                deadline: .now(), repeating: 1.0 / Double(VirtualCameraIdentity.frameRate),
                leeway: .milliseconds(2))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        } else if !needed, let timer {
            timer.cancel()
            self.timer = nil
        }
    }

    private func tick() {
        if sinkRunning {
            consumeFromApp()
        }
        guard sourceRunning else { return }
        let now = Self.hostNanoseconds()
        let index = min(max(source.activeFormatIndex, 0), VirtualCameraIdentity.sizes.count - 1)
        let size = VirtualCameraIdentity.sizes[index]
        let frame: CVPixelBuffer?
        switch feed.choice(at: now) {
        case .latest:
            frame = latest.flatMap { fit($0, to: size) } ?? placeholder(for: size)
        case .placeholder:
            frame = placeholder(for: size)
        }
        guard let frame, let sample = Self.sampleBuffer(frame, hostNanoseconds: now) else { return }
        source.stream.send(sample, discontinuity: [], hostTimeInNanoseconds: now)
    }

    /// Lấy khung ứng dụng vừa đẩy vào luồng nhận (nếu có). Không chặn: hàng đợi rỗng thì lần nhịp sau lấy lại.
    private func consumeFromApp() {
        guard let client = sinkClient else { return }
        sink.stream.consumeSampleBuffer(from: client) { [weak self] buffer, sequence, _, _, error in
            guard let self, error == nil, let buffer, let image = CMSampleBufferGetImageBuffer(buffer) else {
                return
            }
            let box = PixelBox(image)
            self.queue.async {
                let now = Self.hostNanoseconds()
                self.latest = box.buffer
                self.feed.received(at: now)
                self.sink.stream.notifyScheduledOutputChanged(
                    CMIOExtensionScheduledOutput(sequenceNumber: sequence, hostTimeInNanoseconds: now))
            }
        }
    }

    /// Khung đúng cỡ luồng phát. Cỡ khác (ví dụ ứng dụng gửi 1080, phần mềm họp chọn 720) thì thu nhỏ bằng GPU.
    /// Z23: khung app chưa đổi thì dùng lại bản đã thu nhỏ, không thu nhỏ lại cùng một khung mỗi nhịp.
    private var lastFit: (source: CVPixelBuffer, height: Int32, scaled: CVPixelBuffer)?

    private func fit(_ buffer: CVPixelBuffer, to size: (width: Int32, height: Int32)) -> CVPixelBuffer? {
        if CVPixelBufferGetWidth(buffer) == Int(size.width), CVPixelBufferGetHeight(buffer) == Int(size.height) {
            return buffer
        }
        if let lastFit, lastFit.source === buffer, lastFit.height == size.height {
            return lastFit.scaled
        }
        if transfer == nil {
            var session: VTPixelTransferSession?
            VTPixelTransferSessionCreate(allocator: kCFAllocatorDefault, pixelTransferSessionOut: &session)
            transfer = session
        }
        if scaledPools[size.height] == nil {
            scaledPools[size.height] = Self.makePool(width: size.width, height: size.height)
        }
        var scaled: CVPixelBuffer?
        guard let transfer, let pool = scaledPools[size.height],
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &scaled) == kCVReturnSuccess,
            let scaled, VTPixelTransferSessionTransferImage(transfer, from: buffer, to: scaled) == noErr
        else { return nil }
        lastFit = (buffer, size.height, scaled)
        return scaled
    }

    private func placeholder(for size: (width: Int32, height: Int32)) -> CVPixelBuffer? {
        if let cached = placeholders[size.height] {
            return cached
        }
        let buffer = PlaceholderFrame.make(width: size.width, height: size.height)
        placeholders[size.height] = buffer
        return buffer
    }

    // MARK: - Tiện ích

    static func hostNanoseconds() -> UInt64 {
        let time = CMClockGetTime(CMClockGetHostTimeClock())
        let seconds = CMTimeGetSeconds(time)
        return seconds.isFinite && seconds > 0 ? UInt64(seconds * 1_000_000_000) : 0
    }

    static func makePool(width: Int32, height: Int32) -> CVPixelBufferPool? {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(width),
            kCVPixelBufferHeightKey as String: Int(height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(
            kCFAllocatorDefault, [kCVPixelBufferPoolMinimumBufferCountKey as String: 3] as CFDictionary,
            attributes as CFDictionary, &pool)
        return pool
    }

    static func makeBuffer(width: Int32, height: Int32) -> CVPixelBuffer? {
        let attributes: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault, Int(width), Int(height), kCVPixelFormatType_32BGRA, attributes as CFDictionary,
            &buffer)
        return buffer
    }

    static func sampleBuffer(_ buffer: CVPixelBuffer, hostNanoseconds: UInt64) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        guard
            CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format) == noErr,
            let format
        else { return nil }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: VirtualCameraIdentity.frameRate),
            presentationTimeStamp: CMTime(value: CMTimeValue(hostNanoseconds), timescale: 1_000_000_000),
            decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard
            CMSampleBufferCreateReadyWithImageBuffer(
                allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: format,
                sampleTiming: &timing, sampleBufferOut: &sample) == noErr
        else { return nil }
        return sample
    }
}

/// Chuyển đệm hình sang hàng đợi của thiết bị. Đệm chỉ được đọc, không ghi, sau khi chuyển.
private struct PixelBox: @unchecked Sendable {
    let buffer: CVPixelBuffer
    init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
}

/// Một luồng (phát hoặc nhận) của camera ảo.
final class CameraStreamSource: NSObject, CMIOExtensionStreamSource, @unchecked Sendable {
    private(set) var stream: CMIOExtensionStream!
    let formats: [CMIOExtensionStreamFormat]
    let direction: CMIOExtensionStream.Direction
    private weak var device: CameraDeviceSource?
    private let lock = NSLock()
    private var formatIndex = 0

    init(
        name: String, streamID: UUID, direction: CMIOExtensionStream.Direction,
        formats: [CMIOExtensionStreamFormat], device: CameraDeviceSource
    ) {
        self.formats = formats
        self.direction = direction
        self.device = device
        super.init()
        stream = CMIOExtensionStream(
            localizedName: name, streamID: streamID, direction: direction, clockType: .hostTime, source: self)
    }

    var activeFormatIndex: Int {
        lock.withLock { formatIndex }
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        var properties: Set<CMIOExtensionProperty> = [.streamActiveFormatIndex, .streamFrameDuration]
        if direction == .sink {
            properties.formUnion([.streamSinkBufferQueueSize, .streamSinkBuffersRequiredForStartup])
        }
        return properties
    }

    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
        -> CMIOExtensionStreamProperties
    {
        let result = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) {
            result.activeFormatIndex = activeFormatIndex
        }
        if properties.contains(.streamFrameDuration) {
            result.frameDuration = CMTime(value: 1, timescale: VirtualCameraIdentity.frameRate)
        }
        if properties.contains(.streamSinkBufferQueueSize) {
            result.sinkBufferQueueSize = 2
        }
        if properties.contains(.streamSinkBuffersRequiredForStartup) {
            result.sinkBuffersRequiredForStartup = 1
        }
        return result
    }

    func setStreamProperties(_ streamProperties: CMIOExtensionStreamProperties) throws {
        if let index = streamProperties.activeFormatIndex, formats.indices.contains(index) {
            lock.withLock { formatIndex = index }
        }
    }

    /// Z22: chỉ chính Hệ thống (cùng mã ký với gói chứa camera) được đẩy hình vào luồng nhận; app khác trên máy bị từ
    /// chối. Luồng phát (phần mềm họp đọc hình) vẫn mở cho mọi app.
    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        if direction == .sink {
            guard Self.isHostApp(client) else { return false }
            device?.authorizeSink(client)
        }
        return true
    }

    /// Mã ký của app chứa: mã gói của phần mở rộng (`<app>.Camera`) bỏ phần cuối.
    static let hostSigningID: String? = {
        guard let id = Bundle.main.bundleIdentifier, let dot = id.lastIndex(of: ".") else { return nil }
        return String(id[..<dot])
    }()

    static func isHostApp(_ client: CMIOExtensionClient) -> Bool {
        guard let expected = hostSigningID, let signing = client.signingID else { return false }
        return signing == expected
    }

    func startStream() throws {
        device?.streamStarted(direction)
    }

    func stopStream() throws {
        device?.streamStopped(direction)
    }
}
