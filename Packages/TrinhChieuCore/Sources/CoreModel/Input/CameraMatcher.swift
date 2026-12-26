import Foundation

/// Danh tính của một camera (TV.1), ghi lại lần cuối thấy thiết bị. Mã thiết bị quay phim USB trên macOS đi theo cổng
/// cắm, nên ``CameraMatcher`` khớp thêm theo kiểu máy và tên khi mã đổi.
public struct CameraIdentity: Sendable, Hashable, Codable {
    /// Mã thiết bị lần cuối thấy (đổi khi cắm sang cổng khác).
    public var uniqueID: String
    /// Kiểu máy do thiết bị khai. Rỗng thì không dùng để khớp.
    public var modelID: String
    /// Tên hiển thị lần cuối.
    public var name: String

    public init(uniqueID: String, modelID: String, name: String) {
        self.uniqueID = uniqueID
        self.modelID = modelID
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case uniqueID
        case modelID
        case name
    }

    /// Giải mã khoan dung: chỉ `uniqueID` bắt buộc.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            uniqueID: try container.decode(String.self, forKey: .uniqueID),
            modelID: (try? container.decodeIfPresent(String.self, forKey: .modelID)) ?? "",
            name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "")
    }
}

/// Một camera đang có trên máy, do lớp bắt hình (AVFoundation trên Mac) liệt kê.
public struct CameraCandidate: Sendable, Hashable {
    public var uniqueID: String
    public var modelID: String
    public var name: String

    public init(uniqueID: String, modelID: String, name: String) {
        self.uniqueID = uniqueID
        self.modelID = modelID
        self.name = name
    }

    /// Danh tính để lưu khi gắn nguồn với thiết bị này.
    public var identity: CameraIdentity {
        CameraIdentity(uniqueID: uniqueID, modelID: modelID, name: name)
    }
}

/// Nhận lại đúng camera của một nguồn sau khi rút cắm, đổi cổng hay khởi động lại (TV.1). Hàm thuần, tất định.
public enum CameraMatcher {
    /// Thiết bị nên gắn cho `identity` lúc này; `nil`: nguồn ở trạng thái "chờ camera".
    ///
    /// Thứ tự: (1) `uniqueID` khớp; (2) đúng một ứng viên chưa bị lấy cùng `modelID` và cùng tên; (3) đúng một ứng viên
    /// chưa bị lấy cùng `modelID`. Còn lại `nil`: hai máy cùng kiểu mà không phân biệt được thì chờ người dùng chọn lại.
    /// `modelID` rỗng không bao giờ dùng để khớp.
    ///
    /// - Parameters:
    ///   - taken: mã thiết bị đã gắn cho camera khác trong danh sách (một thiết bị không gắn cho hai nguồn).
    ///   - reserved: mã thiết bị đã ghi trong danh tính của camera khác trong danh sách, kể cả camera chưa chạy. Chỉ
    ///     loại khỏi bước khớp theo kiểu máy: hai camera cùng kiểu, một cái lỏng dây lúc mở máy, thì camera kia không
    ///     được lấy thiết bị của camera đã mở trước (rồi ghi đè danh tính, đổi vai vĩnh viễn; dò lỗi 25/12, M5).
    public static func bestMatch(
        for identity: CameraIdentity, among candidates: [CameraCandidate], taken: Set<String>,
        reserved: Set<String> = []
    ) -> CameraCandidate? {
        if !identity.uniqueID.isEmpty, !taken.contains(identity.uniqueID),
            let exact = candidates.first(where: { $0.uniqueID == identity.uniqueID })
        {
            return exact
        }
        guard !identity.modelID.isEmpty else {
            return nil
        }
        var free: [CameraCandidate] = []
        var ids: Set<String> = []
        for candidate in candidates
        where candidate.modelID == identity.modelID && !taken.contains(candidate.uniqueID)
            && !reserved.contains(candidate.uniqueID) && ids.insert(candidate.uniqueID).inserted
        {
            free.append(candidate)
        }
        let sameName = free.filter { $0.name == identity.name }
        if sameName.count == 1 {
            return sameName[0]
        }
        if sameName.count > 1 {
            return nil
        }
        return free.count == 1 ? free[0] : nil
    }

    /// Mã thiết bị trong danh tính của mọi camera của `list` trừ `id` (tham số `reserved` của ``bestMatch``).
    public static func reservedIDs(in list: InputSourceList, except id: InputSourceID) -> Set<String> {
        var ids: Set<String> = []
        for source in list.sources where source.id != id {
            if case .camera(let identity) = source.kind, !identity.uniqueID.isEmpty {
                ids.insert(identity.uniqueID)
            }
        }
        return ids
    }

    /// Gắn mọi camera của `list` với thiết bị, theo thứ tự danh sách: camera trước được ưu tiên. Nguồn khớp đúng mã
    /// được xét trước để camera khác không lấy mất thiết bị của nó.
    public static func assign(_ list: InputSourceList, among candidates: [CameraCandidate]) -> [InputSourceID:
        CameraCandidate]
    {
        var result: [InputSourceID: CameraCandidate] = [:]
        var taken: Set<String> = []
        let cameras: [(InputSourceID, CameraIdentity)] = list.sources.compactMap { source in
            if case .camera(let identity) = source.kind {
                return (source.id, identity)
            }
            return nil
        }
        let present = Set(candidates.map(\.uniqueID))
        for (id, identity) in cameras where present.contains(identity.uniqueID) && !taken.contains(identity.uniqueID) {
            if let found = candidates.first(where: { $0.uniqueID == identity.uniqueID }) {
                result[id] = found
                taken.insert(found.uniqueID)
            }
        }
        for (id, identity) in cameras where result[id] == nil {
            let others = reservedIDs(in: list, except: id)
            if let found = bestMatch(for: identity, among: candidates, taken: taken, reserved: others) {
                result[id] = found
                taken.insert(found.uniqueID)
            }
        }
        return result
    }

    /// Tên các camera cần dùng mà không tìm ra thiết bị (phép kiểm trước buổi nhóm, TD.8). `needed`: mã nguồn đang
    /// ghim hoặc nằm trong bố cục đang chọn (bí danh ``InputSourceID/mainCamera`` được đổi ra mã thật). Không trùng,
    /// theo thứ tự danh sách.
    public static func missing(
        needed: Set<InputSourceID>, in list: InputSourceList, among candidates: [CameraCandidate]
    ) -> [String] {
        let wanted = Set(needed.compactMap { list.resolved($0) })
        let matched = assign(list, among: candidates)
        return list.cameras.filter { wanted.contains($0.id) && matched[$0.id] == nil }.map { source in
            if !source.name.isEmpty {
                return source.name
            }
            if case .camera(let identity) = source.kind {
                return InputSource.cleanName(identity.name)
            }
            return ""
        }
    }
}
