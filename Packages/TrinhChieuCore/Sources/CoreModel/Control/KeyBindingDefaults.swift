/// Phím mặc định, chép đúng bảng `LiveKeyMap` của App (T1.8, T1.24, T1.25, TD.3, TD.7, TZ.12). Người không mở tab
/// Phím tắt thì không thấy gì đổi. Test `KeyBindingDefaultsTests` khoá từng dòng.
public enum KeyBindingDefaults {
    /// Bước tua ngắn (giây). Phím J, K, L đã bỏ (Phuoc 2026-12-30 "Huỷ phím J K L luôn"): hành động vẫn gán được
    /// ở Cài đặt › Phím tắt, MIDI, Stream Deck, nhưng không có phím mặc định.
    public static let transportStep: Double = 10
    /// Bước tua dài (giây).
    public static let transportLongStep: Double = 30

    public static let table: [ControlBinding] = live + stageBoard

    /// Phím của chế độ Trực tiếp.
    static let live: [ControlBinding] = {
        typealias K = KeyCode
        var list: [ControlBinding] = [
            .key(K.rightArrow, [], .next), .key(K.space, [], .next), .key(K.downArrow, [], .next),
            .key(K.pageDown, [], .next),
            .key(K.leftArrow, [], .previous), .key(K.upArrow, [], .previous), .key(K.pageUp, [], .previous),
            .key(K.home, [], .firstSlide),
            .key(K.f1, [], .clearAll),
            .key(K.f2, [], .clearLayer(.background)),
            .key(K.f3, [], .clearLayer(.slide)),
            .key(K.f4, [], .toggleZoomSource),
            .key(K.f5, [], .clearLayer(.clip)),
            .key(K.f6, [], .clearLayer(.overlay)),
            .key(K.f7, [], .clearAudio),
            .key(K.f2, .shift, .unpinBackground),
            .key(K.f3, .shift, .cutLayer(.slide)),
            .key(K.f4, .shift, .cutLayer(.zoom)),
            .key(K.f5, .shift, .cutLayer(.clip)),
            .key(K.f6, .shift, .cutLayer(.overlay)),
            .key(K.f7, .shift, .cutAudio),
            .key(K.space, .option, .toggleAudioPause),
            .key(K.m, [], .addMediaCue),
            .key(K.s, .option, .toggleStageBoard),
            .key(K.d, [.control, .command], .toggleLedCountdown),
            .key(K.u, [.control, .command], .toggleZoomRibbon),
            .key(K.l, [.control, .command], .revealLive),
            .key(K.g, [.control, .command], .toggleProgramAudio),
        ]
        for (index, digit) in K.digits.enumerated() {
            list.append(.key(digit, .control, .quickSlot(index)))
        }
        for (index, digit) in K.digits.enumerated() {
            list.append(.key(digit, [.control, .option], .look(index)))
        }
        // Phím theo đoạn (Phuoc 2026-12-23), thêm ở cuối bảng để không xô thứ tự các dòng cũ. `B`, `C` khi khung Media
        // nhận phím vẫn mở ngăn Media (``LivePaneKey`` chạy trước bảng này); phím chữ không chạy khi đang gõ.
        list += groupKeys.map { .key($0.key, [], .goToGroup($0.kind)) }
        // Trang Bảng bấm nhanh (2027-01-01): ⌃⇧1 đến ⌃⇧4, thêm ở cuối bảng.
        for (index, digit) in K.digits.prefix(QuickBoard.pageCount).enumerated() {
            list.append(.key(digit, [.control, .shift], .quickPage(index)))
        }
        return list
    }()

    /// Phím theo đoạn: loại đoạn và phím mặc định, theo thứ tự hiện ở Cài đặt › Phím tắt.
    public static let groupKeys: [(kind: GroupLabelKind, key: UInt16)] = [
        (.chorus, KeyCode.c), (.verse, KeyCode.v), (.prechorus, KeyCode.p), (.bridge, KeyCode.b),
        (.intro, KeyCode.i), (.ending, KeyCode.e),
    ]

    /// Phím chỉ chạy khi Bảng Sân khấu đang mở.
    static let stageBoard: [ControlBinding] = {
        typealias K = KeyCode
        var list: [ControlBinding] = []
        for (index, digit) in K.digits.prefix(4).enumerated() {
            list.append(.key(digit, [], .stageLayout(index), context: .stageBoard))
        }
        list.append(.key(K.l, .option, .stageLock, context: .stageBoard))
        for (index, digit) in K.digits.enumerated() {
            list.append(.key(digit, .option, .stagePreset(index), context: .stageBoard))
        }
        list.append(.key(K.leftArrow, .option, .stagePage(-1), context: .stageBoard))
        list.append(.key(K.rightArrow, .option, .stagePage(1), context: .stageBoard))
        return list
    }()
}

/// Tìm hành động của một lần bấm phím.
public enum KeyBindingResolver {
    /// Hành động của `chord` trong `bindings`. Bảng Sân khấu đang mở thì phím của Bảng thắng phím cùng tổ hợp của
    /// chế độ Trực tiếp; Bảng đóng thì phím của Bảng không chạy.
    public static func action(
        for chord: KeyChord, stageBoardOpen: Bool = false, in bindings: [ControlBinding] = KeyBindingDefaults.table
    ) -> ControlAction? {
        if stageBoardOpen,
            let hit = bindings.last(where: { $0.context == .stageBoard && $0.trigger.chord == chord })
        {
            return hit.action
        }
        return bindings.last { $0.context == .live && $0.trigger.chord == chord }?.action
    }

    /// Như trên nhưng thêm luật khi đang gõ chữ: chỉ hành động an toàn khi gõ và tổ hợp không sinh ký tự.
    public static func action(
        for chord: KeyChord, typing: Bool, stageBoardOpen: Bool = false,
        in bindings: [ControlBinding] = KeyBindingDefaults.table
    ) -> ControlAction? {
        guard let action = action(for: chord, stageBoardOpen: stageBoardOpen, in: bindings) else { return nil }
        if typing, !action.isSafeWhileTyping || chord.typesText { return nil }
        return action
    }

    /// Các phím đang gán cho `action`, theo thứ tự bảng (phím đầu là phím hiện trên nút, Bảng lệnh).
    public static func chords(for action: ControlAction, in bindings: [ControlBinding] = KeyBindingDefaults.table)
        -> [KeyChord]
    {
        bindings.filter { $0.action == action }.compactMap(\.trigger.chord)
    }

    /// Chữ phím hiện cạnh một việc (Bảng lệnh, ô Bảng bấm nhanh, ô Cảnh, menu chuột phải): phím đầu của chế độ Trực
    /// tiếp, `nil` khi việc không còn phím nào (giai đoạn 5, K3b).
    public static func label(for action: ControlAction, in bindings: [ControlBinding] = KeyBindingDefaults.table)
        -> String?
    {
        bindings.first { $0.context == .live && $0.action == action && $0.trigger.chord != nil }?.trigger
            .displayText
    }

    /// Hành động của một lần nhấn nút MIDI `press` (có kênh, thiết bị cụ thể). Bảng Sân khấu mở thì nút của Bảng thắng.
    public static func action(
        forMIDI press: MIDITrigger, stageBoardOpen: Bool = false,
        in bindings: [ControlBinding] = KeyBindingDefaults.table
    ) -> ControlAction? {
        func hit(_ context: ControlContext) -> ControlAction? {
            bindings.last { $0.context == context && $0.trigger.midi?.matches(press) == true }?.action
        }
        if stageBoardOpen, let action = hit(.stageBoard) { return action }
        return hit(.live)
    }

    /// Hành động gán cho một địa chỉ OSC ngoài bảng cố định (so không phân biệt hoa thường).
    public static func action(
        forOSCAddress address: String, stageBoardOpen: Bool = false,
        in bindings: [ControlBinding] = KeyBindingDefaults.table
    ) -> ControlAction? {
        guard let normalized = ControlTrigger.normalizedOSCAddress(address) else { return nil }
        func hit(_ context: ControlContext) -> ControlAction? {
            bindings.last { $0.context == context && $0.trigger.oscAddress == normalized }?.action
        }
        if stageBoardOpen, let action = hit(.stageBoard) { return action }
        return hit(.live)
    }

    /// Các nút MIDI, địa chỉ OSC đang gán cho `action` trong `context` (cột "Nút" ở tab Phím tắt, N11.4).
    public static func buttons(
        for action: ControlAction, context: ControlContext = .live,
        in bindings: [ControlBinding] = KeyBindingDefaults.table
    ) -> [ControlTrigger] {
        bindings.filter { $0.action == action && $0.context == context && $0.trigger.chord == nil }.map(\.trigger)
    }
}
