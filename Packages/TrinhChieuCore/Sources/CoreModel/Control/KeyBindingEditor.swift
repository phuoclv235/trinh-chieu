import Foundation

/// Phần không giao diện của tab Phím tắt (giai đoạn 5, K3): gán, đổi, gỡ, trả mặc định một phím, kèm báo trùng theo
/// `KeyBindingConflicts`. Không bao giờ để một phím hai việc trong một ngữ cảnh.
public struct KeyBindingEditor: Sendable, Equatable {
    public enum AssignResult: Sendable, Equatable {
        /// Đã gán; `notes` là lời báo không chặn (`typesText`, `shadowsStageBoard`).
        case assigned(notes: [KeyBindingIssue])
        /// Phím đang của việc khác: hỏi "Chuyển phím?" rồi gọi lại với `confirmed: true`.
        case confirmMove(from: ControlAction)
        /// Phím của macOS hay của menu: từ chối, không đổi gì.
        case rejected(KeyBindingIssue)
        /// Đổi phím cũ (`replacing`) làm "Trang kế" mất phím cuối của bấm chuyển trang không dây: hỏi như khi gỡ phím,
        /// rồi gọi lại với `clickerConfirmed: true` (dò lỗi 25/12, R12).
        case confirmClicker
    }

    public enum RemoveResult: Sendable, Equatable {
        case removed
        /// Gỡ phím cuối mà bấm chuyển trang không dây gửi khỏi "Trang kế": hỏi trước.
        case confirmClicker
    }

    public private(set) var bindingSet: KeyBindingSet
    public let defaults: [ControlBinding]

    public init(_ set: KeyBindingSet?, defaults: [ControlBinding] = KeyBindingDefaults.table) {
        self.bindingSet = set ?? KeyBindingSet()
        self.defaults = defaults
    }

    public var effective: [ControlBinding] { bindingSet.effective(defaults: defaults) }

    /// Phím đang gán cho một dòng, kèm cờ "bạn tự gán" (khác mặc định).
    public func chords(for action: ControlAction, context: ControlContext) -> [(chord: KeyChord, isCustom: Bool)] {
        effective.filter { $0.action == action && $0.context == context }.compactMap { binding in
            binding.trigger.chord.map { ($0, !defaults.contains(binding)) }
        }
    }

    /// Dòng có khác mặc định không (hiện nút trả mặc định).
    public func isCustomized(_ action: ControlAction, context: ControlContext) -> Bool {
        let now = effective.filter { $0.action == action && $0.context == context }
        let base = defaults.filter { $0.action == action && $0.context == context }
        return Set(now) != Set(base)
    }

    /// Gán `chord` cho `action`. `replacing` là phím cũ của dòng khi bấm vào một phím để đổi.
    public mutating func assign(
        _ chord: KeyChord, to action: ControlAction, context: ControlContext, replacing old: KeyChord? = nil,
        confirmed: Bool = false, clickerConfirmed: Bool = false
    ) -> AssignResult {
        assign(
            trigger: .key(chord), to: action, context: context, replacing: old.map { .key($0) }, confirmed: confirmed,
            clickerConfirmed: clickerConfirmed)
    }

    /// Nút MIDI và địa chỉ OSC đang gán cho một dòng (N11.4, ô nút cạnh ô phím), theo thứ tự gán.
    public func buttons(for action: ControlAction, context: ControlContext) -> [ControlTrigger] {
        effective.filter { $0.action == action && $0.context == context && $0.trigger.chord == nil }.map(\.trigger)
    }

    /// Gán một cái kích hoạt bất kỳ (phím, nút MIDI, địa chỉ OSC) cho `action`; cùng luật trùng với phím: một nút một
    /// việc trong một ngữ cảnh, trùng thì hỏi chuyển. `replacing` là cái cũ của dòng khi bấm vào ô để đổi.
    public mutating func assign(
        trigger: ControlTrigger, to action: ControlAction, context: ControlContext,
        replacing old: ControlTrigger? = nil,
        confirmed: Bool = false, clickerConfirmed: Bool = false
    ) -> AssignResult {
        let candidate = ControlBinding(trigger, action, context: context)
        if let old, old != trigger, !clickerConfirmed {
            let after = effective.contains(candidate) ? effective : effective + [candidate]
            let replaced = ControlBinding(old, action, context: context)
            if !KeyBindingConflicts.checkRemoval(replaced, in: after).isEmpty { return .confirmClicker }
        }
        if effective.contains(candidate) {
            if let old, old != trigger {
                bindingSet.unassign(ControlBinding(old, action, context: context), defaults: defaults)
            }
            return .assigned(notes: [])
        }
        let issues = KeyBindingConflicts.check(candidate, in: effective)
        if let block = issues.first(where: \.blocks) {
            return .rejected(block)
        }
        for issue in issues {
            if case .duplicate(let other) = issue, !confirmed, other != action {
                return .confirmMove(from: other)
            }
        }
        if let old, old != trigger {
            bindingSet.unassign(ControlBinding(old, action, context: context), defaults: defaults)
        }
        bindingSet.assign(candidate, defaults: defaults)
        return .assigned(
            notes: issues.filter {
                if case .duplicate = $0 { return false }
                return true
            })
    }

    /// Gỡ một nút MIDI hay địa chỉ OSC của dòng (không có hỏi lại như phím bấm chuyển trang).
    public mutating func remove(trigger: ControlTrigger, from action: ControlAction, context: ControlContext) {
        bindingSet.unassign(ControlBinding(trigger, action, context: context), defaults: defaults)
    }

    /// Gỡ một phím của dòng.
    public mutating func remove(
        _ chord: KeyChord, from action: ControlAction, context: ControlContext, confirmed: Bool = false
    ) -> RemoveResult {
        let binding = ControlBinding(.key(chord), action, context: context)
        if !confirmed, !KeyBindingConflicts.checkRemoval(binding, in: effective).isEmpty {
            return .confirmClicker
        }
        bindingSet.unassign(binding, defaults: defaults)
        return .removed
    }

    /// Trả một dòng về phím mặc định. Phím mặc định của dòng đang bị việc khác dùng thì việc kia giữ phím (phím của
    /// bạn thắng), dòng này thiếu phím đó.
    public mutating func reset(_ action: ControlAction) {
        bindingSet.reset(action)
    }

    /// Trả cả bảng về mặc định; trả bản cũ để hoàn tác một lần.
    public mutating func resetAll() -> KeyBindingSet {
        let previous = bindingSet
        bindingSet = KeyBindingSet()
        return previous
    }

    public mutating func restore(_ previous: KeyBindingSet) {
        bindingSet = previous
    }

    /// Giá trị để lưu: rỗng là `nil` (máy chưa tuỳ biến).
    public var stored: KeyBindingSet? { bindingSet.isEmpty ? nil : bindingSet }
}
