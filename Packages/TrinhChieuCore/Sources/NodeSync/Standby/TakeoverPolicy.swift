import Foundation

/// Các bước nhận quyền (mục 5.3), theo đúng thứ tự làm.
public enum TakeoverStep: String, Sendable, Hashable, Codable, CaseIterable {
    /// Ghi nhiệm kỳ mới xuống đĩa. Hỏng thì dừng: không được cầm quyền khi số chưa nằm trên đĩa.
    case saveTerm
    /// Ghi ảnh chụp mới nhất và ``TakeoverMarker`` vào sổ.
    case saveState
    /// Đổi chế độ ứng dụng sang đầy đủ, đặt thư viện bản sao làm thư viện đang mở.
    case switchMode
    /// Báo Màn chắn giữ khung rồi mở lại ứng dụng.
    case relaunch
    /// Sau khi mở lại: áp ảnh chụp, không hỏi khôi phục.
    case restoreState
    case applySettings
    /// Nạp danh sách máy con đã ghép.
    case loadNodes
    /// Bật máy chủ `/node/`, quảng bá Bonjour cùng `masterID` với nhiệm kỳ mới.
    case advertise
    /// "Lệnh thiết bị khi nhận quyền" (mục 7), nếu có.
    case deviceCommand
    /// Dải "Máy này đang điều khiển…, chưa có: …".
    case report

    public static let beforeRelaunch: [TakeoverStep] = [.saveTerm, .saveState, .switchMode, .relaunch]
    public static let afterRelaunch: [TakeoverStep] = [
        .restoreState, .applySettings, .loadNodes, .advertise, .deviceCommand, .report,
    ]
}

public enum TakeoverReason: String, Sendable, Hashable, Codable {
    /// Người trực bấm "Nhận điều khiển".
    case pressed
    /// "Tự nhận sau".
    case automatic
    /// Máy chính giao quyền.
    case handover
}

/// Dấu "nhận quyền" ghi vào sổ trước khi mở lại ứng dụng. Mở lại thấy dấu này thì ``TakeoverPolicy/init(resuming:)``.
/// Đọc hỏng thì tầng ứng dụng mở như sau crash (hỏi khôi phục), nhiệm kỳ đã nằm ở tệp riêng.
public struct TakeoverMarker: Sendable, Hashable, Codable {
    public var term: Int
    public var reason: TakeoverReason
    /// Bước đã hỏng trước khi mở lại, để dải báo nói rõ thiếu gì.
    public var failed: [TakeoverStep]

    public init(term: Int, reason: TakeoverReason, failed: [TakeoverStep] = []) {
        self.term = term
        self.reason = reason
        self.failed = failed
    }

    private enum CodingKeys: String, CodingKey {
        case term
        case reason
        case failed
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        term = try container.decode(Int.self, forKey: .term)
        guard StandbyTerm.isValid(term), term > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .term, in: container, debugDescription: "nhiệm kỳ lạ")
        }
        let reasonText = (try? container.decodeIfPresent(String.self, forKey: .reason)) ?? nil
        reason = reasonText.flatMap(TakeoverReason.init(rawValue:)) ?? .pressed
        let names = ((try? container.decodeIfPresent([String].self, forKey: .failed)) ?? nil) ?? []
        failed = names.prefix(TakeoverStep.allCases.count).compactMap(TakeoverStep.init(rawValue:))
    }
}

/// Giai đoạn của máy dự phòng, lộ ra cho giao diện.
public enum TakeoverPhase: Sendable, Hashable {
    /// Máy con thường, không phải máy dự phòng.
    case inactive
    case following
    /// Dải vàng.
    case suspect
    /// Bảng lớn, chờ người trực (hay đếm ngược "Tự nhận sau").
    case asking(MasterCondition)
    /// Người trực bấm "Chưa cần": bảng lớn thu lại tới khi máy chính bình thường trở lại.
    case declined(MasterCondition)
    /// Máy chính đang giao quyền, chờ máy chính biết là đã nhận.
    case handingOver(term: Int)
    case takingOver(term: Int)
    /// Máy này đang là máy chính.
    case master(term: Int)
}

/// Máy trạng thái của máy dự phòng (mục 5.3, 5.5): "sự kiện vào, việc ra", thuần, đồng hồ đơn điệu truyền vào. Tầng ứng
/// dụng đưa ``Event/tick`` ít nhất mỗi giây một lần, đưa nhịp đang chờ vào trước, và báo xong từng
/// ``Effect/perform(_:term:)`` bằng ``Event/stepFinished(_:ok:)``.
///
/// Không máy nào tự bỏ cổng ra của mình: ở đây không có việc nào tắt hình. Bước hỏng hay quá ``stepTimeout`` thì bỏ qua
/// và đi tiếp với phần còn dùng được; riêng ghi nhiệm kỳ và mở lại ứng dụng hỏng thì về lại bảng hỏi.
public struct TakeoverPolicy: Sendable {
    public enum Event: Sendable, Hashable {
        /// `assign.standby` đổi.
        case roleChanged(isStandby: Bool)
        /// `hello` của máy chủ đang theo.
        case masterConnected(term: Int)
        /// Kết nối tới máy chính bị từ chối ngay (không phải hết giờ chờ).
        case connectionRefused
        case beat(StandbyBeat)
        /// "Tự nhận sau" (giây) từ ``StandbyNotice``; `nil` là tắt.
        case autoTakeoverChanged(Int?)
        /// Bản sao (ảnh chụp và thư viện) đủ để nhận quyền chưa. Chỉ chặn việc tự nhận và bàn giao, không chặn người trực.
        case replicaChanged(ready: Bool)
        /// Nút "Nhận điều khiển". Máy chính còn sống mà `confirmed` là `false` thì ra ``Effect/confirmTakeover``.
        case takeoverPressed(confirmed: Bool)
        /// Nút "Chưa cần".
        case declinePressed
        /// `masterNow`: giờ máy chủ ước lượng lúc nhận (``NodeClient/masterDate(now:)``); `nil` thì tính hạn từ lúc nhận.
        case handover(StandbyHandover, masterNow: Date?)
        case handoverAnswered(HandoverAnswer)
        case stepFinished(TakeoverStep, ok: Bool)
        /// Thấy một máy chủ khác cùng `masterID` (Bonjour, `GET /node/term`).
        case otherMasterSeen(term: Int)
        case tick
    }

    /// Kết quả gửi `POST /node/standby/ack` cho một lần bàn giao.
    public enum HandoverAnswer: Sendable, Hashable {
        /// `200`: máy chính biết là đã nhận.
        case accepted
        /// `409`: máy chính đã huỷ.
        case refused
        /// Lỗi mạng: thử lại tới hạn chót.
        case failed
    }

    public enum Effect: Sendable, Hashable {
        case phaseChanged(TakeoverPhase)
        /// Máy chính còn sống: hỏi xác nhận rồi mới nhận.
        case confirmTakeover
        case perform(TakeoverStep, term: Int)
        /// Gửi ``StandbyAck`` với nhiệm kỳ này và `ready` là `true`, rồi báo ``Event/handoverAnswered(_:)``.
        case answerHandover(term: Int)
        /// Không nhận bàn giao: quá hạn, máy chính huỷ, nhiệm kỳ cũ hay bản sao chưa đủ. Vẫn theo máy chính như trước.
        case handoverCancelled
        /// Nhận quyền không xong (ghi nhiệm kỳ hay mở lại ứng dụng hỏng), bảng hỏi hiện lại.
        case takeoverFailed(TakeoverStep)
        /// Đã là máy chính. `failed`: các bước hỏng, cho dải báo.
        case takeoverFinished(term: Int, failed: [TakeoverStep])
        /// Đang là máy chính mà thấy máy có nhiệm kỳ cao hơn: hiện hộp hỏi, vẫn giữ hình.
        case askYield(term: Int)
    }

    /// Một bước quá chừng này giây thì coi như hỏng, để không kẹt giữa chừng. Mở lại ứng dụng có hạn riêng.
    public static let stepTimeout: TimeInterval = 5
    public static let relaunchTimeout: TimeInterval = 15
    /// Khoảng cách giữa hai lần gửi lại câu trả lời bàn giao.
    public static let answerRetry: TimeInterval = 1

    public private(set) var phase: TakeoverPhase
    /// Nhiệm kỳ cao nhất từng biết hay từng định nhận. Có thể cao hơn ``masterTerm`` khi một lần nhận quyền không xong.
    public private(set) var term: Int
    /// Nhiệm kỳ của máy chính đang theo.
    public private(set) var masterTerm = 0
    public private(set) var autoTakeover: Int?
    public private(set) var detector = MasterLossDetector()
    public private(set) var isReplicaReady = false

    private var clock = StandbySteadyClock()
    private var declined = false
    /// Lúc bảng lớn hiện, để đếm "Tự nhận sau".
    private var askingSince: TimeInterval?
    private var reason = TakeoverReason.pressed
    private var steps: [TakeoverStep] = []
    private var stepStartedAt: TimeInterval = 0
    private var failed: [TakeoverStep] = []
    private var handoverUntil: TimeInterval = 0
    /// Lúc gửi lại câu trả lời; `nil` khi đang chờ trả lời.
    private var answerAt: TimeInterval?
    private var yieldAsked = 0
    private var resuming = false
    private var out: [Effect] = []

    /// `term`: nhiệm kỳ đã lưu của máy này (``StandbyTermRecord``).
    public init(term: Int = 0) {
        phase = .inactive
        self.term = StandbyTerm.isValid(term) ? term : 0
    }

    /// Mở lại ứng dụng sau khi nhận quyền. Gọi `handle(.tick, …)` để ra bước đầu tiên.
    public init(resuming marker: TakeoverMarker) {
        phase = .takingOver(term: marker.term)
        term = marker.term
        reason = marker.reason
        failed = marker.failed
        steps = TakeoverStep.afterRelaunch
        resuming = true
    }

    /// Dấu cần ghi ở bước ``TakeoverStep/saveState``; `nil` khi không đang nhận quyền.
    public var marker: TakeoverMarker? {
        guard case .takingOver(let term) = phase else {
            return nil
        }
        return TakeoverMarker(term: term, reason: reason, failed: failed)
    }

    /// Số giây còn lại của "Tự nhận sau"; `nil` khi không đếm.
    public var autoSecondsLeft: TimeInterval? {
        guard case .asking = phase, isReplicaReady, let auto = autoTakeover, let since = askingSince else {
            return nil
        }
        return max(Double(auto) - (clock.elapsed - since), 0)
    }

    public mutating func handle(_ event: Event, now: NodeClientTime) -> [Effect] {
        out = []
        let raw = now.uptime
        let t = clock.advance(to: raw)
        switch event {
        case .roleChanged(let isStandby):
            roleChanged(isStandby, raw: raw)
        case .masterConnected(let next):
            if StandbyTerm.isValid(next) {
                masterTerm = next
                raiseTerm(next)
            }
            detector.connected(now: raw)
        case .connectionRefused:
            detector.connectionRefused(now: raw)
        case .beat(let beat):
            // Nhịp của một máy chủ cũ (nhiệm kỳ thấp hơn) không nói gì về máy chính đang theo.
            if beat.term >= masterTerm {
                masterTerm = beat.term
                raiseTerm(beat.term)
                detector.beat(beat, now: raw)
            }
        case .autoTakeoverChanged(let seconds):
            autoTakeover = StandbyNotice.cleaned(seconds)
        case .replicaChanged(let ready):
            if ready, !isReplicaReady, askingSince != nil {
                // Vừa đủ bản sao giữa lúc đang hỏi: cho người trực trọn thời gian đếm ngược.
                askingSince = t
            }
            isReplicaReady = ready
        case .takeoverPressed(let confirmed):
            pressed(confirmed: confirmed, t: t)
        case .declinePressed:
            if case .asking = phase {
                declined = true
            }
        case .handover(let handover, let masterNow):
            receive(handover, masterNow: masterNow, t: t)
        case .handoverAnswered(let answer):
            answered(answer, t: t)
        case .stepFinished(let step, let ok):
            finished(step, ok: ok, t: t)
        case .otherMasterSeen(let other):
            otherMaster(other)
        case .tick:
            tick(t)
        }
        refresh(t, raw: raw)
        let result = out
        out = []
        return result
    }

    // MARK: - Theo dõi máy chính

    private var isWatching: Bool {
        switch phase {
        case .following, .suspect, .asking, .declined: true
        case .inactive, .handingOver, .takingOver, .master: false
        }
    }

    private mutating func roleChanged(_ isStandby: Bool, raw: TimeInterval) {
        switch phase {
        case .inactive where isStandby:
            declined = false
            detector.reset(now: raw)
            setPhase(.following)
        case .following, .suspect, .asking, .declined, .handingOver:
            if !isStandby {
                askingSince = nil
                setPhase(.inactive)
            }
        case .inactive, .takingOver, .master:
            // Đang nhận quyền hay đã là máy chính: vai cũ không còn nghĩa.
            break
        }
    }

    private mutating func refresh(_ t: TimeInterval, raw: TimeInterval) {
        // Xét cả khi đang nhận bàn giao, để hết hạn thì biết ngay máy chính còn sống không.
        let condition = detector.evaluate(now: raw)
        guard isWatching else {
            return
        }
        switch condition {
        case .normal:
            declined = false
            askingSince = nil
            setPhase(.following)
        case .suspect:
            askingSince = nil
            setPhase(.suspect)
        case .lost, .stalled:
            guard !declined else {
                askingSince = nil
                setPhase(.declined(condition))
                return
            }
            let since = askingSince ?? t
            askingSince = since
            setPhase(.asking(condition))
            if let auto = autoTakeover, isReplicaReady, t - since >= Double(auto) {
                begin(term: StandbyTerm.next(after: term), reason: .automatic, t: t)
            }
        }
    }

    // MARK: - Nhận quyền

    private mutating func pressed(confirmed: Bool, t: TimeInterval) {
        guard isWatching else {
            return
        }
        guard detector.condition.isTrouble || confirmed else {
            out.append(.confirmTakeover)
            return
        }
        begin(term: StandbyTerm.next(after: term), reason: .pressed, t: t)
    }

    private mutating func begin(term next: Int, reason: TakeoverReason, t: TimeInterval) {
        term = next
        self.reason = reason
        failed = []
        askingSince = nil
        steps = TakeoverStep.beforeRelaunch
        setPhase(.takingOver(term: next))
        startStep(t)
    }

    private mutating func startStep(_ t: TimeInterval) {
        stepStartedAt = t
        if let step = steps.first {
            out.append(.perform(step, term: term))
        }
    }

    private mutating func finished(_ step: TakeoverStep, ok: Bool, t: TimeInterval) {
        // Bước trả lời muộn (đã bị coi là quá hạn) hay không phải bước đang làm thì bỏ.
        guard case .takingOver = phase, steps.first == step else {
            return
        }
        if !ok {
            guard step != .saveTerm, step != .relaunch else {
                // Nhiệm kỳ đã tăng trong bộ nhớ vẫn giữ: lần sau lấy số cao hơn nữa.
                steps = []
                out.append(.takeoverFailed(step))
                setPhase(.following)
                return
            }
            failed.append(step)
        }
        steps.removeFirst()
        guard steps.isEmpty else {
            startStep(t)
            return
        }
        guard step != .relaunch else {
            // Tiến trình này sắp thoát; tiến trình mới đi tiếp từ dấu nhận quyền.
            return
        }
        setPhase(.master(term: term))
        out.append(.takeoverFinished(term: term, failed: failed))
    }

    // MARK: - Bàn giao

    private mutating func receive(_ handover: StandbyHandover, masterNow: Date?, t: TimeInterval) {
        guard isWatching else {
            // Máy chính gửi lại (nối lại giữa chừng) cùng một lần bàn giao: đang trả lời rồi.
            return
        }
        let left = masterNow.map { handover.deadline.timeIntervalSince($0) } ?? StandbyHandover.window
        guard handover.term > masterTerm, isReplicaReady, left > 0 else {
            out.append(.handoverCancelled)
            return
        }
        handoverUntil = t + min(left, StandbyHandover.window)
        setPhase(.handingOver(term: handover.term))
        sendAnswer(handover.term)
    }

    private mutating func sendAnswer(_ term: Int) {
        answerAt = nil
        out.append(.answerHandover(term: term))
    }

    private mutating func answered(_ answer: HandoverAnswer, t: TimeInterval) {
        guard case .handingOver(let next) = phase else {
            return
        }
        switch answer {
        case .accepted:
            begin(term: max(next, term), reason: .handover, t: t)
        case .refused:
            cancelHandover()
        case .failed:
            answerAt = t + Self.answerRetry
        }
    }

    private mutating func cancelHandover() {
        out.append(.handoverCancelled)
        setPhase(.following)
    }

    // MARK: - Nhịp

    private mutating func tick(_ t: TimeInterval) {
        switch phase {
        case .handingOver(let next):
            if t >= handoverUntil {
                cancelHandover()
            } else if let answerAt, t >= answerAt {
                sendAnswer(next)
            }
        case .takingOver:
            if resuming {
                resuming = false
                startStep(t)
            } else if let step = steps.first {
                let limit = step == .relaunch ? Self.relaunchTimeout : Self.stepTimeout
                if t - stepStartedAt >= limit {
                    finished(step, ok: false, t: t)
                }
            }
        case .inactive, .following, .suspect, .asking, .declined, .master:
            break
        }
    }

    private mutating func otherMaster(_ other: Int) {
        guard case .master(let mine) = phase, StandbyTerm.isValid(other), other > mine, other > yieldAsked else {
            return
        }
        yieldAsked = other
        out.append(.askYield(term: other))
    }

    private mutating func raiseTerm(_ next: Int) {
        if StandbyTerm.isValid(next) {
            term = max(term, next)
        }
    }

    private mutating func setPhase(_ next: TakeoverPhase) {
        guard next != phase else {
            return
        }
        phase = next
        out.append(.phaseChanged(next))
    }
}
