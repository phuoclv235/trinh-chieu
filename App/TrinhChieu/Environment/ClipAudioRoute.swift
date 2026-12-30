import CoreAudio
import CoreModel
import Foundation
import os

private let routeLog = Logger(.audio, "ClipAudioRoute")

/// Đưa tiếng clip, video nền, video trong trang và lớp Âm thanh ra một cặp kênh của thiết bị nhiều kênh (TK.1 PR 2,
/// đường A của `plans/giai-doan-3/TK.1-cap-kenh-tieng-clip.md`).
///
/// `AVPlayer` không có bảng kênh, nên Hệ thống dựng một **thiết bị gộp riêng tư** chỉ bọc thiết bị đã chọn và đặt "kênh
/// stereo ưa dùng" của nó là cặp đã chọn; bộ phát ra thiết bị gộp này. Bản thử trên Mac mini (2026-12-22): tiếng theo
/// đúng cặp, đổi cặp khi đang phát có tác dụng ngay. Thiết bị gộp riêng tư không hiện với ứng dụng khác và mất khi app
/// thoát.
///
/// Luật đã thử: muốn huỷ hay dựng lại thiết bị gộp thì chuyển bộ phát sang thiết bị thật **trước**; để thiết bị gộp mất
/// dưới chân bộ phát thì item hỏng (−12746). Cặp 1–2, "theo hệ thống" hay thiết bị chỉ 2 kênh thì không dựng gì, bộ phát
/// ra thẳng thiết bị như trước TK.1.
@MainActor final class ClipAudioRoute {
    /// Tiền tố UID của thiết bị gộp; danh sách thiết bị ở Cài đặt bỏ qua các UID này.
    nonisolated static let uidPrefix = "app.trinhchieu.clip-route."

    /// Gọi mỗi khi bộ phát phải đổi thiết bị: UID thật, UID thiết bị gộp, hoặc `nil` (theo hệ thống).
    var onDevice: ((String?) -> Void)?

    /// Thiết bị bộ phát đang dùng (sau lần gọi `onDevice` gần nhất).
    private(set) var playbackUID: String?
    /// Cặp thật sự đang phát (đã xét số kênh của thiết bị); `nil` khi phát ra 1–2 không qua thiết bị gộp.
    private(set) var activePair: ChannelPair?

    private var wantedDevice: String?
    private var wantedPair = ChannelPair(first: 0)
    private var aggregate: (id: AudioObjectID, uid: String, device: String)?
    /// Tăng mỗi lần đổi ý; kết quả dựng thiết bị gộp đến muộn của lần cũ bị huỷ ngay.
    private var generation = 0
    private var isLost = false

    /// Việc chờ tới khi bộ phát đã ở đúng chỗ (dựng xong thiết bị gộp, hoặc quá hạn).
    private var waiting: [() -> Void] = []

    /// Đặt thiết bị và cặp kênh mong muốn. Gọi lúc mở app, khi đổi ở Cài đặt, khi thiết bị có lại. `ready` chạy khi bộ
    /// phát đã ra đúng cặp (để mở tiếng sau khi cắm lại mà không lọt một nhịp ra kênh 1–2).
    func apply(device: String?, pair: ChannelPair?, ready: (() -> Void)? = nil) {
        wantedDevice = device
        wantedPair = pair ?? ChannelPair(first: 0)
        isLost = false
        if let ready { waiting.append(ready) }
        reconcile()
    }

    private func settle() {
        let done = waiting
        waiting = []
        for action in done { action() }
    }

    /// Thiết bị đã chọn vắng (rút Wing): rời thiết bị gộp trước rồi mới huỷ nó, bộ phát theo hệ thống (đang tắt tiếng
    /// nên không lọt tiếng ra loa máy, xem `AppEnvironment.audioDeviceLost`).
    func deviceLost() {
        isLost = true
        generation &+= 1
        route(nil)
        destroyAggregate()
        activePair = nil
    }

    /// Cặp sẽ phát với thiết bị `channelCount` kênh: cặp đã lưu nếu thiết bị đủ kênh, không thì 1–2.
    nonisolated static func effectivePair(_ pair: ChannelPair, channelCount: Int) -> ChannelPair {
        pair.resolved(channelCount: channelCount)
    }

    // MARK: - Đối chiếu

    private func reconcile() {
        generation &+= 1
        let ticket = generation
        guard let device = wantedDevice else {
            // Theo hệ thống.
            route(nil)
            destroyAggregate()
            activePair = nil
            settle()
            return
        }
        // Hỏi Core Audio ở nền có thời hạn: rút bộ trộn đúng lúc hệ thống âm thanh bận thì lời gọi đồng bộ có thể kẹt
        // nhiều giây, trước đây kẹt ngay trên luồng chính (dò lỗi 25/12, E9).
        let wanted = wantedPair
        let reuse = aggregate.flatMap { $0.device == device ? $0.id : nil }
        Task { [weak self] in
            let probe = await Self.probe(device: device, pair: wanted, reuse: reuse)
            self?.finishProbe(probe, device: device, ticket: ticket)
        }
    }

    /// Kết quả hỏi thiết bị ở nền: cặp sẽ phát, và đã đặt được cặp trên thiết bị gộp đang có chưa.
    private struct Probe: Sendable {
        var pair: ChannelPair
        var reused: Bool
    }

    private func finishProbe(_ probe: Probe?, device: String, ticket: Int) {
        guard ticket == generation, !isLost else { return }
        guard let probe else {
            // Thiết bị chưa cắm, hay Core Audio không trả lời kịp (bộ giữ thiết bị sẽ báo vắng và tắt tiếng).
            route(device)
            destroyAggregate()
            activePair = nil
            settle()
            return
        }
        let pair = probe.pair
        guard pair.first > 0 else {
            route(device)
            destroyAggregate()
            activePair = nil
            settle()
            return
        }
        if probe.reused, let aggregate, aggregate.device == device {
            // Cùng thiết bị, chỉ đổi cặp: kênh ưa dùng đã đặt, có tác dụng ngay, không dựng lại.
            activePair = pair
            route(aggregate.uid)
            settle()
            return
        }
        // Đổi thiết bị: bộ phát rời thiết bị gộp cũ trước khi huỷ (luật 3b của bản thử).
        route(device)
        destroyAggregate()
        activePair = nil
        let uid = Self.uidPrefix + UUID().uuidString
        // giữ tiếng Việt: tên thiết bị âm thanh gộp
        let name = String(localized: "TrinhChieu · tiếng clip")
        Task { [weak self] in
            let built = await Self.buildAggregate(uid: uid, name: name, device: device, pair: pair)
            self?.finishBuild(built, uid: uid, device: device, pair: pair, ticket: ticket)
        }
    }

    /// Tìm thiết bị, đếm kênh và (khi có thiết bị gộp của đúng thiết bị) đặt cặp kênh, ở hàng đợi nền, chờ tối đa
    /// 2 giây. `nil` khi thiết bị vắng hay quá hạn.
    private static func probe(device: String, pair: ChannelPair, reuse: AudioObjectID?) async -> Probe? {
        let box = ResultBox<Probe>()
        return await withCheckedContinuation { continuation in
            box.continuation = continuation
            DispatchQueue.global(qos: .userInitiated).async {
                guard let deviceID = AudioDevices.deviceID(forUniqueID: device) else {
                    box.finish(nil)
                    return
                }
                let effective = effectivePair(pair, channelCount: AudioDevices.outputChannelCount(deviceID))
                let reused = effective.first > 0 && reuse.map { setStereoPair($0, effective) } == true
                box.finish(Probe(pair: effective, reused: reused))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(2)) {
                if box.finish(nil) { routeLog.error("Hỏi thiết bị tiếng clip quá 2 giây, bỏ") }
            }
        }
    }

    private func finishBuild(_ built: AudioObjectID?, uid: String, device: String, pair: ChannelPair, ticket: Int) {
        guard ticket == generation, !isLost else {
            // Lần dựng cũ đến muộn: huỷ, không gắn.
            if let built { Self.destroy(built) }
            return
        }
        guard let built else {
            routeLog.warning(
                "Không dựng được thiết bị gộp cho cặp \(pair.title, privacy: .public); phát kênh 1–2")
            settle()
            return
        }
        aggregate = (built, uid, device)
        activePair = pair
        route(uid)
        routeLog.info("Tiếng clip ra cặp \(pair.title, privacy: .public)")
        settle()
    }

    private func route(_ uid: String?) {
        guard uid != playbackUID else { return }
        playbackUID = uid
        onDevice?(uid)
    }

    /// Huỷ thiết bị gộp ở nền (bộ phát đã rời nó trước đó): lời gọi Core Audio không chặn luồng chính (E9).
    private func destroyAggregate() {
        guard let aggregate else { return }
        self.aggregate = nil
        let id = aggregate.id
        DispatchQueue.global(qos: .userInitiated).async { Self.destroy(id) }
    }

    // MARK: - Core Audio

    /// Dựng ở hàng đợi nền, chờ tối đa 5 giây. Quá hạn thì trả `nil`; thiết bị dựng xong muộn bị huỷ ngay.
    private static func buildAggregate(uid: String, name: String, device: String, pair: ChannelPair) async
        -> AudioObjectID?
    {
        let box = ResultBox<AudioObjectID>()
        return await withCheckedContinuation { continuation in
            box.continuation = continuation
            DispatchQueue.global(qos: .userInitiated).async {
                let id = create(uid: uid, name: name, device: device)
                if let id, !setStereoPair(id, pair) {
                    destroy(id)
                    box.finish(nil)
                    return
                }
                if !box.finish(id), let id { destroy(id) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(5)) {
                if box.finish(nil) { routeLog.error("Dựng thiết bị gộp quá 5 giây, bỏ") }
            }
        }
    }

    /// Một lần trả kết quả cho `buildAggregate`, `probe`, dù xong hay hết hạn trước.
    private final class ResultBox<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        var continuation: CheckedContinuation<Value?, Never>?

        /// `true` nếu lần gọi này là lần trả kết quả.
        @discardableResult func finish(_ value: Value?) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !done, let continuation else { return false }
            done = true
            continuation.resume(returning: value)
            return true
        }
    }

    nonisolated private static func create(uid: String, name: String, device: String) -> AudioObjectID? {
        let description: [String: Any] = [
            kAudioAggregateDeviceUIDKey: uid,
            kAudioAggregateDeviceNameKey: name,
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceMainSubDeviceKey: device,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: device]],
        ]
        var id = AudioObjectID(0)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
        guard status == noErr, id != 0 else {
            routeLog.error("Tạo thiết bị gộp lỗi \(status, privacy: .public)")
            return nil
        }
        return id
    }

    nonisolated private static func destroy(_ id: AudioObjectID) {
        let status = AudioHardwareDestroyAggregateDevice(id)
        if status != noErr { routeLog.warning("Huỷ thiết bị gộp lỗi \(status, privacy: .public)") }
    }

    /// Đặt "kênh stereo ưa dùng" (Core Audio đánh số từ 1).
    @discardableResult
    nonisolated private static func setStereoPair(_ id: AudioObjectID, _ pair: ChannelPair) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyPreferredChannelsForStereo, mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var channels: [UInt32] = [UInt32(pair.first + 1), UInt32(pair.first + 2)]
        let size = UInt32(MemoryLayout<UInt32>.size * 2)
        let status = AudioObjectSetPropertyData(id, &address, 0, nil, size, &channels)
        if status != noErr { routeLog.warning("Đặt cặp kênh lỗi \(status, privacy: .public)") }
        return status == noErr
    }
}
