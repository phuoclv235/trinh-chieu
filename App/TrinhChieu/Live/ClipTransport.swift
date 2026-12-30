import AVFoundation
import CoreGraphics
import CoreModel
import Foundation
import Observation
import os

/// Lớp mà thanh tua trên khung LED điều khiển (T1.24). Thứ tự tự chọn: Clip, Nền, Lớp phủ, Âm thanh.
enum TransportLayer: String, CaseIterable, Sendable {
    case clip
    case background
    case overlay
    case audio

    /// Thứ tự trong menu chọn lớp, khớp hàng lớp T1.25 (trên xuống: Âm thanh, Lớp phủ, Clip, Nền).
    /// Thứ tự `allCases` là thứ tự tự chọn khi chưa chọn lớp nào.
    var menuOrder: Int {
        switch self {
        case .audio: 0
        case .overlay: 1
        case .clip: 2
        case .background: 3
        }
    }

    var title: String {
        switch self {
        case .clip: String(localized: "Clip")
        case .background: String(localized: "Nền")
        case .overlay: String(localized: "Lớp phủ")
        case .audio: String(localized: "Âm thanh")
        }
    }

    var systemImage: String {
        switch self {
        case .clip: "film"
        case .background: "photo"
        case .overlay: "square.on.square"
        case .audio: "speaker.wave.2"
        }
    }

    /// Nhãn lớp (biểu tượng, màu) của ô Lớp.
    var tagKind: LayerTagKind {
        switch self {
        case .clip: .clip
        case .background: .background
        case .overlay: .overlay
        case .audio: .audio
        }
    }

    /// Lớp hình tương ứng; Âm thanh không phải lớp hình.
    var layer: LayerKind? {
        switch self {
        case .clip: .clip
        case .background: .background
        case .overlay: .overlay
        case .audio: nil
        }
    }

    var mediaTarget: MediaTarget? {
        switch self {
        case .clip: .clip
        case .background: .background
        case .overlay: .overlay
        case .audio: nil
        }
    }
}

/// Đích tua đang gộp từ phím (T1.24 mục 2 điểm 3).
struct TransportPending: Equatable {
    var layer: TransportLayer
    /// Giây từ đầu clip, đã kẹp trong clip.
    var target: Double
}

/// Thứ đang chạy ở một lớp tua được: tên, mốc phát (vị trí, độ dài), tệp để lấy hình thu nhỏ.
struct TransportInfo: Equatable {
    var layer: TransportLayer
    var mediaID: MediaID
    var title: String
    var playback: LayerItem.Playback
    /// Video (có hình thu nhỏ khi rê chuột); âm thanh thì không.
    var isVideo: Bool

    var isPaused: Bool { playback.pausedAt != nil }

    /// Vị trí trong một vòng (giây) lúc `now`.
    func position(at now: Date) -> Double {
        playback.progress(at: now).fraction * playback.duration
    }
}

/// Lỡ kéo tua rồi thả (Phuoc 2026-12-30 "lỡ rê ... thì làm sao để huỷ?", chọn A): nút "Quay lại" hiện 5 giây ngay chỗ
/// vừa kéo. Bấm là lớp về chỗ nó lẽ ra đang phát nếu không bị tua (giờ cũ cộng thời gian đã trôi; đang dừng thì đúng giờ
/// cũ). Tua lệch dưới 2 giây không hiện nút. Mẫu: `design/layer-seek-cancel.html`.
struct SeekUndoOffer: Equatable {
    enum Source: Equatable {
        case layerRow
        case strip
    }

    static let duration: Double = 5
    static let minimumJump: Double = 2

    var layer: TransportLayer
    var mediaID: MediaID
    var source: Source
    /// Vị trí trong vòng trước khi tua (giây).
    var from: Double
    var wasPlaying: Bool
    var at: Date

    /// Đích của "Quay lại" lúc `now`.
    func returnTarget(at now: Date) -> Double {
        from + (wasPlaying ? max(0, now.timeIntervalSince(at)) : 0)
    }

    /// Còn trong 5 giây hiện nút.
    func isLive(at now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(at)
        return elapsed >= 0 && elapsed < Self.duration
    }

    /// Lệch đủ xa (sau khi kẹp, quấn vòng) mới đáng có nút.
    static func worthOffering(from: Double, to: Double) -> Bool {
        from.isFinite && to.isFinite && abs(to - from) >= minimumJump
    }
}

extension AppEnvironment {
    /// Bước tua của nút ±10 giây và lệnh tua gán phím (phím J, K, L mặc định đã bỏ, Phuoc 2026-12-30).
    nonisolated static let transportStep: Double = 10
    nonisolated static let transportLongStep: Double = 30
    /// Lệnh tua bước bấm liên tiếp trong khoảng này được gộp thành một lần tua.
    static let transportCoalesce: Duration = .milliseconds(200)

    /// Các lớp đang có thứ tua được (video ghim có độ dài, hoặc bản ở lớp Âm thanh), theo thứ tự tự chọn.
    var transportInfos: [TransportInfo] {
        guard let state = show?.state else { return [] }
        let summary = LayerBarSummary(environment: self)
        var result: [TransportInfo] = []
        for layer in TransportLayer.allCases {
            let item: LayerItem?
            let mediaID: MediaID?
            switch layer {
            case .clip, .background, .overlay:
                guard let kind = layer.layer, case .media(let id, _)? = state.layers[kind],
                    library?.media[id]?.kind == .video
                else { continue }
                item = layer == .clip ? summary.clip : layer == .background ? summary.background : summary.overlay
                mediaID = id
            case .audio:
                guard summary.audioIsOwnTrack, let playing = state.audio else { continue }
                item = summary.audio
                mediaID = playing.mediaID
            }
            guard let item, let playback = item.playback, let mediaID else { continue }
            result.append(
                TransportInfo(
                    layer: layer, mediaID: mediaID, title: item.text, playback: playback, isVideo: layer != .audio))
        }
        return result
    }

    /// Lớp dải tua đang điều khiển: lớp bạn chọn nếu còn tua được, không thì lớp đầu tiên tua được.
    var activeTransport: TransportInfo? {
        let infos = transportInfos
        if let choice = transportChoice, let chosen = infos.first(where: { $0.layer == choice }) {
            return chosen
        }
        return infos.first
    }

    /// Đích tua quấn vòng (clip lặp) hoặc kẹp trong clip (không lặp: dừng trước cuối 0,1 s, không sinh "phát hết").
    nonisolated static func clampTransport(_ target: Double, playback: LayerItem.Playback) -> Double {
        guard target.isFinite, playback.duration > 0 else { return 0 }
        if playback.loops {
            let wrapped = target.truncatingRemainder(dividingBy: playback.duration)
            return wrapped < 0 ? wrapped + playback.duration : wrapped
        }
        return min(max(0, target), max(0, playback.duration - 0.1))
    }

    /// Tua lớp `layer` tới `target` giây (thả chuột, bấm thanh). Huỷ đích đang gộp từ phím.
    @discardableResult func seekTransport(_ layer: TransportLayer, to target: Double) -> Bool {
        transportPendingTask?.cancel()
        transportPendingTask = nil
        transportPending = nil
        guard let info = transportInfos.first(where: { $0.layer == layer }) else { return false }
        let position = Self.clampTransport(target, playback: info.playback)
        guard let kind = layer.layer else {
            return send(.seekAudio(to: position)) == .applied
        }
        // Clip lặp: lõi tính vị trí không quấn vòng; gửi vị trí trong vòng là đủ (bộ phát quấn theo độ dài).
        return send(.seekLayerMedia(kind, to: position)) == .applied
    }

    /// Thả chuột sau khi kéo tua (dòng ô Lớp, thanh tua khung LED): tua như ``seekTransport(_:to:)`` rồi hiện nút
    /// "Quay lại" 5 giây nếu lệch từ 2 giây trở lên. Lần tua mới thay nút cũ.
    @discardableResult func seekTransportFromDrag(
        _ layer: TransportLayer, to target: Double, source: SeekUndoOffer.Source
    ) -> Bool {
        guard let info = transportInfos.first(where: { $0.layer == layer }) else { return false }
        let now = Date.now
        let from = info.position(at: now)
        guard seekTransport(layer, to: target) else { return false }
        let landed = Self.clampTransport(target, playback: info.playback)
        guard SeekUndoOffer.worthOffering(from: from, to: landed) else {
            dismissSeekUndo()
            return true
        }
        let offer = SeekUndoOffer(
            layer: layer, mediaID: info.mediaID, source: source, from: from, wasPlaying: !info.isPaused, at: now)
        seekUndo = offer
        seekUndoTask?.cancel()
        seekUndoTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(SeekUndoOffer.duration))
            guard !Task.isCancelled, let self, seekUndo == offer else { return }
            seekUndo = nil
        }
        return true
    }

    /// Bấm "Quay lại": lớp về chỗ lẽ ra đang phát. Media đã đổi hay quá 5 giây thì thôi, không tua nhầm tệp khác.
    @discardableResult func undoSeek() -> Bool {
        guard let offer = seekUndo else { return false }
        dismissSeekUndo()
        let now = Date.now
        guard offer.isLive(at: now),
            let info = transportInfos.first(where: { $0.layer == offer.layer }), info.mediaID == offer.mediaID
        else { return false }
        return seekTransport(offer.layer, to: offer.returnTarget(at: now))
    }

    func dismissSeekUndo() {
        seekUndoTask?.cancel()
        seekUndoTask = nil
        seekUndo = nil
    }

    /// Nút ±10 giây, phím gán, MIDI: dời đích tua `delta` giây. Bấm liên tiếp thì cộng dồn, gửi một lần sau 200 ms không bấm thêm.
    @discardableResult func nudgeTransport(by delta: Double) -> Bool {
        guard let info = activeTransport else { return false }
        let base: Double
        if let pending = transportPending, pending.layer == info.layer {
            base = pending.target
        } else {
            base = info.position(at: .now)
        }
        let target = Self.clampTransport(base + delta, playback: info.playback)
        transportPending = TransportPending(layer: info.layer, target: target)
        transportPendingTask?.cancel()
        transportPendingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.transportCoalesce)
            guard !Task.isCancelled, let self, let pending = transportPending else { return }
            seekTransport(pending.layer, to: pending.target)
        }
        return true
    }

    /// Nút giữa của dải tua (và phím gán, MIDI): tạm dừng hoặc phát tiếp lớp đang tua.
    @discardableResult func toggleTransportPause() -> Bool {
        guard let info = activeTransport else { return false }
        if let target = info.layer.mediaTarget {
            return toggleMediaPause(on: target)
        }
        return toggleAudioPause()
    }

    /// Tệp của media (cho hình thu nhỏ khi rê chuột).
    func transportURL(_ id: MediaID) -> URL? {
        library?.mediaURL(id)
    }
}

/// AVFoundation cho phép gọi bộ tạo ảnh từ luồng khác; mỗi bộ chỉ có một việc chạy một lúc (một worker).
private struct GeneratorBox: @unchecked Sendable {
    let generator: AVAssetImageGenerator
}

/// Hình thu nhỏ của điểm sẽ tua tới (T1.24 mục 5): ở nền, cạnh dài 160 px, đệm 12 ảnh gần nhất mỗi clip, hạn 300 ms
/// mỗi ảnh. Quá hạn hoặc lỗi thì không có ảnh (ô chỉ hiện giờ); không bao giờ chặn luồng chính hay bộ phát đang chiếu.
@MainActor @Observable final class ClipFrameThumbnailer {
    static let deadline: Duration = .milliseconds(300)
    static let capacity = 12
    /// Làm tròn thời điểm để rê chuột qua lại dùng lại ảnh: 1 giây.
    static let step: Double = 1

    private(set) var revision = 0
    @ObservationIgnored private var cache: [String: CGImage] = [:]
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var generators: [URL: AVAssetImageGenerator] = [:]
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var wanted: (url: URL, second: Double)?

    private static func key(_ url: URL, _ second: Double) -> String { "\(url.path)#\(Int(second))" }

    /// Ảnh đã có cho `url` ở giây `seconds` (làm tròn); chưa có thì xin ở nền và trả `nil`.
    func image(for url: URL, at seconds: Double) -> CGImage? {
        let second = (max(0, seconds) / Self.step).rounded(.down) * Self.step
        if let image = cache[Self.key(url, second)] { return image }
        wanted = (url, second)
        startIfNeeded()
        return nil
    }

    private func startIfNeeded() {
        guard worker == nil else { return }
        worker = Task { @MainActor [weak self] in
            while let self, let request = wanted {
                wanted = nil
                let key = Self.key(request.url, request.second)
                if cache[key] != nil { continue }
                let box = GeneratorBox(generator: generator(for: request.url))
                let time = CMTime(seconds: request.second, preferredTimescale: 600)
                let image = await Self.withDeadline { try? await box.generator.image(at: time).image }
                if let image { store(image, key: key) }
            }
            self?.worker = nil
        }
    }

    private func generator(for url: URL) -> AVAssetImageGenerator {
        if let existing = generators[url] { return existing }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 160, height: 160)
        generator.appliesPreferredTrackTransform = true
        // Cho lệch 1 giây: lấy khung khoá gần nhất, nhanh hơn nhiều so với đúng khung.
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        if generators.count > 4 { generators.removeAll() }
        generators[url] = generator
        return generator
    }

    private func store(_ image: CGImage, key: String) {
        cache[key] = image
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > Self.capacity {
            cache[order.removeFirst()] = nil
        }
        revision += 1
    }

    /// Chạy `work` có hạn `deadline`; quá hạn trả `nil` (việc nền tự bỏ khi xong, không giữ ai chờ). Không dùng nhóm
    /// tác vụ: nhóm chờ mọi tác vụ con xong, nên ổ treo làm hạn 300 ms vô hiệu (dò lỗi 25/12, G46).
    private static func withDeadline(_ work: @escaping @Sendable () async -> CGImage?) async -> CGImage? {
        await MediaThumbnails.withDeadline(timeout: deadline, work) ?? nil
    }
}
