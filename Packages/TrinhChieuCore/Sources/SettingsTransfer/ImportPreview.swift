import Foundation

/// Một dòng của bản xem trước khi nhập: mục trong tệp so với mục đang có trên máy.
public struct ImportChange: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// Máy chưa có mục này.
        case added
        /// Máy đang có giá trị khác: nhập là ghi đè.
        case replaced
        /// Giống hệt, nhập không đổi gì.
        case unchanged
    }

    public var entry: SettingsEntry
    public var current: SettingsValue?
    public var kind: Kind

    public var id: String { entry.id }

    /// Câu mô tả một dòng, ví dụ "Khoá Gemini: ghi đè ••••a1b2 bằng ••••c3d4". Khoá bí mật chỉ hiện 4 ký tự cuối.
    public var summary: String {
        let incoming = Self.describe(entry.value, secret: entry.isSecret)
        switch kind {
        case .added:
            return SettingsTransferUIText.s("%@: thêm mới (%@)", "\(entry.title)", "\(incoming)")
        case .unchanged:
            return SettingsTransferUIText.s("%@: giống trên máy, giữ nguyên", "\(entry.title)")
        case .replaced:
            if case .stringMap(let new) = entry.value, case .stringMap(let old)? = current {
                let changed = new.filter { old[$0.key] != nil && old[$0.key] != $0.value }.count
                let added = new.keys.filter { old[$0] == nil }.count
                let kept = old.keys.filter { new[$0] == nil }.count
                return SettingsTransferUIText.s(
                    "%@: thêm %@, ghi đè %@, giữ %@ mục chỉ có trên máy", "\(entry.title)", "\(added)", "\(changed)",
                    "\(kept)")
            }
            let existing =
                current.map { Self.describe($0, secret: entry.isSecret) } ?? SettingsTransferUIText.t("trống")
            return SettingsTransferUIText.s("%@: ghi đè %@ bằng %@", "\(entry.title)", "\(existing)", "\(incoming)")
        }
    }

    /// Giá trị ngắn gọn để hiện. Khoá bí mật che hết trừ 4 ký tự cuối (khoá dưới 12 ký tự che hết).
    public static func describe(_ value: SettingsValue, secret: Bool) -> String {
        switch value {
        case .string(let text):
            if secret {
                return text.count >= 12 ? "••••" + String(text.suffix(4)) : "••••"
            }
            let flat = text.replacingOccurrences(of: "\n", with: " ")
            if flat.isEmpty { return SettingsTransferUIText.t("trống") }
            return flat.count > 40 ? "“" + String(flat.prefix(40)) + "…”" : "“" + flat + "”"
        case .bool(let flag):
            return flag ? SettingsTransferUIText.t("bật") : SettingsTransferUIText.t("tắt")
        case .number(let number):
            if number.rounded() == number, abs(number) < 1e15 { return String(Int(number)) }
            return String(format: "%.2f", number)
        case .stringMap(let map):
            return SettingsTransferUIText.s("%@ mục", "\(map.count)")
        case .json:
            return SettingsTransferUIText.t("thiết lập đã lưu")
        }
    }
}

/// So sánh tệp với máy và áp phần bạn chọn.
public struct ImportPreview: Sendable, Equatable {
    public var bundle: SettingsBundle
    public var changes: [ImportChange]
    /// Mục trong tệp mà bản Hệ thống này không biết (từ bản mới hơn): bỏ qua.
    public var unknownCount: Int

    /// `current`: các mục đang có trên máy, cùng mã với lúc xuất. `known`: mọi mã bản này biết ghi; `nil` là nhận hết.
    public init(bundle: SettingsBundle, current: [SettingsEntry], known: Set<String>? = nil) {
        self.bundle = bundle
        let existing = Dictionary(current.map { ($0.id, $0.value) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var changes: [ImportChange] = []
        var unknown = 0
        for entry in bundle.entries where seen.insert(entry.id).inserted {
            if let known, !known.contains(entry.id) {
                unknown += 1
                continue
            }
            let now = existing[entry.id]
            let kind: ImportChange.Kind
            if now == nil {
                kind = .added
            } else if entry.value.merged(over: now) == now {
                kind = .unchanged
            } else {
                kind = .replaced
            }
            changes.append(ImportChange(entry: entry, current: now, kind: kind))
        }
        self.changes = changes.sorted { ($0.entry.group, $0.entry.title) < ($1.entry.group, $1.entry.title) }
        unknownCount = unknown
    }

    /// Các nhóm có trong tệp, theo thứ tự hiện.
    public var groups: [SettingsGroup] {
        Array(Set(changes.map(\.entry.group))).sorted()
    }

    public func changes(in group: SettingsGroup) -> [ImportChange] {
        changes.filter { $0.entry.group == group }
    }

    /// Nhóm có ít nhất một mục sẽ đổi.
    public func hasEffect(in group: SettingsGroup) -> Bool {
        changes(in: group).contains { $0.kind != .unchanged }
    }

    /// Các mục cần ghi cho những nhóm đã chọn, giá trị đã gộp sẵn (bảng chữ gộp vào bảng đang có). Bỏ mục không đổi.
    public func entriesToApply(groups selected: Set<SettingsGroup>) -> [SettingsEntry] {
        changes.compactMap { change in
            guard selected.contains(change.entry.group), change.kind != .unchanged else { return nil }
            var entry = change.entry
            entry.value = entry.value.merged(over: change.current)
            return entry
        }
    }
}
