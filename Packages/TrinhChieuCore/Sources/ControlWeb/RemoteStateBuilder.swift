import CoreModel
import Foundation

/// Dựng JSON trạng thái và nội dung cho remote theo quyền (giai đoạn 5, mục 2.5). Thuần. Tên trường là hợp đồng với
/// `app.js` (ghi ở `docs/giao-thuc-remote-web.md`); JSON một dòng, khoá xếp theo chữ cái.
public enum RemoteStateBuilder {
    /// Chữ tối đa mỗi trang trong `state`.
    public static let slideTextLength = 300
    /// Đầu trang tối đa trong `content`.
    public static let previewLength = 80
    /// Chữ ngắn khác (tên mục, tên lớp, tên đồng hồ).
    public static let nameLength = 80
    /// Phần tử tối đa của mỗi danh sách trong `content`.
    public static let listLimit = 400

    /// Gói `state`. Quyền "Chỉ sang trang" chỉ nhận trang đang lên, trang kế và ba cờ.
    public static func state(
        _ input: RemoteStateInput, role: RemoteRole, rev: Int, serverTime: Date
    ) -> StatePayload {
        var payload = StatePayload(
            rev: rev,
            serverTime: milliseconds(serverTime),
            itemTitle: clip(input.itemTitle, nameLength),
            slideIndex: input.slideIndex,
            slideCount: max(input.slideCount, 0),
            slideText: clip(input.slideText, slideTextLength),
            nextText: clip(input.nextText, slideTextLength),
            frozen: input.frozen,
            locked: input.locked,
            rehearsal: input.rehearsal
        )
        guard role == .operator else {
            return payload
        }
        payload.itemID = input.itemID
        var layers: [String: String] = [:]
        for (kind, name) in input.layers {
            layers[kind.rawValue] = clip(name, nameLength) ?? ""
        }
        payload.layers = layers
        payload.audio = input.audio.map { RemoteAudio(name: clip($0.name, nameLength) ?? "", paused: $0.paused) }
        payload.timers = input.timers.prefix(8).map {
            TimerPayload(
                slot: $0.slot, label: clip($0.label, nameLength) ?? "", dueAt: $0.dueAt.map(milliseconds),
                running: $0.running, remaining: $0.remaining)
        }
        payload.autoAdvancePaused = input.autoAdvancePaused
        payload.ledCountdown = input.ledCountdown
        payload.zoomRibbon = input.zoomRibbon ? true : nil
        payload.activeQuickSlots = Array(input.activeQuickSlots.prefix(64))
        payload.look = input.look
        payload.warnings = max(input.warnings, 0)
        return payload
    }

    /// Gói `content`; quyền "Chỉ sang trang" không nhận (trả `nil`).
    public static func content(_ input: RemoteContentInput, role: RemoteRole, rev: Int) -> ContentPayload? {
        guard role == .operator else {
            return nil
        }
        return ContentPayload(
            contentRev: rev,
            planTitle: clip(input.planTitle, nameLength),
            items: input.items.prefix(listLimit).map {
                RemotePlanItem(id: $0.id, title: clip($0.title, nameLength) ?? "", kind: clip($0.kind, 20) ?? "")
            },
            slides: input.slides.prefix(listLimit).map {
                RemoteSlidePreview(label: clip($0.label, 40) ?? "", preview: clip($0.preview, previewLength) ?? "")
            },
            quickSlots: input.quickSlots.prefix(64).map {
                RemoteQuickSlot(
                    index: $0.index, id: $0.id, title: clip($0.title, nameLength) ?? "", kind: clip($0.kind, 20) ?? "",
                    available: $0.available)
            },
            looks: input.looks.prefix(32).map { clip($0, nameLength) ?? "" },
            macros: input.macros.prefix(listLimit).map {
                RemoteMacro(id: $0.id, name: clip($0.name, nameLength) ?? "")
            }
        )
    }

    /// Mili giây kể từ 1970; số nguyên để JSON giống hệt nhau trên Linux và macOS.
    static func milliseconds(_ date: Date) -> Int64 {
        let value = (date.timeIntervalSince1970 * 1_000).rounded()
        guard value.isFinite, abs(value) < 9e15 else {
            return 0
        }
        return Int64(value)
    }

    /// Cắt theo ký tự (không cắt giữa dấu tiếng Việt), gộp xuống dòng thành `\n` đơn; `nil` giữ `nil`.
    static func clip(_ text: String?, _ limit: Int) -> String? {
        guard let text else {
            return nil
        }
        let cleaned = text.unicodeScalars.filter {
            $0 == "\n" || !CharacterSet.controlCharacters.contains($0)
        }
        let value = String(String.UnicodeScalarView(cleaned))
        guard value.count > limit else {
            return value
        }
        return String(value.prefix(max(limit - 1, 0))) + "…"
    }

    public struct TimerPayload: Sendable, Hashable, Codable {
        public var slot: Int
        public var label: String
        /// Mili giây kể từ 1970 (UTC), như `Date.now()` của JavaScript.
        public var dueAt: Int64?
        public var running: Bool
        /// Giây còn lại của đồng hồ đếm ngược đang dừng; vắng khi đang chạy (xem `dueAt`).
        public var remaining: Double?
    }

    public struct StatePayload: Sendable, Hashable, Codable {
        public var rev: Int
        /// Giờ máy chủ (mili giây kể từ 1970), để trang bù lệch giờ khi đếm đồng hồ.
        public var serverTime: Int64
        public var itemTitle: String?
        public var slideIndex: Int?
        public var slideCount: Int
        public var slideText: String?
        public var nextText: String?
        public var frozen: Bool
        public var locked: Bool
        public var rehearsal: Bool
        // Chỉ quyền "Điều khiển đầy đủ":
        public var itemID: UUID?
        public var layers: [String: String]?
        public var audio: RemoteAudio?
        public var timers: [TimerPayload]?
        public var autoAdvancePaused: Bool?
        /// Khe Đồng hồ của khối đếm ngược trên LED (TB.5).
        public var ledCountdown: Int?
        /// Dải Zoom đang lên LED (TB.6); không có khi tắt.
        public var zoomRibbon: Bool?
        public var activeQuickSlots: [Int]?
        public var look: Int?
        public var warnings: Int?
    }

    public struct ContentPayload: Sendable, Hashable, Codable {
        public var contentRev: Int
        public var planTitle: String?
        public var items: [RemotePlanItem]
        public var slides: [RemoteSlidePreview]
        public var quickSlots: [RemoteQuickSlot]
        public var looks: [String]
        public var macros: [RemoteMacro]
    }

    /// Gói `resync` (và `GET /remote/state`): cả hai, kèm quyền.
    public struct ResyncPayload: Sendable, Hashable, Codable {
        public var role: RemoteRole
        public var state: StatePayload
        public var content: ContentPayload?
    }

    /// JSON một dòng, khoá xếp theo chữ cái, ngày giờ là số giây. Không mã hoá được thì `{}`.
    public static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
