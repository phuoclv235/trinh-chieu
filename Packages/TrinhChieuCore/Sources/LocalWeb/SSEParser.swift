import Foundation

/// Bộ đọc luồng `text/event-stream` phía khách, nạp dần (giai đoạn 2b, TM.1): máy con đọc `/node/events` của máy chủ.
///
/// Theo chuẩn SSE: dòng kết thúc bằng LF, CRLF hoặc CR; dòng bắt đầu `:` là chú thích; trường `id`, `event`, `data`
/// (nhiều dòng `data` nối bằng `\n`), bỏ một dấu cách sau dấu hai chấm; dòng trống kết thúc sự kiện; sự kiện không
/// có `data` thì bỏ (nên dòng giữ kết nối không sinh sự kiện). Sự kiện không có `event` mang tên `message` như chuẩn.
/// `id` là số nguyên thì nhớ thành `lastEventID`; `sequence` của sự kiện là `lastEventID ?? 0`.
///
/// Cắt khối ở bất kỳ byte nào (giữa ký tự UTF-8, giữa CRLF) cho cùng kết quả như nạp một lần. UTF-8 hỏng thành ký tự
/// thay thế. Độ bền: không ném lỗi; sự kiện vượt `maxEventBytes` bị bỏ cả tới dòng trống kế và đếm ở
/// `overflowCount`, bộ nhớ không phình quá trần.
public struct SSEParser: Sendable {
    public static let defaultEventName = "message"

    public let maxEventBytes: Int
    /// `id` số nguyên gần nhất (gửi lại ở `Last-Event-ID` khi nối lại).
    public private(set) var lastEventID: Int?
    /// Số sự kiện bị bỏ vì quá trần.
    public private(set) var overflowCount = 0

    private var line: [UInt8] = []
    /// Byte trước là CR: nếu byte kế là LF thì đó là nửa sau của CRLF, bỏ qua.
    private var afterCR = false
    /// Đang bỏ một sự kiện quá trần, chờ dòng trống.
    private var discarding = false
    /// Dòng hiện tại có byte nào không (dùng cả khi đang bỏ, lúc không giữ byte).
    private var lineHasBytes = false
    private var eventName: [UInt8] = []
    private var data: [UInt8] = []
    private var hasData = false
    /// Số byte trường đã giữ của sự kiện đang đọc.
    private var eventBytes = 0

    public init(maxEventBytes: Int = 4 * 1024 * 1024) {
        self.maxEventBytes = max(maxEventBytes, 1)
    }

    /// Nạp một khối byte; trả các sự kiện vừa trọn.
    public mutating func feed(_ chunk: Data) -> [SSEMessage] {
        var messages: [SSEMessage] = []
        for byte in chunk {
            if afterCR {
                afterCR = false
                if byte == 0x0A {
                    continue
                }
            }
            switch byte {
            case 0x0A:
                endLine(into: &messages)
            case 0x0D:
                endLine(into: &messages)
                afterCR = true
            default:
                lineHasBytes = true
                guard !discarding else {
                    continue
                }
                line.append(byte)
                if eventBytes + line.count > maxEventBytes {
                    startDiscarding()
                }
            }
        }
        return messages
    }

    private mutating func startDiscarding() {
        discarding = true
        overflowCount += 1
        line = []
        resetEvent()
    }

    private mutating func resetEvent() {
        eventName = []
        data = []
        hasData = false
        eventBytes = 0
    }

    private mutating func endLine(into messages: inout [SSEMessage]) {
        defer {
            line.removeAll(keepingCapacity: line.count <= 4096)
            lineHasBytes = false
        }
        if discarding {
            if !lineHasBytes {
                discarding = false
                resetEvent()
            }
            return
        }
        guard !line.isEmpty else {
            dispatch(into: &messages)
            return
        }
        guard line[0] != UInt8(ascii: ":") else {
            return
        }
        let field: ArraySlice<UInt8>
        var value: ArraySlice<UInt8>
        if let colon = line.firstIndex(of: UInt8(ascii: ":")) {
            field = line[..<colon]
            value = line[(colon + 1)...]
            if value.first == UInt8(ascii: " ") {
                value = value.dropFirst()
            }
        } else {
            field = line[...]
            value = []
        }
        switch String(decoding: field, as: UTF8.self) {
        case "data":
            if hasData {
                data.append(0x0A)
            }
            data.append(contentsOf: value)
            hasData = true
            eventBytes += line.count
        case "event":
            eventName = Array(value)
            eventBytes += line.count
        case "id":
            if let id = Int(String(decoding: value, as: UTF8.self)) {
                lastEventID = id
            }
        default:
            // `retry` và trường lạ: bỏ như chuẩn.
            break
        }
    }

    private mutating func dispatch(into messages: inout [SSEMessage]) {
        defer { resetEvent() }
        guard hasData else {
            return
        }
        let name = eventName.isEmpty ? Self.defaultEventName : String(decoding: eventName, as: UTF8.self)
        messages.append(
            SSEMessage(sequence: lastEventID ?? 0, event: name, data: String(decoding: data, as: UTF8.self)))
    }
}
