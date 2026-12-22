import Foundation
import Synchronization

/// Bộ đệm và bộ dựng tiếng của máy con (TM.15 mục 4.3, 6): bên giải mã ghi mẫu stereo theo `sampleIndex`, luồng kéo mẫu
/// của loa gọi ``render(left:right:frames:now:)`` để lấy đúng mẫu theo ``NodeProgramAudioPlanner`` (đổi tốc độ nhỏ bằng
/// nội suy tuyến tính, mờ 20 ms khi bắt đầu, dừng, neo lại). Swift thuần nên kiểm được trên Linux.
///
/// ``render(left:right:frames:now:)`` không cấp phát và không chờ khoá: bên giải mã đang giữ khoá thì dùng ảnh chụp của
/// khối trước. Một luồng ghi, một luồng kéo; mở lại loa thì luồng cũ đã dừng trước khi luồng mới chạy.
public final class NodeProgramAudioRenderer: @unchecked Sendable {
    /// Số khung giữ được (luỹ thừa của 2, khoảng 5,5 giây ở 48 kHz: hơn độ trễ phát lớn nhất 3 giây).
    public static let capacity = 1 << 18
    private static let mask = capacity - 1

    /// Vị trí trong bộ đệm chỉ tăng, kể cả khi bộ nén mở lại và `sampleIndex` về 0: phần cũ còn nguyên trong bộ nhớ để mờ
    /// xuống mà không lẫn với phần mới.
    private struct Shared {
        var from: Int64 = 0
        var to: Int64 = 0
        /// Vị trí của `sampleIndex` 0; `nil` tới khi có khối đầu sau ``reset()``.
        var base: Int64?
        /// Mốc theo `sampleIndex`.
        var anchor: NodeProgramAudioAnchor?
        var gaps = 0

        /// Mốc theo vị trí trong bộ đệm.
        var placedAnchor: NodeProgramAudioAnchor? {
            guard let base, var placed = anchor else {
                return nil
            }
            placed.zeroAt -= Double(base) / placed.sampleRate
            return placed
        }
    }

    private struct Snapshot {
        var from: Int64 = 0
        var to: Int64 = 0
        var anchor: NodeProgramAudioAnchor?
        var gaps = 0
    }

    /// Chỉ luồng kéo mẫu đụng.
    private struct Playback {
        var planner = NodeProgramAudioPlanner()
        var snapshot = Snapshot()
        var gaps = 0
        var position = 0.0
        var rate = 1.0
        var gain: Float = 0
        var rising = false
        /// Đang mờ xuống để nhảy tới đây; tiến 1 mẫu mỗi mẫu ra.
        var pending: Double?
        /// Khoảng mẫu đọc được của đoạn đang phát (còn dùng để mờ xuống sau khi bên giải mã đã sang đoạn mới).
        var readableFrom: Int64 = 0
        var readableTo: Int64 = 0
    }

    private let samples: UnsafeMutablePointer<Float>
    private let playback: UnsafeMutablePointer<Playback>
    private let shared = Mutex(Shared())
    private let underrunCount = Atomic<Int>(0)
    private let reanchorCount = Atomic<Int>(0)
    private let bufferedFrames = Atomic<Int>(0)
    private let audible = Atomic<Bool>(false)
    /// Mức tiếng vừa đưa ra loa, cho thanh mức ở cửa sổ máy con.
    public let meter = NodeAudioLevelMeter()
    /// Bit của số giây từ lúc mẫu rời ứng dụng tới lúc ra loa.
    private let latencyBits = Atomic<UInt64>(0)

    public init() {
        samples = .allocate(capacity: Self.capacity * 2)
        samples.initialize(repeating: 0, count: Self.capacity * 2)
        playback = .allocate(capacity: 1)
        playback.initialize(to: Playback())
    }

    deinit {
        samples.deallocate()
        playback.deinitialize(count: 1)
        playback.deallocate()
    }

    // MARK: - Bên giải mã

    /// Cấu hình mới, `đứt quãng` hay đường vừa đóng: bỏ phần chưa phát. Đang có tiếng thì mờ xuống rồi im.
    public func reset() {
        shared.withLock { state in
            state.from = state.to
            state.base = nil
            state.anchor = nil
            state.gaps += 1
        }
    }

    public func setAnchor(_ anchor: NodeProgramAudioAnchor?) {
        shared.withLock { $0.anchor = anchor }
    }

    /// Thêm `frames` khung đã giải mã, mẫu đầu là `sampleIndex`. Cách quãng với khối trước (khung muộn đã bỏ) thì bộ đệm
    /// bắt đầu lại từ khối này; lùi lại (trùng) thì bỏ khối.
    public func append(
        left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int, sampleIndex: Int64
    ) {
        guard frames > 0, frames <= Self.capacity / 4, sampleIndex >= 0,
            sampleIndex <= NodeProgramAudioFrame.maxSampleIndex
        else {
            return
        }
        let start: Int64? = shared.withLock { state in
            let base = state.base ?? state.to - sampleIndex
            state.base = base
            let start = base + sampleIndex
            guard start >= state.to else {
                return nil
            }
            if start > state.to {
                state.from = start
                state.to = start
            }
            // Thu hẹp trước khi ghi đè, để bên kéo mẫu không đọc vùng đang ghi.
            state.from = max(state.from, start + Int64(frames - Self.capacity))
            return start
        }
        guard let start else {
            return
        }
        for frame in 0..<frames {
            let slot = (Int(start) + frame) & Self.mask
            samples[slot * 2] = left[frame]
            samples[slot * 2 + 1] = right[frame]
        }
        shared.withLock { $0.to = start + Int64(frames) }
    }

    // MARK: - Theo dõi

    /// Số đếm cộng dồn cho ``NodeProgramAudioHealth``.
    public func counts(lateFrames: Int) -> NodeProgramAudioHealth.Counts {
        NodeProgramAudioHealth.Counts(
            underruns: underrunCount.load(ordering: .relaxed), lateFrames: lateFrames,
            reanchors: reanchorCount.load(ordering: .relaxed))
    }

    /// Mức đệm (mili giây) ở khối vừa phát.
    public var bufferMs: Int { bufferedFrames.load(ordering: .relaxed) / 48 }

    /// Khối vừa rồi có tiếng của luồng (kể cả khi bản trộn đang im).
    public var isPlaying: Bool { audible.load(ordering: .relaxed) }

    /// Loa vừa dừng (luồng kéo mẫu không còn chạy): không còn gì đang phát.
    public func outputStopped() {
        audible.store(false, ordering: .relaxed)
        bufferedFrames.store(0, ordering: .relaxed)
        meter.reset()
    }

    /// Trễ của thiết bị ra (giây), cộng vào giờ của mỗi khối.
    public func setOutputLatency(_ latency: TimeInterval) {
        let value = latency.isFinite ? min(max(latency, 0), 1) : 0
        latencyBits.store(value.bitPattern, ordering: .relaxed)
    }

    // MARK: - Luồng kéo mẫu

    /// Dựng `frames` mẫu ra; `now` là `uptime` lúc mẫu đầu tới thiết bị ra (``setOutputLatency(_:)`` cộng thêm
    /// phần tới loa). Luôn ghi đủ `frames` mẫu.
    public func render(
        left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int, now: TimeInterval
    ) {
        guard frames > 0 else {
            return
        }
        let fresh = shared.withLockIfAvailable { state in
            Snapshot(from: state.from, to: state.to, anchor: state.placedAnchor, gaps: state.gaps)
        }
        if let fresh {
            playback.pointee.snapshot = fresh
        }
        decide(frames: frames, now: now + Double(bitPattern: latencyBits.load(ordering: .relaxed)))
        let sampleRate = playback.pointee.snapshot.anchor?.sampleRate ?? 48_000
        let step = Float(1 / (NodeProgramAudioPlanner.fade * max(sampleRate, 8000)))
        for frame in 0..<frames {
            let sample = next(step: step)
            left[frame] = sample.left
            right[frame] = sample.right
        }
        meter.note(left: left, right: right, frames: frames)
        publish()
    }

    private func decide(frames: Int, now: TimeInterval) {
        let snapshot = playback.pointee.snapshot
        if snapshot.gaps != playback.pointee.gaps {
            playback.pointee.gaps = snapshot.gaps
            playback.pointee.planner.noteGap()
        }
        playback.pointee.planner.setAnchor(snapshot.anchor)
        let current: Double? =
            playback.pointee.pending ?? (playback.pointee.rising ? playback.pointee.position : nil)
        let decision = playback.pointee.planner.next(
            now: now, bufferedFrom: snapshot.from, bufferedTo: snapshot.to, outputPosition: current,
            blockFrames: frames)
        switch decision {
        case .play(let rate):
            playback.pointee.rate = rate
            if playback.pointee.pending == nil {
                extendReadable(snapshot)
            }
        case .reanchor(let target):
            if playback.pointee.gain > 0 {
                playback.pointee.pending = target
            } else {
                jump(to: target)
            }
        case .silence:
            playback.pointee.pending = nil
            playback.pointee.rising = false
        }
    }

    /// Đang phát đoạn trong `snapshot`: mở rộng khoảng đọc được theo phần mới tới.
    private func extendReadable(_ snapshot: Snapshot) {
        playback.pointee.readableFrom = snapshot.from
        playback.pointee.readableTo = snapshot.to
    }

    private func jump(to target: Double) {
        playback.pointee.pending = nil
        playback.pointee.position = target
        playback.pointee.rate = 1
        playback.pointee.gain = 0
        playback.pointee.rising = true
        extendReadable(playback.pointee.snapshot)
    }

    private func next(step: Float) -> (left: Float, right: Float) {
        if let pending = playback.pointee.pending {
            if playback.pointee.gain <= 0 {
                jump(to: pending)
            } else {
                playback.pointee.pending = pending + 1
            }
        }
        let falling = playback.pointee.pending != nil || !playback.pointee.rising
        guard playback.pointee.gain > 0 || !falling else {
            return (0, 0)
        }
        let position = playback.pointee.position
        let whole = Int64(position.rounded(.down))
        guard whole >= playback.pointee.readableFrom, whole + 1 < playback.pointee.readableTo else {
            // Hết mẫu trước khi mờ xong: im, không phát lặp.
            playback.pointee.gain = 0
            return (0, 0)
        }
        playback.pointee.gain =
            falling ? max(playback.pointee.gain - step, 0) : min(playback.pointee.gain + step, 1)
        let gain = playback.pointee.gain
        let fraction = Float(position - Double(whole))
        let first = (Int(whole) & Self.mask) * 2
        let second = (Int(whole + 1) & Self.mask) * 2
        playback.pointee.position = position + playback.pointee.rate
        return (
            (samples[first] + (samples[second] - samples[first]) * fraction) * gain,
            (samples[first + 1] + (samples[second + 1] - samples[first + 1]) * fraction) * gain
        )
    }

    private func publish() {
        underrunCount.store(playback.pointee.planner.underruns, ordering: .relaxed)
        reanchorCount.store(playback.pointee.planner.reanchors, ordering: .relaxed)
        let playing = playback.pointee.gain > 0 && playback.pointee.rising
        audible.store(playing, ordering: .relaxed)
        let ahead = Double(playback.pointee.readableTo) - playback.pointee.position
        bufferedFrames.store(playing ? Int(max(ahead, 0)) : 0, ordering: .relaxed)
    }
}
