import Foundation

/// Người điều Sân khấu (TZ.8 + TZ.12 đợt 1b, `plans/giai-doan-1b/TZ.8-TZ.12-giao-som.md` L2): nối danh sách người dự
/// của Cầu nối và lệnh của người trực vào ``StageState``, giải bố cục và giữ lần chuyển đang chạy.
///
/// Hàm thuần của thời gian: mọi thao tác nhận `now` (đồng hồ của vòng dựng hình), nên test trên Linux bằng đồng hồ giả.
/// Bộ dựng (TZ.11) chỉ đọc ``transition`` rồi `sample(at:)` ở `targetPresentationTimestamp`; giao diện chỉ gọi
/// ``perform(_:at:)``. Chỉ khi ô đích đổi thật thì mới tạo lần chuyển mới (danh sách người dự gửi lại y hệt không làm
/// khung giật về đầu), và lần chuyển mới đi tiếp từ dáng hiện tại của lần đang chạy.
public struct StageDirector: Sendable, Equatable {
    /// Lệnh của người trực từ ô Zoom, Bảng Sân khấu, phím tắt.
    public enum Command: Sendable, Hashable {
        case setLayout(StageLayoutKind)
        /// Bấm khung người: lên tiêu điểm; bấm lại người đang là tiêu điểm duy nhất thì về Lưới.
        case tap(StageTileID)
        /// Thêm hoặc bỏ một người khỏi nhóm tiêu điểm (⇧ bấm, "Thêm vào tiêu điểm").
        case toggleSpotlight(StageTileID)
        case clearSpotlight
        case setHidden(StageTileID, Bool)
        case move(StageTileID, to: Int)
        /// Kéo khung thả lên khung khác: nhận chỗ của khung đó.
        case moveOnto(StageTileID, StageTileID)
        /// Đổi tên hiện; `nil` là về tên Zoom.
        case rename(StageTileID, String?)
        case lock
        case unlock
        case showGridPage(Int)
        case showStripPage(Int)
        /// Lướt trang theo bước (`+1`, `-1`) của bố cục đang dùng: Lưới lướt trang lưới, Tiêu điểm kèm dải lướt dải.
        case stepPage(Int)
        case setHidesNoVideo(Bool)
        /// Người tắt camera ở Lưới: `true` thành hàng thẻ tên ở dưới (mặc định), `false` ở trong lưới như mọi người.
        case setRowsNoVideo(Bool)
        case setFollowsSpeaker(Bool)
        case setStripEdge(StageStripEdge)
        case apply(StagePreset)
    }

    public private(set) var state: StageState
    /// Vùng xem chính được giao (điểm ảnh của texture Sân khấu).
    public private(set) var area: PixelRect
    public var timing: StageTiming
    public var parameters: StageLayoutParameters
    /// Lần chuyển đang chạy hoặc đã đứng yên; bộ dựng lấy mẫu từ đây.
    public private(set) var transition: StageTransition

    public init(
        area: PixelRect, state: StageState = StageState(), timing: StageTiming = .standard,
        parameters: StageLayoutParameters = .standard, now: Duration = .zero
    ) {
        self.state = state
        self.area = area
        self.timing = timing
        self.parameters = parameters
        let frame = StageLayoutSolver.solve(state, in: area, parameters: parameters)
        transition = StageTransition(resting: frame, at: now, parameters: parameters)
    }

    /// Ô đích hiện tại (sau khi lần chuyển xong).
    public var frame: StageFrame { transition.frame }

    // MARK: Đầu vào

    /// Danh sách người dự và người nói mới từ Cầu nối. `true` khi ô đích đổi (đã tạo lần chuyển mới).
    @discardableResult
    public mutating func update(
        roster: ZoomRoster, speaker: UInt32?, excluded: Set<UInt32> = [], at now: Duration
    ) -> Bool {
        state.update(roster: roster, speaker: speaker, excluded: excluded)
        return resolve(at: now)
    }

    /// Lệnh của người trực. `true` khi ô đích đổi.
    @discardableResult
    public mutating func perform(_ command: Command, at now: Duration) -> Bool {
        switch command {
        case .setLayout(let layout):
            state.layout = layout
            if layout == .grid {
                state.clearSpotlight()
            }
        case .tap(let id):
            let isOnlyFocus = state.spotlit == [id] && state.layout != .grid && state.layout != .shareWithSpeaker
            if isOnlyFocus {
                state.clearSpotlight()
            } else {
                state.spotlight(id)
            }
        case .toggleSpotlight(let id):
            state.toggleSpotlight(id)
            if state.spotlit.isEmpty {
                state.clearSpotlight()
            } else if state.layout == .grid {
                state.layout = state.spotlit.count > 1 ? .sideBySide : .spotlightStrip
            }
        case .clearSpotlight:
            state.clearSpotlight()
        case .setHidden(let id, let isHidden):
            state.setHidden(id, isHidden)
        case .move(let id, let index):
            state.move(id, to: index)
        case .moveOnto(let id, let target):
            state.move(id, onto: target)
        case .rename(let id, let name):
            state.rename(id, to: name)
        case .lock:
            state.lock()
        case .unlock:
            state.unlock()
        case .showGridPage(let page):
            state.showGridPage(page)
        case .showStripPage(let page):
            state.showStripPage(page)
        case .stepPage(let step):
            let current = frame
            // L11: kẹp theo số trang đang có, bấm quá trang cuối không tăng số trang lưu.
            func clamp(_ index: Int, _ count: Int) -> Int { min(max(0, index + step), max(count - 1, 0)) }
            if state.layout == .spotlightStrip {
                state.showStripPage(clamp(current.stripPage.index, current.stripPage.count))
            } else if state.layout == .grid, current.gridPage.count <= 1, current.stripPage.count > 1 {
                // Lưới vừa một trang, hàng thẻ tên người tắt camera nhiều trang: lật hàng thẻ (L7).
                state.showStripPage(clamp(current.stripPage.index, current.stripPage.count))
            } else {
                state.showGridPage(clamp(current.gridPage.index, current.gridPage.count))
            }
        case .setHidesNoVideo(let value):
            state.hidesNoVideo = value
        case .setRowsNoVideo(let value):
            state.rowsNoVideo = value
        case .setFollowsSpeaker(let value):
            state.followsSpeaker = value
        case .setStripEdge(let edge):
            state.stripEdge = edge
        case .apply(let preset):
            state.apply(preset)
        }
        return resolve(at: now)
    }

    /// Vùng được giao đổi (đổi Cảnh đầu ra, đổi cỡ vùng): nhảy thẳng tới dáng mới, không trôi.
    public mutating func resize(to area: PixelRect, at now: Duration) {
        guard area != self.area else {
            return
        }
        self.area = area
        let frame = StageLayoutSolver.solve(state, in: area, parameters: parameters)
        transition = StageTransition(resting: frame, at: now, parameters: parameters)
    }

    /// Sân khấu vừa lên LED: các khung tụ lại từ ngoài vào và rõ dần theo kiểu, tốc độ đang chọn (Mờ chéo thì chỉ rõ
    /// dần, Cắt thì hiện ngay). Ô đích không đổi.
    public mutating func replayEntrance(at now: Duration) {
        transition = StageTransition.make(from: nil, to: frame, at: now, timing: timing, parameters: parameters)
    }

    /// Sân khấu sắp rời LED: các khung tản ra và mờ hẳn theo kiểu, tốc độ đang chọn. Trả số giây của hiệu ứng (0 khi
    /// kiểu Cắt) để người gọi gỡ Sân khấu khỏi LED sau chừng đó.
    @discardableResult
    public mutating func playExit(at now: Duration) -> Double {
        transition = StageTransition.exit(from: transition, at: now, timing: timing, parameters: parameters)
        return (transition.end - transition.start).stageSeconds
    }

    /// Sau khi đã gỡ khỏi LED: về đứng yên ở ô đích (ô Zoom thu nhỏ, Bảng Sân khấu lại thấy đủ khung).
    public mutating func settle(at now: Duration) {
        transition = StageTransition(resting: frame, at: now, parameters: parameters)
    }

    /// Đổi nhịp (Cài đặt): áp từ lần chuyển sau.
    public mutating func setPace(_ pace: StagePace) {
        timing.pace = pace
    }

    /// Chuyển động và khe giữa ô người trực chọn ở Bảng Sân khấu. Nhịp và kiểu áp từ lần chuyển sau; khe đổi thì các
    /// ô trôi (hay mờ, cắt theo kiểu mới) tới chỗ mới ngay. `true` khi ô đích đổi.
    @discardableResult
    public mutating func setMotion(_ motion: StageMotion, at now: Duration) -> Bool {
        timing = motion.applied(to: timing)
        parameters = motion.applied(to: parameters)
        return resolve(at: now)
    }

    // MARK: Luồng cần nhận

    /// Luồng hình cần nhận lúc `now` cho ``ZoomSubscriptionPlanner``: ô đích của bố cục mới (khung sắp lớn lên được
    /// đăng ký cỡ cao ngay khi bắt đầu chuyển, mục 8.3), cộng các khung còn đang trên đường ra ở cỡ lưới để không mất
    /// hình giữa chừng.
    public func streamDemands(at now: Duration, maximum: ZoomResolution = .p720) -> [ZoomStreamDemand] {
        var demands = frame.streamDemands(maximum: maximum)
        guard !transition.isSettled(at: now) else {
            return demands
        }
        let wanted = Set(demands.map(\.target))
        var leaving: Set<StageTileID> = []
        for visual in transition.sample(at: now) where !wanted.contains(visual.id) {
            guard leaving.insert(visual.id).inserted else {
                continue
            }
            demands.append(ZoomStreamDemand(target: visual.id, resolution: .p180, placement: .grid))
        }
        return demands
    }

    // MARK: Giải

    private mutating func resolve(at now: Duration) -> Bool {
        let next = StageLayoutSolver.solve(state, in: area, parameters: parameters)
        guard next != transition.frame else {
            return false
        }
        transition = StageTransition.make(from: transition, to: next, at: now, timing: timing, parameters: parameters)
        return true
    }
}
