import Foundation

// Tệp nguy hiểm: tên trường của `standbyState` là hợp đồng giữa Máy chính và Máy dự phòng (TM.11).

/// Sự kiện `standbyState` (mục 4.2): ảnh chụp trạng thái buổi nhóm của máy chính. `snapshot` là đúng byte JSON mà
/// `ShowJournal` ghi (`ShowSnapshot`), ở đây không giải mã: chuyển thẳng, không mã hoá lại. Chỉ bản mới nhất có nghĩa.
///
/// `{"seq":12,"snapshot":{…},"term":7}`
public struct StandbyStateEnvelope: Sendable, Hashable {
    /// Trần của ảnh chụp: cả sự kiện phải dưới trần 4 MB của luồng (``NodeClient/maxBodyBytes``).
    public static let maxSnapshotBytes = 2 * 1024 * 1024

    public var term: Int
    /// Tăng dần trong một lần chạy của máy chính (`epoch`).
    public var seq: UInt64
    /// JSON thô của một đối tượng, một dòng.
    public let snapshot: Data

    /// `nil` khi `snapshot` rỗng, quá trần hay không phải một đối tượng JSON trọn vẹn (cụt, thừa).
    public init?(term: Int, seq: UInt64, snapshot: Data) {
        guard StandbyTerm.isValid(term), snapshot.count <= Self.maxSnapshotBytes else {
            return nil
        }
        let bytes = [UInt8](snapshot)
        guard StandbyJSON.fields(bytes) != nil else {
            return nil
        }
        self.term = term
        self.seq = seq
        self.snapshot = Data(StandbyJSON.oneLine(bytes))
    }

    /// JSON một dòng cho SSE.
    public var line: String {
        "{\"seq\":\(seq),\"snapshot\":" + String(decoding: snapshot, as: UTF8.self) + ",\"term\":\(term)}"
    }

    /// Đọc sự kiện; `nil` khi hỏng.
    public init?(line: String) {
        self.init(bytes: Array(line.utf8)[...])
    }

    init?(bytes: ArraySlice<UInt8>) {
        let all = Array(bytes)
        guard let fields = StandbyJSON.fields(all), let raw = fields["snapshot"],
            let term = fields["term"].flatMap({ Int(String(decoding: all[$0], as: UTF8.self)) }),
            let seq = fields["seq"].flatMap({ UInt64(String(decoding: all[$0], as: UTF8.self)) })
        else {
            return nil
        }
        self.init(term: term, seq: seq, snapshot: Data(all[raw]))
    }

    /// Bản này có thay bản đang giữ không: nhiệm kỳ cao hơn, hay cùng nhiệm kỳ và `seq` lớn hơn.
    public func supersedes(_ other: StandbyStateEnvelope?) -> Bool {
        guard let other else {
            return true
        }
        return term == other.term ? seq > other.seq : term > other.term
    }
}

/// Đọc khoá ở tầng ngoài cùng của một đối tượng JSON mà giữ nguyên byte của giá trị. Không kiểm từng giá trị con (bên
/// dùng giải mã sẽ kiểm), chỉ bảo đảm ngoặc và chuỗi đóng đủ. Không đệ quy, không ném lỗi.
enum StandbyJSON {
    /// Khoá → khoảng byte của giá trị; `nil` khi không phải một đối tượng trọn vẹn. Khoá trùng: giữ khoá sau.
    static func fields(_ bytes: [UInt8]) -> [String: Range<Int>]? {
        var index = skipSpace(bytes, 0)
        guard index < bytes.count, bytes[index] == UInt8(ascii: "{") else {
            return nil
        }
        var result: [String: Range<Int>] = [:]
        index = skipSpace(bytes, index + 1)
        if index < bytes.count, bytes[index] == UInt8(ascii: "}") {
            return skipSpace(bytes, index + 1) == bytes.count ? result : nil
        }
        while true {
            guard let keyEnd = stringEnd(bytes, index) else {
                return nil
            }
            let key = String(decoding: bytes[(index + 1)..<(keyEnd - 1)], as: UTF8.self)
            index = skipSpace(bytes, keyEnd)
            guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else {
                return nil
            }
            index = skipSpace(bytes, index + 1)
            guard let valueEnd = valueEnd(bytes, index), valueEnd > index else {
                return nil
            }
            result[key] = index..<valueEnd
            index = skipSpace(bytes, valueEnd)
            guard index < bytes.count else {
                return nil
            }
            if bytes[index] == UInt8(ascii: "}") {
                return skipSpace(bytes, index + 1) == bytes.count ? result : nil
            }
            guard bytes[index] == UInt8(ascii: ",") else {
                return nil
            }
            index = skipSpace(bytes, index + 1)
        }
    }

    /// Bỏ xuống dòng để một ảnh chụp là một dòng `data:`. CR, LF thô chỉ có ngoài chuỗi nên thay bằng dấu cách; U+0085,
    /// U+2028, U+2029 (hợp lệ trong chuỗi, nhưng ``SSEMessage/text`` coi là xuống dòng) thành dạng `\u`.
    static func oneLine(_ bytes: [UInt8]) -> [UInt8] {
        guard bytes.contains(where: { $0 == 10 || $0 == 13 || $0 == 0xC2 || $0 == 0xE2 }) else {
            return bytes
        }
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count + 16)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 10 || byte == 13 {
                result.append(32)
                index += 1
            } else if byte == 0xC2, index + 1 < bytes.count, bytes[index + 1] == 0x85 {
                result.append(contentsOf: "\\u0085".utf8)
                index += 2
            } else if byte == 0xE2, index + 2 < bytes.count, bytes[index + 1] == 0x80,
                bytes[index + 2] == 0xA8 || bytes[index + 2] == 0xA9
            {
                result.append(contentsOf: (bytes[index + 2] == 0xA8 ? "\\u2028" : "\\u2029").utf8)
                index += 3
            } else {
                result.append(byte)
                index += 1
            }
        }
        return result
    }

    private static func skipSpace(_ bytes: [UInt8], _ start: Int) -> Int {
        var index = start
        while index < bytes.count, [32, 9, 10, 13].contains(bytes[index]) {
            index += 1
        }
        return index
    }

    /// Vị trí sau dấu `"` đóng; `nil` khi không bắt đầu bằng `"` hay không đóng.
    private static func stringEnd(_ bytes: [UInt8], _ start: Int) -> Int? {
        guard start < bytes.count, bytes[start] == UInt8(ascii: "\"") else {
            return nil
        }
        var index = start + 1
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "\\"): index += 2
            case UInt8(ascii: "\""): return index + 1
            default: index += 1
            }
        }
        return nil
    }

    private static func valueEnd(_ bytes: [UInt8], _ start: Int) -> Int? {
        guard start < bytes.count else {
            return nil
        }
        switch bytes[start] {
        case UInt8(ascii: "\""):
            return stringEnd(bytes, start)
        case UInt8(ascii: "{"), UInt8(ascii: "["):
            var open: [UInt8] = []
            var index = start
            while index < bytes.count {
                switch bytes[index] {
                case UInt8(ascii: "\""):
                    guard let end = stringEnd(bytes, index) else {
                        return nil
                    }
                    index = end
                    continue
                case UInt8(ascii: "{"): open.append(UInt8(ascii: "}"))
                case UInt8(ascii: "["): open.append(UInt8(ascii: "]"))
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    guard open.popLast() == bytes[index] else {
                        return nil
                    }
                    if open.isEmpty {
                        return index + 1
                    }
                default: break
                }
                index += 1
            }
            return nil
        default:
            var index = start
            while index < bytes.count, ![44, 125, 93, 32, 9, 10, 13].contains(bytes[index]) {
                index += 1
            }
            return index
        }
    }
}
