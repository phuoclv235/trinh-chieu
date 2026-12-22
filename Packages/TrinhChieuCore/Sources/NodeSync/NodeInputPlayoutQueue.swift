import Foundation

/// Hàng chờ khung của một Nguồn vào trên máy con có độ trễ phát (TM.16, mục 4), thuần. Giữ khung **còn nén** (giữ khung đã
/// giải nén tốn 8 MB mỗi khung 1080p), đưa cho bộ giải nén sớm hơn mốc ``decodeLead`` giây; bộ dựng trình ở mốc.
///
/// Khung H.264 dựa vào khung trước nên khung quá muộn vẫn phải giải nén, chỉ không trình (``Presentation/never``); khung
/// chỉ thật sự bị bỏ khi hàng vượt trần, lúc đó bỏ trọn tới khung khoá kế. Độ trễ 0 hay đồng hồ chưa tin: khung đi thẳng.
/// Bên gọi: ``add(_:clock:now:)`` khi có bản ghi, ``take(clock:now:)`` khi tới ``nextDeadline(clock:)``.
public struct NodeInputPlayoutQueue: Sendable {
    /// Trần thời gian (mili giây `pts`) và số khung.
    public static let maxSpanMs: UInt64 = 3500
    public static let maxFrames = 120
    public static let decodeLead: TimeInterval = 0.08
    /// Khung muộn dưới chừng này giây thì trình ngay, muộn hơn thì không trình.
    public static let lateLimit: TimeInterval = 0.1

    public enum Presentation: Sendable, Hashable {
        case now
        /// Mốc trên đồng hồ đơn điệu của máy con.
        case at(TimeInterval)
        /// Giải nén để giữ chuỗi khung, không trình.
        case never
    }

    /// Một bản ghi cấu hình hay khung, đưa cho bộ giải nén theo đúng thứ tự.
    public struct Item: Sendable, Hashable {
        public var record: NodeInputRecord
        public var presentation: Presentation

        public init(record: NodeInputRecord, presentation: Presentation) {
            self.record = record
            self.presentation = presentation
        }
    }

    /// Bù riêng của nguồn (``NodeInputItem/offsetMs``).
    public var offsetMs: Int
    /// Số lần luồng tới muộn quá ``lateLimit`` (một chuỗi khung muộn liền nhau tính một lần): tầng ứng dụng báo
    /// ``NodeClientEvent/streamStalled``.
    public private(set) var stalls = 0
    /// Khung đã bỏ hẳn (vượt trần, hay chờ khung khoá).
    public private(set) var droppedFrames = 0
    private var entries: [NodeInputRecord] = []
    private var waitsForKeyFrame = false
    private var wantsKeyFrame = false
    private var isLate = false

    public init(offsetMs: Int = 0) {
        self.offsetMs = offsetMs
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var frameCount: Int { entries.count { $0.type == .frame } }

    /// Thêm một bản ghi vừa nhận, trả các bản ghi tới lúc giải nén. Nhịp và loại lạ bị bỏ qua.
    public mutating func add(_ record: NodeInputRecord, clock: NodePlayoutClock, now: TimeInterval) -> [Item] {
        switch record.type {
        case .config,
            nil where record.isConfig:
            entries.append(record)
        case .frame where waitsForKeyFrame && !record.isKeyFrame:
            droppedFrames += 1
        case .frame:
            waitsForKeyFrame = false
            entries.append(record)
            trim()
        case .heartbeat, nil:
            break
        }
        return take(clock: clock, now: now)
    }

    /// Các bản ghi tới lúc giải nén lúc `now`.
    public mutating func take(clock: NodePlayoutClock, now: TimeInterval) -> [Item] {
        guard let head = entries.first else {
            return []
        }
        guard clock.delay > 0, due(head, clock: clock) != nil else {
            // Đi thẳng. Độ trễ vừa về 0 mà hàng còn nhiều khung thì chỉ trình khung mới nhất.
            let all = entries
            entries = []
            let last = all.lastIndex { $0.type == .frame }
            return all.enumerated().map { index, record in
                Item(record: record, presentation: record.isConfig || index == last ? .now : .never)
            }
        }
        var items: [Item] = []
        // Mốc xa hơn mức này là đồng hồ máy chủ vừa đổi: trình ngay, không treo hình.
        let farthest = clock.delay + NodeFrameSync.maxLead + max(Double(offsetMs) / 1000, 0)
        while let record = entries.first {
            let lead = (due(record, clock: clock) ?? now) - now
            guard lead <= Self.decodeLead || lead > farthest else {
                break
            }
            entries.removeFirst()
            if record.isConfig {
                items.append(Item(record: record, presentation: .now))
            } else if lead < -Self.lateLimit {
                if !isLate {
                    stalls += 1
                }
                isLate = true
                items.append(Item(record: record, presentation: .never))
            } else {
                isLate = false
                items.append(Item(record: record, presentation: lead > 0 && lead <= farthest ? .at(now + lead) : .now))
            }
        }
        return items
    }

    /// Lúc sớm nhất phải gọi ``take(clock:now:)``.
    public func nextDeadline(clock: NodePlayoutClock) -> TimeInterval? {
        entries.first.flatMap { due($0, clock: clock) }.map { $0 - Self.decodeLead }
    }

    /// Đã bỏ khung khoá: bên gọi xin máy chủ ra khung khoá (mở lại đường) nếu không muốn chờ khung khoá định kỳ. Trả
    /// `true` một lần cho mỗi lần bỏ.
    public mutating func takeKeyFrameRequest() -> Bool {
        defer { wantsKeyFrame = false }
        return wantsKeyFrame
    }

    /// `resync`, máy chủ mở lại, bị gỡ: bỏ khung đang chờ.
    public mutating func flush() {
        guard frameCount > 0 else {
            return
        }
        dropToKeyFrame(from: entries.count)
    }

    private func due(_ record: NodeInputRecord, clock: NodePlayoutClock) -> TimeInterval? {
        clock.due(serverTime: Date(timeIntervalSince1970: Double(record.pts) / 1000 + Double(offsetMs) / 1000))
    }

    private mutating func trim() {
        while let first = entries.first(where: { $0.type == .frame }), let last = entries.last {
            guard frameCount > Self.maxFrames || (last.pts > first.pts && last.pts - first.pts > Self.maxSpanMs) else {
                return
            }
            // Nhóm khung cũ nhất: từ đầu hàng tới trước khung khoá kế.
            let head = entries.firstIndex { $0.type == .frame } ?? 0
            let next = entries.indices.dropFirst(head + 1).first { entries[$0].isKeyFrame }
            dropToKeyFrame(from: next ?? entries.count)
        }
    }

    /// Bỏ các khung trước `index`, giữ cấu hình mới nhất trong đó (khung khoá kế cần nó).
    private mutating func dropToKeyFrame(from index: Int) {
        let removed = entries[..<index]
        droppedFrames += removed.count { $0.type == .frame }
        let config = removed.last { $0.isConfig }
        entries.removeFirst(index)
        if entries.isEmpty {
            waitsForKeyFrame = true
            wantsKeyFrame = true
        }
        if let config {
            entries.insert(config, at: 0)
        }
    }
}

/// Khung đã giải nén của một Nguồn vào chờ tới mốc trình (TM.16), thuần: bộ giải nén đưa vào sớm hơn mốc
/// ``NodeInputPlayoutQueue/decodeLead`` giây, vòng dựng hình hỏi ``latest(now:)`` mỗi khung hình nên khung lên đúng mốc
/// mà không cần hẹn giờ. Khung cuối giữ mãi (mất luồng thì màn đứng ở đó).
public struct NodeTimedFrames<Frame: Sendable>: Sendable {
    /// Khung chờ tối đa; đầy (không ai hỏi) thì khung cũ nhất lên ngay để nhả bộ nhớ.
    public static var maxPending: Int { 8 }

    private struct Entry: Sendable {
        var due: TimeInterval
        var frame: Frame
    }

    private var shown: Frame?
    private var pending: [Entry] = []

    public init() {}

    public var pendingCount: Int { pending.count }

    /// Trình ngay; khung đang chờ là khung cũ hơn nên bị bỏ.
    public mutating func show(_ frame: Frame) {
        pending.removeAll()
        shown = frame
    }

    /// Trình từ lúc `due` (đồng hồ đơn điệu của máy con). Khung tới sau thắng khung trước có mốc không sớm hơn.
    public mutating func hold(_ frame: Frame, until due: TimeInterval) {
        while let last = pending.last, last.due >= due {
            pending.removeLast()
        }
        pending.append(Entry(due: due, frame: frame))
        if pending.count > Self.maxPending {
            shown = pending.removeFirst().frame
        }
    }

    /// Khung phải đang hiện lúc `now`; `nil` khi chưa khung nào tới mốc.
    public mutating func latest(now: TimeInterval) -> Frame? {
        if let index = pending.lastIndex(where: { $0.due <= now + NodeFrameSync.fireTolerance }) {
            shown = pending[index].frame
            pending.removeFirst(index + 1)
        }
        return shown
    }
}
