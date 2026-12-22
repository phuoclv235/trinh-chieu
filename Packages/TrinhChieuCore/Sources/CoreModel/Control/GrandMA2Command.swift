import Foundation

/// Một dòng lệnh gửi tới grandMA2 qua Telnet (TL.13 mục 3). Dạng dựng sẵn theo Executor (trang.số) và một dạng
/// `raw` để gõ lệnh MA2 bất kỳ. Không phụ thuộc mạng: dòng chữ dựng ở ``text``, phần Telnet ở
/// `ControlLink.GrandMA2Codec`.
public enum GrandMA2Command: Sendable, Hashable, Codable {
    /// Executor trên MA2, viết `trang.số` (`1.5`).
    public struct Executor: Sendable, Hashable, Codable {
        public static let pages = 1...9999
        public static let numbers = 1...999

        public var page: Int
        public var number: Int

        public init(page: Int = 1, number: Int) {
            self.page = page
            self.number = number
        }

        public var isValid: Bool { Self.pages.contains(page) && Self.numbers.contains(number) }
        public var text: String { "\(page).\(number)" }

        /// Đọc "1.5" hay "5" (trang 1).
        public init?(parsing raw: String) {
            let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
            switch parts.count {
            case 1:
                guard let number = Int(parts[0]) else { return nil }
                self.init(number: number)
            case 2:
                guard let page = Int(parts[0]), let number = Int(parts[1]) else { return nil }
                self.init(page: page, number: number)
            default: return nil
            }
            guard isValid else { return nil }
        }
    }

    public static let maxRawLength = 200
    public static let macros = 1...9999
    /// Số cue lớn nhất MA2 nhận.
    public static let maxCue = 9999.999

    case go(Executor)
    case goBack(Executor)
    case off(Executor)
    case gotoCue(cue: Double, Executor)
    /// Đặt fader của executor, phần trăm 0...100.
    case fader(Executor, percent: Double)
    case macro(Int)
    /// Dòng lệnh MA2 gõ tay, gửi nguyên văn.
    case raw(String)

    /// Dòng lệnh (không có xuống dòng); `nil` khi không hợp lệ. Cue và phần trăm viết dấu chấm, bỏ số 0 thừa.
    public var text: String? {
        guard let valid = validated else { return nil }
        switch valid {
        case .go(let executor): return "Go Executor \(executor.text)"
        case .goBack(let executor): return "GoBack Executor \(executor.text)"
        case .off(let executor): return "Off Executor \(executor.text)"
        case .gotoCue(let cue, let executor): return "Goto Cue \(Self.number(cue)) Executor \(executor.text)"
        case .fader(let executor, let percent): return "Executor \(executor.text) At \(Self.number(percent))"
        case .macro(let number): return "Go Macro \(number)"
        case .raw(let line): return line
        }
    }

    /// Bản gửi được: executor trong khoảng, cue dương tối đa ba chữ số lẻ, fader kẹp 0...100 làm tròn một chữ số lẻ,
    /// dòng gõ tay tối đa 200 ký tự in được, không xuống dòng, số dấu `"` chẵn.
    public var validated: GrandMA2Command? {
        switch self {
        case .go(let executor), .goBack(let executor), .off(let executor):
            return executor.isValid ? self : nil
        case .gotoCue(let cue, let executor):
            guard executor.isValid, cue.isFinite, cue > 0, cue <= Self.maxCue else { return nil }
            return .gotoCue(cue: (cue * 1000).rounded() / 1000, executor)
        case .fader(let executor, let percent):
            guard executor.isValid, percent.isFinite else { return nil }
            return .fader(executor, percent: (min(max(percent, 0), 100) * 10).rounded() / 10)
        case .macro(let number):
            return Self.macros.contains(number) ? self : nil
        case .raw(let line):
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed.count <= Self.maxRawLength,
                trimmed.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 }),
                trimmed.filter({ $0 == "\"" }).count.isMultiple(of: 2)
            else { return nil }
            return .raw(trimmed)
        }
    }

    /// Executor của lệnh, `nil` với macro và dòng gõ tay.
    public var executor: Executor? {
        switch self {
        case .go(let executor), .goBack(let executor), .off(let executor), .gotoCue(_, let executor),
            .fader(let executor, _):
            return executor
        case .macro, .raw: return nil
        }
    }

    static func number(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }

    // MARK: Codable phẳng, khoá `type`

    private enum CodingKeys: String, CodingKey {
        case type, page, number, cue, percent, macro, line
    }

    private enum Kind: String, Codable {
        case go, goBack, off, gotoCue, fader, macro, raw
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func executor() throws -> Executor {
            Executor(
                page: try container.decodeIfPresent(Int.self, forKey: .page) ?? 1,
                number: try container.decode(Int.self, forKey: .number))
        }
        switch try container.decode(Kind.self, forKey: .type) {
        case .go: self = .go(try executor())
        case .goBack: self = .goBack(try executor())
        case .off: self = .off(try executor())
        case .gotoCue: self = .gotoCue(cue: try container.decode(Double.self, forKey: .cue), try executor())
        case .fader: self = .fader(try executor(), percent: try container.decode(Double.self, forKey: .percent))
        case .macro: self = .macro(try container.decode(Int.self, forKey: .macro))
        case .raw: self = .raw(try container.decode(String.self, forKey: .line))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        func put(_ kind: Kind, _ executor: Executor) throws {
            try container.encode(kind, forKey: .type)
            try container.encode(executor.page, forKey: .page)
            try container.encode(executor.number, forKey: .number)
        }
        switch self {
        case .go(let executor): try put(.go, executor)
        case .goBack(let executor): try put(.goBack, executor)
        case .off(let executor): try put(.off, executor)
        case .gotoCue(let cue, let executor):
            try put(.gotoCue, executor)
            try container.encode(cue, forKey: .cue)
        case .fader(let executor, let percent):
            try put(.fader, executor)
            try container.encode(percent, forKey: .percent)
        case .macro(let number):
            try container.encode(Kind.macro, forKey: .type)
            try container.encode(number, forKey: .macro)
        case .raw(let line):
            try container.encode(Kind.raw, forKey: .type)
            try container.encode(line, forKey: .line)
        }
    }
}
