import Foundation
import VietText

/// Chữ thuần của một tài liệu RTF (TN.3): lời bài hát trong ProPresenter và EasyWorship lưu dạng RTF. Bộ đọc theo byte,
/// không ném, có trần cỡ đầu vào, độ sâu ngoặc và độ dài kết quả: RTF hỏng trả phần đọc được.
///
/// Xử lý: `\par`, `\line`, `\sect` xuống dòng; `\tab` dấu cách; `\uN` (số âm cộng 65 536, bỏ `\ucN` ký tự thay thế
/// theo sau, cặp thay thế UTF-16); `\'hh` theo bảng mã `\ansicpgN` (1252, 1258, 65001; lạ thì 1252); bỏ nhóm đích
/// (`\fonttbl`, `\colortbl`, `\stylesheet`, `\info`, `\pict`, `\object` và mọi nhóm `\*`); `\\`, `\{`, `\}`; `\~` dấu
/// cách không ngắt, `\-` bỏ, `\_` gạch nối. Kết quả chuẩn hoá NFC, bỏ khoảng trắng cuối dòng, tối đa hai dòng trống
/// liền nhau.
public enum RTFPlainText {
    public struct Limits: Sendable {
        public var maxBytes = 2_000_000
        public var maxDepth = 64
        public var maxOutputCharacters = 200_000

        public init() {}
    }

    /// Có bắt đầu bằng `{\rtf` (bỏ khoảng trắng đầu).
    public static func looksLikeRTF(_ data: Data) -> Bool {
        let leading: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D, 0xEF, 0xBB, 0xBF]
        let head = data.prefix(64).drop { leading.contains($0) }
        return head.starts(with: Array("{\\rtf".utf8))
    }

    /// Chữ thuần của `data`. Không phải RTF (thiếu `{\rtf`): `nil`.
    public static func text(from data: Data, limits: Limits = Limits()) -> String? {
        guard looksLikeRTF(data) else { return nil }
        var reader = Reader(limits: limits)
        let bytes = [UInt8](data.prefix(limits.maxBytes))
        reader.read(bytes)
        return clean(reader.finish())
    }

    /// Nhóm đích bị bỏ cả nhóm.
    static let skippedDestinations: Set<String> = [
        "fonttbl", "colortbl", "stylesheet", "info", "pict", "object", "listtable", "listoverridetable", "rsidtbl",
        "generator", "xmlnstbl", "themedata", "colorschememapping", "datastore", "latentstyles", "header", "footer",
        "headerl", "headerr", "footerl", "footerr", "fldinst", "bkmkstart", "bkmkend", "filetbl", "revtbl",
    ]

    struct Group {
        var skip = false
        var unicodeSkip = 1
    }

    struct Reader {
        let limits: Limits
        var stack = [Group()]
        var output = String.UnicodeScalarView()
        var characters = 0
        var pending: [UInt8] = []
        var codePage = 1252
        var highSurrogate: UInt32?
        var stopped = false

        init(limits: Limits) {
            self.limits = limits
        }

        mutating func read(_ bytes: [UInt8]) {
            var index = 0
            let count = bytes.count
            while index < count, !stopped {
                let byte = bytes[index]
                switch byte {
                case UInt8(ascii: "{"):
                    flush()
                    guard stack.count < limits.maxDepth else {
                        stopped = true
                        return
                    }
                    stack.append(stack[stack.count - 1])
                    index += 1
                case UInt8(ascii: "}"):
                    flush()
                    if stack.count > 1 { stack.removeLast() }
                    index += 1
                case UInt8(ascii: "\\"):
                    index = control(bytes, at: index)
                case 0x0A, 0x0D:
                    index += 1
                default:
                    if byte >= 0x80 {
                        if !skipping { pending.append(byte) }
                    } else {
                        flush()
                        emit(Unicode.Scalar(byte))
                    }
                    index += 1
                }
            }
        }

        var skipping: Bool { stack[stack.count - 1].skip }

        /// Đọc một lệnh bắt đầu bằng `\` ở `start`; trả vị trí kế tiếp.
        mutating func control(_ bytes: [UInt8], at start: Int) -> Int {
            let count = bytes.count
            var index = start + 1
            guard index < count else { return count }
            let symbol = bytes[index]
            if !isLetter(symbol) {
                index += 1
                switch symbol {
                case UInt8(ascii: "\\"), UInt8(ascii: "{"), UInt8(ascii: "}"):
                    flush()
                    emit(Unicode.Scalar(symbol))
                case UInt8(ascii: "'"):
                    guard index + 1 < count, let high = hex(bytes[index]), let low = hex(bytes[index + 1]) else {
                        return index
                    }
                    if !skipping { pending.append(high << 4 | low) }
                    return index + 2
                case UInt8(ascii: "~"):
                    flush()
                    emit(Unicode.Scalar(0xA0))
                case UInt8(ascii: "_"):
                    flush()
                    emit("-")
                case UInt8(ascii: "*"):
                    stack[stack.count - 1].skip = true
                case 0x0A, 0x0D:
                    flush()
                    emit("\n")
                default:
                    // `\-` (gạch nối mềm) và ký hiệu lạ: bỏ.
                    break
                }
                return index
            }
            // Từ lệnh: tối đa 32 chữ cái, tham số có dấu tối đa 10 chữ số, một dấu cách phân cách bị nuốt.
            let wordStart = index
            while index < count, isLetter(bytes[index]), index - wordStart < 32 {
                index += 1
            }
            let word = String(decoding: bytes[wordStart..<index], as: UTF8.self)
            var parameter: Int?
            var negative = false
            if index < count, bytes[index] == UInt8(ascii: "-") {
                negative = true
                index += 1
            }
            let digitStart = index
            var value = 0
            while index < count, (48...57).contains(bytes[index]), index - digitStart < 10 {
                value = value * 10 + Int(bytes[index] - 48)
                index += 1
            }
            if index > digitStart {
                parameter = negative ? -value : value
            }
            if index < count, bytes[index] == UInt8(ascii: " ") {
                index += 1
            }
            switch word {
            case "par", "line", "sect", "page", "row":
                flush()
                emit("\n")
            case "tab", "cell":
                flush()
                emit(" ")
            case "u":
                flush()
                if let parameter {
                    unicode(parameter < 0 ? parameter + 65_536 : parameter)
                }
                index = skipFallback(bytes, from: index)
            case "uc":
                if let parameter { stack[stack.count - 1].unicodeSkip = min(max(parameter, 0), 8) }
            case "ansicpg":
                flush()
                codePage = parameter ?? 1252
            default:
                if RTFPlainText.skippedDestinations.contains(word) {
                    stack[stack.count - 1].skip = true
                }
            }
            return index
        }

        /// Bỏ `\ucN` ký tự thay thế sau `\uN`: mỗi `\'hh` hay ký tự thường tính một; ngoặc dừng việc bỏ.
        func skipFallback(_ bytes: [UInt8], from start: Int) -> Int {
            var index = start
            var remaining = stack[stack.count - 1].unicodeSkip
            while remaining > 0, index < bytes.count {
                let byte = bytes[index]
                if byte == UInt8(ascii: "{") || byte == UInt8(ascii: "}") { break }
                if byte == UInt8(ascii: "\\") {
                    if index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "'") {
                        index += 4
                    } else {
                        break
                    }
                } else {
                    index += 1
                }
                remaining -= 1
            }
            return min(index, bytes.count)
        }

        mutating func unicode(_ value: Int) {
            let code = UInt32(truncatingIfNeeded: value)
            if (0xD800...0xDBFF).contains(code) {
                highSurrogate = code
                return
            }
            if (0xDC00...0xDFFF).contains(code) {
                if let high = highSurrogate {
                    let combined = 0x10000 + ((high - 0xD800) << 10) + (code - 0xDC00)
                    highSurrogate = nil
                    emit(Unicode.Scalar(combined) ?? "\u{FFFD}")
                }
                return
            }
            highSurrogate = nil
            emit(Unicode.Scalar(code) ?? "\u{FFFD}")
        }

        /// Giải mã các byte `\'hh` (và byte 8 bit thô) đang chờ theo bảng mã hiện tại.
        mutating func flush() {
            guard !pending.isEmpty else { return }
            let bytes = pending
            pending = []
            let decoded: String
            switch codePage {
            case 65001: decoded = String(decoding: bytes, as: UTF8.self)
            case 1258: decoded = VietText.decodeWindows1258(Data(bytes))
            default: decoded = RTFPlainText.decode1252(bytes)
            }
            for scalar in decoded.unicodeScalars {
                emit(scalar)
            }
        }

        mutating func emit(_ scalar: Unicode.Scalar) {
            guard !skipping, !stopped else { return }
            guard characters < limits.maxOutputCharacters else {
                stopped = true
                return
            }
            output.append(scalar)
            characters += 1
        }

        mutating func finish() -> String {
            flush()
            return String(output)
        }

        func isLetter(_ byte: UInt8) -> Bool {
            (65...90).contains(byte) || (97...122).contains(byte)
        }

        func hex(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 48...57: return byte - 48
            case 65...70: return byte - 55
            case 97...102: return byte - 87
            default: return nil
            }
        }
    }

    /// Windows-1252: 0x80–0x9F theo bảng, phần còn lại trùng Latin-1.
    static func decode1252(_ bytes: [UInt8]) -> String {
        var scalars = String.UnicodeScalarView()
        for byte in bytes {
            if (0x80...0x9F).contains(byte) {
                scalars.append(Unicode.Scalar(cp1252High[Int(byte) - 0x80]) ?? "\u{FFFD}")
            } else {
                scalars.append(Unicode.Scalar(byte))
            }
        }
        return String(scalars)
    }

    static let cp1252High: [UInt32] = [
        0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0xFFFD,
        0x017D, 0xFFFD, 0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A,
        0x0153, 0xFFFD, 0x017E, 0x0178,
    ]

    /// NFC, bỏ khoảng trắng cuối dòng, tối đa hai dòng trống liền nhau, bỏ dòng trống đầu và cuối.
    static func clean(_ text: String) -> String {
        let normalized = VietText.normalize(text)
        var lines: [String] = []
        var blanks = 0
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw).replacingOccurrences(
                of: "[ \\t\\u00A0]+$", with: "", options: .regularExpression)
            if line.isEmpty {
                blanks += 1
                if blanks > 2 { continue }
            } else {
                blanks = 0
            }
            lines.append(line)
        }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }
}
