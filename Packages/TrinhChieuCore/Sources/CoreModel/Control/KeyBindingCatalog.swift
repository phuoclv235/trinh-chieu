import Foundation

/// Một dòng của tab Cài đặt > Phím tắt: một hành động trong một ngữ cảnh.
public struct KeyBindingRow: Sendable, Hashable, Identifiable {
    public var action: ControlAction
    public var context: ControlContext
    public var title: String
    /// Ghi chú nhỏ dưới tên (rỗng là không có).
    public var note: String
    /// Đích không còn (Thao tác nhanh đã xoá): dòng mờ, phím không làm gì, không tự xoá.
    public var missing: Bool

    public init(
        _ action: ControlAction, _ title: String, note: String = "", context: ControlContext = .live,
        missing: Bool = false
    ) {
        self.action = action
        self.context = context
        self.title = title
        self.note = note
        self.missing = missing
    }

    public var id: String { "\(context.rawValue)|\(action)" }
}

/// Một nhóm dòng có tiêu đề.
public struct KeyBindingGroup: Sendable, Hashable, Identifiable {
    public var title: String
    public var rows: [KeyBindingRow]

    public init(_ title: String, _ rows: [KeyBindingRow]) {
        self.title = title
        self.rows = rows
    }

    public var id: String { title }
}

/// Danh mục các việc gán được phím, theo nhóm của mẫu `design/settings-shortcuts.html` (giai đoạn 5, K3). Thuần:
/// tên Thao tác nhanh do ứng dụng đưa vào.
public enum KeyBindingCatalog {
    /// Các nhóm. `macros` là Thao tác nhanh đang có (id, tên); phím trỏ tới Thao tác nhanh không còn thì thêm dòng mờ.
    /// `lightScenes` là tên Cảnh đèn theo thứ tự ở ô Đèn (TL.8); `nil` khi điều khiển đèn tắt: không có nhóm "Đèn".
    public static func groups(
        macros: [(id: UUID, name: String)], bindings: [ControlBinding], lightScenes: [String]? = nil
    ) -> [KeyBindingGroup] {
        var quick: [KeyBindingRow] = (0..<9).map { KeyBindingRow(.quickSlot($0), "Ô bấm nhanh \($0 + 1)") }
        quick += (0..<9).map { KeyBindingRow(.look($0), "Cảnh \($0 + 1)") }
        let known = Set(macros.map(\.id))
        quick += macros.map { KeyBindingRow(.runMacro($0.id), $0.name, note: "Thao tác nhanh") }
        var lost: [UUID] = []
        for binding in bindings {
            if case .runMacro(let id) = binding.action, !known.contains(id), !lost.contains(id) {
                lost.append(id)
            }
        }
        quick += lost.map {
            KeyBindingRow(
                .runMacro($0), "Thao tác nhanh đã xoá", note: "Thao tác nhanh này đã bị xoá: phím không làm gì",
                missing: true)
        }
        var groups = [
            KeyBindingGroup(
                "Sang trang",
                [
                    KeyBindingRow(.next, "Trang kế", note: "Bấm chuyển trang không dây gửi → hoặc PageDown"),
                    KeyBindingRow(.previous, "Trang trước"),
                    KeyBindingRow(.firstSlide, "Trang đầu"),
                    KeyBindingRow(.goToGroup(.chorus), "Tới Điệp khúc", note: "Bấm lại: lần Điệp khúc kế tiếp"),
                    KeyBindingRow(.goToGroup(.verse), "Tới câu kế tiếp"),
                    KeyBindingRow(.goToGroup(.prechorus), "Tới Tiền điệp khúc"),
                    KeyBindingRow(.goToGroup(.bridge), "Tới Cầu nối"),
                    KeyBindingRow(.goToGroup(.intro), "Tới Dạo đầu"),
                    KeyBindingRow(.goToGroup(.ending), "Tới Kết"),
                    KeyBindingRow(
                        .revealLive, "Về đang chiếu",
                        note: "Đưa lưới trang, Chương trình, khung Media về thứ đang lên màn; bấm lại đổi lớp media"),
                ]),
            KeyBindingGroup(
                "Lớp",
                [
                    KeyBindingRow(.clearAll, "Xoá tất cả"),
                    KeyBindingRow(.clearLayer(.background), "Xoá Nền"),
                    KeyBindingRow(.unpinBackground, "Bỏ ghim Nền"),
                    KeyBindingRow(.clearLayer(.slide), "Xoá Trang chiếu"),
                    KeyBindingRow(.cutLayer(.slide), "Cắt Trang chiếu ngay", note: "Không mờ dần"),
                    KeyBindingRow(.toggleZoomSource, "Bật, tắt Zoom"),
                    KeyBindingRow(.cutLayer(.zoom), "Cắt Zoom ngay", note: "Không mờ dần"),
                    KeyBindingRow(.clearLayer(.clip), "Xoá Clip/Ảnh"),
                    KeyBindingRow(.cutLayer(.clip), "Cắt Clip/Ảnh ngay", note: "Không mờ dần"),
                    KeyBindingRow(.clearLayer(.overlay), "Xoá Lớp phủ"),
                    KeyBindingRow(.cutLayer(.overlay), "Cắt Lớp phủ ngay", note: "Không mờ dần"),
                    KeyBindingRow(.clearAudio, "Xoá Âm thanh"),
                    KeyBindingRow(.cutAudio, "Cắt nhạc ngay"),
                ]),
            KeyBindingGroup(
                "Âm thanh và video",
                [
                    KeyBindingRow(.toggleAudioPause, "Tạm dừng, phát tiếp Âm thanh"),
                    KeyBindingRow(.nudgeTransport(seconds: -KeyBindingDefaults.transportStep), "Tua lùi 10 giây"),
                    KeyBindingRow(.toggleTransportPause, "Tạm dừng, phát tiếp dải tua"),
                    KeyBindingRow(.nudgeTransport(seconds: KeyBindingDefaults.transportStep), "Tua tới 10 giây"),
                    KeyBindingRow(.nudgeTransport(seconds: -KeyBindingDefaults.transportLongStep), "Tua lùi 30 giây"),
                    KeyBindingRow(.nudgeTransport(seconds: KeyBindingDefaults.transportLongStep), "Tua tới 30 giây"),
                    KeyBindingRow(
                        .addMediaCue, "Thêm mốc ở vị trí đang chạy", note: "Clip video đang ở dải tua; mở bảng Mốc"),
                ]),
            KeyBindingGroup("Bấm nhanh, Cảnh, Thao tác nhanh", quick),
            KeyBindingGroup(
                "Trạng thái",
                [
                    KeyBindingRow(.toggleFreeze, "Đóng băng", note: "Phím menu ⌘⇧F giữ nguyên"),
                    KeyBindingRow(.toggleLock, "Khoá", note: "Phím menu ⌘L giữ nguyên"),
                    KeyBindingRow(.toggleRehearsal, "Tập dượt", note: "Phím menu ⌘R giữ nguyên"),
                    KeyBindingRow(.toggleAutoAdvancePause, "Tạm dừng Tự chạy", note: "Phím menu ⌘. giữ nguyên"),
                    KeyBindingRow(.toggleRecording, "Bắt đầu, dừng ghi hình", note: "Dừng ghi luôn hỏi lại"),
                    KeyBindingRow(.resumePageTiming, "Theo lại nhịp trang"),
                    KeyBindingRow(
                        .toggleLedCountdown, "Đếm ngược lên LED, gỡ xuống",
                        note: "Khe Đồng hồ đang chọn ở nút Đồng hồ"),
                    KeyBindingRow(
                        .toggleZoomRibbon, "Dải Zoom lên LED, gỡ xuống", note: "Cần vào phòng Zoom bằng Cầu nối"),
                    KeyBindingRow(
                        .toggleProgramAudio, "Gửi tiếng chương trình: bật / tắt", note: "Cần bật Máy con ở Cài đặt"),
                ]),
            KeyBindingGroup(
                "Bảng Sân khấu (khi đang mở)",
                [KeyBindingRow(.toggleStageBoard, "Hiện, ẩn Bảng Sân khấu")]
                    + ["Lưới", "Tiêu điểm", "Cạnh nhau", "Chia sẻ"].enumerated().map {
                        KeyBindingRow(.stageLayout($0.offset), "Bố cục \($0.element)", context: .stageBoard)
                    }
                    + [
                        KeyBindingRow(.stageLock, "Khoá Sân khấu", context: .stageBoard),
                        KeyBindingRow(.stagePage(-1), "Trang Sân khấu trước", context: .stageBoard),
                        KeyBindingRow(.stagePage(1), "Trang Sân khấu sau", context: .stageBoard),
                    ]
                    + (0..<9).map {
                        KeyBindingRow(.stagePreset($0), "Bố cục đã lưu \($0 + 1)", context: .stageBoard)
                    }),
        ]
        if let lightScenes {
            groups.append(KeyBindingGroup("Đèn", lightRows(lightScenes)))
        }
        return groups
    }

    /// Số phím Cảnh đèn gán được (TL.8): chín cảnh đầu ở ô Đèn.
    public static let lightSceneSlots = 9

    /// Chín dòng "Cảnh đèn 1" đến "Cảnh đèn 9", kèm tên cảnh đang ở vị trí đó. Tắt đèn không gán phím được (phải giữ
    /// 0,5 giây hoặc ⇧ bấm).
    static func lightRows(_ names: [String]) -> [KeyBindingRow] {
        (0..<lightSceneSlots).map { index in
            let note = index < names.count ? names[index] : "Chưa có cảnh ở vị trí này"
            return KeyBindingRow(.lightScene(index), "Cảnh đèn \(index + 1)", note: note)
        }
    }

    /// Lọc theo chữ tìm: khớp tên việc (không phân biệt hoa thường, dấu) hoặc đúng chữ của một phím đang gán.
    public static func filter(_ groups: [KeyBindingGroup], query: String, bindings: [ControlBinding])
        -> [KeyBindingGroup]
    {
        let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return groups }
        return groups.compactMap { group in
            let rows = group.rows.filter { row in
                if fold(row.title).contains(needle) { return true }
                return bindings.contains {
                    $0.action == row.action && $0.context == row.context
                        && fold($0.trigger.displayText) == needle
                }
            }
            return rows.isEmpty ? nil : KeyBindingGroup(group.title, rows)
        }
    }

    /// Tên việc để nói trong lời báo trùng ("đang là phím của …").
    public static func title(of action: ControlAction, in groups: [KeyBindingGroup]) -> String {
        for group in groups {
            if let row = group.rows.first(where: { $0.action == action }) {
                return row.title
            }
        }
        return "việc khác"
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
    }
}
