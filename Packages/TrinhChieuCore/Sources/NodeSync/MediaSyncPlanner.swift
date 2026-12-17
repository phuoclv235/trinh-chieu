import CoreModel
import Foundation

/// Một tệp đủ trong bộ đệm media của máy con.
public struct MediaCacheEntry: Sendable, Hashable, Codable {
    public var id: MediaID
    public var fileExtension: String
    public var byteCount: Int
    /// Rỗng khi chỉ mục vừa dựng lại bằng cách quét thư mục (chưa biết tệp thuộc phiên bản nào).
    public var etag: String
    public var lastUsed: Date

    public init(id: MediaID, fileExtension: String, byteCount: Int, etag: String, lastUsed: Date) {
        self.id = id
        self.fileExtension = fileExtension
        self.byteCount = byteCount
        self.etag = etag
        self.lastUsed = lastUsed
    }
}

/// Một tệp đang tải dở (`<id>.part`).
public struct MediaPartialEntry: Sendable, Hashable, Codable {
    public var id: MediaID
    public var etag: String
    /// Số byte thật trên đĩa.
    public var bytesOnDisk: Int

    public init(id: MediaID, etag: String, bytesOnDisk: Int) {
        self.id = id
        self.etag = etag
        self.bytesOnDisk = bytesOnDisk
    }
}

/// Ảnh chụp bộ đệm media của máy con (`NodeMediaStore.snapshot()`). Mỗi mã xuất hiện tối đa một lần mỗi danh sách.
public struct MediaCacheSnapshot: Sendable, Hashable {
    public var complete: [MediaCacheEntry]
    public var partial: [MediaPartialEntry]

    public init(complete: [MediaCacheEntry] = [], partial: [MediaPartialEntry] = []) {
        self.complete = complete
        self.partial = partial
    }
}

/// Một lượt tải: `GET /node/media/<id>` với `Range: bytes=<resumeOffset>-` khi `resumeOffset` lớn hơn 0.
/// `resumeOffset` bằng `expectedBytes` (tệp dở đã đủ byte, chưa kịp đổi tên) thì không cần tải, chỉ `finish`.
public struct MediaDownload: Sendable, Hashable, Codable {
    public var id: MediaID
    public var fileExtension: String
    public var etag: String
    public var expectedBytes: Int
    public var resumeOffset: Int

    public init(id: MediaID, fileExtension: String, etag: String, expectedBytes: Int, resumeOffset: Int = 0) {
        self.id = id
        self.fileExtension = fileExtension
        self.etag = etag
        self.expectedBytes = expectedBytes
        self.resumeOffset = resumeOffset
    }
}

/// Giới hạn của bộ đệm media.
public struct MediaSyncLimits: Sendable, Hashable {
    /// Trần mặc định 50 GB (kế hoạch giai đoạn 2b mục 5).
    public static let defaultMaxCacheBytes = 50 * 1_000 * 1_000 * 1_000

    public var maxCacheBytes: Int

    public init(maxCacheBytes: Int = MediaSyncLimits.defaultMaxCacheBytes) {
        self.maxCacheBytes = max(maxCacheBytes, 0)
    }
}

/// Kế hoạch đồng bộ media của máy con.
public struct MediaSyncPlan: Sendable, Hashable {
    /// Theo thứ tự tải.
    public var downloads: [MediaDownload]
    /// Tệp đủ cần xoá để vừa trần, cũ nhất trước. Không bao giờ có mã trong Danh sách cần có.
    public var evictions: [MediaID]
    /// Tệp dở cần bỏ (khác `etag`, dài hơn, không còn trong danh sách).
    public var discardPartials: [MediaID]
    /// Số byte còn phải tải của `downloads`.
    public var bytesRemaining: Int
    /// Số mục của danh sách chưa có bản đủ đúng phiên bản: sẽ tải, vượt trần, hay bị chặn.
    public var missingCount: Int
    /// Số mục nhóm `rest` để lại vì riêng danh sách đã vượt trần.
    public var overBudgetCount: Int
    /// Số mục bị chặn (tệp giải mã hỏng hai lần cùng `etag`, `NodeMediaStore.blocked(in:)`).
    public var blockedCount: Int

    public init(
        downloads: [MediaDownload] = [],
        evictions: [MediaID] = [],
        discardPartials: [MediaID] = [],
        bytesRemaining: Int = 0,
        missingCount: Int = 0,
        overBudgetCount: Int = 0,
        blockedCount: Int = 0
    ) {
        self.downloads = downloads
        self.evictions = evictions
        self.discardPartials = discardPartials
        self.bytesRemaining = bytesRemaining
        self.missingCount = missingCount
        self.overBudgetCount = overBudgetCount
        self.blockedCount = blockedCount
    }
}

/// Lập kế hoạch tải và dọn bộ đệm media của máy con (giai đoạn 2b, mục 5), thuần, tất định.
///
/// Luật:
/// - Tệp đủ cùng phần mở rộng, cùng số byte và cùng `etag` thì không tải. `etag` rỗng trong bộ đệm (chỉ mục vừa
///   dựng lại) mà cùng số byte thì chấp nhận; `NodeMediaStore.reconcile(with:)` điền `etag`.
/// - Khác `etag`, khác số byte hay khác phần mở rộng thì tải lại từ 0. Bản cũ vẫn ở bộ đệm và vẫn phát được tới khi
///   bản mới đủ: `NodeMediaStore.finish` mới thay nó (đổi tên `.part` đè lên, xoá bản cũ khác phần mở rộng).
/// - Tệp dở cùng `etag` (không rỗng) và ngắn hơn hoặc bằng số byte thì nối tiếp từ `bytesOnDisk`; khác `etag` hay dài
///   hơn thì bỏ, tải từ 0; không còn trong danh sách (hoặc đã có bản đủ) thì bỏ.
/// - Thứ tự tải: `urgent` (media cảnh đang vẽ còn thiếu, theo thứ tự cho; mã ngoài danh sách bị bỏ qua vì máy con
///   không được tải tệp ngoài danh sách), rồi `onAir`, `next`, `rest`; trong nhóm giữ thứ tự danh sách.
/// - Dọn: tổng (tệp đủ + sẽ tải) vượt trần thì bỏ tệp không có trong danh sách, `lastUsed` cũ nhất trước (bằng
///   nhau thì theo mã), tới khi vừa. Không bao giờ bỏ tệp có trong danh sách. Riêng danh sách đã vượt trần thì vẫn tải
///   `urgent`, `onAir`, `next`; mục `rest` không vừa thì để lại, đếm `overBudgetCount`.
public enum MediaSyncPlanner {
    public static func plan(
        manifest: MediaManifest,
        cache: MediaCacheSnapshot,
        urgent: [MediaID] = [],
        blocked: Set<MediaID> = [],
        limits: MediaSyncLimits = MediaSyncLimits()
    ) -> MediaSyncPlan {
        // Mã trùng trong ảnh chụp (không nên có): giữ mục đầu.
        let complete = Dictionary(cache.complete.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let partials = Dictionary(cache.partial.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var listed = Set<MediaID>(minimumCapacity: manifest.items.count)
        var keptBytes = 0
        var discard = Set<MediaID>()
        var blockedCount = 0
        // Hạng của mã urgent (thứ tự cho, lần đầu).
        var urgentRank: [MediaID: Int] = [:]
        for (rank, id) in urgent.enumerated() where urgentRank[id] == nil {
            urgentRank[id] = rank
        }
        let items = manifest.items
        // Ứng viên tải theo vị trí trong danh sách: (vị trí, chỗ nối tiếp).
        var candidates: [(index: Int, offset: Int)] = []
        candidates.reserveCapacity(items.count)
        // Ứng viên urgent: (hạng, vị trí trong `candidates`).
        var urgentCandidates: [(rank: Int, position: Int)] = []
        var candidateIDs = Set<MediaID>()
        for index in items.indices {
            let item = items[index]
            guard listed.insert(item.id).inserted else {
                continue
            }
            if let entry = complete[item.id], isSatisfied(entry, by: item) {
                keptBytes = saturatingAdd(keptBytes, entry.byteCount)
                continue
            }
            if blocked.contains(item.id) {
                blockedCount += 1
                continue
            }
            var offset = 0
            if let partial = partials[item.id] {
                candidateIDs.insert(item.id)
                if !partial.etag.isEmpty, partial.etag == item.etag, partial.bytesOnDisk >= 0,
                    partial.bytesOnDisk <= item.byteCount
                {
                    offset = partial.bytesOnDisk
                } else {
                    discard.insert(item.id)
                }
            }
            if !urgentRank.isEmpty, let rank = urgentRank[item.id] {
                urgentCandidates.append((rank, candidates.count))
            }
            candidates.append((index, offset))
        }
        // Tệp dở không còn trong danh sách, hay của mục không cần tải (đã đủ, bị chặn), thì bỏ.
        for id in partials.keys where !candidateIDs.contains(id) {
            discard.insert(id)
        }

        // Thứ tự: urgent trước (theo thứ tự cho), rồi từng nhóm ưu tiên; ứng viên đã theo vị trí trong danh sách nên
        // chia nhóm giữ nguyên thứ tự, không cần sắp xếp cả danh sách.
        var isUrgent = [Bool](repeating: false, count: candidates.count)
        var ordered: [Int] = []
        ordered.reserveCapacity(candidates.count)
        for entry in urgentCandidates.sorted(by: { $0.rank < $1.rank }) {
            isUrgent[entry.position] = true
            ordered.append(entry.position)
        }
        for priority in MediaSyncPriority.allCases {
            for position in candidates.indices
            where !isUrgent[position] && items[candidates[position].index].priority == priority {
                ordered.append(position)
            }
        }

        var downloads: [MediaDownload] = []
        downloads.reserveCapacity(ordered.count)
        var plannedBytes = keptBytes
        var bytesRemaining = 0
        var overBudget = 0
        for position in ordered {
            let item = items[candidates[position].index]
            let offset = candidates[position].offset
            let fits = saturatingAdd(plannedBytes, item.byteCount) <= limits.maxCacheBytes
            guard fits || item.priority != .rest || isUrgent[position] else {
                overBudget += 1
                continue
            }
            plannedBytes = saturatingAdd(plannedBytes, item.byteCount)
            bytesRemaining = saturatingAdd(bytesRemaining, max(item.byteCount - offset, 0))
            downloads.append(
                MediaDownload(
                    id: item.id, fileExtension: item.fileExtension, etag: item.etag, expectedBytes: item.byteCount,
                    resumeOffset: offset))
        }

        // Dọn tệp không cần, cũ nhất trước (bằng nhau thì theo mã). Chỉ sắp xếp khi thật sự phải dọn.
        let unneeded = cache.complete.indices.filter { index in
            let id = cache.complete[index].id
            return !listed.contains(id) && complete[id] == cache.complete[index]
        }
        var unneededBytes = 0
        for index in unneeded {
            unneededBytes = saturatingAdd(unneededBytes, cache.complete[index].byteCount)
        }
        var evictionOrder: [Int] = []
        if saturatingAdd(plannedBytes, unneededBytes) > limits.maxCacheBytes {
            let times = unneeded.map { cache.complete[$0].lastUsed.timeIntervalSince1970 }
            evictionOrder = unneeded.indices.sorted { lhs, rhs in
                times[lhs] != times[rhs]
                    ? times[lhs] < times[rhs] : cache.complete[unneeded[lhs]].id < cache.complete[unneeded[rhs]].id
            }.map { unneeded[$0] }
        }
        var evictions: [MediaID] = []
        for index in evictionOrder where saturatingAdd(plannedBytes, unneededBytes) > limits.maxCacheBytes {
            let entry = cache.complete[index]
            evictions.append(entry.id)
            unneededBytes -= max(entry.byteCount, 0)
        }

        return MediaSyncPlan(
            downloads: downloads,
            evictions: evictions,
            discardPartials: discard.sorted(),
            bytesRemaining: bytesRemaining,
            missingCount: candidates.count + blockedCount,
            overBudgetCount: overBudget,
            blockedCount: blockedCount
        )
    }

    /// Tệp đủ dùng được cho mục này.
    public static func isSatisfied(_ entry: MediaCacheEntry, by item: MediaManifestItem) -> Bool {
        entry.byteCount == item.byteCount && entry.fileExtension == item.fileExtension
            && (entry.etag == item.etag || entry.etag.isEmpty)
    }

    static func saturatingAdd(_ lhs: Int, _ rhs: Int) -> Int {
        let (sum, overflow) = lhs.addingReportingOverflow(max(rhs, 0))
        return overflow ? Int.max : sum
    }
}
