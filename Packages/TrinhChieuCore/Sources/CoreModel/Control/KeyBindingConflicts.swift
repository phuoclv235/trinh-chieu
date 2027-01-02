/// Điều cần báo khi gán hay gỡ một phím (kế hoạch giai đoạn 5 mục 3.3).
public enum KeyBindingIssue: Sendable, Hashable {
    /// Tổ hợp đã gán cho hành động khác cùng ngữ cảnh: hỏi chuyển phím, không bao giờ để một phím hai việc.
    case duplicate(with: ControlAction)
    /// Trùng một phím của Bảng Sân khấu: khi Bảng mở thì phím chạy việc của Bảng.
    case shadowsStageBoard(ControlAction)
    /// Phím macOS giữ (`⌘Q`, `⌘Tab`...): từ chối.
    case reservedSystem
    /// Phím của menu Hệ thống: từ chối, nêu tên lệnh đang giữ.
    case reservedMenu(title: String)
    /// Phím chữ, số, dấu không kèm `⌘`, `⌃`: cho gán, không chạy khi con trỏ ở ô chữ.
    case typesText
    /// Địa chỉ OSC thuộc bảng cố định `/trinhchieu/…` (`docs/giao-thuc-osc.md`): từ chối, địa chỉ đó đã có việc.
    case reservedOSCAddress
    /// Gỡ hết phím bấm chuyển trang không dây gửi (`→`, `PageDown`) khỏi "Trang kế".
    case clickerKey

    /// Vấn đề chặn hẳn việc gán.
    public var blocks: Bool {
        switch self {
        case .reservedSystem, .reservedMenu, .reservedOSCAddress: return true
        default: return false
        }
    }
}

/// Tổ hợp phím đã có chủ, không gán được.
public enum ReservedChords {
    /// Phím macOS giữ.
    public static let system: Set<KeyChord> = [
        KeyChord(KeyCode.q, .command), KeyChord(KeyCode.w, .command), KeyChord(KeyCode.h, .command),
        KeyChord(KeyCode.m, .command), KeyChord(KeyCode.tab, .command), KeyChord(KeyCode.space, .command),
        KeyChord(KeyCode.comma, .command), KeyChord(KeyCode.h, [.command, .option]),
        KeyChord(KeyCode.escape, [.command, .option]), KeyChord(KeyCode.space, .control),
    ]

    /// Phím menu và phím thuần giao diện của Hệ thống (`.keyboardShortcut` ở App), kèm tên lệnh.
    public static let menu: [KeyChord: String] = {
        typealias K = KeyCode
        func letter(_ name: String) -> UInt16 {
            K.characters.first { $0.value == name }?.key ?? 0
        }
        var map: [KeyChord: String] = [
            KeyChord(letter("Z"), .command): UIText.t("Hoàn tác"),
            KeyChord(letter("Z"), [.command, .shift]): UIText.t("Làm lại"),
            KeyChord(letter("K"), .command): UIText.t("Bảng lệnh"),
            KeyChord(letter("L"), .command): UIText.t("Khoá"),
            KeyChord(letter("R"), .command): UIText.t("Tập dượt"),
            KeyChord(letter("E"), .command): UIText.t("Sửa bài hát"),
            KeyChord(letter("F"), .command): UIText.t("Tìm"),
            KeyChord(letter("F"), [.command, .shift]): UIText.t("Đóng băng"),
            KeyChord(letter("N"), .command): UIText.t("Bài hát mới"),
            KeyChord(letter("D"), .command): UIText.t("Nhân bản"),
            KeyChord(letter("I"), .command): UIText.t("Nhập"),
            KeyChord(letter("O"), .command): UIText.t("Mở gói mang đi"),
            KeyChord(letter("T"), .command): UIText.t("Chỉ chữ"),
            KeyChord(letter("."), .command): UIText.t("Tạm dừng Tự chạy"),
            KeyChord(letter("L"), [.command, .option]): UIText.t("Cảnh đầu ra"),
            KeyChord(letter("M"), [.command, .option]): UIText.t("Khung Media"),
            KeyChord(letter("B"), [.command, .option]): UIText.t("Khung Thư viện"),
            KeyChord(letter("P"), [.command, .option]): UIText.t("Kiểm tra trước buổi nhóm"),
            KeyChord(letter("I"), [.command, .option]): UIText.t("Bảng Tình trạng"),
            KeyChord(letter("J"), [.command, .option]): UIText.t("Đánh dấu lúc này"),
            KeyChord(letter("G"), .option): UIText.t("Nhóm thư viện"),
            // Dò lỗi 25/12, R13: các phím menu và nút của cửa sổ chính mà bảng từng thiếu (test
            // `KeyBindingMenuTableTests` so bảng này với mã của app). `⌘B` không lệnh nào dùng nên không giữ.
            KeyChord(letter("B"), [.command, .control]): UIText.t("Song ngữ cho bài đang chiếu"),
            KeyChord(letter("O"), [.command, .control]): UIText.t("Chiếu theo thứ tự"),
            KeyChord(letter("K"), [.command, .control]): UIText.t("Chỉnh vị trí khối Zoom, phụ đề"),
            KeyChord(letter("T"), [.command, .control]): UIText.t("Bắt đầu đếm ngược"),
            KeyChord(letter("M"), [.command, .control]): UIText.t("Gửi thông báo lên màn hình nhắc…"),
            KeyChord(letter("M"), [.command, .control, .shift]): UIText.t("Nhấp nháy thông báo"),
            KeyChord(letter("="), [.command, .control]): UIText.t("Chữ màn hình nhắc to hơn"),
            KeyChord(letter("-"), [.command, .control]): UIText.t("Chữ màn hình nhắc nhỏ hơn"),
            KeyChord(K.zero, [.command, .control]): UIText.t("Cỡ chữ màn hình nhắc mặc định"),
            KeyChord(letter("Z"), [.command, .control]): UIText.t("Hình Zoom trên màn hình nhắc"),
            KeyChord(letter("M"), [.command, .shift]): UIText.t("Về chế độ đầy đủ…"),
            KeyChord(K.zero, [.command, .option]): UIText.t("Ẩn hoặc hiện dải màn hình"),
            KeyChord(letter("N"), [.command, .option]): UIText.t("Bài hát mới từ văn bản…"),
            KeyChord(letter("N"), [.command, .option, .shift]): UIText.t("Chương trình mới"),
            KeyChord(letter("I"), [.command, .option, .control]): UIText.t("Bật phiên dịch"),
            KeyChord(letter("N"), [.command, .option, .control]): UIText.t("Người nói mới (trao mic)"),
            KeyChord(letter("M"), [.command, .option, .control]): UIText.t("Thao tác nhanh…"),
            KeyChord(letter("S"), [.command, .option, .control]): UIText.t("Lưu đang chiếu thành Thao tác nhanh…"),
            KeyChord(letter("J"), [.command, .option, .control]): UIText.t("Phụ đề thử (thêm một dòng)"),
            KeyChord(letter("N"), .option): UIText.t("Theo lại nhịp"),
            KeyChord(letter("="), .command): UIText.t("Thẻ to hơn"),
            KeyChord(letter("="), [.command, .shift]): UIText.t("Thẻ to hơn"),
            KeyChord(letter("-"), .command): UIText.t("Thẻ nhỏ hơn"),
            KeyChord(K.slash, [.command, .shift]): UIText.t("Hướng dẫn sử dụng"),
            KeyChord(K.returnKey, .command): UIText.t("Áp dụng lên màn"),
            KeyChord(K.slash, []): UIText.t("Tìm trong Thư viện"),
            KeyChord(K.backspace, []): UIText.t("Xoá mục"),
            KeyChord(K.forwardDelete, []): UIText.t("Xoá mục"),
        ]
        for (index, digit) in K.digits.prefix(3).enumerated() {
            map[KeyChord(digit, .command)] = UIText.s("Chế độ %@", "\(index + 1)")
        }
        return map
    }()
}

/// Kiểm một phím trước khi gán hay gỡ.
public enum KeyBindingConflicts {
    /// Vấn đề khi gán `candidate` vào bảng hiệu lực `bindings`.
    public static func check(_ candidate: ControlBinding, in bindings: [ControlBinding]) -> [KeyBindingIssue] {
        guard let chord = candidate.trigger.chord else {
            return checkButton(candidate, in: bindings)
        }
        if ReservedChords.system.contains(chord) { return [.reservedSystem] }
        if let title = ReservedChords.menu[chord] { return [.reservedMenu(title: title)] }
        var issues: [KeyBindingIssue] = []
        if let other = bindings.last(where: {
            $0.context == candidate.context && $0.trigger.chord == chord && $0.action != candidate.action
        }) {
            issues.append(.duplicate(with: other.action))
        }
        if candidate.context == .live,
            let stage = bindings.last(where: { $0.context == .stageBoard && $0.trigger.chord == chord })
        {
            issues.append(.shadowsStageBoard(stage.action))
        }
        if chord.typesText { issues.append(.typesText) }
        return issues
    }

    /// Nút MIDI, địa chỉ OSC (N11): không có phím hệ thống, phím chữ; chỉ báo trùng (nút MIDI "kênh nào cũng nhận"
    /// trùng mọi kênh), trùng Bảng Sân khấu, và địa chỉ OSC thuộc bảng cố định `/trinhchieu/…`.
    static func checkButton(_ candidate: ControlBinding, in bindings: [ControlBinding]) -> [KeyBindingIssue] {
        if let address = candidate.trigger.oscAddress, address == "/trinhchieu" || address.hasPrefix("/trinhchieu/") {
            return [.reservedOSCAddress]
        }
        var issues: [KeyBindingIssue] = []
        if let other = bindings.last(where: { $0.sharesTrigger(with: candidate) && $0.action != candidate.action }) {
            issues.append(.duplicate(with: other.action))
        }
        if candidate.context == .live {
            var stageVersion = candidate
            stageVersion.context = .stageBoard
            if let stage = bindings.last(where: { $0.sharesTrigger(with: stageVersion) }) {
                issues.append(.shadowsStageBoard(stage.action))
            }
        }
        return issues
    }

    /// Phím bấm chuyển trang không dây gửi cho "Trang kế".
    public static let clickerChords: Set<KeyChord> = [
        KeyChord(KeyCode.rightArrow), KeyChord(KeyCode.pageDown),
    ]

    /// Vấn đề khi gỡ `binding` khỏi bảng hiệu lực `bindings`.
    public static func checkRemoval(_ binding: ControlBinding, in bindings: [ControlBinding]) -> [KeyBindingIssue] {
        guard binding.action == .next, binding.context == .live, let chord = binding.trigger.chord,
            clickerChords.contains(chord)
        else { return [] }
        let remaining = bindings.filter {
            $0 != binding && $0.action == .next && $0.context == .live
                && $0.trigger.chord.map { clickerChords.contains($0) } == true
        }
        return remaining.isEmpty ? [.clickerKey] : []
    }
}
