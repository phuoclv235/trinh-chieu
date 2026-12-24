import Foundation

/// Nguồn hình của một dòng gửi Zoom (TZ.18 mục 2.2).
public enum ZoomSendSource: Sendable, Hashable, Codable {
    /// `.broadcast`: "Hình gửi Zoom" (bố cục chọn ở tab Gửi đi); `.program`: "Màn LED". `.stage` không hợp lệ.
    case output(OutputTarget)
    /// Một camera của máy, kể cả bí danh `camera-main`; hình sạch, phủ kín khung.
    case camera(InputSourceID)

    private enum CodingKeys: String, CodingKey {
        case type
        case target
        case id
    }

    private enum Kind: String, Codable {
        case output
        case camera
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .output:
            self = .output(try container.decode(OutputTarget.self, forKey: .target))
        case .camera:
            self = .camera(try container.decode(InputSourceID.self, forKey: .id))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .output(let target):
            try container.encode(Kind.output, forKey: .type)
            try container.encode(target, forKey: .target)
        case .camera(let id):
            try container.encode(Kind.camera, forKey: .type)
            try container.encode(id, forKey: .id)
        }
    }

    /// Nhãn mặc định khi người dùng chưa đặt (mục 2.3).
    func defaultLabel(cameraNames: [InputSourceID: String]) -> String {
        switch self {
        case .output(.program): return UIText.t("Màn LED")
        case .output: return UIText.t("Trang chiếu")
        case .camera(let id): return cameraNames[id].flatMap(ZoomSendLine.cleanLabel) ?? "Camera"
        }
    }
}

/// Một dòng của đội hình gửi.
public struct ZoomSendLine: Sendable, Hashable, Codable, Identifiable {
    /// Nhãn dài nhất (đếm ký tự).
    public static let maxLabelLength = 24

    public var id: UUID
    public var source: ZoomSendSource
    /// `nil`: nhãn mặc định theo nguồn. Dòng đầu bỏ qua.
    public var label: String?
    /// Tắt: dòng 2, 3 không vào phòng. Dòng đầu luôn coi là bật.
    public var isEnabled: Bool

    public init(id: UUID = UUID(), source: ZoomSendSource, label: String? = nil, isEnabled: Bool = true) {
        self.id = id
        self.source = source
        self.label = label.flatMap(Self.cleanLabel)
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case source
        case label
        case isEnabled
    }

    /// Khoan dung: thiếu hay hỏng `id`, `label`, `isEnabled` thì về mặc định. `source` hỏng hay lạ thì ném lỗi để đội
    /// hình bỏ dòng này.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let source = try container.decode(ZoomSendSource.self, forKey: .source)
        self.init(
            id: (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID(),
            source: source,
            label: (try? container.decodeIfPresent(String.self, forKey: .label)) ?? nil,
            isEnabled: (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(label, forKey: .label)
        try container.encode(isEnabled, forKey: .isEnabled)
    }

    /// Chuẩn hoá NFC, bỏ khoảng trắng đầu cuối, cắt còn ``maxLabelLength`` ký tự; rỗng thì `nil`.
    static func cleanLabel(_ raw: String) -> String? {
        let trimmed = raw.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let cut = String(trimmed.prefix(maxLabelLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        return cut.isEmpty ? nil : cut
    }
}

/// Cảnh báo của đội hình (không chặn).
public enum ZoomSendLineupWarning: Sendable, Hashable {
    case duplicateSource

    public var text: String {
        switch self {
        case .duplicateSource: return UIText.t("Hai luồng đang gửi cùng một hình")
        }
    }
}

/// Đội hình gửi Zoom (TZ.18): tối đa ba dòng, dòng đầu là Cầu nối Chính, hai dòng sau là Cầu nối gửi 1 và 2. Lưu ở cài
/// đặt của máy (khoá `zoom.send.lineup`), không vào thư viện.
public struct ZoomSendLineup: Sendable, Hashable, Codable {
    public static let maxLines = 3
    /// Một dòng gửi "Hình gửi Zoom": đúng hành vi trước TZ.18.
    public static let standard = ZoomSendLineup(lines: [
        ZoomSendLine(id: UUID(hashing: "zoom-send:main"), source: .output(.broadcast))
    ])

    /// Dòng đầu là Cầu nối Chính.
    public var lines: [ZoomSendLine]

    public init(lines: [ZoomSendLine]) {
        self.lines = lines
    }

    private enum CodingKeys: String, CodingKey {
        case lines
    }

    /// Khoan dung: dòng hỏng hay có nguồn lạ bị bỏ; thiếu `lines` thì về ``standard``. Luôn trả bản đã ``repaired()``.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let lossy = (try? container.decodeIfPresent([Lossy].self, forKey: .lines)) ?? nil
        self = ZoomSendLineup(lines: lossy?.compactMap(\.line) ?? []).repaired()
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(lines, forKey: .lines)
    }

    /// Đọc từ dữ liệu đã lưu; thiếu hay hỏng cả tệp thì về ``standard``.
    public static func decode(_ data: Data?) -> ZoomSendLineup {
        guard let data, let lineup = try? JSONDecoder().decode(ZoomSendLineup.self, from: data) else {
            return .standard
        }
        return lineup
    }

    private struct Lossy: Decodable {
        var line: ZoomSendLine?

        init(from decoder: any Decoder) throws {
            line = try? ZoomSendLine(from: decoder)
        }
    }

    /// Rỗng thì về ``standard``; cắt còn ba dòng; `id` trùng thì cấp mới; nguồn màn nhắc về "Hình gửi Zoom"; dòng đầu
    /// luôn bật và không có nhãn; nhãn chuẩn hoá.
    public func repaired() -> ZoomSendLineup {
        guard !lines.isEmpty else { return .standard }
        var seen: Set<UUID> = []
        var result: [ZoomSendLine] = []
        for (index, original) in lines.prefix(Self.maxLines).enumerated() {
            var line = original
            if !seen.insert(line.id).inserted {
                line.id = UUID()
                seen.insert(line.id)
            }
            if line.source == .output(.stage) {
                line.source = .output(.broadcast)
            }
            line.label = line.label.flatMap(ZoomSendLine.cleanLabel)
            if index == 0 {
                line.isEnabled = true
                line.label = nil
            }
            result.append(line)
        }
        return ZoomSendLineup(lines: result)
    }

    /// Cảnh báo không chặn: hai dòng cùng một nguồn hình.
    public var warnings: [ZoomSendLineupWarning] {
        let sources = lines.map(\.source)
        return Set(sources).count < sources.count ? [.duplicateSource] : []
    }

    /// Vai của một dòng, theo **vị trí** (tắt dòng 2 thì dòng 3 vẫn là `send(2)`).
    public func role(of line: ZoomSendLine.ID) -> ZoomBridgeRole? {
        guard let index = lines.firstIndex(where: { $0.id == line }) else { return nil }
        return Self.role(at: index)
    }

    /// Dòng mang một vai.
    public func line(for role: ZoomBridgeRole) -> ZoomSendLine? {
        let index: Int
        switch role {
        case .main: index = 0
        case .send(let number): index = number
        case .grid: return nil
        }
        return lines.indices.contains(index) ? lines[index] : nil
    }

    /// Các dòng đang bật, Cầu nối Chính đứng đầu.
    public var activeRoles: [ZoomBridgeRole] {
        lines.indices.compactMap { index in
            index == 0 || lines[index].isEnabled ? Self.role(at: index) : nil
        }
    }

    /// Tên trong phòng của một vai: dòng đầu là `base`; dòng 2, 3 là `base + " " + nhãn`, nhãn mặc định theo nguồn.
    /// Trùng tên dòng trước hay trùng `reserved` (tên Cầu nối lưới) thì thêm " 2", " 3"….
    public func participantName(
        for role: ZoomBridgeRole, base: String, cameraNames: [InputSourceID: String], reserved: Set<String>
    ) -> String {
        guard case .send(let number) = role else { return role.participantName(base: base) }
        return names(base: base, cameraNames: cameraNames, reserved: reserved)[number]
            ?? role.participantName(base: base)
    }

    /// Tên của mọi dòng theo vị trí (0 là Cầu nối Chính).
    func names(base: String, cameraNames: [InputSourceID: String], reserved: Set<String>) -> [Int: String] {
        var taken = Set(reserved.map { $0.precomposedStringWithCanonicalMapping })
        var result: [Int: String] = [:]
        for index in lines.indices {
            if index == 0 {
                result[0] = base
                taken.insert(base.precomposedStringWithCanonicalMapping)
                continue
            }
            let line = lines[index]
            let label = line.label ?? line.source.defaultLabel(cameraNames: cameraNames)
            let stem = "\(base) \(label)".precomposedStringWithCanonicalMapping
            var name = stem
            var suffix = 2
            while taken.contains(name) {
                name = "\(stem) \(suffix)"
                suffix += 1
            }
            taken.insert(name)
            result[index] = name
        }
        return result
    }

    static func role(at index: Int) -> ZoomBridgeRole {
        index == 0 ? .main : .send(index)
    }
}

/// Người dự là chính Hệ thống (TZ.18 mục 3.4): không được lên Sân khấu, chọn làm người nói, xin luồng hay đếm.
public enum ZoomOwnParticipants {
    /// Mã người dự là các Cầu nối khác của Hệ thống: lấy theo mã mỗi Cầu nối tự báo; Cầu nối nào chưa báo thì khớp
    /// đúng tên (so sau khi chuẩn hoá NFC, bỏ khoảng trắng đầu cuối). Khớp tên chỉ là đường lùi trong vài giây đầu:
    /// người dự thật trùng đúng tên sẽ bị loại nhầm cho tới khi Cầu nối báo mã. Chấp nhận.
    public static func ids(in roster: ZoomRoster, reported: [ZoomBridgeRole: UInt32], names: Set<String>) -> Set<UInt32>
    {
        var result = Set(reported.values)
        guard !names.isEmpty else { return result }
        func normalized(_ text: String) -> String {
            text.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let wanted = Set(names.map(normalized))
        // Tên của Cầu nối đã báo mã thì không còn khớp theo tên (tránh loại nhầm người thật trùng tên).
        let reportedNames = Set(
            reported.values.compactMap { roster[$0] }.map { normalized($0.displayName) })
        for participant in roster.participants
        where wanted.contains(normalized(participant.displayName))
            && !reportedNames.contains(normalized(participant.displayName))
        {
            result.insert(participant.id)
        }
        return result
    }
}
