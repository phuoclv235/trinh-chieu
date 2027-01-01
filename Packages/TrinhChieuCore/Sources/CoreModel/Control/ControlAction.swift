import Foundation

/// Một việc gán được vào phím, nút cứng hay remote web (giai đoạn 5, `plans/giai-doan-5/remote-web-va-phim-gan.md`
/// mục 3.1). Tên `type` trong JSON là hợp đồng như `ShowCommand`: không đổi tên, chỉ thêm.
public enum ControlAction: Sendable, Hashable, Codable {
    /// Trang kế.
    case next
    /// Trang trước.
    case previous
    /// Trang đầu của nguồn đang xem.
    case firstSlide
    /// Tới trang thứ `index` (0 là trang đầu) của nguồn đang lên.
    case goToSlide(index: Int)
    /// Tới một mục của chương trình buổi nhóm.
    case goToPlanItem(id: UUID)
    /// Tới lần kế tiếp của một loại đoạn trong bài đang xem, theo thứ tự hát (Phuoc 2026-12-23): `C` Điệp khúc, `B`
    /// Cầu nối, `E` Kết, `P` Tiền điệp khúc, `I` Dạo đầu, `V` câu kế tiếp. Xem ``SlideSequence/groupJumpTarget(_:from:)``.
    case goToGroup(GroupLabelKind)
    /// Xoá tất cả (`F1`).
    case clearAll
    /// Xoá một lớp, mờ dần theo Cài đặt (`F2` nền, `F3` trang chiếu, `F5` Clip, `F6` lớp phủ).
    case clearLayer(LayerKind)
    /// Xoá lớp cắt ngay, không mờ (`⇧F3` đến `⇧F6`).
    case cutLayer(LayerKind)
    /// Nền trở về theo trang, bỏ ghim (`⇧F2`).
    case unpinBackground
    /// Xoá lớp Âm thanh, mờ dần (`F7`).
    case clearAudio
    /// Cắt nhạc ngay (`⇧F7`).
    case cutAudio
    /// Tạm dừng hoặc phát tiếp lớp Âm thanh (`⌥Space`).
    case toggleAudioPause
    /// Bật, tắt lớp Zoom (`F4`).
    case toggleZoomSource
    /// Tạm dừng hoặc phát tiếp video của một lớp.
    case toggleLayerMediaPause(LayerKind)
    /// Tua lớp ở dải tua lùi (âm) hay tới (dương) bấy nhiêu giây (`J`, `L`).
    case nudgeTransport(seconds: Double)
    /// Tạm dừng hoặc phát tiếp lớp ở dải tua (`K`).
    case toggleTransportPause
    /// Ô thứ mấy của trang Bảng bấm nhanh đang mở, 0 là ô đầu (`⌃1` đến `⌃9`; Phuoc 2027-01-01 "Ở trang nào thì bấm
    /// phím tắt ứng với trang đó"). Số từ 9 trở lên là vị trí tuyệt đối trên bảng 4 trang (tệp gán phím cũ).
    case quickSlot(Int)
    /// Cảnh thứ mấy của dải nút Cảnh, 0 là cảnh đầu (`⌃⌥1` đến `⌃⌥9`).
    case look(Int)
    /// Chạy một Thao tác nhanh.
    case runMacro(UUID)
    /// Bấm một ô ghim của Bảng bấm nhanh theo mã ô.
    case runQuickItem(UUID)
    /// Đóng băng hoặc thôi đóng băng đầu ra.
    case toggleFreeze
    /// Khoá hoặc mở Khoá chế độ Trực tiếp.
    case toggleLock
    /// Bật, tắt Tập dượt.
    case toggleRehearsal
    /// Chạy hoặc dừng đồng hồ ở khe thứ mấy, 0 là khe đầu.
    case toggleTimer(slot: Int)
    /// Tạm dừng hoặc chạy tiếp Tự chạy.
    case toggleAutoAdvancePause
    /// Hiện thông báo lên màn hình nhắc; `nil` là tắt thông báo.
    case setStageMessage(String?)
    /// Hiện, ẩn Bảng Sân khấu Zoom (`⌥S`).
    case toggleStageBoard
    /// Bố cục Sân khấu thứ mấy khi Bảng Sân khấu đang mở (`1` đến `4`): Lưới, Tiêu điểm, Cạnh nhau, Chia sẻ.
    case stageLayout(Int)
    /// Khoá, mở khoá Sân khấu (`⌥L` khi Bảng Sân khấu đang mở).
    case stageLock
    /// Bố cục sân khấu đã lưu thứ mấy (`⌥1` đến `⌥9` khi Bảng Sân khấu đang mở).
    case stagePreset(Int)
    /// Lướt trang Sân khấu, -1 lùi, 1 tới (`⌥←`, `⌥→` khi Bảng Sân khấu đang mở).
    case stagePage(Int)
    /// Lệnh chỉ có ở Bảng lệnh, theo mã lệnh (mở Cài đặt, Kiểm tra...).
    case palette(String)
    /// Bắt đầu hoặc dừng ghi hình (TG.1). Mặc định không gán phím; dừng luôn hỏi lại một lần.
    case toggleRecording
    /// Theo lại nhịp trang sau khi bấm tay (TA.6). Mặc định không gán phím.
    case resumePageTiming
    /// Cảnh đèn thứ mấy theo thứ tự ở ô Đèn, 0 là cảnh đầu (TL.8). Bấm như nút cảnh ở ô Đèn; mặc định không gán phím,
    /// không cho remote, không chạy khi đang gõ, không chạy khi Tập dượt.
    case lightScene(Int)
    /// Đưa khối đếm ngược của khe Đồng hồ đang chọn lên LED, hoặc gỡ khối đang lên (TB.5, `⌃⌘D`).
    case toggleLedCountdown
    /// Đưa Dải Zoom lên dưới màn LED, hoặc gỡ dải đang lên (TB.6, `⌃⌘U`).
    case toggleZoomRibbon
    /// Đưa các khung của màn điều khiển về đúng thứ đang chiếu (Phuoc 2026-12-20, `⌃⌘L`): lưới trang, mục chương
    /// trình, khung Media đúng ngăn và thẻ nền, video đang lên. Chỉ đổi cách xem, không đổi gì trên màn; không cho
    /// remote.
    case revealLive
    /// Bật hoặc tắt gửi tiếng chương trình tới máy con (TM.15, `⌃⌘G`).
    case toggleProgramAudio
    /// Thêm mốc ở vị trí đang chạy của clip trên dải tua và mở bảng Mốc của clip (N3b, phím `M`; G7). Không có clip
    /// video nào để tua thì phím đi tiếp. Không cho remote; không chạy khi đang gõ (phím trần sinh chữ).
    case addMediaCue
    /// Bật, tắt làm mờ, tối nền khi bật Zoom (Phuoc 2026-12-31 "Đưa nút on/off mờ nền khi bật Zoom ra ngoài bảng điều
    /// khiển", nút Mờ nền ở ô Zoom). Mặc định không gán phím; không cho remote.
    case toggleZoomBackdrop
    /// Mở trang thứ mấy của Bảng bấm nhanh, 0 là trang 1 (`⌃⇧1` đến `⌃⇧4`).
    case quickPage(Int)

    /// Thông báo màn hình nhắc dài nhất remote được gửi.
    public static let maximumMessageLength = 200

    /// Phím xoá lớp: chạy ở mọi cửa sổ của Hệ thống, kể cả khi đang gõ (giữ đúng `LiveKey.clearsLayer`).
    public var clearsLayer: Bool {
        switch self {
        case .clearAll, .clearLayer, .cutLayer, .clearAudio, .cutAudio:
            return true
        default:
            return false
        }
    }

    /// Được chạy khi con trỏ gõ đang ở ô chữ, nếu tổ hợp phím không sinh ký tự: xoá lớp và đổi Cảnh.
    public var isSafeWhileTyping: Bool {
        if case .look = self { return true }
        return clearsLayer
    }

    /// Danh sách cho phép của remote web (mục 2.4). Hành động mới mặc định không cho remote.
    public var isRemoteSafe: Bool {
        switch self {
        case .next, .previous, .firstSlide, .goToSlide, .goToPlanItem, .goToGroup, .clearAll, .quickSlot, .runMacro,
            .quickPage, .runQuickItem,
            .look, .toggleAudioPause, .toggleLayerMediaPause, .toggleTimer, .toggleAutoAdvancePause, .toggleFreeze,
            .toggleRecording, .resumePageTiming, .toggleLedCountdown, .toggleZoomRibbon,
            .toggleProgramAudio:
            // Ghi hình: chỉ thiết bị quyền đầy đủ (không thuộc ``isAdvance``).
            return true
        case .clearLayer(let layer):
            return Self.clearableLayers.contains(layer)
        case .setStageMessage(let text):
            return (text?.count ?? 0) <= Self.maximumMessageLength
        default:
            return false
        }
    }

    /// Lớp xoá được bằng phím hay remote.
    public static let clearableLayers: Set<LayerKind> = [.background, .slide, .zoom, .clip, .overlay]

    /// Chỉ sang trang: quyền "Chỉ sang trang" của remote chỉ được các hành động này.
    public var isAdvance: Bool {
        self == .next || self == .previous
    }

    // MARK: - Mã hoá

    private enum CodingKeys: String, CodingKey {
        case type
        case index
        case id
        case layer
        case seconds
        case slot
        case text
        case command
        case group
    }

    private enum Kind: String, Codable {
        case next
        case previous
        case firstSlide
        case goToSlide
        case goToPlanItem
        case clearAll
        case clearLayer
        case cutLayer
        case unpinBackground
        case clearAudio
        case cutAudio
        case toggleAudioPause
        case toggleZoomSource
        case toggleLayerMediaPause
        case nudgeTransport
        case toggleTransportPause
        case quickSlot
        case look
        case runMacro
        case runQuickItem
        case toggleFreeze
        case toggleLock
        case toggleRehearsal
        case toggleTimer
        case toggleAutoAdvancePause
        case setStageMessage
        case toggleStageBoard
        case stageLayout
        case stageLock
        case stagePreset
        case stagePage
        case palette
        case toggleRecording
        case resumePageTiming
        case lightScene
        case toggleLedCountdown
        case toggleZoomRibbon
        case revealLive
        case toggleProgramAudio
        case addMediaCue
        case goToGroup
        case toggleZoomBackdrop
        case quickPage
    }

    private var kind: Kind {
        switch self {
        case .next: return .next
        case .previous: return .previous
        case .firstSlide: return .firstSlide
        case .goToSlide: return .goToSlide
        case .goToPlanItem: return .goToPlanItem
        case .clearAll: return .clearAll
        case .clearLayer: return .clearLayer
        case .cutLayer: return .cutLayer
        case .unpinBackground: return .unpinBackground
        case .clearAudio: return .clearAudio
        case .cutAudio: return .cutAudio
        case .toggleAudioPause: return .toggleAudioPause
        case .toggleZoomSource: return .toggleZoomSource
        case .toggleLayerMediaPause: return .toggleLayerMediaPause
        case .nudgeTransport: return .nudgeTransport
        case .toggleTransportPause: return .toggleTransportPause
        case .quickSlot: return .quickSlot
        case .look: return .look
        case .runMacro: return .runMacro
        case .runQuickItem: return .runQuickItem
        case .toggleFreeze: return .toggleFreeze
        case .toggleLock: return .toggleLock
        case .toggleRehearsal: return .toggleRehearsal
        case .toggleTimer: return .toggleTimer
        case .toggleAutoAdvancePause: return .toggleAutoAdvancePause
        case .setStageMessage: return .setStageMessage
        case .toggleStageBoard: return .toggleStageBoard
        case .stageLayout: return .stageLayout
        case .stageLock: return .stageLock
        case .stagePreset: return .stagePreset
        case .stagePage: return .stagePage
        case .palette: return .palette
        case .toggleRecording: return .toggleRecording
        case .resumePageTiming: return .resumePageTiming
        case .lightScene: return .lightScene
        case .toggleLedCountdown: return .toggleLedCountdown
        case .toggleZoomRibbon: return .toggleZoomRibbon
        case .revealLive: return .revealLive
        case .toggleProgramAudio: return .toggleProgramAudio
        case .addMediaCue: return .addMediaCue
        case .goToGroup: return .goToGroup
        case .toggleZoomBackdrop: return .toggleZoomBackdrop
        case .quickPage: return .quickPage
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .next: self = .next
        case .previous: self = .previous
        case .firstSlide: self = .firstSlide
        case .goToSlide: self = .goToSlide(index: try container.decode(Int.self, forKey: .index))
        case .goToPlanItem: self = .goToPlanItem(id: try container.decode(UUID.self, forKey: .id))
        case .clearAll: self = .clearAll
        case .clearLayer: self = .clearLayer(try container.decode(LayerKind.self, forKey: .layer))
        case .cutLayer: self = .cutLayer(try container.decode(LayerKind.self, forKey: .layer))
        case .unpinBackground: self = .unpinBackground
        case .clearAudio: self = .clearAudio
        case .cutAudio: self = .cutAudio
        case .toggleAudioPause: self = .toggleAudioPause
        case .toggleZoomSource: self = .toggleZoomSource
        case .toggleLayerMediaPause:
            self = .toggleLayerMediaPause(try container.decode(LayerKind.self, forKey: .layer))
        case .nudgeTransport:
            let seconds = try container.decode(Double.self, forKey: .seconds)
            guard seconds.isFinite else {
                throw DecodingError.dataCorruptedError(
                    forKey: .seconds, in: container, debugDescription: "Số giây tua không hợp lệ")
            }
            self = .nudgeTransport(seconds: seconds)
        case .toggleTransportPause: self = .toggleTransportPause
        case .quickSlot: self = .quickSlot(try container.decode(Int.self, forKey: .index))
        case .look: self = .look(try container.decode(Int.self, forKey: .index))
        case .runMacro: self = .runMacro(try container.decode(UUID.self, forKey: .id))
        case .runQuickItem: self = .runQuickItem(try container.decode(UUID.self, forKey: .id))
        case .toggleFreeze: self = .toggleFreeze
        case .toggleLock: self = .toggleLock
        case .toggleRehearsal: self = .toggleRehearsal
        case .toggleTimer: self = .toggleTimer(slot: try container.decode(Int.self, forKey: .slot))
        case .toggleAutoAdvancePause: self = .toggleAutoAdvancePause
        case .setStageMessage: self = .setStageMessage(try container.decodeIfPresent(String.self, forKey: .text))
        case .toggleStageBoard: self = .toggleStageBoard
        case .stageLayout: self = .stageLayout(try container.decode(Int.self, forKey: .index))
        case .stageLock: self = .stageLock
        case .stagePreset: self = .stagePreset(try container.decode(Int.self, forKey: .index))
        case .stagePage: self = .stagePage(try container.decode(Int.self, forKey: .index))
        case .palette: self = .palette(try container.decode(String.self, forKey: .command))
        case .toggleRecording: self = .toggleRecording
        case .resumePageTiming: self = .resumePageTiming
        case .lightScene: self = .lightScene(try container.decode(Int.self, forKey: .index))
        case .toggleLedCountdown: self = .toggleLedCountdown
        case .toggleZoomRibbon: self = .toggleZoomRibbon
        case .revealLive: self = .revealLive
        case .toggleProgramAudio: self = .toggleProgramAudio
        case .addMediaCue: self = .addMediaCue
        case .goToGroup: self = .goToGroup(try container.decode(GroupLabelKind.self, forKey: .group))
        case .toggleZoomBackdrop: self = .toggleZoomBackdrop
        case .quickPage: self = .quickPage(try container.decode(Int.self, forKey: .index))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .type)
        switch self {
        case .goToSlide(let index), .quickSlot(let index), .look(let index), .stageLayout(let index),
            .stagePreset(let index), .stagePage(let index), .lightScene(let index), .quickPage(let index):
            try container.encode(index, forKey: .index)
        case .goToPlanItem(let id), .runMacro(let id), .runQuickItem(let id):
            try container.encode(id, forKey: .id)
        case .clearLayer(let layer), .cutLayer(let layer), .toggleLayerMediaPause(let layer):
            try container.encode(layer, forKey: .layer)
        case .nudgeTransport(let seconds):
            try container.encode(seconds, forKey: .seconds)
        case .toggleTimer(let slot):
            try container.encode(slot, forKey: .slot)
        case .setStageMessage(let text):
            try container.encodeIfPresent(text, forKey: .text)
        case .palette(let command):
            try container.encode(command, forKey: .command)
        case .goToGroup(let kind):
            try container.encode(kind, forKey: .group)
        default:
            break
        }
    }
}
