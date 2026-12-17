import Foundation

/// Thiết lập theo máy của mảng đèn (TL.5 mục 4.1): công tắc "Dùng điều khiển đèn", dây USB-DMX, cách thoát. Lưu trong
/// `AppSettings` (khoá `app.settings.v1`, trường `lighting`), không lưu trong thư viện: máy soạn bài mở cùng thư viện
/// không tự gửi đèn.
///
/// Giải mã khoan dung từng trường (trường hỏng, thiếu về mặc định); ghi phẳng, không dùng dạng enum tự sinh.
public struct LightingSettings: Sendable, Hashable, Codable {
    /// Số dây đã xác nhận nhớ tối đa.
    public static let maxConfirmedCables = 8

    /// Dây dùng để gửi.
    public enum Cable: Sendable, Hashable {
        /// Tự chọn khi chỉ có một dây đã xác nhận (mặc định).
        case automatic
        /// Chỉ dùng dây có tên này; vắng thì chờ, không lấy dây khác.
        case fixed(String)
    }

    /// Cách thoát Hệ thống với đèn (mục 4.5).
    public enum ExitMode: Sendable, Hashable {
        /// Giữ nguyên đèn (mặc định).
        case hold
        /// Chạy cảnh này rồi mới thoát.
        case restScene(UUID)
    }

    /// Mảng Đèn bật. Mặc định tắt (Phuoc 2026-12-16 "Ẩn toggle module đèn").
    public var isEnabled: Bool
    public var cable: Cable
    /// Tên dây bạn đã bấm "Dùng dây này"; mới nhất trước, tối đa ``maxConfirmedCables``.
    public private(set) var confirmedCables: [String]
    public var exitMode: ExitMode
    /// Bạn tự tắt công tắc khi đang có cảnh: lần bật sau chỉ mời chạy lại, không tự gửi.
    public var handedOff: Bool

    public init(
        isEnabled: Bool = false, cable: Cable = .automatic, confirmedCables: [String] = [],
        exitMode: ExitMode = .hold, handedOff: Bool = false
    ) {
        self.isEnabled = isEnabled
        self.cable = cable
        self.confirmedCables = Self.normalized(confirmedCables)
        self.exitMode = exitMode
        self.handedOff = handedOff
    }

    /// Ghi nhớ một dây bạn vừa xác nhận (đưa lên đầu, bỏ trùng, cắt còn tối đa).
    public mutating func confirm(cable name: String) {
        confirmedCables = Self.normalized([name] + confirmedCables)
    }

    /// Bỏ một dây khỏi danh sách đã xác nhận.
    public mutating func forget(cable name: String) {
        confirmedCables.removeAll { $0 == name }
    }

    private static func normalized(_ names: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
            if result.count == maxConfirmedCables { break }
        }
        return result
    }

    // MARK: Codable phẳng

    private enum CodingKeys: String, CodingKey {
        case isEnabled, cable, cableName, confirmedCables, exitMode, exitSceneID, handedOff
    }

    public init(from decoder: any Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        isEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let cableMode = (try? c.decodeIfPresent(String.self, forKey: .cable)) ?? nil
        let cableName = ((try? c.decodeIfPresent(String.self, forKey: .cableName)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cableMode == "fixed", let cableName, !cableName.isEmpty { cable = .fixed(cableName) }
        confirmedCables = Self.normalized(
            ((try? c.decodeIfPresent([LossyString].self, forKey: .confirmedCables)) ?? nil)?.compactMap(\.value)
                ?? [])
        let exit = (try? c.decodeIfPresent(String.self, forKey: .exitMode)) ?? nil
        if exit == "restScene", let id = (try? c.decodeIfPresent(UUID.self, forKey: .exitSceneID)) ?? nil {
            exitMode = .restScene(id)
        }
        handedOff = (try? c.decodeIfPresent(Bool.self, forKey: .handedOff)) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(isEnabled, forKey: .isEnabled)
        switch cable {
        case .automatic:
            try c.encode("automatic", forKey: .cable)
        case .fixed(let name):
            try c.encode("fixed", forKey: .cable)
            try c.encode(name, forKey: .cableName)
        }
        try c.encode(confirmedCables, forKey: .confirmedCables)
        switch exitMode {
        case .hold:
            try c.encode("hold", forKey: .exitMode)
        case .restScene(let id):
            try c.encode("restScene", forKey: .exitMode)
            try c.encode(id, forKey: .exitSceneID)
        }
        try c.encode(handedOff, forKey: .handedOff)
    }

    /// Bản đem đi trong tệp cấu hình `.tccfg`: bỏ `handedOff` (trạng thái của máy này, không phải lựa chọn).
    public var forExport: LightingSettings {
        var copy = self
        copy.handedOff = false
        return copy
    }
}

/// Một phần tử mảng chuỗi đọc khoan dung: phần tử không phải chuỗi thành `nil` thay vì làm hỏng cả mảng.
private struct LossyString: Decodable {
    var value: String?

    init(from decoder: any Decoder) throws {
        value = try? decoder.singleValueContainer().decode(String.self)
    }
}
