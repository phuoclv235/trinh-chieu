import Foundation

/// Hằng số của giao thức giữa Hệ thống và Màn chắn (TR.3).
public enum CurtainProtocol {
    /// Phiên bản giao thức. Màn chắn chỉ trả lời `hello` cùng phiên bản; Hệ thống thấy `ready` lệch phiên bản (hoặc
    /// không thấy `ready`) thì gửi `bye` cho Màn chắn cũ rồi mở Màn chắn của gói mới.
    public static let version = 1
    /// Mỗi tin là một dòng JSON, không quá cỡ này (không tính ký tự xuống dòng).
    public static let maxLineBytes = 4_096
    /// Số đầu ra tối đa trong một tin `outputs`.
    public static let maxOutputs = 16
    /// Số ngăn của mỗi đầu ra trong vùng nhớ chung.
    public static let slotCount = 2
    /// Cạnh lớn nhất của một khung (điểm ảnh).
    public static let maxDimension = 8_192
    /// Tên vùng nhớ chung tối đa 31 byte (giới hạn `PSHMNAMLEN` của macOS).
    public static let maxShmNameBytes = 31
    static let maxTextBytes = 128
}

/// Một đầu ra màn hình mà Màn chắn giữ hình: cỡ khung và tên vùng nhớ chung chứa hai ngăn của nó.
public struct CurtainOutput: Sendable, Equatable, Codable {
    public var id: String
    /// Định danh màn (UUID như `OutputRouter`): Màn chắn gắn cửa sổ theo định danh này, không theo thứ tự.
    public var displayUUID: String
    public var width: Int
    public var height: Int
    public var bytesPerRow: Int
    /// Tên POSIX bắt đầu bằng "/", không có "/" nào khác, tối đa 31 byte.
    public var shmName: String

    public init(id: String, displayUUID: String, width: Int, height: Int, bytesPerRow: Int, shmName: String) {
        self.id = id
        self.displayUUID = displayUUID
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.shmName = shmName
    }

    /// Mọi số đều trong biên trước khi bên nhận dùng để tính vùng nhớ.
    public var isValid: Bool {
        let range = 1...CurtainProtocol.maxDimension
        guard range.contains(width), range.contains(height) else { return false }
        // Chặn trên để tích không tràn và một khung không quá 256 MB.
        guard bytesPerRow >= width * 4, bytesPerRow <= CurtainProtocol.maxDimension * 4 + 4_096 else { return false }
        guard CurtainText.isValid(id), CurtainText.isValid(displayUUID) else { return false }
        return CurtainNames.isValidShmName(shmName)
    }

    /// Cỡ một ngăn (byte).
    public var slotByteCount: Int { bytesPerRow * height }
    /// Cỡ cả vùng nhớ chung của đầu ra (hai ngăn).
    public var sharedMemoryByteCount: Int { slotByteCount * CurtainProtocol.slotCount }

    /// Vị trí đầu ngăn trong vùng nhớ chung; `nil` khi số ngăn sai.
    public func offset(ofSlot slot: Int) -> Int? {
        guard (0..<CurtainProtocol.slotCount).contains(slot) else { return nil }
        return slot * slotByteCount
    }
}

/// Tin trao đổi qua ổ cắm Unix, mỗi tin một dòng JSON.
public enum CurtainMessage: Sendable, Equatable {
    /// Hệ thống chào ngay khi nối. `crashLoopWindow` lấy từ `ShowJournal.crashLoopWindow`.
    case hello(protocolVersion: Int, appBuild: String, pid: Int32, crashLoopWindow: Double)
    /// Toàn bộ danh sách đầu ra hiện tại; đầu ra vắng trong danh sách thì Màn chắn đóng cửa sổ của nó.
    case outputs([CurtainOutput])
    /// Hệ thống đã ghi xong ngăn `slot` của đầu ra; `sequence` tăng dần theo từng đầu ra.
    case frame(outputID: String, slot: Int, sequence: UInt64)
    /// Hệ thống thoát sạch: Màn chắn đóng cửa sổ và thoát, không mở lại.
    case bye
    /// Màn chắn trả lời `hello`.
    case ready(protocolVersion: Int, helperBuild: String)
    /// Màn chắn đã chép xong (hoặc bỏ qua) mọi khung tới `sequence` của đầu ra: Hệ thống được ghi lại ngăn của các
    /// khung đó. Thêm so với đặc tả để bên đọc không bao giờ chép một ngăn đang bị ghi (xem `CurtainSlots`).
    case copied(outputID: String, sequence: UInt64)

    /// Tin đủ điều kiện để bên nhận dùng. Bộ giải mã bỏ mọi tin không hợp lệ.
    public var isValid: Bool {
        switch self {
        case .hello(let version, let build, let pid, let window):
            return version >= 1 && CurtainText.isValid(build, allowEmpty: true) && pid > 0 && window.isFinite
                && (1...3_600).contains(window)
        case .outputs(let list):
            guard list.count <= CurtainProtocol.maxOutputs, list.allSatisfy(\.isValid) else { return false }
            return Set(list.map(\.id)).count == list.count
        case .frame(let outputID, let slot, _):
            return CurtainText.isValid(outputID) && (0..<CurtainProtocol.slotCount).contains(slot)
        case .bye:
            return true
        case .ready(let version, let build):
            return version >= 1 && CurtainText.isValid(build, allowEmpty: true)
        case .copied(let outputID, _):
            return CurtainText.isValid(outputID)
        }
    }

    /// Một dòng JSON kết thúc bằng "\n"; `nil` khi tin không hợp lệ hoặc dài quá `maxLineBytes`.
    public func encodedLine() -> [UInt8]? {
        guard isValid else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self), data.count <= CurtainProtocol.maxLineBytes else { return nil }
        return [UInt8](data) + [0x0A]
    }
}

extension CurtainMessage: Codable {
    private enum Kind: String, Codable {
        case hello, outputs, frame, bye, ready, copied
    }

    private enum CodingKeys: String, CodingKey {
        case type, protocolVersion, appBuild, pid, crashLoopWindow, outputs, outputID, slot, sequence, helperBuild
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .type) {
        case .hello:
            self = .hello(
                protocolVersion: try c.decode(Int.self, forKey: .protocolVersion),
                appBuild: try c.decode(String.self, forKey: .appBuild),
                pid: try c.decode(Int32.self, forKey: .pid),
                crashLoopWindow: try c.decode(Double.self, forKey: .crashLoopWindow)
            )
        case .outputs:
            self = .outputs(try c.decode([CurtainOutput].self, forKey: .outputs))
        case .frame:
            self = .frame(
                outputID: try c.decode(String.self, forKey: .outputID),
                slot: try c.decode(Int.self, forKey: .slot),
                sequence: try c.decode(UInt64.self, forKey: .sequence)
            )
        case .bye:
            self = .bye
        case .ready:
            self = .ready(
                protocolVersion: try c.decode(Int.self, forKey: .protocolVersion),
                helperBuild: try c.decode(String.self, forKey: .helperBuild)
            )
        case .copied:
            self = .copied(
                outputID: try c.decode(String.self, forKey: .outputID),
                sequence: try c.decode(UInt64.self, forKey: .sequence)
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .hello(let version, let build, let pid, let window):
            try c.encode(Kind.hello, forKey: .type)
            try c.encode(version, forKey: .protocolVersion)
            try c.encode(build, forKey: .appBuild)
            try c.encode(pid, forKey: .pid)
            try c.encode(window, forKey: .crashLoopWindow)
        case .outputs(let list):
            try c.encode(Kind.outputs, forKey: .type)
            try c.encode(list, forKey: .outputs)
        case .frame(let outputID, let slot, let sequence):
            try c.encode(Kind.frame, forKey: .type)
            try c.encode(outputID, forKey: .outputID)
            try c.encode(slot, forKey: .slot)
            try c.encode(sequence, forKey: .sequence)
        case .bye:
            try c.encode(Kind.bye, forKey: .type)
        case .ready(let version, let build):
            try c.encode(Kind.ready, forKey: .type)
            try c.encode(version, forKey: .protocolVersion)
            try c.encode(build, forKey: .helperBuild)
        case .copied(let outputID, let sequence):
            try c.encode(Kind.copied, forKey: .type)
            try c.encode(outputID, forKey: .outputID)
            try c.encode(sequence, forKey: .sequence)
        }
    }
}

enum CurtainText {
    static func isValid(_ text: String, allowEmpty: Bool = false) -> Bool {
        let count = text.utf8.count
        return (allowEmpty || count > 0) && count <= CurtainProtocol.maxTextBytes
    }
}
