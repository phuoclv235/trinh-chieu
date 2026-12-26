import CoreModel
import Foundation

/// Quảng bá máy chủ trong mạng nội bộ bằng Bonjour (TM.5 phát, TM.6 tìm): kiểu dịch vụ và bản ghi TXT.
public enum NodeBonjour {
    /// Kiểu dịch vụ (`docs/giao-thuc-may-con.md`). Phải có trong `NSBonjourServices` của `Info.plist`.
    public static let serviceType = "_trinhchieu-node._tcp"
    public static let masterIDKey = "masterID"
    public static let nameKey = "name"
    public static let protoKey = "proto"
    /// Nhiệm kỳ (TM.11); chỉ ghi khi lớn hơn 0.
    public static let termKey = "term"

    /// Bản ghi TXT của máy chủ: `masterID` để máy con tìm lại khi địa chỉ đổi, tên hiện cạnh mã ghép, phiên bản giao
    /// thức. Tên đã làm sạch, tối đa 64 ký tự (một mục TXT tối đa 255 byte).
    public static func txt(
        masterID: UUID, name: String, proto: Int = NodeProtocolVersion.current, term: Int = 0
    ) -> [String: String] {
        var record = [
            masterIDKey: masterID.uuidString, nameKey: NodeRegistry.cleanName(name), protoKey: String(proto),
        ]
        if term > 0 {
            record[termKey] = String(term)
        }
        return record
    }

    /// Đọc bản ghi TXT khoan dung: trường thiếu hay sai dạng là `nil`; `term` thiếu hay sai là 0 (máy chủ bản cũ).
    public static func parse(_ txt: [String: String]) -> (masterID: UUID?, name: String?, proto: Int?, term: Int) {
        let name = txt[nameKey].map { NodeRegistry.cleanName($0) }
        let term = txt[termKey].flatMap { Int($0) }.flatMap { StandbyTerm.isValid($0) ? $0 : nil } ?? 0
        return (txt[masterIDKey].flatMap(UUID.init(uuidString:)), name, txt[protoKey].flatMap { Int($0) }, term)
    }
}

/// Quyết định cảnh báo máy con nào lên thanh cảnh báo của máy chủ (TM.5). Thuần.
///
/// - **Ân hạn lúc khởi động:** máy chủ vừa mở (hay vừa bật "Cho máy con nối vào") thì máy con chưa kịp nối lại; trong
///   `startupGrace` giây không báo "mất liên lạc" hay "chậm".
/// - Máy con không được gán màn nào (mọi màn "Không dùng") thì không báo mất liên lạc: không có màn nào đứng hình.
public struct NodeWarningGate: Sendable, Hashable {
    public static let startupGrace: TimeInterval = 15
    /// Máy con không phát được tiếng chương trình liên tục chừng này giây mới báo (TM.15).
    public static let programAudioGrace: TimeInterval = 15

    public var startedAt: Date

    public init(startedAt: Date) {
        self.startedAt = startedAt
    }

    public func inGrace(now: Date) -> Bool {
        now.timeIntervalSince(startedAt) < Self.startupGrace
    }

    /// Cảnh báo cần hiện, theo thứ tự máy con. `assigned`: máy con có ít nhất một màn được gán vai. `farRoom` (TM.18): máy
    /// con đường xa mất liên lạc thành `remoteLost` kèm số giây, vừa hiện Trang chờ thì có `holdingShown`; `false` thì như
    /// trước TM.18.
    public func warnings(
        statuses: [NodeStatus], assigned: Set<NodeID>, now: Date, farRoom: Bool = false
    ) -> [NodeWarning] {
        let grace = inGrace(now: now)
        return statuses.flatMap { status -> [NodeWarning] in
            let passed = status.warnings.filter { warning in
                switch warning {
                case .offline(let id):
                    return !grace && assigned.contains(id)
                case .remoteLost(let id, _):
                    return !grace && assigned.contains(id)
                case .holdingShown:
                    return true
                case .lagging, .linkWeak:
                    return !grace
                case .versionMismatch, .missingMedia, .missingFonts, .noInputs, .unverifiedMaster:
                    return true
                case .noProgramAudio:
                    return status.programAudioMissingSince.map {
                        now.timeIntervalSince($0) >= Self.programAudioGrace
                    } ?? false
                }
            }
            guard farRoom, status.link == .far else {
                return passed
            }
            guard status.health == .offline else {
                return passed + (status.report?.holding == true ? [.holdingShown(status.nodeID)] : [])
            }
            // Chưa nghe được lần nào từ lúc mở máy chủ: tính từ lúc mở.
            let seconds = Int(max(now.timeIntervalSince(status.lastHeard ?? startedAt), 0))
            return passed.map { warning in
                if case .offline(let id) = warning { .remoteLost(id, seconds: seconds) } else { warning }
            }
        }
    }
}

extension NodeWarning {
    /// Dải "Máy dự phòng … chưa sẵn sàng" (TM.11, ``StandbyText/notReadyBanner(_:)``) đã nói đủ ý của cảnh báo này khi nó
    /// là của chính máy dự phòng: mất liên lạc (kể cả ở đường xa, TM.18) và khác phiên bản. Tầng ứng dụng chỉ bỏ khi dải
    /// đó đang hiện. `holdingShown` thì giữ: nó báo máy đó **đã nối lại** và người xem vừa thấy Trang chờ, dải không nói.
    public var isCoveredByStandbyBanner: Bool {
        switch self {
        case .offline, .remoteLost, .versionMismatch:
            true
        case .lagging, .missingMedia, .missingFonts, .noInputs, .noProgramAudio, .linkWeak, .holdingShown,
            .unverifiedMaster:
            false
        }
    }
}

extension NodeRegistryArchive {
    /// Có nên ghi lại Keychain: tên, vai, màn hay mã thiết bị đổi thì ghi ngay; chỉ "lần cuối thấy" đổi thì tối đa
    /// mỗi `lastSeenInterval` giây (mỗi yêu cầu của máy con đều đổi giờ đó).
    public static let lastSeenInterval: TimeInterval = 300

    public static func needsSave(
        saved: NodeRegistryArchive, current: NodeRegistryArchive, lastSave: Date, now: Date
    ) -> Bool {
        guard saved != current else {
            return false
        }
        func stable(_ archive: NodeRegistryArchive) -> [NodeRegistryArchive.Node] {
            archive.nodes.map { entry in
                var node = entry
                node.node.lastSeen = Date(timeIntervalSince1970: 0)
                return node
            }
        }
        if stable(saved) != stable(current) {
            return true
        }
        return now.timeIntervalSince(lastSave) >= lastSeenInterval
    }
}

/// Ba nhóm mã media cho `MediaManifestBuilder` (kế hoạch giai đoạn 2b mục 5): đang lên màn, mục kế tiếp trong chương
/// trình, phần còn lại. Thuần.
public enum NodeManifestSources {
    public struct Groups: Sendable, Equatable {
        public var onAir: [MediaID]
        public var next: [MediaID]
        public var rest: [MediaID]

        public init(onAir: [MediaID], next: [MediaID], rest: [MediaID]) {
            self.onAir = onAir
            self.next = next
            self.rest = rest
        }
    }

    /// - `scenes`: cảnh đang trên các Đầu ra đích.
    /// - `lookScenes`: cảnh của các kênh riêng (TM.8, ``NodeHub/publishedScenes(for:)-(Set<NodeChannel>)``): ảnh nền,
    ///   logo của Cảnh đầu ra riêng cũng thành "đang chiếu", sau media của `scenes`.
    /// - `planItems`: media của từng mục chương trình theo thứ tự (mã mục, media).
    /// - `liveItemID`: mục đang chiếu; `nil` thì "mục kế tiếp" là mục đầu có media.
    /// - `extra`: Bảng bấm nhanh, danh sách phát đang ghim, cả thư viện khi bật "Chép cả thư viện media".
    /// - `audio`: nhạc đang ở lớp Âm thanh (TM.13), đứng đầu nhóm "đang lên màn". Nhạc của mục chương trình (tự phát hay
    ///   không) nằm trong `media` của mục đó nên theo nhóm của mục.
    /// - `holding`: tệp Trang chờ của phòng phụ (TM.18), đứng đầu danh sách để luôn có sẵn trên đĩa máy con. Danh sách
    ///   dùng chung cho mọi máy con nên máy nội bộ cũng chép tệp này; chưa đặt thì danh sách như cũ.
    public static func groups(
        scenes: [RenderScene], lookScenes: [RenderScene] = [], planItems: [(id: UUID, media: [MediaID])],
        liveItemID: UUID?, extra: [MediaID], audio: [MediaID] = [], holding: [MediaID] = []
    ) -> Groups {
        var onAir: [MediaID] = []
        var seen = Set<MediaID>()
        for id in holding where seen.insert(id).inserted {
            onAir.append(id)
        }
        for id in audio where seen.insert(id).inserted {
            onAir.append(id)
        }
        for scene in scenes + lookScenes {
            for id in MediaManifestBuilder.mediaIDs(in: scene) where seen.insert(id).inserted {
                onAir.append(id)
            }
        }
        var nextIndex: Int?
        if let liveItemID, let index = planItems.firstIndex(where: { $0.id == liveItemID }) {
            nextIndex = planItems[(index + 1)...].firstIndex { !$0.media.isEmpty }
        } else if liveItemID == nil {
            nextIndex = planItems.firstIndex { !$0.media.isEmpty }
        }
        let next = nextIndex.map { planItems[$0].media } ?? []
        var rest: [MediaID] = []
        for (index, item) in planItems.enumerated() where index != nextIndex {
            rest.append(contentsOf: item.media)
        }
        rest.append(contentsOf: extra)
        return Groups(onAir: onAir, next: next, rest: rest)
    }
}

extension PreflightMachineFacts.Node {
    /// Dòng Kiểm tra trước giờ của một máy con từ tình trạng ở máy chủ.
    public init(name: String, status: NodeStatus) {
        self.init(
            name: name, offline: status.health == .offline, incompatible: status.incompatible,
            missingMedia: status.missingMediaCount, missingFonts: status.missingFonts)
    }
}

/// Ảnh thử phía máy chủ (TM.7, nút "Ảnh thử" ở từng màn của máy con, mẫu `design/nodes.html`): bấm là bật, bấm lần nữa
/// là tắt; tự tắt sau `NodeTestPattern.defaultSeconds` giây để ảnh thử không bị quên trên màn LED. Thuần.
public struct NodeTestPatternSchedule: Sendable, Equatable {
    public let lifetime: TimeInterval
    /// Giờ tự tắt theo máy con, theo UUID màn.
    public private(set) var entries: [NodeID: [String: Date]] = [:]

    public init(lifetime: TimeInterval = NodeTestPattern.defaultSeconds) {
        self.lifetime = max(lifetime, 1)
    }

    public func isOn(_ nodeID: NodeID, display: String, now: Date) -> Bool {
        entries[nodeID]?[display].map { $0 > now } ?? false
    }

    /// Bật hay tắt một màn; trả tin `testPattern` đầy đủ cho máy con đó.
    public mutating func toggle(_ nodeID: NodeID, display: String, now: Date) -> NodeTestPattern {
        var current = (entries[nodeID] ?? [:]).filter { $0.value > now }
        if current[display] != nil {
            current[display] = nil
        } else if current.count < NodeTestPattern.maxDisplays {
            current[display] = now.addingTimeInterval(lifetime)
        }
        entries[nodeID] = current.isEmpty ? nil : current
        return pattern(for: nodeID, now: now)
    }

    /// Tin `testPattern` hiện tại của một máy con (giây còn lại theo màn tắt muộn nhất).
    public func pattern(for nodeID: NodeID, now: Date) -> NodeTestPattern {
        let current = (entries[nodeID] ?? [:]).filter { $0.value > now }
        let left = current.values.map { $0.timeIntervalSince(now) }.max() ?? 0
        return NodeTestPattern(displays: current.keys.sorted(), seconds: left.rounded(.up))
    }

    /// Bỏ màn đã hết hạn; trả các máy con vừa đổi kèm tin mới.
    public mutating func expire(now: Date) -> [NodeID: NodeTestPattern] {
        var changed: [NodeID: NodeTestPattern] = [:]
        for (nodeID, displays) in entries {
            let alive = displays.filter { $0.value > now }
            guard alive.count != displays.count else {
                continue
            }
            entries[nodeID] = alive.isEmpty ? nil : alive
            changed[nodeID] = pattern(for: nodeID, now: now)
        }
        return changed
    }

    /// Quên máy con (gỡ, rời).
    public mutating func forget(_ nodeID: NodeID) {
        entries[nodeID] = nil
    }
}
