import Foundation
import LiveCaption

/// Ngôn ngữ người xem chọn trên trang điện thoại (TP.7): hai ngôn ngữ phụ đề và lời gốc.
public enum WebLanguage: String, Sendable, Hashable, CaseIterable, Codable {
    case vietnamese = "vi"
    case english = "en"
    /// Lời gốc (tiếng người đang nói), cho người khiếm thính.
    case source = "src"

    /// Ngôn ngữ phụ đề tương ứng; `nil` với lời gốc.
    public var captionLanguage: CaptionLanguage? {
        switch self {
        case .vietnamese: .vietnamese
        case .english: .english
        case .source: nil
        }
    }

    public init?(_ language: CaptionLanguage) {
        switch language {
        case .vietnamese: self = .vietnamese
        case .english: self = .english
        default: return nil
        }
    }
}

/// Trạng thái phiên dịch mà trang hiện cho người xem.
public enum WebStatus: String, Sendable, Hashable, Codable {
    /// Chưa bật phiên dịch: "Buổi nhóm chưa bắt đầu".
    case waiting
    case live
    case paused
    case ended
}

/// Một dòng gửi lên trang. Tên trường là hợp đồng với `app.js` (`docs/giao-thuc-phu-de-web.md`): đổi là phá vỡ.
public struct WebLine: Sendable, Hashable, Codable {
    public var id: String
    public var text: String
    /// Địa chỉ câu Kinh Thánh khi `origin` là `scripture`.
    public var ref: String?
    /// `machine`, `scripture` hoặc `passthrough`.
    public var origin: String
    /// Giây Unix lúc dòng sẵn sàng, làm tròn 0,1 giây.
    public var at: Double

    public init(_ line: CaptionLine) {
        id = line.id.uuidString
        text = line.text
        switch line.origin {
        case .machine, .prepared:
            // Dịch sẵn (TP.8) vẽ như dịch máy: giao thức không đổi.
            origin = "machine"
        case .scripture(_, let reference):
            origin = "scripture"
            ref = reference
        case .passthrough:
            origin = "passthrough"
        }
        let seconds = line.readyAt.timeIntervalSince1970
        at = seconds.isFinite ? (seconds * 10).rounded() / 10 : 0
    }
}

/// Một sự kiện trên luồng SSE của một ngôn ngữ.
public struct WebEvent: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable {
        /// Dòng mới.
        case line
        /// Dòng đã gửi đổi chữ (cùng `id`).
        case revise
        case status
        /// Toàn bộ trạng thái và các dòng cuối: người mới vào, nối lại quá cũ, hoặc người xem chậm bị dồn.
        case resync
        /// Dòng chú thích SSE giữ kết nối, không có số thứ tự.
        case keepAlive
    }

    /// Số thứ tự tăng dần riêng cho từng ngôn ngữ; `resync` mang số của sự kiện mới nhất lúc dựng.
    public var sequence: Int
    public var kind: Kind
    /// JSON một dòng (không có ký tự xuống dòng).
    public var data: String

    public init(sequence: Int, kind: Kind, data: String) {
        self.sequence = sequence
        self.kind = kind
        self.data = data
    }

    public static let keepAlive = WebEvent(sequence: 0, kind: .keepAlive, data: "")

    /// Văn bản đúng định dạng `text/event-stream`, kết thúc bằng một dòng trống.
    public var sse: String {
        if kind == .keepAlive {
            return ": giữ kết nối\n\n"
        }
        return "id: \(sequence)\nevent: \(kind.rawValue)\ndata: \(data)\n\n"
    }
}

/// Mã hoá JSON của giao thức: khoá theo thứ tự chữ cái, không thoát `/`, một dòng.
enum WebJSON {
    static func encode(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }
}

struct RevisePayload: Encodable {
    var id: String
    var text: String
}

struct StatusPayload: Encodable {
    var state: WebStatus
}

/// Ảnh chụp cho `resync` và `/state`. `church`, `service` thêm so với đặc tả: tên Hội Thánh và buổi nhóm ở đầu trang.
public struct WebSnapshot: Sendable, Hashable, Codable {
    public var state: WebStatus
    public var lines: [WebLine]
    public var church: String?
    public var service: String?
}
