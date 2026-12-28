import CoreModel
import Foundation

/// Nguồn của một lớp: thứ cần dựng, kèm mã nội dung để quyết định chuyển cảnh.
protocol LayerSource: Equatable {
    var contentID: UUID { get }
    /// Cùng nội dung nhưng đổi cách hiện (bật, tắt làm mờ của phông Zoom): thời lượng hoà tan từ `previous` sang
    /// nguồn này; 0 là thay tại chỗ như trước.
    func inPlaceFade(from previous: Self) -> Double
    /// Chuyển động riêng của lớp (TB.5): khi có, lớp đổi nội dung, mới xuất hiện hay biến mất thì chạy chuyển động
    /// này thay cho chuyển cảnh của cả cảnh.
    var motion: LayerMotion? { get }
    /// Hiệu ứng chữ (TE.1): khi có, lớp đổi trang thì các dòng trang cũ ra lần lượt, các dòng trang mới vào nối sau.
    var textMotion: TextMotion? { get }
    /// Vùng bao của lớp theo khung vẽ logic, để morph khi lớp đổi chỗ (Phuoc chọn A 2026-12-28); `nil` là không morph.
    var morphBounds: PixelRect? { get }
    /// `true` khi nguồn này chỉ khác `previous` về chỗ và cỡ (``LayerMorph/isMorphable(from:to:)``).
    func morphs(from previous: Self) -> Bool
}

extension LayerSource {
    func inPlaceFade(from previous: Self) -> Double { 0 }
    var motion: LayerMotion? { nil }
    var textMotion: TextMotion? { nil }
    var morphBounds: PixelRect? { nil }
    func morphs(from previous: Self) -> Bool { false }
}

/// Nhận ra lần "cắt nốt ngay" mới (``RenderScene/cutSerial``) giữa các cảnh nối tiếp. Cảnh đầu tiên, cảnh chưa có số và
/// số giữ nguyên không tính.
struct CutSerialTracker {
    private var last: UInt64?
    private var started = false

    mutating func isNewCut(_ serial: UInt64?) -> Bool {
        defer {
            last = serial
            started = true
        }
        return started && serial != nil && serial != last
    }
}

/// Nhận ra lần "cắt nốt ngay" mới (``RenderScene/cutSerial``) giữa các cảnh nối tiếp. Cảnh đầu tiên, cảnh chưa có số và
/// số giữ nguyên không tính.
struct CutSerialTracker {
    private var last: UInt64?
    private var started = false

    mutating func isNewCut(_ serial: UInt64?) -> Bool {
        defer {
            last = serial
            started = true
        }
        return started && serial != nil && serial != last
    }
}

/// Trạng thái hiển thị của một `LayerKind`: một lớp đang hiện và (khi đang chuyển cảnh) một lớp đang tới.
///
/// Thuần logic, không đụng GPU, để test được. `Content` là thứ đã dựng xong (texture), `Source` là thứ cần dựng.
/// - `contentID` đổi: dựng lớp mới; chưa dựng xong thì giữ nguyên lớp cũ (không bao giờ vẽ lớp trống thay thế).
///   Dựng xong thì hoà tan (`dissolve`, thời lượng lớn hơn 0) hoặc thay ngay (`cut`).
/// - `contentID` giữ nguyên nhưng nội dung khác (ví dụ đổi kích thước đầu ra): thay tại chỗ khi dựng xong,
///   không chuyển cảnh.
/// - Nguồn chỉ đổi chỗ, đổi cỡ (``LayerSource/morphs(from:)``, kể cả khi `contentID` đổi vì đổi Cảnh): thay nội dung
///   ngay rồi morph vùng bao từ chỗ đang đứng sang chỗ mới (``LayerMorphTrack``), không hoà tan.
/// - Lớp biến mất khỏi cảnh: chuyển sang "trống" theo cùng quy tắc.
struct LayerSlot<Source: LayerSource, Content> {
    struct Shown {
        /// `nil` là lớp trống (không vẽ gì).
        var source: Source?
        var content: Content?

        static var empty: Shown { Shown(source: nil, content: nil) }
    }

    struct Transition {
        var from: Shown
        var to: Shown
        var start: Double
        var duration: Double
        /// Chuyển động riêng của lớp (TB.5); `nil` là hoà tan.
        var motion: LayerMotion.Kind? = nil
        /// Hiệu ứng chữ (TE.1); `nil` là không.
        var textRun: TextMotionRun? = nil
    }

    enum Plan {
        case nothing
        case steady(Content)
        /// Hoà tan: `from` hoặc `to` có thể trống. `t` đã qua hàm êm.
        case dissolve(from: Content?, to: Content?, t: Double)
        /// Chuyển động riêng (TB.5): `from` hoặc `to` có thể trống. `progress` 0...1 chưa qua đường cong
        /// (``LayerMotionPose`` tự áp đường cong của mẫu).
        case motion(LayerMotion.Kind, from: Content?, to: Content?, progress: Double)
        /// Hiệu ứng chữ (TE.1): `elapsed` giây từ lúc đổi trang; từng dòng của trang cũ và trang mới theo
        /// ``TextMotionRun/outgoing(line:lines:elapsed:)`` và ``TextMotionRun/incoming(line:elapsed:)``.
        case text(TextMotionRun, from: Content?, to: Content?, elapsed: Double)
        /// Morph (Phuoc chọn A 2026-12-28): nội dung đích vẽ dời, co giãn vào `rect` (vùng bao lúc này, khung vẽ logic).
        case morph(Content, rect: PixelRect)
    }

    private(set) var shown: Shown = .empty
    private(set) var transition: Transition?
    /// Lần đổi trang có hiệu ứng chữ gần nhất (TE.1), để nhận bấm nhanh liên tiếp.
    private(set) var lastTextChange: Double?
    /// Lượt morph đang chạy (vùng bao từ chỗ cũ sang chỗ mới); `nil` khi lớp đứng yên.
    private(set) var morph: LayerMorphTrack?

    /// Lớp đang hiện hoặc đang tới (đích hiện tại).
    var target: Shown { transition?.to ?? shown }

    /// Không còn gì để vẽ và không chuyển cảnh: có thể bỏ ô này.
    var isIdle: Bool { transition == nil && shown.source == nil }

    /// Đang hoà tan, chuyển động hay morph: phải vẽ lại mỗi khung.
    func isMoving(at time: Double) -> Bool {
        transition != nil || morph.map { !$0.isDone(at: time) } == true
    }

    /// Cập nhật theo nguồn mới của khung này.
    /// - Parameters:
    ///   - source: nguồn lớp trong cảnh mới nhất, `nil` khi lớp không có trong cảnh.
    ///   - spec: chuyển cảnh của cảnh mới nhất.
    ///   - time: thời điểm của khung (giây).
    ///   - resolve: dựng nguồn; `nil` khi chưa xong.
    ///   - lineCount: số dòng chữ của nội dung đã dựng, để tính thời lượng hiệu ứng chữ (TE.1).
    ///   - morphSpec: morph của cảnh (``RenderScene/morph``); `nil` thì đổi chỗ là nhảy như trước.
    mutating func update(
        source: Source?,
        spec: TransitionSpec,
        time: Double,
        morphSpec: LayerMorph? = nil,
        lineCount: (Content) -> Int = { _ in 1 },
        resolve: (Source) -> Content?
    ) {
        finishTransitionIfDone(at: time)
        if morph?.isDone(at: time) == true { morph = nil }
        let current = target
        if current.source == source { return }

        let next: Shown
        if let source {
            guard let content = resolve(source) else { return }
            next = Shown(source: source, content: content)
        } else {
            next = .empty
        }

        // Chỉ đổi chỗ, đổi cỡ: thay nội dung ngay, vùng bao morph từ chỗ đang đứng (đang morph dở thì từ giữa chừng).
        if let currentSource = current.source, let source, morphSpec != nil, source.morphs(from: currentSource),
            let to = source.morphBounds, let from = morph?.rect(at: time) ?? currentSource.morphBounds
        {
            transition = nil
            shown = next
            morph = LayerMorphTrack(from: from, to: to, at: time, morph: morphSpec)
            return
        }

        if let currentSource = current.source, let source, currentSource.contentID == source.contentID {
            let fade = source.inPlaceFade(from: currentSource)
            if fade > 0, fade.isFinite {
                // Cùng nội dung, đổi cách hiện (phông Zoom): hoà tan ngắn từ hình đang hiện sang hình mới.
                transition = Transition(from: current, to: next, start: time, duration: fade)
                return
            }
            // Cùng nội dung, chỉ dựng lại: thay tại chỗ, không chuyển cảnh. Đang morph dở (phụ đề đổi chữ giữa lúc
            // kéo) thì đi tiếp từ chỗ đang đứng tới vùng mới, không nhảy.
            if let track = morph, let to = source.morphBounds {
                morph = track.retargeted(to: to, at: time, morph: morphSpec)
            }
            if transition != nil {
                transition?.to = next
            } else {
                shown = next
            }
            return
        }

        // Nội dung đổi hẳn: thôi morph, theo chuyển cảnh như trước.
        morph = nil

        // Hiệu ứng chữ (TE.1): trang mới có hiệu ứng. Bấm nhanh (lần đổi trước chưa quá ``TextMotionBurst/threshold``)
        // thì thay ngay, người trực không phải chờ.
        if let textMotion = source?.textMotion {
            let snap = TextMotionBurst.shouldSnap(previous: lastTextChange, now: time)
            lastTextChange = time
            let lines = max(1, next.content.map(lineCount) ?? 1)
            let run = TextMotionRun(
                motion: textMotion, hasOutgoing: current.content != nil, interrupted: textEntry(at: time))
            let duration = run.duration(oldLines: max(1, current.content.map(lineCount) ?? 1), newLines: lines)
            if snap || !(duration > 0) || !duration.isFinite {
                transition = nil
                shown = next
            } else {
                transition = Transition(from: current, to: next, start: time, duration: duration, textRun: run)
            }
            return
        }
        // Xoá chữ khi trang đang hiện có hiệu ứng: ra theo kiểu của trang, dài đúng chuyển cảnh của cảnh, để thời lượng
        // mờ khi xoá (0,8 giây, chỉnh ở Cài đặt) và phím cắt ngay (⇧F3) có tác dụng. Vẫn tính là một lần đổi cho bấm
        // nhanh.
        if source == nil, let textMotion = current.source?.textMotion {
            lastTextChange = time
            if spec.kind == .dissolve, spec.duration > 0, spec.duration.isFinite {
                let run = TextMotionRun(
                    motion: textMotion, hasOutgoing: true, clear: spec.duration, interrupted: textEntry(at: time))
                transition = Transition(from: current, to: next, start: time, duration: spec.duration, textRun: run)
            } else {
                transition = nil
                shown = next
            }
            return
        }

        // Lớp có chuyển động riêng (đếm ngược TB.5): đổi số, hiện, ẩn theo chuyển động của lớp, không theo cảnh.
        // Ẩn lấy chuyển động của lớp đang đi, thời lượng ẩn ngắn hơn.
        if let motion = source?.motion ?? current.source?.motion {
            let duration = source == nil ? motion.hideDuration : motion.duration
            if duration > 0, duration.isFinite {
                transition = Transition(from: current, to: next, start: time, duration: duration, motion: motion.kind)
            } else {
                transition = nil
                shown = next
            }
            return
        }

        if spec.kind == .dissolve, spec.duration > 0 {
            // Đang hoà tan dở mà có cảnh mới: lấy lớp đang tới làm điểm xuất phát.
            transition = Transition(from: current, to: next, start: time, duration: spec.duration)
        } else {
            transition = nil
            shown = next
        }
    }

    /// Dựng lại nội dung của đích hiện tại tại chỗ, không chuyển cảnh (video mở muộn vừa có khung, dò lỗi 25/12 M4).
    /// `resolve` trả `nil` thì giữ nội dung cũ.
    mutating func reresolve(_ resolve: (Source) -> Content?) {
        guard let source = target.source, let content = resolve(source) else { return }
        let next = Shown(source: source, content: content)
        if transition != nil {
            transition?.to = next
        } else {
            shown = next
        }
    }

    /// Lượt vào còn dở của trang đang tới, để trang đó ra từ đúng dáng đang hiện.
    private func textEntry(at time: Double) -> TextMotionRun.Entry? {
        guard let transition, let run = transition.textRun else { return nil }
        return TextMotionRun.Entry(motion: run.motion, elapsed: time - transition.start - run.inDelay)
    }

    /// Kết thúc chuyển cảnh nếu đã hết thời lượng.
    mutating func finishTransitionIfDone(at time: Double) {
        guard let transition, time >= transition.start + transition.duration else { return }
        shown = transition.to
        self.transition = nil
    }

    /// Bỏ dở chuyển cảnh đang chạy, hiện đích ngay (``RenderScene/cutSerial`` đổi).
    mutating func finishNow() {
        morph = nil
        guard let transition else { return }
        shown = transition.to
        self.transition = nil
    }

    /// Cách vẽ lớp ở thời điểm `time`.
    func plan(at time: Double) -> Plan {
        if let transition {
            let progress = (time - transition.start) / transition.duration
            if progress < 1 {
                if let run = transition.textRun {
                    return .text(
                        run, from: transition.from.content, to: transition.to.content,
                        elapsed: max(0, time - transition.start))
                }
                if let kind = transition.motion {
                    return .motion(
                        kind, from: transition.from.content, to: transition.to.content, progress: max(0, progress))
                }
                return .dissolve(
                    from: transition.from.content,
                    to: transition.to.content,
                    t: smoothstep(progress)
                )
            }
            return transition.to.content.map { .steady($0) } ?? .nothing
        }
        if let morph, !morph.isDone(at: time), let content = shown.content {
            return .morph(content, rect: morph.rect(at: time))
        }
        return shown.content.map { .steady($0) } ?? .nothing
    }
}
