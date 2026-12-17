import CoreModel
import Foundation

/// Chấm bộ dò theo lời hát (TA.7 mục 3.2) trên một bản chép có mốc giờ và các mốc sang trang thật của người trực.
///
/// Bộ dò được đặt trang theo mốc thật (người trực sang trang lúc nào thì bộ dò biết lúc đó), nên mỗi đề nghị luôn trỏ
/// tới trang kế của trang thật đang chiếu. Một đề nghị cho trang `i` lúc `t`, với `T` là lúc người trực thật sự sang
/// trang `i`: **đúng** khi `T - 2 <= t <= T + 1,5`; **sớm** khi `T - 5 <= t < T - 2`; **trễ** khi `T + 1,5 < t <= T + 5`;
/// **sai** khi không có lần sang trang `i` nào trong 5 giây quanh đó. Lần sang trang không có đề nghị nào là **sót**.
public enum LyricFollowEvaluation {
    /// Một đoạn nghe được: chữ (nháp dài dần hay câu chốt), mã đoạn, giây từ đầu bản chép.
    public struct Heard: Sendable, Hashable {
        public var text: String
        public var segmentID: UUID
        public var at: TimeInterval

        public init(text: String, segmentID: UUID, at: TimeInterval) {
            self.text = text
            self.segmentID = segmentID
            self.at = at
        }
    }

    /// Người trực sang trang `index` (chỉ số trong thứ tự hát) lúc `at`.
    public struct Transition: Sendable, Hashable, Codable {
        public var index: Int
        public var at: TimeInterval

        public init(index: Int, at: TimeInterval) {
            self.index = index
            self.at = at
        }
    }

    public struct Counts: Sendable, Hashable {
        public var correct = 0
        public var early = 0
        public var late = 0
        public var wrong = 0
        public var missed = 0
        /// Đề nghị sớm quá 2 giây (gồm cả `early`), cho ngưỡng Tự chuyển.
        public var proposals: Int { correct + early + late + wrong }

        public init() {}

        /// Tỉ lệ đúng trên số lần sang trang. Không có lần nào: 0.
        public func correctRate(transitions: Int) -> Double {
            transitions == 0 ? 0 : Double(correct) / Double(transitions)
        }
    }

    public struct Report: Sendable, Hashable {
        public var transitions: Int
        public var hint: Counts
        public var advance: Counts
        public var stats: LyricFollower.Stats
    }

    public static let correctBefore: TimeInterval = 2
    public static let correctAfter: TimeInterval = 1.5
    public static let wrongDistance: TimeInterval = 5

    /// Chạy bộ dò trên bản chép, đặt trang theo `truth`, gọi `tick` mỗi nửa giây (như giao diện), rồi chấm.
    public static func run(
        pages: [LyricFollower.Page], heard: [Heard], truth: [Transition], limits: LyricFollower.Limits = .init(),
        autoAdvance: Bool = true
    ) -> Report {
        var follower = LyricFollower(pages: pages, limits: limits, autoAdvance: autoAdvance)
        let changes = truth.filter { $0.at.isFinite }.sorted { $0.at < $1.at }
        let inputs = heard.filter { $0.at.isFinite }.sorted { $0.at < $1.at }
        let end = max(inputs.last?.at ?? 0, changes.last?.at ?? 0) + 6
        var hints: [(index: Int, at: TimeInterval)] = []
        var advances: [(index: Int, at: TimeInterval)] = []
        func collect(_ events: [LyricFollower.Event], at time: TimeInterval) {
            for event in events {
                switch event {
                case .hint(let index, _): hints.append((index, time))
                case .advance(let index, _): advances.append((index, time))
                case .lost: break
                }
            }
        }
        follower.setCurrent(index: 0, manual: false, at: 0)
        var nextChange = 0
        var nextInput = 0
        var nextTick = 0.5
        while nextChange < changes.count || nextInput < inputs.count || nextTick <= end {
            let changeAt = nextChange < changes.count ? changes[nextChange].at : .infinity
            let inputAt = nextInput < inputs.count ? inputs[nextInput].at : .infinity
            let tickAt = nextTick <= end ? nextTick : .infinity
            if changeAt <= inputAt, changeAt <= tickAt {
                follower.setCurrent(index: changes[nextChange].index, manual: false, at: changeAt)
                nextChange += 1
            } else if inputAt <= tickAt {
                let item = inputs[nextInput]
                collect(follower.heard(item.text, segmentID: item.segmentID, at: item.at), at: item.at)
                nextInput += 1
            } else {
                collect(follower.tick(now: tickAt), at: tickAt)
                nextTick += 0.5
            }
        }
        return Report(
            transitions: changes.count, hint: score(hints, truth: changes), advance: score(advances, truth: changes),
            stats: follower.stats)
    }

    static func score(_ proposals: [(index: Int, at: TimeInterval)], truth: [Transition]) -> Counts {
        var counts = Counts()
        var covered = Set<Int>()
        for proposal in proposals {
            let candidates = truth.enumerated().filter { $0.element.index == proposal.index }
            guard
                let (position, change) = candidates.min(by: {
                    abs($0.element.at - proposal.at) < abs($1.element.at - proposal.at)
                }), abs(change.at - proposal.at) <= wrongDistance
            else {
                counts.wrong += 1
                continue
            }
            if proposal.at < change.at - correctBefore {
                counts.early += 1
            } else if proposal.at > change.at + correctAfter {
                counts.late += 1
            } else {
                counts.correct += 1
                covered.insert(position)
            }
        }
        counts.missed = truth.count - covered.count
        return counts
    }
}

/// Bản chép tổng hợp cho test và CI (TA.7 mục 3.2): sinh từ lời bài, rơi một phần từ, thay một phần bằng từ sai, trễ
/// ngẫu nhiên; hạt giống cố định. Bản ghi thật không vào repo.
public struct SyntheticSinging: Sendable {
    public var secondsPerWord = 0.55
    /// Tỉ lệ từ bị rơi (không nhận ra).
    public var dropRate = 0.5
    /// Tỉ lệ từ còn lại bị thay bằng từ sai.
    public var substituteRate = 0.15
    /// Trễ của bộ nhận dạng, giây.
    public var delay: ClosedRange<Double> = 0.3...1.5
    /// Người trực sang trang trễ chừng này giây so với lúc bắt đầu hát trang.
    public var operatorLag = 0.3

    public init() {}

    public struct Output: Sendable {
        public var heard: [LyricFollowEvaluation.Heard]
        public var truth: [LyricFollowEvaluation.Transition]
    }

    static let junk = ["ừm", "à", "nha", "vâng", "the", "uh", "mmm", "lá", "xa", "trời"]

    public func make(pages: [LyricFollower.Page], seed: UInt64) -> Output {
        var random = SplitMix64(seed: seed)
        func unit() -> Double { Double(random.next() % 1_000_000) / 1_000_000 }
        var heard: [LyricFollowEvaluation.Heard] = []
        var truth: [LyricFollowEvaluation.Transition] = []
        var time = 1.0
        for (index, page) in pages.enumerated() {
            if index > 0 {
                truth.append(.init(index: index, at: time + operatorLag))
            }
            for line in page.lines {
                let words = TextWords.pieces(line)
                guard !words.isEmpty else { continue }
                let segment = UUID(hashing: "synthetic:\(seed):\(index):\(line):\(time)")
                var kept: [String] = []
                for word in words {
                    let sungAt = time
                    time += secondsPerWord
                    if unit() < dropRate { continue }
                    kept.append(
                        unit() < substituteRate ? Self.junk[Int(random.next() % UInt64(Self.junk.count))] : word)
                    let lag = delay.lowerBound + unit() * (delay.upperBound - delay.lowerBound)
                    heard.append(.init(text: kept.joined(separator: " "), segmentID: segment, at: sungAt + lag))
                }
                time += 0.4
            }
        }
        // Trễ khác nhau có thể đảo thứ tự hai bản nháp liền nhau của cùng đoạn: bản ngắn tới sau bị bỏ qua (phần đã xét
        // dài hơn), như bộ nhận dạng thật.
        return Output(heard: heard.sorted { $0.at < $1.at }, truth: truth)
    }
}
