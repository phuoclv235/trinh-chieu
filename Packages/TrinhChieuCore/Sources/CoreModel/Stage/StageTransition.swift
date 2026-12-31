import Foundation

/// Nhịp chuyển của Sân khấu (Cài đặt): Cắt ngay, Nhanh 0,25 giây, Mượt 0,45 giây (mặc định), Chậm 0,7 giây.
public enum StagePace: String, Sendable, Hashable, Codable, CaseIterable {
    case cut
    case fast
    case smooth
    case slow

    public var seconds: Double {
        switch self {
        case .cut:
            return 0
        case .fast:
            return 0.25
        case .smooth:
            return 0.45
        case .slow:
            return 0.7
        }
    }
}

/// Con số chuyển động của Sân khấu (`TZ.10-san-khau-zoom.md` mục 3.3b): nhẹ nhàng, chỉ trôi, đổi cỡ, mờ; không nảy,
/// không vượt quá đích. Mặc định là đề xuất để dựng mẫu, nhịp cuối cùng do Phuoc duyệt trên mẫu chuyển động.
public struct StageTiming: Sendable, Hashable {
    public var pace: StagePace
    /// Khung ra hay bị ẩn: mờ và thu về ``enterScale`` trong chừng này (không quá nhịp chuyển).
    public var leaveSeconds: Double
    /// Khung mới vào: mờ rõ dần trong chừng này (không quá nhịp chuyển).
    public var enterSeconds: Double
    /// Lệch nhịp giữa các khung cùng ra hay cùng vào, để thấy có thứ tự.
    public var staggerStep: Double
    /// Tổng lệch nhịp tối đa (nhiều khung thì mỗi bước ngắn lại).
    public var staggerTotal: Double
    /// Lướt trang lưới: cả trang trôi ngang trong chừng này, trang cũ mờ dần.
    public var pageSlideSeconds: Double
    /// Nhấn người nói: vào nhanh, ra chậm.
    public var emphasisInSeconds: Double
    public var emphasisOutSeconds: Double
    /// Cỡ lúc bắt đầu vào và lúc ra hết, 0,9 đến 1.
    public var enterScale: Double
    /// Tụ lại: khung xa tâm nhất xuất phát cách chỗ của nó chừng này bề rộng vùng.
    public var gatherDrift: Double
    /// Kiểu Mờ chéo (``StageMotionStyle/crossfade``): khung đổi chỗ mờ ở ô cũ rồi hiện ở ô mới, không trôi; lướt
    /// trang và tụ lại cũng chỉ mờ.
    public var crossfades = false
    /// Nảy nhẹ khi Sân khấu hiện ra (Phuoc 2026-12-11): khung lớn dần từ ``bounceScale`` và vượt đích chừng 1% rồi
    /// về đúng cỡ. Mặc định tắt (giữ bất biến khe hở); kiểu Trượt của Bảng Sân khấu bật.
    public var bounces = false
    /// Cỡ lúc bắt đầu tụ lại khi nảy.
    public static let bounceScale = 0.88
    /// Khung người tắt camera thu về thẻ tên (hay thẻ phóng ra khi bật lại) trong chừng này, không quá nhịp chung.
    public static let cardSwapSeconds = 0.25

    public init(
        pace: StagePace = .smooth, leaveSeconds: Double = 0.2, enterSeconds: Double = 0.3, staggerStep: Double = 0.04,
        staggerTotal: Double = 0.2, pageSlideSeconds: Double = 0.5, emphasisInSeconds: Double = 0.3,
        emphasisOutSeconds: Double = 0.6, enterScale: Double = 0.96, gatherDrift: Double = 0.06
    ) {
        self.pace = pace
        self.leaveSeconds = Self.clamp(leaveSeconds, 0...2, fallback: 0.2)
        self.enterSeconds = Self.clamp(enterSeconds, 0...2, fallback: 0.3)
        self.staggerStep = Self.clamp(staggerStep, 0...0.2, fallback: 0.04)
        self.staggerTotal = Self.clamp(staggerTotal, 0...1, fallback: 0.2)
        self.pageSlideSeconds = Self.clamp(pageSlideSeconds, 0...2, fallback: 0.5)
        self.emphasisInSeconds = Self.clamp(emphasisInSeconds, 0...2, fallback: 0.3)
        self.emphasisOutSeconds = Self.clamp(emphasisOutSeconds, 0...2, fallback: 0.6)
        self.enterScale = Self.clamp(enterScale, 0.9...1, fallback: 0.96)
        self.gatherDrift = Self.clamp(gatherDrift, 0...0.2, fallback: 0.06)
    }

    public static let standard = StageTiming()

    private static func clamp(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else {
            return fallback
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Một khung người tại một thời điểm, để bộ dựng vẽ.
public struct StageVisual: Sendable, Hashable {
    public var id: StageTileID
    /// Đã tính phóng của người nói và cỡ lúc vào, ra. Lúc tụ lại hay lướt trang có thể ra ngoài vùng: bộ dựng cắt theo
    /// vùng (mặt dựng Sân khấu đúng bằng vùng), nên không bao giờ vẽ vào phần khuất.
    public var rect: PixelRect
    public var opacity: Double
    /// 1 là sáng bình thường; khung khác khi có người nói ở Lưới tối dần về ``StageLayoutParameters/othersBrightness``.
    public var brightness: Double
    /// 0...1: độ đậm của viền người nói.
    public var emphasis: Double
    public var role: StageTarget.Role
    /// Khung đang phóng lên hay thu về tiêu điểm: vẽ trên cùng, được phép đi qua khung khác.
    public var isFocus: Bool
}

/// Chuyển động giữa hai lần giải bố cục (TZ.10): hàm thuần của thời gian, kiểm được bằng đồng hồ giả. Bộ dựng chỉ gọi
/// ``sample(at:)`` với mốc trình chiếu của khung sắp vẽ (`targetPresentationTimestamp`).
///
/// Ba pha nối nhau, pha trống thì bỏ qua: (1) khung ra mờ và thu nhẹ tại chỗ, lệch nhịp; (2) khung còn lại trôi tới ô
/// mới cùng một đường cong, khung tiêu điểm đi trên cùng; (3) khung mới mờ rõ dần tại ô của nó.
///
/// **Bất biến không chồng lấn** (có test): ngoài khung tiêu điểm, không hai khung đang hiện nào giao nhau ở bất kỳ thời
/// điểm nào, kể cả khi người nói được phóng. Trước khi chạy, mọi đường trôi được kiểm chính xác (vị trí tuyến tính theo
/// tiến độ chung nên khoảng va chạm tính được bằng công thức); khung nào phải đi qua khung khác thì không trôi mà mờ
/// chéo tại chỗ: mờ hẳn ở ô cũ trong nửa đầu nhịp, rồi rõ dần ở ô mới trong nửa sau.
///
/// Đang chuyển mà có lệnh mới thì chuyển hướng từ đúng vị trí, độ mờ, độ nhấn đang hiện, không giật về đầu.
public struct StageTransition: Sendable, Hashable {
    /// Đích của lần chuyển này.
    public let frame: StageFrame
    public let start: Duration
    public let end: Duration
    let tracks: [StageTrack]
    let speakerScale: Double
    private let startSeconds: Double

    private init(frame: StageFrame, start: Duration, length: Double, tracks: [StageTrack], speakerScale: Double) {
        self.frame = frame
        self.start = start
        self.startSeconds = start.stageSeconds
        self.end = start + .seconds(max(0, length))
        self.tracks = tracks
        self.speakerScale = speakerScale
    }

    /// Sân khấu đứng yên ở `frame` (lần dựng đầu với nhịp Cắt ngay, hay sau khi khôi phục).
    public init(resting frame: StageFrame, at now: Duration = .zero, parameters: StageLayoutParameters = .standard) {
        let tracks = frame.targets.map { target in
            StageTrack.fixed(target, pose: StagePose(target: target))
        }
        self.init(frame: frame, start: now, length: 0, tracks: tracks, speakerScale: parameters.speakerScale)
    }

    public func isSettled(at now: Duration) -> Bool {
        now >= end
    }

    /// Các khung đang hiện lúc `now`, theo thứ tự vẽ: khung thường trước, khung tiêu điểm sau cùng.
    public func sample(at now: Duration) -> [StageVisual] {
        let time = now.stageSeconds - startSeconds
        var regular: [StageVisual] = []
        var focus: [StageVisual] = []
        for track in tracks {
            let pose = track.pose(at: time)
            guard pose.opacity > Self.visibleOpacity else {
                continue
            }
            let factor = pose.scale * (1 + (speakerScale - 1) * pose.emphasis)
            let visual = StageVisual(
                id: track.id, rect: pose.base.scaled(by: factor), opacity: pose.opacity,
                brightness: pose.brightness, emphasis: pose.emphasis, role: track.role, isFocus: track.isFocus)
            if track.isFocus {
                focus.append(visual)
            } else {
                regular.append(visual)
            }
        }
        return regular + focus
    }

    static let visibleOpacity = 0.0005

    /// Dáng hiện tại của từng khung lúc `now`, làm điểm xuất phát khi chuyển hướng. Khung đang mờ chéo thì lấy bóng
    /// đang rõ hơn.
    func currentPoses(at now: Duration) -> [StageTileID: (pose: StagePose, role: StageTarget.Role)] {
        let time = now.stageSeconds - startSeconds
        var result: [StageTileID: (pose: StagePose, role: StageTarget.Role)] = [:]
        for track in tracks {
            let pose = track.pose(at: time)
            guard pose.opacity > Self.visibleOpacity else {
                continue
            }
            if let existing = result[track.id], existing.pose.opacity >= pose.opacity {
                continue
            }
            result[track.id] = (pose, track.role)
        }
        return result
    }

    // MARK: Lập chuyển động

    /// Chuyển từ dáng đang hiện của `previous` lúc `now` tới `frame`. `previous` là `nil` (Sân khấu vừa hiện) thì các
    /// khung tụ lại: trôi nhẹ từ ngoài vào theo tia từ tâm vùng, mờ rõ dần.
    public static func make(
        from previous: StageTransition?, to frame: StageFrame, at now: Duration, timing: StageTiming = .standard,
        parameters: StageLayoutParameters = .standard
    ) -> StageTransition {
        let starts = previous?.currentPoses(at: now) ?? [:]
        var builder = StageTransitionBuilder(
            frame: frame, starts: starts, timing: timing, speakerScale: parameters.speakerScale)
        if starts.isEmpty {
            builder.gather()
        } else if let previous, !timing.crossfades, isPageTurn(from: previous, to: frame, at: now) {
            builder.pageTurn(forward: frame.gridPage.index > previous.frame.gridPage.index)
        } else {
            builder.general()
        }
        let length = builder.tracks.map(\.finish).max() ?? 0
        return StageTransition(
            frame: frame, start: now, length: length, tracks: builder.tracks, speakerScale: parameters.speakerScale)
    }

    /// Sân khấu rời LED: từ dáng đang hiện lúc `now`, các khung tản ra và mờ hẳn. Ô đích giữ nguyên để luồng hình
    /// không bị huỷ đăng ký giữa chừng.
    public static func exit(
        from previous: StageTransition, at now: Duration, timing: StageTiming = .standard,
        parameters: StageLayoutParameters = .standard
    ) -> StageTransition {
        var builder = StageTransitionBuilder(
            frame: previous.frame, starts: previous.currentPoses(at: now), timing: timing,
            speakerScale: parameters.speakerScale)
        builder.scatter()
        let length = builder.tracks.map(\.finish).max() ?? 0
        return StageTransition(
            frame: previous.frame, start: now, length: length, tracks: builder.tracks,
            speakerScale: parameters.speakerScale)
    }

    private static func isPageTurn(from previous: StageTransition, to frame: StageFrame, at now: Duration) -> Bool {
        previous.isSettled(at: now) && previous.frame.layout == .grid && frame.layout == .grid
            && previous.frame.area == frame.area && previous.frame.gridPage.index != frame.gridPage.index
    }
}

// MARK: - Phần trong

/// Dáng của một khung: ô gốc (chưa phóng), độ mờ, cỡ vào ra, độ nhấn, độ sáng.
struct StagePose: Sendable, Hashable {
    var base: PixelRect
    var opacity: Double
    var scale: Double
    var emphasis: Double
    var brightness: Double

    init(base: PixelRect, opacity: Double, scale: Double, emphasis: Double, brightness: Double) {
        self.base = base
        self.opacity = opacity
        self.scale = scale
        self.emphasis = emphasis
        self.brightness = brightness
    }

    init(target: StageTarget) {
        self.init(base: target.rect, opacity: 1, scale: 1, emphasis: target.emphasis, brightness: target.brightness)
    }
}

/// Một đường của một khung (một khung đang mờ chéo có hai đường: bóng ở ô cũ và khung ở ô mới).
struct StageTrack: Sendable, Hashable {
    var id: StageTileID
    var role: StageTarget.Role
    var isFocus = false
    var from: PixelRect
    var to: PixelRect
    var moveStart = 0.0
    var moveSeconds = 0.0
    var opacityFrom: Double
    var opacityTo: Double
    var fadeStart = 0.0
    var fadeSeconds = 0.0
    var scaleFrom: Double
    var scaleTo: Double
    var emphasisFrom: Double
    var emphasisTo: Double
    var emphasisSeconds = 0.0
    var brightnessFrom: Double
    var brightnessTo: Double
    var brightnessSeconds = 0.0
    /// Cỡ đi theo đường cong có nảy nhẹ (``StageTiming/bounces``).
    var scaleBounces = false
    /// Đường trôi vượt đích rất nhẹ rồi về (khung phóng lên tiêu điểm khi ``StageTiming/bounces``).
    var moveBounces = false

    /// Lúc mọi thứ của đường này đã tới đích (giây, tính từ đầu lần chuyển).
    var finish: Double {
        max(moveStart + moveSeconds, fadeStart + fadeSeconds, emphasisSeconds, brightnessSeconds)
    }

    static func fixed(_ target: StageTarget, pose: StagePose) -> StageTrack {
        StageTrack(
            id: target.id, role: target.role, from: pose.base, to: pose.base, opacityFrom: pose.opacity,
            opacityTo: pose.opacity, scaleFrom: pose.scale, scaleTo: pose.scale, emphasisFrom: pose.emphasis,
            emphasisTo: pose.emphasis, brightnessFrom: pose.brightness, brightnessTo: pose.brightness)
    }

    func pose(at time: Double) -> StagePose {
        let move =
            moveBounces
            ? Self.bounced(time, moveStart, moveSeconds, overshoot: Self.focusOvershoot)
            : Self.eased(time, moveStart, moveSeconds)
        let fade = Self.eased(time, fadeStart, fadeSeconds)
        let scaleProgress = scaleBounces ? Self.bounced(time, fadeStart, fadeSeconds) : fade
        let emphasis = Self.eased(time, 0, emphasisSeconds)
        let brightness = Self.eased(time, 0, brightnessSeconds)
        return StagePose(
            base: moveBounces ? from.overshooting(to: to, move) : from.interpolated(to: to, move),
            opacity: Self.mix(opacityFrom, opacityTo, fade),
            scale: Self.mix(scaleFrom, scaleTo, scaleProgress),
            emphasis: Self.mix(emphasisFrom, emphasisTo, emphasis),
            brightness: Self.mix(brightnessFrom, brightnessTo, brightness))
    }

    static func mix(_ from: Double, _ to: Double, _ progress: Double) -> Double {
        from + (to - from) * progress
    }

    /// Tiến độ đã qua đường cong ease-out mềm (bậc ba): không vượt quá đích, không nảy.
    static func eased(_ time: Double, _ start: Double, _ seconds: Double) -> Double {
        guard time.isFinite else {
            return 1
        }
        guard seconds > 0 else {
            return time >= start ? 1 : 0
        }
        return ease(min(max((time - start) / seconds, 0), 1))
    }

    /// Tiến độ có nảy nhẹ (ease-out-back): vượt đích chừng 10% quãng rồi về, chỉ dùng cho cỡ khi tụ lại.
    static func bounced(
        _ time: Double, _ start: Double, _ seconds: Double, overshoot: Double = 1.70158
    ) -> Double {
        guard time.isFinite, seconds > 0 else {
            return time >= start ? 1 : 0
        }
        let progress = min(max((time - start) / seconds, 0), 1)
        let rest = progress - 1
        return 1 + (overshoot + 1) * rest * rest * rest + overshoot * rest * rest
    }

    /// Độ nảy của khung phóng lên tiêu điểm: vượt chừng 1,25% quãng (ô 350 điểm phóng lên 1.920 điểm thì vượt
    /// khoảng 20 điểm), nhẹ hơn nhiều so với lúc tụ lại vì quãng đi dài.
    static let focusOvershoot = 0.6

    static func ease(_ progress: Double) -> Double {
        let rest = 1 - progress
        return 1 - rest * rest * rest
    }
}

/// Dựng các đường cho một lần chuyển; độ dài lần chuyển là lúc đường xong muộn nhất.
struct StageTransitionBuilder {
    let frame: StageFrame
    let starts: [StageTileID: (pose: StagePose, role: StageTarget.Role)]
    let timing: StageTiming
    let speakerScale: Double
    private(set) var tracks: [StageTrack] = []

    init(
        frame: StageFrame, starts: [StageTileID: (pose: StagePose, role: StageTarget.Role)], timing: StageTiming,
        speakerScale: Double
    ) {
        self.frame = frame
        self.starts = starts
        self.timing = timing
        self.speakerScale = speakerScale
    }

    private var pace: Double {
        timing.pace.seconds
    }

    private func stagger(_ count: Int) -> Double {
        guard count > 1, pace > 0 else {
            return 0
        }
        return min(timing.staggerStep, timing.staggerTotal / Double(count - 1))
    }

    // MARK: Tụ lại

    /// Mọi khung cùng đi theo một phép giãn quanh tâm vùng (chỉ dời tâm, giữ cỡ): khung xa tâm nhất lùi ra
    /// ``StageTiming/gatherDrift`` bề rộng vùng. Phép giãn với hệ số ≥ 1 chỉ làm khe hở rộng thêm, nên không hai khung
    /// nào giao nhau và khe hở không bao giờ nhỏ hơn khe hở đích.
    mutating func gather() {
        let area = frame.area
        let centerX = area.x + area.width / 2
        let centerY = area.y + area.height / 2
        var farthest = 0.0
        for target in frame.targets {
            let dx = target.rect.x + target.rect.width / 2 - centerX
            let dy = target.rect.y + target.rect.height / 2 - centerY
            farthest = max(farthest, hypot(dx, dy))
        }
        let factor = farthest > 0.5 ? 1 + timing.gatherDrift * area.width / farthest : 1
        for target in frame.targets {
            var from = target.rect
            from.x = centerX + (target.rect.x + target.rect.width / 2 - centerX) * factor - target.rect.width / 2
            from.y = centerY + (target.rect.y + target.rect.height / 2 - centerY) * factor - target.rect.height / 2
            var track = StageTrack.fixed(target, pose: StagePose(target: target))
            track.from = timing.crossfades ? target.rect : from
            track.moveSeconds = pace
            track.opacityFrom = 0
            track.fadeSeconds = pace
            track.scaleFrom = timing.enterScale
            if timing.bounces, !timing.crossfades {
                track.scaleFrom = StageTiming.bounceScale
                track.scaleBounces = true
            }
            tracks.append(track)
        }
    }

    // MARK: Tản ra

    /// Ngược với tụ lại, khi Sân khấu rời LED: mọi khung đang hiện trôi ra theo tia từ tâm vùng (phép giãn, không chồng
    /// nhau), thu nhỏ và mờ hẳn. Mờ chéo thì chỉ mờ tại chỗ.
    mutating func scatter() {
        let area = frame.area
        let centerX = area.x + area.width / 2
        let centerY = area.y + area.height / 2
        var farthest = 0.0
        for start in starts.values {
            let rect = start.pose.base
            farthest = max(farthest, hypot(rect.x + rect.width / 2 - centerX, rect.y + rect.height / 2 - centerY))
        }
        let factor = farthest > 0.5 ? 1 + timing.gatherDrift * area.width / farthest : 1
        for (id, start) in starts.sorted(by: { $0.key < $1.key }) {
            let rect = start.pose.base
            var track = StageTrack.fixed(StageTarget(id: id, rect: rect, role: start.role), pose: start.pose)
            if !timing.crossfades {
                track.to.x = centerX + (rect.x + rect.width / 2 - centerX) * factor - rect.width / 2
                track.to.y = centerY + (rect.y + rect.height / 2 - centerY) * factor - rect.height / 2
            }
            track.moveSeconds = pace
            track.opacityTo = 0
            track.scaleTo = timing.enterScale
            track.fadeSeconds = pace
            tracks.append(track)
        }
    }

    // MARK: Lướt trang

    /// Cả trang cũ trôi ra một phía và mờ dần, trang mới trôi vào từ phía kia; hai trang luôn cách nhau đúng một bề
    /// rộng vùng nên không chồng nhau.
    mutating func pageTurn(forward: Bool) {
        let seconds = pace > 0 ? timing.pageSlideSeconds : 0
        let shift = (forward ? 1.0 : -1.0) * frame.area.width
        for (id, start) in starts.sorted(by: { $0.key < $1.key }) {
            var track = StageTrack.fixed(
                StageTarget(id: id, rect: start.pose.base, role: start.role), pose: start.pose)
            track.to.x -= shift
            track.moveSeconds = seconds
            track.opacityTo = 0
            track.fadeSeconds = seconds
            tracks.append(track)
        }
        for target in frame.targets {
            var track = StageTrack.fixed(target, pose: StagePose(target: target))
            track.from.x += shift
            track.moveSeconds = seconds
            tracks.append(track)
        }
    }

    // MARK: Chuyển thường

    mutating func general() {
        let targetIDs = Set(frame.targets.map(\.id))

        // Pha 1: khung ra.
        let leaving = starts.filter { !targetIDs.contains($0.key) }.sorted { lhs, rhs in
            Self.readingOrder(lhs.value.pose.base, rhs.value.pose.base, lhs.key, rhs.key)
        }
        let leaveSeconds = min(timing.leaveSeconds, pace)
        let leaveStep = stagger(leaving.count)
        for (offset, entry) in leaving.enumerated() {
            var track = StageTrack.fixed(
                StageTarget(id: entry.key, rect: entry.value.pose.base, role: entry.value.role), pose: entry.value.pose)
            track.opacityTo = 0
            track.scaleTo = timing.enterScale
            track.fadeStart = Double(offset) * leaveStep
            track.fadeSeconds = leaveSeconds
            tracks.append(track)
        }
        let moveStart = leaving.isEmpty ? 0 : leaveStep * Double(leaving.count - 1) + leaveSeconds

        // Pha 2: khung còn lại tới ô mới.
        var statics: [StageTarget] = []
        var focus: [StageTarget] = []
        var candidates: [StageTarget] = []
        var entering: [StageTarget] = []
        var cardSwaps: [StageTarget] = []
        for target in frame.targets {
            guard let start = starts[target.id] else {
                entering.append(target)
                continue
            }
            if start.pose.base.isClose(to: target.rect) {
                statics.append(target)
            } else if (start.role == .nameCard) != (target.role == .nameCard) {
                cardSwaps.append(target)
            } else if (start.role == .main) != (target.role == .main) {
                focus.append(target)
            } else {
                candidates.append(target)
            }
        }
        var (movers, faders) = resolveCrossings(candidates: candidates, statics: statics)
        if timing.crossfades {
            // Mờ chéo: không khung nào trôi, kể cả khung đổi vai tiêu điểm.
            faders += movers + focus + cardSwaps
            movers = []
            focus = []
            cardSwaps = []
        }
        // Tắt camera (hình thu về thẻ tên) hay bật lại (thẻ phóng ra thành khung): đi ngay, không chờ pha ra, nhanh hơn
        // nhịp chung và trên cùng như khung tiêu điểm (được đi qua khung khác). Phuoc 2026-12-31: "tôi muốn chuyển liền,
        // animation thu nhỏ nhanh màn thành thẻ".
        let swapSeconds = min(pace, StageTiming.cardSwapSeconds)
        for target in cardSwaps {
            appendSettling(target, moveStart: 0, moveSeconds: swapSeconds, isFocus: true)
        }
        let moves = !(focus.isEmpty && movers.isEmpty && faders.isEmpty)
        let moveSeconds = moves ? pace : 0

        for target in statics {
            appendSettling(target, moveStart: 0, moveSeconds: moveSeconds, isFocus: false)
        }
        for target in movers {
            appendSettling(target, moveStart: moveStart, moveSeconds: moveSeconds, isFocus: false)
        }
        for target in focus {
            appendSettling(target, moveStart: moveStart, moveSeconds: moveSeconds, isFocus: true)
        }
        for target in faders {
            appendCrossfade(target, moveStart: moveStart, moveSeconds: moveSeconds)
        }
        let enterStart = moveStart + moveSeconds

        // Pha 3: khung mới.
        let enterSeconds = min(timing.enterSeconds, pace)
        let enterStep = stagger(entering.count)
        let orderedEntering = entering.sorted { Self.readingOrder($0.rect, $1.rect, $0.id, $1.id) }
        for (offset, target) in orderedEntering.enumerated() {
            var track = StageTrack.fixed(target, pose: StagePose(target: target))
            track.opacityFrom = 0
            track.scaleFrom = timing.enterScale
            track.fadeStart = enterStart + Double(offset) * enterStep
            track.fadeSeconds = enterSeconds
            tracks.append(track)
        }
    }

    /// Khung có sẵn đi (hay đứng) tới ô đích, rõ hẳn, về cỡ chuẩn; độ nhấn và độ sáng đổi dần.
    private mutating func appendSettling(
        _ target: StageTarget, moveStart: Double, moveSeconds: Double, isFocus: Bool
    ) {
        guard let start = starts[target.id] else {
            return
        }
        var track = StageTrack.fixed(target, pose: start.pose)
        track.isFocus = isFocus
        // Phóng lên tiêu điểm (khung lớn dần) thì nảy nhẹ khi tới nơi; thu về ô cũ thì êm, không nảy.
        track.moveBounces = isFocus && timing.bounces && target.role == .main
        track.to = target.rect
        track.moveStart = moveStart
        track.moveSeconds = moveSeconds
        if moveSeconds == 0, start.pose.base != target.rect {
            // Lệch dưới nửa điểm ảnh (đang dừng giữa một lần chuyển): trôi nốt cho liền mạch, không nhảy.
            track.moveStart = 0
            track.moveSeconds = pace
        }
        track.opacityTo = 1
        track.scaleTo = 1
        track.fadeStart = moveStart
        track.fadeSeconds = moveSeconds > 0 ? moveSeconds : (start.pose.opacity < 1 ? pace : 0)
        applyEmphasis(&track, from: start.pose, to: target)
        tracks.append(track)
    }

    /// Mờ chéo tại chỗ: bóng ở ô cũ mờ hẳn trong nửa đầu, khung ở ô mới rõ dần trong nửa sau.
    private mutating func appendCrossfade(_ target: StageTarget, moveStart: Double, moveSeconds: Double) {
        guard let start = starts[target.id] else {
            return
        }
        let half = moveSeconds / 2
        var ghost = StageTrack.fixed(
            StageTarget(id: target.id, rect: start.pose.base, role: start.role), pose: start.pose)
        ghost.opacityTo = 0
        ghost.scaleTo = timing.enterScale
        ghost.fadeStart = moveStart
        ghost.fadeSeconds = half
        tracks.append(ghost)

        var track = StageTrack.fixed(target, pose: StagePose(target: target))
        track.opacityFrom = 0
        track.scaleFrom = timing.enterScale
        track.fadeStart = moveStart + half
        track.fadeSeconds = half
        applyEmphasis(&track, from: start.pose, to: target)
        tracks.append(track)
    }

    private func applyEmphasis(_ track: inout StageTrack, from pose: StagePose, to target: StageTarget) {
        let animated = pace > 0
        track.emphasisFrom = pose.emphasis
        track.emphasisTo = target.emphasis
        if animated, pose.emphasis != target.emphasis {
            track.emphasisSeconds =
                target.emphasis > pose.emphasis ? timing.emphasisInSeconds : timing.emphasisOutSeconds
        }
        track.brightnessFrom = pose.brightness
        track.brightnessTo = target.brightness
        if animated, pose.brightness != target.brightness {
            track.brightnessSeconds =
                target.brightness < pose.brightness ? timing.emphasisInSeconds : timing.emphasisOutSeconds
        }
    }

    // MARK: Kiểm đường trôi

    /// Chia khung cần dời thành khung trôi và khung mờ chéo sao cho không đường trôi nào cắt khung khác. Lặp: khung va
    /// chạm nhiều nhất chuyển sang mờ chéo, tới khi hết va chạm.
    private func resolveCrossings(
        candidates: [StageTarget], statics: [StageTarget]
    ) -> (movers: [StageTarget], faders: [StageTarget]) {
        var movers = candidates
        var faders: [StageTarget] = []
        let half = StageTrack.ease(0.5)
        var obstacles: [StagePath] = statics.map { target in
            StagePath(fixed: target.rect, window: 0...1, inflate: growth(target))
        }
        while !movers.isEmpty {
            let paths = movers.map { target in
                StagePath(
                    from: starts[target.id]?.pose.base ?? target.rect, to: target.rect, window: 0...1,
                    inflate: growth(target))
            }
            var worst: (index: Int, hits: Int)?
            for index in paths.indices {
                var hits = 0
                for other in paths.indices where other != index && paths[index].collides(with: paths[other]) {
                    hits += 1
                }
                for obstacle in obstacles where paths[index].collides(with: obstacle) {
                    hits += 1
                }
                if hits > 0, hits > (worst?.hits ?? 0) {
                    worst = (index, hits)
                }
            }
            guard let worst else {
                break
            }
            let fader = movers.remove(at: worst.index)
            faders.append(fader)
            let old = starts[fader.id]?.pose.base ?? fader.rect
            obstacles.append(StagePath(fixed: old, window: 0...half, inflate: growth(fader)))
            obstacles.append(StagePath(fixed: fader.rect, window: half...1, inflate: growth(fader)))
        }
        return (movers, faders)
    }

    /// Cỡ phóng lớn nhất của khung trong lần chuyển: chỉ khung đang hay sắp được nhấn là người nói mới phóng.
    private func growth(_ target: StageTarget) -> Double {
        let emphasized = target.emphasis > 0 || (starts[target.id]?.pose.emphasis ?? 0) > 0
        return emphasized ? speakerScale : 1
    }

    /// Thứ tự đọc: trên xuống, trái sang; trùng thì theo mã cho tất định.
    static func readingOrder(_ lhs: PixelRect, _ rhs: PixelRect, _ lhsID: StageTileID, _ rhsID: StageTileID) -> Bool {
        if abs(lhs.y - rhs.y) > 0.5 {
            return lhs.y < rhs.y
        }
        if abs(lhs.x - rhs.x) > 0.5 {
            return lhs.x < rhs.x
        }
        return lhsID < rhsID
    }
}

/// Một ô đi tuyến tính theo tiến độ chung `u` (0...1) trong khoảng `window` của `u` mà nó còn hiện. Mọi khung của một
/// lần chuyển dùng chung đường cong thời gian, nên vị trí là tuyến tính theo `u` và khoảng va chạm của hai ô tính đúng
/// bằng bốn bất phương trình bậc nhất.
struct StagePath: Sendable, Hashable {
    var from: PixelRect
    var to: PixelRect
    var window: ClosedRange<Double>

    /// `inflate`: phóng cả hai đầu quanh tâm (cỡ lớn nhất khi được nhấn là người nói), để kiểm thận trọng.
    init(from: PixelRect, to: PixelRect, window: ClosedRange<Double>, inflate: Double) {
        self.from = from.scaled(by: inflate)
        self.to = to.scaled(by: inflate)
        self.window = window
    }

    init(fixed rect: PixelRect, window: ClosedRange<Double>, inflate: Double) {
        self.init(from: rect, to: rect, window: window, inflate: inflate)
    }

    func collides(with other: StagePath) -> Bool {
        var low = max(window.lowerBound, other.window.lowerBound)
        var high = min(window.upperBound, other.window.upperBound)
        guard low <= high else {
            return false
        }
        // Giao nhau thật khi cả bốn hiệu dương: chạm cạnh không tính.
        let gaps: [(Double, Double)] = [
            (other.from.maxX - from.x, other.to.maxX - to.x),
            (from.maxX - other.from.x, to.maxX - other.to.x),
            (other.from.maxY - from.y, other.to.maxY - to.y),
            (from.maxY - other.from.y, to.maxY - other.to.y),
        ]
        let epsilon = 1e-6
        for (start, finish) in gaps {
            let slope = finish - start
            if abs(slope) < 1e-12 {
                guard start > epsilon else {
                    return false
                }
                continue
            }
            let root = (epsilon - start) / slope
            if slope > 0 {
                low = max(low, root)
            } else {
                high = min(high, root)
            }
            guard low <= high else {
                return false
            }
        }
        return low <= high
    }
}

extension PixelRect {
    var maxX: Double {
        x + width
    }

    var maxY: Double {
        y + height
    }

    func scaled(by factor: Double) -> PixelRect {
        guard factor != 1 else {
            return self
        }
        let newWidth = width * factor
        let newHeight = height * factor
        return PixelRect(
            x: x + (width - newWidth) / 2, y: y + (height - newHeight) / 2, width: newWidth, height: newHeight)
    }

    func interpolated(to other: PixelRect, _ progress: Double) -> PixelRect {
        guard progress > 0 else {
            return self
        }
        guard progress < 1 else {
            return other
        }
        return PixelRect(
            x: x + (other.x - x) * progress, y: y + (other.y - y) * progress,
            width: width + (other.width - width) * progress, height: height + (other.height - height) * progress)
    }

    /// Như ``interpolated(to:_:)`` nhưng tiến độ được vượt 1 (đường nảy): đi quá đích rồi về. Hết đường (1) là đúng
    /// `other`.
    func overshooting(to other: PixelRect, _ progress: Double) -> PixelRect {
        guard progress != 1, progress.isFinite else {
            return progress.isFinite ? other : self
        }
        return PixelRect(
            x: x + (other.x - x) * progress, y: y + (other.y - y) * progress,
            width: width + (other.width - width) * progress, height: height + (other.height - height) * progress)
    }

    func isClose(to other: PixelRect, tolerance: Double = 0.5) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance && abs(width - other.width) <= tolerance
            && abs(height - other.height) <= tolerance
    }
}

extension Duration {
    var stageSeconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
    }
}
