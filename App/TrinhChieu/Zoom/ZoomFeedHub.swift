import CoreModel
import Foundation
import IOSurface
import Metal
import QuartzCore
import RenderEngine
import os

/// Khung hình Zoom nhận từ các Cầu nối (TZ.7 PR 2), đưa vào ``InputFrameHub`` như các Nguồn vào `zoom-speaker`,
/// `zoom-share`, `zoom-slot-N`.
///
/// Cầu nối đổi màu vào bể 3 IOSurface mỗi luồng và chỉ gửi số thứ tự khung (bể gửi một lần, gửi lại khi đổi cỡ). Hub
/// bọc mỗi IOSurface thành một texture Metal một lần, giữ khung mới nhất mỗi luồng sau khoá. Luồng nào hiện ở Nguồn vào
/// nào do ``assign(_:to:)`` quyết (người trực gán khe, người đang nói đổi).
///
/// Mất hình (cầu nối sập, người dự tắt camera, huỷ đăng ký) thì giữ khung cuối đúng ``ZoomStreamWatch/holdLastFrame``
/// rồi trả `nil` (lớp dưới lộ ra; TZ.10 vẽ thẻ tên).
final class ZoomFeedHub: @unchecked Sendable {
    /// IOSurface và texture Metal không khai Sendable; chỉ đọc ghi dưới khoá.
    private struct Stream: @unchecked Sendable {
        var surfaces: [IOSurface] = []
        var textures: [any MTLTexture] = []
        var latest: Int?
        var timestamp: CFTimeInterval = 0
        /// Cầu nối đã thôi luồng này (``forget(_:)``): chỉ còn khung cuối, hết 5 giây thì bỏ hẳn (Z6).
        var forgotten = false
    }

    private struct State: Sendable {
        var streams: [ZoomStreamKey: Stream] = [:]
        var assignments: [InputSourceID: ZoomStreamKey] = [:]
        var lastPrune: CFTimeInterval = 0

        /// Bỏ luồng đã thôi mà khung cuối quá hạn giữ: trước đây chúng nằm lại tới hết phiên, mỗi người từng nhận hình
        /// giữ 3,7 đến 8 MB bể IOSurface, bộ nhớ tăng dần trong cuộc họp dài và không trả sau khi Rời phòng (Z6).
        mutating func prune(at time: CFTimeInterval, hold: CFTimeInterval) {
            lastPrune = time
            streams = streams.filter { _, stream in !stream.forgotten || time - stream.timestamp <= hold }
        }
    }

    /// Khoảng tối thiểu giữa hai lần dọn luồng đã thôi.
    static let pruneInterval: CFTimeInterval = 1

    private let device: (any MTLDevice)?
    private let now: @Sendable () -> CFTimeInterval
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let logger = Logger(.zoom, "ZoomFeed")
    /// Nguồn vào của từng luồng Zoom, đăng ký vào ``InputFrameHub``.
    private(set) lazy var sources: [ZoomFeedSource] = ZoomFeed.all.filter { $0 != .stage }.compactMap { feed in
        feed.inputID.map { ZoomFeedSource(id: $0, hub: self) }
    }

    init(
        device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(),
        now: @escaping @Sendable () -> CFTimeInterval = CACurrentMediaTime
    ) {
        self.device = device
        self.now = now
    }

    func register(in hub: InputFrameHub) {
        for source in sources {
            hub.register(source)
        }
    }

    /// Luồng `key` hiện ở Nguồn vào `feed`; `nil` gỡ.
    func assign(_ feed: InputSourceID, to key: ZoomStreamKey?) {
        state.withLock { $0.assignments[feed] = key }
    }

    func assignment(of feed: InputSourceID) -> ZoomStreamKey? {
        state.withLock { $0.assignments[feed] }
    }

    /// Khung mới từ Cầu nối `bridge`. Chạy trên hàng đợi XPC. Tin sai (mã luồng lạ, chỉ số ngoài bể, bể rỗng) bỏ qua.
    func receive(bridge: ZoomBridgeRole, key: String, index: Int, surfaces: [IOSurface]?) {
        guard let target = Self.target(fromKey: key) else { return }
        let streamKey = ZoomStreamKey(bridge: bridge, target: target)
        // Bọc texture ngoài khoá (tạo texture tốn hơn đọc ghi bảng).
        let fresh: Stream?
        if let surfaces {
            let textures = surfaces.compactMap(makeTexture)
            guard !surfaces.isEmpty, textures.count == surfaces.count else {
                logger.error("Cầu nối Zoom gửi bể khung không dùng được (\(surfaces.count) mặt)")
                state.withLock { _ = $0.streams.removeValue(forKey: streamKey) }
                return
            }
            fresh = Stream(surfaces: surfaces, textures: textures)
        } else {
            fresh = nil
        }
        let time = now()
        state.withLock { state in
            if time - state.lastPrune >= Self.pruneInterval {
                state.prune(at: time, hold: ZoomStreamWatch.holdLastFrame.seconds)
            }
            var stream = state.streams[streamKey] ?? Stream()
            if let fresh {
                stream = fresh
            }
            guard stream.textures.indices.contains(index) else { return }
            stream.latest = index
            stream.timestamp = time
            state.streams[streamKey] = stream
        }
    }

    /// Cầu nối huỷ luồng hoặc thôi cần: không tới khung mới nữa; khung cuối vẫn giữ theo luật 5 giây.
    func forget(_ key: ZoomStreamKey) {
        let time = now()
        state.withLock { state in
            defer { state.prune(at: time, hold: ZoomStreamWatch.holdLastFrame.seconds) }
            guard var stream = state.streams[key] else { return }
            if time - stream.timestamp > ZoomStreamWatch.holdLastFrame.seconds {
                state.streams[key] = nil
            } else {
                stream.surfaces = stream.latest.map { [stream.surfaces[$0]] } ?? []
                stream.textures = stream.latest.map { [stream.textures[$0]] } ?? []
                stream.latest = stream.latest == nil ? nil : 0
                stream.forgotten = true
                state.streams[key] = stream
            }
        }
    }

    /// Dọn luồng đã thôi mà quá hạn giữ khung cuối (gọi định kỳ, ví dụ khi Rời phòng xong hay khi không còn khung tới).
    func pruneExpired() {
        let time = now()
        state.withLock { $0.prune(at: time, hold: ZoomStreamWatch.holdLastFrame.seconds) }
    }

    /// Số luồng đang giữ (cho test và đo bộ nhớ).
    var streamCount: Int {
        state.withLock { $0.streams.count }
    }

    /// Khung mới nhất của Nguồn vào `feed`; quá 5 giây không có khung mới thì `nil`.
    func latestFrame(for feed: InputSourceID) -> InputFrame? {
        let time = now()
        return state.withLock { state -> InputFrame? in
            guard let key = state.assignments[feed], let stream = state.streams[key], let index = stream.latest else {
                return nil
            }
            guard time - stream.timestamp <= ZoomStreamWatch.holdLastFrame.seconds else { return nil }
            return InputFrame(
                texture: stream.textures[index], timestamp: stream.timestamp, retain: stream.surfaces[index])
        }
    }

    /// Khung mới nhất của `target` ở bất kỳ Cầu nối nào (Sân khấu Zoom vẽ theo người, không theo Nguồn vào): lấy luồng
    /// có khung mới nhất; quá 5 giây không có khung mới thì `nil` (Sân khấu vẽ thẻ tên).
    func latestFrame(forTarget target: ZoomStreamTarget) -> InputFrame? {
        let time = now()
        return state.withLock { state -> InputFrame? in
            var best: Stream?
            for (key, stream) in state.streams where key.target == target && stream.latest != nil {
                if best.map({ stream.timestamp > $0.timestamp }) ?? true {
                    best = stream
                }
            }
            guard let stream = best, let index = stream.latest,
                time - stream.timestamp <= ZoomStreamWatch.holdLastFrame.seconds
            else { return nil }
            return InputFrame(
                texture: stream.textures[index], timestamp: stream.timestamp, retain: stream.surfaces[index])
        }
    }

    /// Thứ tự khung cuối của luồng (cho test và đo).
    func latestIndex(of key: ZoomStreamKey) -> Int? {
        state.withLock { $0.streams[key]?.latest }
    }

    static func target(fromKey key: String) -> ZoomStreamTarget? {
        let parts = key.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let id = UInt32(parts[1]) else { return nil }
        switch parts[0] {
        case "p": return .participant(id)
        case "s": return .share(id)
        default: return nil
        }
    }

    static func key(for target: ZoomStreamTarget) -> String {
        switch target {
        case .participant(let id): return "p:\(id)"
        case .share(let id): return "s:\(id)"
        }
    }

    private func makeTexture(_ surface: IOSurface) -> (any MTLTexture)? {
        let width = surface.width
        let height = surface.height
        guard let device, width > 0, height > 0, width <= 8192, height <= 8192,
            surface.pixelFormat == OSType(0x4247_5241)  // 'BGRA'
        else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0)
    }
}

/// Một Nguồn vào `zoom-*` trong ``InputFrameHub``.
final class ZoomFeedSource: InputFrameSource, @unchecked Sendable {
    let id: InputSourceID
    private weak var hub: ZoomFeedHub?

    init(id: InputSourceID, hub: ZoomFeedHub) {
        self.id = id
        self.hub = hub
    }

    func latestFrame() -> InputFrame? {
        hub?.latestFrame(for: id)
    }
}

extension Duration {
    fileprivate var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
