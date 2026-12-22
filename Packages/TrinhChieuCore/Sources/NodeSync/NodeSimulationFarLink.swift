import CoreModel
import Foundation

/// Đường xa có sức chứa của một máy con trong mô phỏng (TM.17, bước `far-cap`, `congest`): mô hình dòng chảy từng giây, không
/// có byte thật. Mỗi luồng (từng nguồn, tiếng) là một kết nối TCP: chia đều sức chứa, luồng cần ít hơn phần của mình thì
/// nhường phần thừa. Hàng chờ hình quá ``maxVideoBacklog`` giây thì bỏ (như ``NodeInputBacklog``).
struct NodeSimFarLink: Sendable {
    static let maxVideoBacklog = 1.0
    static let maxAudioBacklog = 1.5

    struct Outcome: Sendable {
        /// Số hàng chờ hình vừa bỏ dữ liệu.
        var drops = 0
        /// Tiếng ứ quá ``maxAudioBacklog`` giây: vi phạm bất biến.
        var isAudioLate = false
    }

    /// Bit/giây.
    var capacity: Double
    /// Bước `congest`: hàng chờ hình bỏ dữ liệu mỗi giây tới lúc này.
    var congestedUntil = -Double.infinity
    private var backlog: [InputSourceID: Double] = [:]
    private var audioBacklog = 0.0
    private var meter = NodeSendMeter()

    init(capacity: Double) {
        self.capacity = capacity
    }

    func sentBitsPerSecond(now: TimeInterval) -> Double { meter.bitsPerSecond(now: now) }
    func recentBitsPerSecond(now: TimeInterval) -> Double { meter.recentBitsPerSecond(now: now) }

    /// Một giây truyền: `video` là tốc độ nén của từng nguồn đang mở.
    mutating func step(video: [InputSourceID: Double], audio: Double, now: TimeInterval) -> Outcome {
        backlog = backlog.filter { video[$0.key] != nil }
        audioBacklog += audio
        for (id, rate) in video {
            backlog[id, default: 0] += rate
        }
        // Chia đều, luồng nhỏ nhất trước.
        var room = max(capacity, 0)
        var flows: [(id: InputSourceID?, need: Double)] = [(nil, audioBacklog)]
        flows += backlog.map { ($0.key, $0.value) }
        flows.sort { ($0.need, $0.id?.rawValue ?? "") < ($1.need, $1.id?.rawValue ?? "") }
        var sent = 0.0
        for (index, flow) in flows.enumerated() {
            let share = min(flow.need, room / Double(flows.count - index))
            room -= share
            sent += share
            if let id = flow.id {
                backlog[id] = flow.need - share
            } else {
                audioBacklog = flow.need - share
            }
        }
        meter.record(bytes: Int(sent / 8), now: now)
        var outcome = Outcome()
        for (id, rate) in video where now < congestedUntil || (backlog[id] ?? 0) > rate * Self.maxVideoBacklog {
            backlog[id] = 0
            outcome.drops += 1
        }
        outcome.isAudioLate = audioBacklog > audio * Self.maxAudioBacklog
        return outcome
    }
}

/// Phần hình đường xa của một máy con trong mô phỏng: hồ sơ đang mở của từng nguồn.
struct NodeSimFarInputs: Sendable {
    var book = NodeInputProfileBook()
    var items: [NodeInputItem] = []
    var open: [InputSourceID: NodeInputProfile] = [:]
}

/// Theo dõi bậc từng nguồn cho dòng in và ba bất biến: nguồn chính không tạm dừng, đổi bậc dưới ``maxChangesPerMinute`` lần
/// mỗi phút, vào và ra "tạm dừng" cộng lại không quá ``maxPauseTogglesPerMinute`` lần mỗi phút.
struct NodeSimFarLevels: Sendable {
    static let maxChangesPerMinute = 12
    static let maxPauseTogglesPerMinute = 2

    private var shown: [InputSourceID: Int?] = [:]
    private var changes: [InputSourceID: [TimeInterval]] = [:]
    private var toggles: [InputSourceID: [TimeInterval]] = [:]

    /// Dòng cần in và bất biến bị vi phạm sau một nhịp.
    mutating func note(_ plan: NodeFarInputPlanner.Plan, now: TimeInterval) -> (lines: [String], violations: [String]) {
        var lines: [String] = []
        var violations: [String] = []
        for id in plan.far.keys.sorted() {
            guard let far = plan.far[id] else {
                continue
            }
            let level = plan.levels[id]
            if far.paused, plan.mains.contains(id) {
                violations.append("nguồn chính \(id.rawValue) bị tạm dừng")
            }
            if let old = shown[id] {
                guard old != level else {
                    continue
                }
                let recent = (changes[id] ?? []).filter { now - $0 < 60 } + [now]
                changes[id] = recent
                if recent.count >= Self.maxChangesPerMinute {
                    violations.append("nguồn \(id.rawValue) đổi bậc \(recent.count) lần trong một phút")
                }
                if (old == nil) != (level == nil) {
                    let recent = (toggles[id] ?? []).filter { now - $0 < 60 } + [now]
                    toggles[id] = recent
                    if recent.count > Self.maxPauseTogglesPerMinute {
                        violations.append("nguồn \(id.rawValue) vào ra tạm dừng \(recent.count) lần trong một phút")
                    }
                }
            }
            shown[id] = .some(level)
            lines.append("hình đường xa \(id.rawValue): " + Self.describe(far, level: level))
        }
        shown = shown.filter { plan.far[$0.key] != nil }
        return (lines, violations)
    }

    static func describe(_ far: NodeInputFar, level: Int?) -> String {
        guard let level, !far.paused else {
            return "tạm dừng"
        }
        return "bậc \(level), \(far.width)×\(far.height) \(far.fps) khung/giây \(far.codec.rawValue), "
            + String(format: "%.1f Mb/s", Double(far.bitrate) / 1_000_000)
    }
}
