import Foundation

/// Nhịp trang (TA.6, ĐC17): các mốc chuyển trang của một bộ trình chiếu theo một bản nhạc thu sẵn. Tệp
/// `timings/<id>.json` trong thư viện, tách khỏi tệp bộ trình chiếu.
///
/// Giải mã khoan dung: mốc có `at` âm, không phải số hay thiếu trường bị bỏ; mốc không tăng dần được sắp lại ổn định;
/// quá ``maxCues`` mốc thì cắt.
public struct PageTimingTrack: Sendable, Hashable, Codable, Identifiable {
    /// Một mốc: lúc `at` (giây từ đầu bản nhạc) thì trang `slideID` lên màn.
    public struct Cue: Sendable, Hashable, Codable {
        public var at: Double
        public var slideID: UUID
        /// Lần thứ mấy trang này xuất hiện trong thứ tự hát (0, 1, …): phân biệt điệp khúc hát lặp.
        public var occurrence: Int

        public init(at: Double, slideID: UUID, occurrence: Int = 0) {
            self.at = at
            self.slideID = slideID
            self.occurrence = occurrence
        }
    }

    /// Số mốc tối đa của một nhịp.
    public static let maxCues = 2_000
    /// Độ dài tên tối đa.
    public static let maxNameLength = 120

    public var schemaVersion: Int
    public var id: UUID
    public var presentationID: UUID
    public var arrangementID: UUID?
    public var mediaID: MediaID
    /// Độ dài bản nhạc khi ghi (giây); dùng để quấn vòng khi bản nhạc phát lặp.
    public var mediaDuration: Double?
    /// Tăng dần theo `at`.
    public var cues: [Cue]
    public var recordedAt: Date
    public var name: String?

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), presentationID: UUID,
        arrangementID: UUID? = nil, mediaID: MediaID, mediaDuration: Double? = nil, cues: [Cue], recordedAt: Date,
        name: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.presentationID = presentationID
        self.arrangementID = arrangementID
        self.mediaID = mediaID
        self.mediaDuration = Self.cleanDuration(mediaDuration)
        self.cues = Self.cleanCues(cues)
        self.recordedAt = recordedAt
        self.name = Self.cleanName(name)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, presentationID, arrangementID, mediaID, mediaDuration, cues, recordedAt, name
    }

    /// Mốc đọc khoan dung: trường hỏng thì cả mốc là `nil`, không làm hỏng cả tệp.
    private struct LenientCue: Decodable {
        var value: Cue?

        init(from decoder: any Decoder) throws {
            guard let container = try? decoder.container(keyedBy: Key.self),
                let at = try? container.decode(Double.self, forKey: .at),
                let slideID = try? container.decode(UUID.self, forKey: .slideID)
            else { return }
            let occurrence = (try? container.decode(Int.self, forKey: .occurrence)) ?? 0
            value = Cue(at: at, slideID: slideID, occurrence: max(0, occurrence))
        }

        private enum Key: String, CodingKey { case at, slideID, occurrence }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        id = try container.decode(UUID.self, forKey: .id)
        presentationID = try container.decode(UUID.self, forKey: .presentationID)
        arrangementID = try? container.decodeIfPresent(UUID.self, forKey: .arrangementID)
        mediaID = try container.decode(MediaID.self, forKey: .mediaID)
        mediaDuration = Self.cleanDuration(try? container.decodeIfPresent(Double.self, forKey: .mediaDuration))
        let raw = (try? container.decodeIfPresent([LenientCue].self, forKey: .cues)) ?? []
        cues = Self.cleanCues(raw.compactMap(\.value))
        recordedAt = (try? container.decode(Date.self, forKey: .recordedAt)) ?? Date(timeIntervalSince1970: 0)
        name = Self.cleanName(try? container.decodeIfPresent(String.self, forKey: .name))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(presentationID, forKey: .presentationID)
        try container.encodeIfPresent(arrangementID, forKey: .arrangementID)
        try container.encode(mediaID, forKey: .mediaID)
        try container.encodeIfPresent(mediaDuration, forKey: .mediaDuration)
        try container.encode(cues, forKey: .cues)
        try container.encode(recordedAt, forKey: .recordedAt)
        try container.encodeIfPresent(name, forKey: .name)
    }

    /// Bỏ mốc âm hay không phải số, sắp ổn định theo `at`, cắt ở ``maxCues``.
    static func cleanCues(_ cues: [Cue]) -> [Cue] {
        let valid = cues.enumerated().filter { $0.element.at.isFinite && $0.element.at >= 0 }
        let sorted = valid.sorted { a, b in
            a.element.at != b.element.at ? a.element.at < b.element.at : a.offset < b.offset
        }
        return sorted.prefix(maxCues).map { cue in
            var value = cue.element
            value.occurrence = max(0, value.occurrence)
            return value
        }
    }

    static func cleanDuration(_ duration: Double?) -> Double? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    static func cleanName(_ name: String?) -> String? {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxNameLength))
    }
}

/// Bộ ghi nhịp trang: người soạn phát bản nhạc và bấm sang trang như thường; mỗi lần một trang lên màn thì ghi một mốc.
public struct PageTimingRecorder: Sendable {
    /// Người bấm thường trễ chừng này giây so với tiếng hát; trừ đi khi ghi.
    public var tapLatency = 0.15
    /// Hai lần bấm gần hơn mức này: lần sau thay lần trước.
    public var minimumGap = 0.3

    public let presentationID: UUID
    public let arrangementID: UUID?
    public let mediaID: MediaID
    public private(set) var cues: [PageTimingTrack.Cue] = []
    private var lastPosition: Double?

    public init(presentationID: UUID, arrangementID: UUID?, mediaID: MediaID) {
        self.presentationID = presentationID
        self.arrangementID = arrangementID
        self.mediaID = mediaID
    }

    /// Ghi lúc một trang lên màn khi bản nhạc ở `position`. Vị trí lùi (người soạn tua lại): xoá mọi mốc từ vị trí đó.
    public mutating func slideWentLive(_ slideID: UUID, occurrence: Int, position: Double) {
        guard position.isFinite else { return }
        let position = max(0, position)
        let at = max(0, position - tapLatency)
        if let lastPosition, position < lastPosition {
            cues.removeAll { $0.at >= at }
        }
        lastPosition = position
        if let last = cues.last, at - last.at < minimumGap {
            cues.removeLast()
        }
        guard cues.count < PageTimingTrack.maxCues else { return }
        cues.append(PageTimingTrack.Cue(at: at, slideID: slideID, occurrence: max(0, occurrence)))
    }

    /// Bỏ mốc vừa ghi.
    public mutating func undoLast() {
        guard !cues.isEmpty else { return }
        cues.removeLast()
    }

    /// Nhịp đã ghi; `nil` khi chưa có mốc nào.
    public func finish(mediaDuration: Double?, now: Date, name: String?) -> PageTimingTrack? {
        guard !cues.isEmpty else { return nil }
        return PageTimingTrack(
            presentationID: presentationID, arrangementID: arrangementID, mediaID: mediaID,
            mediaDuration: mediaDuration, cues: cues, recordedAt: now, name: name)
    }
}

/// Bộ phát nhịp trang: phép tính thuần mỗi nhịp, nhận vị trí của bản nhạc, trả trang cần lên màn. Chạy theo đồng hồ của
/// bản nhạc nên tạm dừng, tua, phát lại đều đúng. Người trực bấm tay sang trang khác thì tạm dừng tới khi ``resume()``.
public struct PageTimingPlayer: Sendable, Hashable, Codable {
    public enum Status: String, Sendable, Codable {
        /// Đang tự chuyển theo bản nhạc.
        case following
        /// Người trực đã bấm tay sang trang khác.
        case pausedByUser
        /// Đã qua mốc cuối.
        case finished
        /// Hơn một nửa số mốc trỏ tới trang không còn: không tự chuyển, cần ghi lại.
        case stale
    }

    /// Một trang trong thứ tự hát (kèm lần xuất hiện).
    public struct Step: Sendable, Hashable, Codable {
        public var slideID: UUID
        public var occurrence: Int

        public init(slideID: UUID, occurrence: Int = 0) {
            self.slideID = slideID
            self.occurrence = occurrence
        }
    }

    /// Chữ lên trước tiếng hát chừng này giây.
    public var lead = 0.25
    public private(set) var status: Status
    /// Số mốc trỏ tới trang không còn trong thứ tự hát (bị bỏ qua).
    public private(set) var staleCues: Int
    public let trackID: UUID
    /// Mốc còn dùng được, tăng dần theo `at`.
    private let cues: [PageTimingTrack.Cue]
    private let mediaDuration: Double?
    /// Chỉ số mốc vừa trả gần nhất.
    private var lastReturned: Int?

    /// - Parameter validSlides: các trang (và số lần xuất hiện) hiện có trong thứ tự hát.
    public init(track: PageTimingTrack, validSlides: [Step]) {
        let valid = Set(validSlides)
        let usable = track.cues.filter { valid.contains(Step(slideID: $0.slideID, occurrence: $0.occurrence)) }
        trackID = track.id
        cues = usable
        mediaDuration = track.mediaDuration
        staleCues = track.cues.count - usable.count
        if track.cues.isEmpty {
            status = .finished
        } else if staleCues * 2 > track.cues.count {
            status = .stale
        } else {
            status = .following
        }
    }

    /// Số mốc còn dùng được.
    public var cueCount: Int { cues.count }

    /// Gọi mỗi nhịp với vị trí hiện tại của bản nhạc. Trả trang cần lên màn, `nil` khi không đổi.
    ///
    /// Trả mốc mới nhất có `at - lead <= position`; vị trí nhảy (tua, lặp lại từ đầu) thì trả mốc phủ vị trí mới, kể cả
    /// lùi. Không bao giờ trả cùng một mốc hai lần liên tiếp. Không phát (`isPlaying == false`), đang tạm dừng bởi người
    /// trực hay nhịp đã cũ: không trả gì, không đổi trạng thái.
    public mutating func update(position: Double, isPlaying: Bool) -> Step? {
        guard isPlaying, status == .following || status == .finished, position.isFinite, !cues.isEmpty else {
            return nil
        }
        var position = max(0, position)
        if let mediaDuration, position >= mediaDuration {
            // Bản nhạc phát lặp: vị trí của lớp Âm thanh không quấn vòng, tự quấn theo độ dài khi ghi.
            position = position.truncatingRemainder(dividingBy: mediaDuration)
        }
        guard let target = coveringCue(position) else {
            // Trước mốc đầu (tua về đầu, lặp lại): lần tới mốc đầu sẽ trả.
            lastReturned = nil
            status = .following
            return nil
        }
        status = target == cues.count - 1 ? .finished : .following
        guard target != lastReturned else { return nil }
        lastReturned = target
        return Step(slideID: cues[target].slideID, occurrence: cues[target].occurrence)
    }

    /// Người trực tự đưa trang lên. Trùng trang bộ phát vừa trả: bỏ qua. Khác: tạm dừng tự chuyển.
    public mutating func noteManual(_ step: Step) {
        guard status != .stale else { return }
        if let lastReturned,
            Step(slideID: cues[lastReturned].slideID, occurrence: cues[lastReturned].occurrence) == step
        {
            return
        }
        status = .pausedByUser
    }

    /// Đang tự chuyển (hoặc đã qua mốc cuối mà vẫn theo khi tua lùi).
    public var isFollowing: Bool { status == .following || status == .finished }

    /// Tạm dừng như người trực bấm tay (khôi phục sau crash, TA.6 PR 2). Nhịp đã cũ thì giữ nguyên.
    public mutating func pauseByUser() {
        guard status != .stale else { return }
        status = .pausedByUser
    }

    /// Theo lại: lần ``update(position:isPlaying:)`` kế trả mốc phủ vị trí hiện tại.
    public mutating func resume() {
        guard status == .pausedByUser else { return }
        status = .following
        lastReturned = nil
    }

    /// Mốc kế tiếp sau `position` (TA.6 PR 3: vạch tiến tới trang kế ở dải nhịp): trang, số giây còn lại, phần đã đi
    /// (0…1) từ mốc trước (hay đầu bản) tới mốc kế. `nil` khi không theo, đã qua mốc cuối hay vị trí không hợp lệ.
    public func upcoming(position: Double) -> Upcoming? {
        guard status == .following, position.isFinite, !cues.isEmpty else { return nil }
        var position = max(0, position)
        if let mediaDuration, mediaDuration > 0, position >= mediaDuration {
            position = position.truncatingRemainder(dividingBy: mediaDuration)
        }
        let current = coveringCue(position)
        let nextIndex = current.map { $0 + 1 } ?? 0
        guard nextIndex < cues.count else { return nil }
        let start = current.map { max(0, cues[$0].at - lead) } ?? 0
        let end = max(0, cues[nextIndex].at - lead)
        let span = end - start
        let progress = span > 0 ? min(1, max(0, (position - start) / span)) : 1
        return Upcoming(
            step: Step(slideID: cues[nextIndex].slideID, occurrence: cues[nextIndex].occurrence),
            secondsLeft: max(0, end - position), progress: progress)
    }

    /// Mốc kế tiếp, xem ``upcoming(position:)``.
    public struct Upcoming: Sendable, Hashable {
        public var step: Step
        public var secondsLeft: Double
        public var progress: Double
    }

    /// Chỉ số mốc cuối cùng có `at - lead <= position` (tìm nhị phân).
    private func coveringCue(_ position: Double) -> Int? {
        var low = 0
        var high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].at - lead <= position {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low == 0 ? nil : low - 1
    }
}

extension PageTimingPlayer {
    /// Thứ tự hát của một chuỗi trang kèm lần xuất hiện của từng trang (điệp khúc lặp: 0, 1, 2…). Bộ ghi (giao diện) và
    /// bộ điều khiển cùng dùng hàm này, nên `occurrence` khớp nhau. Trang tắt vẫn được đếm để chỉ số không lệch.
    public static func steps(in sequence: SlideSequence) -> [Step] {
        var seen: [UUID: Int] = [:]
        return sequence.slides.map { entry in
            let occurrence = seen[entry.slide.id, default: 0]
            seen[entry.slide.id] = occurrence + 1
            return Step(slideID: entry.slide.id, occurrence: occurrence)
        }
    }
}

/// Nhịp trang đang theo trong buổi nhóm (TA.6 PR 2): gắn một nhịp với đúng một lần phát của lớp Âm thanh và bộ trình
/// chiếu đang lên màn. Lần phát đổi, bộ khác lên màn hay Xoá tất cả thì bộ điều khiển bỏ.
public struct PageTimingRun: Sendable, Hashable, Codable {
    public var trackID: UUID
    public var presentationID: UUID
    /// `AudioLayerState.playbackID` của lần phát đang theo.
    public var playbackID: UUID
    public var player: PageTimingPlayer

    public init(trackID: UUID, presentationID: UUID, playbackID: UUID, player: PageTimingPlayer) {
        self.trackID = trackID
        self.presentationID = presentationID
        self.playbackID = playbackID
        self.player = player
    }
}
