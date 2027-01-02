import CoreModel
import Foundation

/// Nhóm kết quả của Bảng lệnh (đặc tả T1.10). Thứ tự khai báo là thứ tự mặc định khi các nhóm khớp ngang nhau.
public enum PaletteGroup: String, Sendable, Hashable, CaseIterable {
    /// Mục dùng gần đây, chỉ hiện khi ô trống.
    case recent
    case scripture
    case songs
    /// Bộ trình chiếu không phải bài hát.
    case presentations
    case media
    /// Mục trong chương trình buổi nhóm đang mở.
    case planItems
    case commands
}

/// Lệnh chạy được từ Bảng lệnh. Giá trị thô ghi vào cài đặt (đếm số lần dùng), không đổi tên.
public enum PaletteCommandID: String, Sendable, Hashable, Codable, CaseIterable {
    case clearAll
    case clearText
    case clearBackground
    case toggleRehearsal
    case toggleFreeze
    case liveMode
    case editorMode
    case newSong
    case importFiles
    case openSettings
    case identifyScreens
    /// "Đổi cảnh đầu ra: <tên>" (TB.1): một dòng cho mỗi Cảnh đầu ra, đích là ``PaletteTarget/look(id:)``. Không đếm
    /// vào lệnh hay dùng.
    case setLook
    /// Bật hoặc tắt Nguồn Zoom làm nền (TZ.3).
    case toggleZoomSource
    /// Đếm ngược trên màn hình nhắc (Đồng hồ khe 1): đặt phút giây, chạy hoặc tạm dừng, đặt lại.
    case setCountdown
    case toggleCountdown
    case resetCountdown
    /// Thông báo một dòng chỉ trên màn hình nhắc: gửi, xoá.
    case sendStageMessage
    case stageTextLarger
    case stageTextSmaller
    case cycleStageZoom
    /// Nhấp nháy lời nhắn đang hiện trên màn hình nhắc (30/12), bấm lại khi đang chớp thì dừng.
    case flashStageMessage
    case clearStageMessage
    /// Tạm dừng hoặc phát tiếp video ghim ở lớp Nền, Clip, Lớp phủ (T1.22).
    case toggleBackgroundVideoPause
    case toggleClipVideoPause
    case toggleOverlayVideoPause
    /// Khoá hoặc mở khoá chương trình khi đang nhóm (TD.2, `⌘L`).
    case toggleLock
    /// Kiểm tra trước buổi nhóm (TD.8, `⌥⌘P`).
    case runPreflight
    /// Tạm dừng hoặc chạy tiếp tự sang trang (TD.4, `⌘.`); bật hoặc tắt công tắc tổng hành động theo trang.
    case toggleAutoAdvancePause
    case toggleSlideActions
    /// Mở hộp thoại Tạo Vòng trước giờ nhóm (TD.6).
    case newPreServiceLoop
    /// Mở hộp Quản lý Thao tác nhanh (TD.4 PR 2b).
    case manageMacros
    /// Mở bảng "Lưu đang chiếu thành Thao tác nhanh" (TD.10).
    case saveLiveAsMacro
    /// "Chương trình mới từ mẫu <tên>" (TD.1): mỗi mẫu một dòng mang đích ``PaletteTarget/planTemplate(id:)``, không
    /// có trong danh sách lệnh cố định.
    case newPlanFromTemplate
    /// Bấm một ô của Bảng bấm nhanh (TD.7): mỗi ô một dòng mang đích ``PaletteTarget/quickItem(id:)``, không có trong
    /// danh sách lệnh cố định.
    case runQuickItem
    /// "Sửa ô ⌃n: <tên>": mở bảng Sửa ô của một ô trang đang mở (2027-01-02, dùng được khi không tiện chuột phải).
    /// Mỗi ô một dòng mang đích ``PaletteTarget/editQuickItem(id:)``.
    case editQuickItem
    /// "Chạy Thao tác nhanh: <tên>" (TD.4 PR 2b): mỗi Thao tác nhanh một dòng mang đích ``PaletteTarget/macro(id:)``.
    case runMacro
    /// Nút LIVE (T1.25, `⌘B`): gắn lại hoặc gỡ màn LED của Đầu ra chính. Hai dòng riêng để gõ được đúng việc.
    case attachMainOutput
    case detachMainOutput
    /// "Thêm camera…" (TV.1 PR 2): chọn một camera đang cắm làm Nguồn vào, tạm trước khi có giao diện TV.1 PR 3.
    case addCamera
    /// Ghi hình (TG.1 PR 2): bắt đầu ghi ngay; dừng thì hỏi lại trước khi đóng tệp.
    case startRecording
    case stopRecording
    /// Bật hoặc tắt Chia sẻ hình qua Syphon (TX.1 PR 3).
    case toggleSharedOutputs
    /// Thêm 6 Nền chuyển động dựng sẵn vào thư viện (N7.2), bỏ qua nền đã có.
    case addBuiltInGeneratedBackgrounds
    /// Lối thoát khi lỡ kéo góc làm không thấy gì trên màn (N8.2): tắt kéo góc của mọi màn, giữ số đã chỉnh.
    case disableAllOutputWarps
    /// Ảnh thử trên LED (N6 PR 2), tạm qua ⌘K trước khi có chỗ bấm theo mẫu M-N: lưới, dải màu, viền khung, toàn trắng.
    case testPatternGrid
    case testPatternColorBars
    case testPatternBorder
    case testPatternWhite
    /// Tắt ảnh thử ở mọi đầu ra, trở lại đúng cảnh đang chiếu.
    case clearTestPatterns
    /// "Cảnh đèn: <tên>" (TL.8 PR 3): mỗi Cảnh đèn một dòng mang đích ``PaletteTarget/lightScene(id:)``, chỉ khi mảng
    /// Đèn bật.
    case runLightScene
    /// "Nhả mọi Cảnh đèn chồng" (TL.8 PR 3), chỉ khi mảng Đèn bật.
    case releaseLightOverlays
    /// Mốc trên clip (N3b.2): thêm mốc ở vị trí đang chạy của dải tua, mở bảng Mốc của clip đang tua.
    case addMediaCue
    case editMediaCues
    /// Đếm ngược trên LED (TB.5 PR 2): đưa khối của Đồng hồ 1 đến 4 lên LED, gỡ khối đang lên.
    case ledCountdownSlot1
    case ledCountdownSlot2
    case ledCountdownSlot3
    case ledCountdownSlot4
    case clearLedCountdown
    /// Bật hoặc tắt song ngữ của bài hát đang chiếu (`⌃⌘B`, Phuoc 2026-12-20).
    case toggleSongTranslation
    /// Dải Zoom dưới LED (TB.6 PR 2, `⌃⌘U`): đưa lên, gỡ xuống.
    case showZoomRibbon
    case clearZoomRibbon
    /// Gỡ hết tiêu điểm của cả phòng Zoom (TZ.20, Phuoc 2026-12-28).
    case clearRoomSpotlight
    /// Mở cửa sổ Sửa mẫu với mẫu của bài đang soạn, không thì mẫu mặc định (Phuoc 2026-12-20).
    case editTheme
    /// Bật hoặc tắt gửi tiếng chương trình tới máy con (TM.15).
    case toggleProgramAudio
    /// "Chuyển sang máy dự phòng…" (TM.11 mục 5.5): soát, hỏi rồi mới chuyển.
    case handOverToStandby
    /// Hiệu ứng chữ ghi đè cả buổi (TE.1, ô "Hiệu ứng" dưới khung LED): Theo mẫu, Tắt, một kiểu.
    case textMotionTheme
    case textMotionOff
    case textMotionRise
    case textMotionFocus
    case textMotionSweep
    /// Bật tắt "Phông camera: Mờ" trên hình gửi Zoom (TV.6, nút ở ô Zoom).
    case toggleBroadcastBlurCamera
    /// Bật tắt "Gửi cả nguồn vào lên Zoom" (TZ.19, nút "Nguồn vào LED" ở ô Zoom).
    case toggleBroadcastSendInputs
    /// Bật tắt "Làm mờ, tối nền khi bật Zoom" (Phuoc 2026-12-31, nút Mờ nền ở ô Zoom).
    case toggleZoomBackdrop
    /// "Chỉnh hình nguồn vào…" (N3a, G7): mở hộp Chỉnh hình của nguồn đang lên (ghim làm Nền), không thì camera chính,
    /// không thì nguồn đầu tiên.
    case adjustInputSource
    /// "Gỡ nền riêng của trang đang chiếu" (Phuoc 2026-12-29): trang đang chiếu về nền mẫu, đổi màn ngay.
    case detachLiveSlideBackground

    /// Bốn lệnh hay dùng khi chưa có số đếm: xoá màn là việc gấp nhất giữa buổi nhóm.
    public static let defaultFrequent: [PaletteCommandID] = [.clearAll, .clearText, .clearBackground, .toggleRehearsal]
}

/// Đích của một dòng: Bảng lệnh làm gì khi bạn bấm `Enter` hoặc `⌘Enter`.
public enum PaletteTarget: Sendable, Hashable, Codable {
    /// Địa chỉ Kinh Thánh đầy đủ. `translation` là mã bản dịch; `nil` khi chưa có bản dịch nào.
    case scripture(translation: String?, reference: String)
    /// Mới có tên sách: chọn thì điền `text` vào ô và chờ gõ tiếp.
    case bookCompletion(text: String)
    case presentation(id: UUID)
    case media(MediaID)
    case planItem(id: UUID)
    case command(PaletteCommandID)
    /// Áp một Cảnh đầu ra cho đầu ra chính.
    case look(id: UUID)
    /// Tạo chương trình mới từ một chương trình mẫu (TD.1).
    case planTemplate(id: UUID)
    /// Bấm một ô của Bảng bấm nhanh (TD.7), theo mã ô.
    case quickItem(id: UUID)
    /// Mở bảng Sửa ô của một ô Bảng bấm nhanh, theo mã ô.
    case editQuickItem(id: UUID)
    /// Chạy một Thao tác nhanh (TD.4 PR 2b).
    case macro(id: UUID)
    /// Bấm một Cảnh đèn như ở ô Đèn (TL.8 PR 3).
    case lightScene(id: UUID)

    /// Có hành động phụ (`⌘Enter`) không.
    public var hasSecondaryAction: Bool {
        switch self {
        case .scripture(let translation, _): return translation != nil
        case .presentation, .media, .planItem: return true
        case .bookCompletion, .command, .look, .planTemplate, .quickItem, .editQuickItem, .macro, .lightScene:
            return false
        }
    }

    /// Đích này được ghi vào danh sách dùng gần đây không (lệnh được đếm riêng, gợi ý tên sách thì không ghi).
    public var isRecordable: Bool {
        switch self {
        case .scripture(let translation, _): return translation != nil
        case .presentation, .media, .planItem: return true
        case .bookCompletion, .command, .look, .planTemplate, .quickItem, .editQuickItem, .macro, .lightScene:
            return false
        }
    }

    /// Khoá ổn định để so trùng và làm `id` của dòng.
    public var key: String {
        switch self {
        case .scripture(let translation, let reference): return "scripture:\(translation ?? "-"):\(reference)"
        case .bookCompletion(let text): return "book:\(text)"
        case .presentation(let id): return "presentation:\(id.uuidString)"
        case .media(let id): return "media:\(id.rawValue)"
        case .planItem(let id): return "plan:\(id.uuidString)"
        case .command(let id): return "command:\(id.rawValue)"
        case .look(let id): return "look:\(id.uuidString)"
        case .planTemplate(let id): return "plan-template:\(id.uuidString)"
        case .quickItem(let id): return "quick:\(id.uuidString)"
        case .editQuickItem(let id): return "quick-edit:\(id.uuidString)"
        case .macro(let id): return "macro:\(id.uuidString)"
        case .lightScene(let id): return "light:\(id.uuidString)"
        }
    }
}

/// Một lệnh đưa vào xếp hạng. Tên đã dịch sẵn ở ứng dụng; bộ xếp hạng tự gộp dấu để tìm không dấu.
public struct PaletteCommand: Sendable, Hashable {
    public var id: PaletteCommandID
    public var title: String
    /// Tên khác để tìm (ví dụ "xoa man", "clear"), không hiện ra.
    public var keywords: [String]
    /// Phím tắt hiện ở bên phải, ví dụ "F2".
    public var shortcut: String?
    /// Cảnh đầu ra lệnh ``PaletteCommandID/setLook`` áp.
    public var lookID: UUID?
    /// Chương trình mẫu lệnh ``PaletteCommandID/newPlanFromTemplate`` dùng.
    public var templateID: UUID?
    /// Ô Bảng bấm nhanh lệnh ``PaletteCommandID/runQuickItem`` bấm.
    public var quickItemID: UUID?
    /// Thao tác nhanh lệnh ``PaletteCommandID/runMacro`` chạy.
    public var macroID: UUID?
    /// Cảnh đèn lệnh ``PaletteCommandID/runLightScene`` bấm.
    public var lightSceneID: UUID?

    public init(
        id: PaletteCommandID, title: String, keywords: [String] = [], shortcut: String? = nil, lookID: UUID? = nil,
        templateID: UUID? = nil, quickItemID: UUID? = nil, macroID: UUID? = nil, lightSceneID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.keywords = keywords
        self.shortcut = shortcut
        self.lookID = lookID
        self.templateID = templateID
        self.quickItemID = quickItemID
        self.macroID = macroID
        self.lightSceneID = lightSceneID
    }

    /// Đích của dòng lệnh này.
    public var target: PaletteTarget {
        if let lookID {
            return .look(id: lookID)
        }
        if let templateID {
            return .planTemplate(id: templateID)
        }
        if let quickItemID {
            return id == .editQuickItem ? .editQuickItem(id: quickItemID) : .quickItem(id: quickItemID)
        }
        if let macroID {
            return .macro(id: macroID)
        }
        if let lightSceneID {
            return .lightScene(id: lightSceneID)
        }
        return .command(id)
    }

    /// Lệnh cố định (không phải một dòng cho mỗi cảnh hay mỗi mẫu).
    public var isFixed: Bool {
        lookID == nil && templateID == nil && quickItemID == nil && macroID == nil && lightSceneID == nil
    }
}

/// Mục có sẵn không qua chỉ mục: mục chương trình buổi nhóm, mục dùng gần đây (lưu trong cài đặt).
public struct PaletteItem: Sendable, Hashable, Codable {
    public var target: PaletteTarget
    public var title: String
    public var subtitle: String?

    public init(target: PaletteTarget, title: String, subtitle: String? = nil) {
        self.target = target
        self.title = title
        self.subtitle = subtitle
    }
}

/// Ngữ cảnh Kinh Thánh cho dòng địa chỉ đầy đủ: bản dịch đang chọn và chữ của câu đầu.
public struct PaletteScriptureContext: Sendable, Hashable {
    public var translationCode: String
    /// "TT1925".
    public var abbreviation: String
    /// Chữ của đoạn (câu đầu trở đi); bộ xếp hạng cắt còn ``PaletteRanker/previewLength`` ký tự.
    public var previewText: String?

    public init(translationCode: String, abbreviation: String, previewText: String?) {
        self.translationCode = translationCode
        self.abbreviation = abbreviation
        self.previewText = previewText
    }
}

/// Một dòng kết quả.
public struct PaletteRow: Sendable, Hashable, Identifiable {
    public var group: PaletteGroup
    public var target: PaletteTarget
    public var title: String
    /// Chữ phụ cạnh tên, nhạt hơn: "(TT1925)".
    public var detail: String?
    /// Dòng dưới: 80 ký tự đầu của câu, tác giả, phụ đề mục.
    public var subtitle: String?
    /// Phím tắt của lệnh.
    public var shortcut: String?

    public var id: String { group.rawValue + "|" + target.key }

    public init(
        group: PaletteGroup, target: PaletteTarget, title: String, detail: String? = nil, subtitle: String? = nil,
        shortcut: String? = nil
    ) {
        self.group = group
        self.target = target
        self.title = title
        self.detail = detail
        self.subtitle = subtitle
        self.shortcut = shortcut
    }
}

/// Một nhóm kết quả.
public struct PaletteSection: Sendable, Hashable, Identifiable {
    public var group: PaletteGroup
    public var rows: [PaletteRow]

    public var id: PaletteGroup { group }

    public init(group: PaletteGroup, rows: [PaletteRow]) {
        self.group = group
        self.rows = rows
    }
}

/// Danh sách dùng gần đây và số lần dùng lệnh (lưu trong cài đặt ứng dụng).
public enum PaletteHistory {
    /// Số mục gần đây giữ lại.
    public static let recentLimit = 5

    /// Đưa `item` lên đầu, bỏ bản trùng đích, giữ tối đa ``recentLimit``. Đích không ghi được thì giữ nguyên.
    public static func recording(_ item: PaletteItem, in recents: [PaletteItem]) -> [PaletteItem] {
        guard item.target.isRecordable else { return recents }
        var result = [item]
        for existing in recents where existing.target != item.target {
            result.append(existing)
        }
        return Array(result.prefix(recentLimit))
    }

    /// Tăng số lần dùng của một lệnh.
    public static func counting(_ id: PaletteCommandID, in usage: [String: Int]) -> [String: Int] {
        var usage = usage
        usage[id.rawValue, default: 0] += 1
        return usage
    }

    /// `count` lệnh hay dùng nhất: theo số lần dùng giảm dần, bằng nhau thì theo ``PaletteCommandID/defaultFrequent``
    /// rồi theo thứ tự khai báo.
    public static func frequent(_ usage: [String: Int], count: Int = 4) -> [PaletteCommandID] {
        let all = PaletteCommandID.allCases
        func baseOrder(_ id: PaletteCommandID) -> Int {
            if let index = PaletteCommandID.defaultFrequent.firstIndex(of: id) { return index }
            return PaletteCommandID.defaultFrequent.count + (all.firstIndex(of: id) ?? all.count)
        }
        let sorted = all.sorted { lhs, rhs in
            let left = usage[lhs.rawValue] ?? 0
            let right = usage[rhs.rawValue] ?? 0
            if left != right { return left > right }
            return baseOrder(lhs) < baseOrder(rhs)
        }
        return Array(sorted.prefix(max(0, count)))
    }
}
