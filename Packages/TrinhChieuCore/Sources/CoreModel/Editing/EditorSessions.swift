import Foundation

/// Quy tắc "một bộ trình chiếu chỉ có một phiên soạn" (T1.14): chế độ Soạn thảo của cửa sổ chính và các Cửa sổ Soạn
/// thảo. Kiểu giá trị thuần; `EditorWindowRegistry` ở tầng App làm theo kết quả.
public struct EditorSessions: Sendable, Hashable {
    /// Tối đa 3 Cửa sổ Soạn thảo; cái thứ tư bị từ chối, không tự đóng hộ cửa sổ nào.
    public static let maxWindows = 3

    /// Bộ đang mở ở chế độ Soạn thảo của cửa sổ chính.
    public private(set) var main: UUID?
    /// Bộ có Cửa sổ Soạn thảo, theo thứ tự mở.
    public private(set) var windows: [UUID]

    public enum Outcome: Sendable, Hashable {
        /// Mở cửa sổ mới; `closeInMain` khi bộ đang mở ở cửa sổ chính (cửa sổ chính đóng bộ đó trước).
        case openWindow(UUID, closeInMain: Bool)
        /// Bộ đã có cửa sổ: đưa cửa sổ đó lên trước, không tạo mới.
        case focusWindow(UUID)
        /// Mở ở chế độ Soạn thảo của cửa sổ chính.
        case openInMain(UUID)
        /// Đang mở đủ ``maxWindows`` cửa sổ.
        case refusedTooManyWindows
    }

    public init(main: UUID? = nil, windows: [UUID] = []) {
        self.main = nil
        self.windows = []
        for id in windows where self.windows.count < Self.maxWindows && !self.windows.contains(id) {
            self.windows.append(id)
        }
        if let main, !self.windows.contains(main) {
            self.main = main
        }
    }

    /// Yêu cầu Cửa sổ Soạn thảo cho bộ `id`.
    public mutating func requestWindow(for id: UUID) -> Outcome {
        if windows.contains(id) {
            return .focusWindow(id)
        }
        guard windows.count < Self.maxWindows else {
            return .refusedTooManyWindows
        }
        let closeInMain = main == id
        if closeInMain {
            main = nil
        }
        windows.append(id)
        return .openWindow(id, closeInMain: closeInMain)
    }

    /// Chế độ Soạn thảo của cửa sổ chính mở bộ `id` (`nil`: đóng bộ đang mở, trả `nil`). Bộ đang có cửa sổ thì không
    /// mở ở cửa sổ chính mà đưa cửa sổ đó lên trước.
    public mutating func requestMain(for id: UUID?) -> Outcome? {
        guard let id else {
            main = nil
            return nil
        }
        if windows.contains(id) {
            return .focusWindow(id)
        }
        main = id
        return .openInMain(id)
    }

    /// Cửa sổ của bộ `id` đã đóng.
    public mutating func closeWindow(_ id: UUID) {
        windows.removeAll { $0 == id }
    }

    /// Các bộ bị xoá khỏi thư viện: đóng ở cửa sổ chính và bỏ khỏi danh sách cửa sổ.
    public mutating func removeDeleted(_ ids: Set<UUID>) {
        if let main, ids.contains(main) {
            self.main = nil
        }
        windows.removeAll { ids.contains($0) }
    }
}
