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
        var quick: [KeyBindingRow] = (0..<9).map {
            KeyBindingRow(.quickSlot($0), UIText.s("Ô bấm nhanh %@", "\($0 + 1)"))
        }
        quick += (0..<QuickBoard.pageCount).map {
            KeyBindingRow(.quickPage($0), UIText.s("Trang bấm nhanh %@", "\($0 + 1)"))
        }
        quick += (0..<9).map { KeyBindingRow(.look($0), UIText.s("Cảnh %@", "\($0 + 1)")) }
        let known = Set(macros.map(\.id))
        quick += macros.map { KeyBindingRow(.runMacro($0.id), $0.name, note: UIText.t("Thao tác nhanh")) }
        var lost: [UUID] = []
        for binding in bindings {
            if case .runMacro(let id) = binding.action, !known.contains(id), !lost.contains(id) {
                lost.append(id)
            }
        }
        quick += lost.map {
            KeyBindingRow(
                .runMacro($0), UIText.t("Thao tác nhanh đã xoá"),
                note: UIText.t("Thao tác nhanh này đã bị xoá: phím không làm gì"),
                missing: true)
        }
        var groups = [
            KeyBindingGroup(
                UIText.t("Sang trang"),
                [
                    KeyBindingRow(
                        .next, UIText.t("Trang kế"), note: UIText.t("Bấm chuyển trang không dây gửi → hoặc PageDown")),
                    KeyBindingRow(.previous, UIText.t("Trang trước")),
                    KeyBindingRow(.firstSlide, UIText.t("Trang đầu")),
                    KeyBindingRow(
                        .goToGroup(.chorus), UIText.t("Tới Điệp khúc"), note: UIText.t("Bấm lại: lần Điệp khúc kế tiếp")
                    ),
                    KeyBindingRow(.goToGroup(.verse), UIText.t("Tới câu kế tiếp")),
                    KeyBindingRow(.goToGroup(.prechorus), UIText.t("Tới Tiền điệp khúc")),
                    KeyBindingRow(.goToGroup(.bridge), UIText.t("Tới Cầu nối")),
                    KeyBindingRow(.goToGroup(.intro), UIText.t("Tới Dạo đầu")),
                    KeyBindingRow(.goToGroup(.ending), UIText.t("Tới Kết")),
                    KeyBindingRow(
                        .revealLive, UIText.t("Về đang chiếu"),
                        note: UIText.t(
                            "Đưa lưới trang, Chương trình, khung Media về thứ đang lên màn; bấm lại đổi lớp media")),
                ]),
            KeyBindingGroup(
                UIText.t("Lớp"),
                [
                    KeyBindingRow(.clearAll, UIText.t("Xoá tất cả")),
                    KeyBindingRow(.clearLayer(.background), UIText.t("Xoá Nền")),
                    KeyBindingRow(.unpinBackground, UIText.t("Bỏ ghim Nền")),
                    KeyBindingRow(.clearLayer(.slide), UIText.t("Xoá Trang chiếu")),
                    KeyBindingRow(.cutLayer(.slide), UIText.t("Cắt Trang chiếu ngay"), note: UIText.t("Không mờ dần")),
                    KeyBindingRow(.toggleZoomSource, UIText.t("Bật, tắt Zoom")),
                    KeyBindingRow(.cutLayer(.zoom), UIText.t("Cắt Zoom ngay"), note: UIText.t("Không mờ dần")),
                    KeyBindingRow(.clearLayer(.clip), UIText.t("Xoá Clip")),
                    KeyBindingRow(.cutLayer(.clip), UIText.t("Cắt Clip ngay"), note: UIText.t("Không mờ dần")),
                    KeyBindingRow(.clearLayer(.overlay), UIText.t("Xoá Lớp phủ")),
                    KeyBindingRow(.cutLayer(.overlay), UIText.t("Cắt Lớp phủ ngay"), note: UIText.t("Không mờ dần")),
                    KeyBindingRow(.clearAudio, UIText.t("Xoá Âm thanh")),
                    KeyBindingRow(.cutAudio, UIText.t("Cắt nhạc ngay")),
                ]),
            KeyBindingGroup(
                UIText.t("Âm thanh và video"),
                [
                    KeyBindingRow(.toggleAudioPause, UIText.t("Tạm dừng, phát tiếp Âm thanh")),
                    KeyBindingRow(
                        .nudgeTransport(seconds: -KeyBindingDefaults.transportStep), UIText.t("Tua lùi 10 giây")),
                    KeyBindingRow(.toggleTransportPause, UIText.t("Tạm dừng, phát tiếp dải tua")),
                    KeyBindingRow(
                        .nudgeTransport(seconds: KeyBindingDefaults.transportStep), UIText.t("Tua tới 10 giây")),
                    KeyBindingRow(
                        .nudgeTransport(seconds: -KeyBindingDefaults.transportLongStep), UIText.t("Tua lùi 30 giây")),
                    KeyBindingRow(
                        .nudgeTransport(seconds: KeyBindingDefaults.transportLongStep), UIText.t("Tua tới 30 giây")),
                    KeyBindingRow(
                        .addMediaCue, UIText.t("Thêm mốc ở vị trí đang chạy"),
                        note: UIText.t("Clip video đang ở dải tua; mở bảng Mốc")),
                ]),
            KeyBindingGroup(UIText.t("Bấm nhanh, Cảnh, Thao tác nhanh"), quick),
            KeyBindingGroup(
                UIText.t("Trạng thái"),
                [
                    KeyBindingRow(.toggleFreeze, UIText.t("Đóng băng"), note: UIText.t("Phím menu ⌘⇧F giữ nguyên")),
                    KeyBindingRow(.toggleLock, UIText.t("Khoá"), note: UIText.t("Phím menu ⌘L giữ nguyên")),
                    KeyBindingRow(.toggleRehearsal, UIText.t("Tập dượt"), note: UIText.t("Phím menu ⌘R giữ nguyên")),
                    KeyBindingRow(
                        .toggleAutoAdvancePause, UIText.t("Tạm dừng Tự chạy"), note: UIText.t("Phím menu ⌘. giữ nguyên")
                    ),
                    KeyBindingRow(
                        .toggleRecording, UIText.t("Bắt đầu, dừng ghi hình"), note: UIText.t("Dừng ghi luôn hỏi lại")),
                    KeyBindingRow(.resumePageTiming, UIText.t("Theo lại nhịp trang")),
                    KeyBindingRow(
                        .toggleLedCountdown, UIText.t("Đếm ngược lên LED, gỡ xuống"),
                        note: UIText.t("Khe Đồng hồ đang chọn ở nút Đồng hồ")),
                    KeyBindingRow(
                        .toggleZoomRibbon, UIText.t("Dải Zoom lên LED, gỡ xuống"),
                        note: UIText.t("Cần vào phòng Zoom bằng Cầu nối")),
                    KeyBindingRow(.toggleZoomBackdrop, UIText.t("Mờ nền khi bật Zoom: bật / tắt")),
                    KeyBindingRow(
                        .toggleProgramAudio, UIText.t("Gửi tiếng chương trình: bật / tắt"),
                        note: UIText.t("Cần bật Máy con ở Cài đặt")),
                ]),
            KeyBindingGroup(
                UIText.t("Bảng Sân khấu (khi đang mở)"),
                [KeyBindingRow(.toggleStageBoard, UIText.t("Hiện, ẩn Bảng Sân khấu"))]
                    + [UIText.t("Lưới"), UIText.t("Tiêu điểm"), UIText.t("Cạnh nhau"), UIText.t("Chia sẻ")].enumerated()
                    .map {
                        KeyBindingRow(
                            .stageLayout($0.offset), UIText.s("Bố cục %@", "\($0.element)"), context: .stageBoard)
                    }
                    + [
                        KeyBindingRow(.stageLock, UIText.t("Khoá Sân khấu"), context: .stageBoard),
                        KeyBindingRow(.stagePage(-1), UIText.t("Trang Sân khấu trước"), context: .stageBoard),
                        KeyBindingRow(.stagePage(1), UIText.t("Trang Sân khấu sau"), context: .stageBoard),
                    ]
                    + (0..<9).map {
                        KeyBindingRow(.stagePreset($0), UIText.s("Bố cục đã lưu %@", "\($0 + 1)"), context: .stageBoard)
                    }),
        ]
        if let lightScenes {
            groups.append(KeyBindingGroup(UIText.t("Đèn"), lightRows(lightScenes)))
        }
        return groups
    }

    /// Số phím Cảnh đèn gán được (TL.8): chín cảnh đầu ở ô Đèn.
    public static let lightSceneSlots = 9

    /// Chín dòng "Cảnh đèn 1" đến "Cảnh đèn 9", kèm tên cảnh đang ở vị trí đó. Tắt đèn không gán phím được (phải giữ
    /// 0,5 giây hoặc ⇧ bấm).
    static func lightRows(_ names: [String]) -> [KeyBindingRow] {
        (0..<lightSceneSlots).map { index in
            let note = index < names.count ? names[index] : UIText.t("Chưa có cảnh ở vị trí này")
            return KeyBindingRow(.lightScene(index), UIText.s("Cảnh đèn %@", "\(index + 1)"), note: note)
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
        return UIText.t("việc khác")
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
    }
}
