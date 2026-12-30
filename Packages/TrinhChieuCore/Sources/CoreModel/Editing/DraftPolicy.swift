import Foundation

/// Cách sửa một tài liệu đang lên màn (T1.14, TB.2): giữ ở bản nháp tới khi bấm "Áp dụng", hay lưu và đổi màn ngay.
public enum LiveEditMode: String, Sendable, Hashable, Codable, CaseIterable {
    /// Sửa tài liệu đang lên màn thì giữ ở bản nháp; hội chúng không thấy chữ gõ dở.
    case manualApply
    /// Mỗi thay đổi lưu và lên màn ngay (công tắc "Live bật").
    case immediate
}

/// Nơi một thay đổi của trình soạn đi tới.
public enum DraftRoute: Sendable, Hashable {
    /// Lưu vào thư viện như thường (tài liệu không lên màn, hoặc đang ở chế độ cập nhật ngay).
    case saveToLibrary
    /// Giữ ở bản nháp; màn không đổi.
    case holdAsDraft
}

/// Quy tắc chung cho trình soạn bài và trình soạn Cảnh đầu ra: khi nào thay đổi vào bản nháp.
public enum DraftPolicy {
    /// - Parameters:
    ///   - mode: cách sửa tài liệu đang lên màn.
    ///   - isOnAir: tài liệu đang lên ít nhất một đầu ra.
    ///   - hasDraft: đã có bản nháp chưa áp dụng. Thôi lên màn mà nháp còn thì vẫn giữ ở nháp, không lặng lẽ lưu.
    ///   - changesLiveOutput: thay đổi làm đổi hình đang chiếu (``LiveEditImpact``). `false` (vd gắn nền cho trang kế
    ///     của bài đang hát, T1.29) thì lưu thư viện ngay dù đang lên màn ở chế độ nháp.
    ///   - appliesNow: lệnh một bước người điều khiển chủ ý làm ở màn Trực tiếp (thả thẻ lên trang, gỡ nền riêng; Phuoc
    ///     2026-12-29, 2026-12-30 "cho kéo thả, cho gỡ ra"), không phải gõ dở: lưu thư viện và đổi màn ngay dù đang ở
    ///     chế độ nháp, kể cả khi bài đã có bản nháp (bản nháp cũng nhận cùng thay đổi, `applySlideEdit`). Trước đây
    ///     có nháp thì mọi lần thả đều vào nháp nên trông như kéo thả không ăn.
    public static func route(
        mode: LiveEditMode, isOnAir: Bool, hasDraft: Bool, changesLiveOutput: Bool = true, appliesNow: Bool = false
    ) -> DraftRoute {
        if appliesNow {
            return .saveToLibrary
        }
        if hasDraft {
            return .holdAsDraft
        }
        if isOnAir && mode == .manualApply && changesLiveOutput && !appliesNow {
            return .holdAsDraft
        }
        return .saveToLibrary
    }

    /// Số thay đổi hiện trên dải nháp: số bước kể từ lúc lưu, nhưng tài liệu đã khác bản lưu thì ít nhất 1.
    public static func displayedChangeCount(steps: Int, differsFromSaved: Bool) -> Int {
        guard differsFromSaved else { return 0 }
        return max(1, steps)
    }
}

extension ShowState {
    /// Các đầu ra đang dùng Cảnh đầu ra `lookID`. Đầu ra chính và Cửa sổ phát chưa chọn cảnh là "Toàn màn";
    /// màn hình nhắc chưa chọn cảnh thì dùng bố cục riêng của nó, không tính.
    public func targets(showingLook lookID: UUID) -> Set<OutputTarget> {
        var result: Set<OutputTarget> = []
        for target in OutputTarget.allCases {
            if let chosen = looks[target] {
                if chosen == lookID { result.insert(target) }
            } else if target != .stage && lookID == OutputLook.fullScreenID {
                result.insert(target)
            }
        }
        return result
    }
}
