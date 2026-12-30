import Foundation

// Tệp nguy hiểm: tên case là hợp đồng cho remote và nhật ký. Đổi tên một case là thay đổi phá vỡ.

/// Nguồn nội dung có thể lên màn.
public enum LiveSource: Sendable, Hashable, Codable {
    case planItem(planID: UUID, itemID: UUID)
    /// `arrangementID` `nil` (hoặc ``Arrangement/originalOrderID``) là trang gốc, mỗi đoạn một lần; có mã là chiếu
    /// theo thứ tự hát đó (Phuoc 2026-12-30).
    case presentation(id: UUID, arrangementID: UUID?)
    /// `reference` là chuỗi địa chỉ đã chuẩn hoá bởi `Scripture`.
    case scripture(translation: String, reference: String)
    case media(MediaID)

    private enum CodingKeys: String, CodingKey {
        case type
        case planID
        case itemID
        case id
        case arrangementID
        case translation
        case reference
        case mediaID
    }

    private enum Kind: String, Codable {
        case planItem
        case presentation
        case scripture
        case media
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .planItem:
            let planID = try container.decode(UUID.self, forKey: .planID)
            self = .planItem(planID: planID, itemID: try container.decode(UUID.self, forKey: .itemID))
        case .presentation:
            let id = try container.decode(UUID.self, forKey: .id)
            let arrangementID = try container.decodeIfPresent(UUID.self, forKey: .arrangementID)
            self = .presentation(id: id, arrangementID: arrangementID)
        case .scripture:
            let translation = try container.decode(String.self, forKey: .translation)
            let reference = try container.decode(String.self, forKey: .reference)
            self = .scripture(translation: translation, reference: reference)
        case .media:
            self = .media(try container.decode(MediaID.self, forKey: .mediaID))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .planItem(let planID, let itemID):
            try container.encode(Kind.planItem, forKey: .type)
            try container.encode(planID, forKey: .planID)
            try container.encode(itemID, forKey: .itemID)
        case .presentation(let id, let arrangementID):
            try container.encode(Kind.presentation, forKey: .type)
            try container.encode(id, forKey: .id)
            try container.encodeIfPresent(arrangementID, forKey: .arrangementID)
        case .scripture(let translation, let reference):
            try container.encode(Kind.scripture, forKey: .type)
            try container.encode(translation, forKey: .translation)
            try container.encode(reference, forKey: .reference)
        case .media(let mediaID):
            try container.encode(Kind.media, forKey: .type)
            try container.encode(mediaID, forKey: .mediaID)
        }
    }
}

/// Lệnh điều khiển trình chiếu. Mọi thao tác trực tiếp đi qua `ShowController.send(_:)`.
/// Mã hoá JSON với khoá phân biệt `"type"` bằng đúng tên case.
public enum ShowCommand: Sendable, Equatable, Codable {
    /// `nil` là không dùng chương trình.
    case loadPlan(planID: UUID?)
    /// Hiện lưới trang của nguồn, không lên màn.
    case selectItem(LiveSource)
    /// `slideIndex` là chỉ số trong `SlideSequence` của nguồn. `runActions` (TD.4): `false` là chiếu "trần" (`⌥` bấm
    /// thẻ trang), hành động theo trang không chạy. JSON thiếu `runActions` là `true`.
    case goLive(LiveSource, slideIndex: Int, runActions: Bool = true)
    case next
    case previous
    /// Xoá một lớp (TD.3): lớp mờ dần trong `fade` giây; `nil` là theo ``ShowSettings/clearFadeDuration``, 0 là cắt
    /// ngay. JSON thiếu `fade` là `nil`.
    case clearLayer(LayerKind, fade: Double? = nil)
    case clearAll
    case setFreeze(Bool)
    case setRehearsal(Bool)
    /// Thư viện báo nội dung đổi; dựng lại cảnh nếu đang chiếu nội dung đó.
    case contentDidChange(ids: Set<UUID>)
    /// Áp Cảnh đầu ra cho một đầu ra. Màn hình nhắc chưa dùng Cảnh đầu ra (`.ignored(.notLiveable)`).
    case setLook(OutputTarget, lookID: UUID)
    /// Bật, tắt phiên dịch. Tắt thì xoá khung phụ đề.
    case setCaptionsRunning(Bool)
    /// Tạm dừng phiên dịch: không thu, không gửi tiếng; xoá khung phụ đề.
    case setCaptionsPaused(Bool)
    /// Phụ đề có lên nơi này không.
    case setCaptionsVisible(OutputTarget, Bool)
    /// Ngôn ngữ đích của nơi này ("vi", "en").
    case setCaptionLanguage(OutputTarget, String)
    /// Kiểu phụ đề của nơi này.
    case setCaptionStyle(OutputTarget, CaptionStyle)
    /// Dịch vụ phiên dịch đẩy khung mới. Bỏ qua khi phiên dịch tắt hoặc đang tạm dừng.
    case updateCaptions(CaptionFrameSnapshot)
    /// Xoá chữ phụ đề đang hiện, phiên dịch vẫn chạy.
    case clearCaptions
    /// Bật: ghim nguồn vào ở lớp Zoom (TZ.3, T1.25). Tắt: gỡ nguồn khỏi lớp Zoom.
    case setInputLive(InputSourceID, Bool)
    /// Tắt hoặc bật lại tiếng của media đang phát (video nền và video trong trang). Hình không đổi (T1.15).
    case setMediaMuted(Bool)
    /// Bật, tắt Khoá khi đang nhóm (TD.2): chặn sửa chương trình đang chạy và đổi chương trình; lệnh chiếu vẫn chạy.
    case setLocked(Bool)
    /// Phát một tệp ở lớp Âm thanh (T1.18), thay bản đang phát bằng mờ chéo. Hình trên màn không đổi.
    case playAudio(MediaID, loop: Bool)
    case setAudioPaused(Bool)
    /// Dừng lớp Âm thanh và xoá hàng chờ. `fade` tính bằng giây; 0 là cắt ngay.
    case stopAudio(fade: Double)
    /// Tua tới `to` giây từ đầu bản.
    case seekAudio(to: Double)
    /// Đặt lại cả hàng chờ (xếp thêm, bỏ bớt, đổi thứ tự đều gửi cả hàng).
    case setAudioQueue([MediaID])
    /// Bộ phát báo bản có `playbackID` đã hết: lõi lấy bản kế trong hàng chờ. `playbackID` cũ thì bỏ qua.
    case advanceAudio(playbackID: UUID)
    /// Ghim một media vào một lớp, độc lập với trang đang chiếu (T1.17, khung Media). `layer` chỉ nhận `.background`
    /// hoặc `.overlay` (lớp khác: `.ignored(.notLiveable)`). `nil`: bỏ ghim; nền trở về theo trang, lớp phủ trống.
    case setLayerMedia(LayerKind, MediaID?)
    /// Đặt Đồng hồ ở khe 1...4 (TD.5): kiểu và thời lượng, về trạng thái dừng ở đầu. Khe ngoài 1...4 hoặc tham số
    /// không dùng được: `.ignored(.notFound)`.
    case setTimer(Int, TimerSetup)
    /// Chạy Đồng hồ (chạy tiếp nếu đang dừng giữa chừng).
    case startTimer(Int)
    case pauseTimer(Int)
    /// Về đầu và dừng, giữ kiểu đã đặt.
    case resetTimer(Int)
    /// Chạy một Thao tác nhanh (TD.4): các bước chạy lần lượt, một lần xuất cảnh. Không tìm thấy:
    /// `.ignored(.notFound)`.
    case runMacro(UUID)
    /// Tạm dừng (`true`) hoặc chạy tiếp hẹn giờ tự sang trang đang chờ. Không có hẹn giờ: `.ignored(.nothingLive)`.
    case setAutoAdvancePaused(Bool)
    /// Huỷ hẹn giờ tự sang trang đang chờ; trang vẫn trên màn.
    case cancelAutoAdvance
    /// Bộ phát báo video có `playbackID` đã chạy tới cuối (`failed == false`) hoặc hỏng hẳn (`failed == true`), T1.19.
    /// `playbackID` không còn trên màn: `.ignored(.nothingLive)`. JSON thiếu `failed` là `false`.
    case mediaDidEnd(playbackID: UUID, failed: Bool = false)
    /// Đổi ý tại chỗ Khi phát hết cho clip đang ghim ở `layer` (`.background` hoặc `.overlay`), không sửa thư viện.
    /// `nil`: trở về thiết lập của media. Lớp không có video ghim: `.ignored(.nothingLive)`.
    case setLayerEndAction(LayerKind, EndAction?)
    /// Thông báo cho người đứng trên sân khấu: một dòng chữ nổi bật chỉ trên màn hình nhắc, không bao giờ lên LED hay
    /// phát sóng. `nil` hoặc chỉ khoảng trắng: xoá. Dài quá ``ShowState/maxStageMessage`` ký tự thì cắt.
    case setStageMessage(String?)
    /// Nhấp nháy lời nhắn đang hiện trên màn hình nhắc để người trên bục để ý: `true` chớp lại từ đầu
    /// ``StageLayout/messageFlashDuration`` giây, `false` dừng. Chưa có lời nhắn: `.ignored(.nothingLive)`.
    case flashStageMessage(Bool)
    /// Hình Zoom trên màn hình nhắc: tắt, khung nhỏ ở góc, toàn màn. Dùng chung lần chụp với nguồn Zoom (F5).
    case setStageInput(StageInputMode)
    /// Phát lại từ đầu media đang ghim ở `layer` (Nền, Clip, Lớp phủ): lần phát mới, cùng media. Lớp không có media
    /// ghim: `.ignored(.nothingLive)`. Bấm lại media đang ghim trong khung Media gửi lệnh này (2026-12-03).
    case restartLayerMedia(LayerKind)
    /// Tạm dừng (`true`) hoặc phát tiếp (`false`) video đang ghim ở `layer` (Nền, Clip, Lớp phủ), T1.22. Hình giữ khung
    /// đang hiện, tiếng của video im. Lần phát không đổi. Lớp không ghim video, hoặc clip đã hết:
    /// `.ignored(.nothingLive)`.
    case setLayerMediaPaused(LayerKind, Bool)
    /// Tua video đang ghim ở `layer` (Nền, Clip, Lớp phủ) tới `to` giây từ đầu clip (T1.24). Giữ trạng thái tạm dừng;
    /// clip đã hết (đứng ở khung cuối) thì thành tạm dừng ở điểm tua. Lần phát không đổi. Âm: 0. Không phải số hữu
    /// hạn: `.ignored(.notLiveable)`. Lõi không biết độ dài clip: giao diện và bộ phát kẹp phía trên.
    case seekLayerMedia(LayerKind, to: Double)
    /// Theo nhịp trang `trackID` (TA.6) cho bộ trình chiếu đang lên màn, theo lần phát bản nhạc của nhịp đang ở lớp Âm
    /// thanh; trang nhảy ngay tới mốc phủ vị trí hiện tại. `nil`: thôi theo, và không tự bật lại cho lần phát này. Nhịp
    /// không thuộc bộ đang lên màn hay bản nhạc của nhịp không ở lớp Âm thanh: `.ignored(.notFound)`.
    case setPageTiming(trackID: UUID?)
    /// Theo lại nhịp trang sau khi người trực bấm tay sang trang khác: về đúng trang theo vị trí bản nhạc. Nhịp không
    /// đang tạm dừng bởi người trực: `.ignored(.nothingLive)`.
    case resumePageTiming
    /// Đưa Đồng hồ ở khe `slot` lên LED làm khối đếm ngược (TB.5), kiểu `style` (`nil`: kiểu đã chọn cho khe, không có
    /// thì kiểu đầu tiên). Cùng lúc chỉ một khe: bật khe khác thì khe cũ xuống. `slot` là `nil`: gỡ khối khỏi LED, Đồng
    /// hồ vẫn chạy. Khe ngoài 1...4, khe chưa đặt, kiểu không có: `.ignored(.notFound)`; gỡ khi không có khối:
    /// `.ignored(.nothingLive)`.
    case setLedCountdown(slot: Int?, style: UUID?)
    /// Dải Zoom dưới màn LED (TB.6): `true` đưa lớp Zoom về kiểu Dải (lớp Zoom trống hay đang là nguồn khác thì ghim
    /// Sân khấu Zoom; chưa vào phòng bằng Cầu nối thì `.ignored(.notFound)`), giữ Cảnh Màn LED đang dùng. `false` gỡ
    /// dải khỏi lớp Zoom; không có dải thì `.ignored(.nothingLive)`.
    case setZoomRibbon(Bool)
    /// Đưa nguồn vào lên một lớp (T1.27): `.zoom` như ``setInputLive(_:_:)``, `.background` (nền theo trang nằm dưới,
    /// trả lại khi gỡ) hoặc `.overlay`. Một nguồn chỉ ở một lớp: lên lớp này thì rời lớp kia. `nil`: gỡ nguồn đang ở
    /// lớp đó (lớp không có nguồn: `.ignored(.nothingLive)`). Lớp khác: `.ignored(.notLiveable)`; nguồn không có
    /// trong danh sách: `.ignored(.notFound)`.
    case setLayerInput(LayerKind, InputSourceID?)

    private enum CodingKeys: String, CodingKey {
        case type
        case planID
        case source
        case slideIndex
        case layer
        case enabled
        case ids
        case target
        case lookID
        case language
        case style
        case frame
        case input
        case mediaID
        case loop
        case fade
        case position
        case queue
        case playbackID
        case media
        case slot
        case setup
        case runActions
        case macroID
        case failed
        case endAction
        case text
        case mode
        case trackID
    }

    private enum Kind: String, Codable {
        case loadPlan
        case selectItem
        case goLive
        case next
        case previous
        case clearLayer
        case clearAll
        case setFreeze
        case setRehearsal
        case contentDidChange
        case setLook
        case setCaptionsRunning
        case setCaptionsPaused
        case setCaptionsVisible
        case setCaptionLanguage
        case setCaptionStyle
        case updateCaptions
        case clearCaptions
        case setInputLive
        case setMediaMuted
        case setLocked
        case playAudio
        case setAudioPaused
        case stopAudio
        case seekAudio
        case setAudioQueue
        case advanceAudio
        case setLayerMedia
        case setTimer
        case startTimer
        case pauseTimer
        case resetTimer
        case runMacro
        case setAutoAdvancePaused
        case cancelAutoAdvance
        case mediaDidEnd
        case setLayerEndAction
        case setStageMessage
        case flashStageMessage
        case setStageInput
        case restartLayerMedia
        case setLayerMediaPaused
        case seekLayerMedia
        case setPageTiming
        case resumePageTiming
        case setLedCountdown
        case setZoomRibbon
        case setLayerInput
    }

    /// Bộ mã hoá dùng cho remote và nhật ký: JSON một dòng, khoá sắp xếp.
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .loadPlan:
            self = .loadPlan(planID: try container.decodeIfPresent(UUID.self, forKey: .planID))
        case .selectItem:
            self = .selectItem(try container.decode(LiveSource.self, forKey: .source))
        case .goLive:
            let source = try container.decode(LiveSource.self, forKey: .source)
            let slideIndex = try container.decode(Int.self, forKey: .slideIndex)
            let runActions = try container.decodeIfPresent(Bool.self, forKey: .runActions) ?? true
            self = .goLive(source, slideIndex: slideIndex, runActions: runActions)
        case .next:
            self = .next
        case .previous:
            self = .previous
        case .clearLayer:
            let layer = try container.decode(LayerKind.self, forKey: .layer)
            self = .clearLayer(layer, fade: try container.decodeIfPresent(Double.self, forKey: .fade))
        case .clearAll:
            self = .clearAll
        case .setFreeze:
            self = .setFreeze(try container.decode(Bool.self, forKey: .enabled))
        case .setRehearsal:
            self = .setRehearsal(try container.decode(Bool.self, forKey: .enabled))
        case .contentDidChange:
            self = .contentDidChange(ids: Set(try container.decode([UUID].self, forKey: .ids)))
        case .setLook:
            let target = try container.decode(OutputTarget.self, forKey: .target)
            self = .setLook(target, lookID: try container.decode(UUID.self, forKey: .lookID))
        case .setCaptionsRunning:
            self = .setCaptionsRunning(try container.decode(Bool.self, forKey: .enabled))
        case .setCaptionsPaused:
            self = .setCaptionsPaused(try container.decode(Bool.self, forKey: .enabled))
        case .setCaptionsVisible:
            let target = try container.decode(OutputTarget.self, forKey: .target)
            self = .setCaptionsVisible(target, try container.decode(Bool.self, forKey: .enabled))
        case .setCaptionLanguage:
            let target = try container.decode(OutputTarget.self, forKey: .target)
            self = .setCaptionLanguage(target, try container.decode(String.self, forKey: .language))
        case .setCaptionStyle:
            let target = try container.decode(OutputTarget.self, forKey: .target)
            self = .setCaptionStyle(target, try container.decode(CaptionStyle.self, forKey: .style))
        case .updateCaptions:
            self = .updateCaptions(try container.decode(CaptionFrameSnapshot.self, forKey: .frame))
        case .clearCaptions:
            self = .clearCaptions
        case .setInputLive:
            let input = try container.decode(InputSourceID.self, forKey: .input)
            self = .setInputLive(input, try container.decode(Bool.self, forKey: .enabled))
        case .setMediaMuted:
            self = .setMediaMuted(try container.decode(Bool.self, forKey: .enabled))
        case .setLocked:
            self = .setLocked(try container.decode(Bool.self, forKey: .enabled))
        case .playAudio:
            let mediaID = try container.decode(MediaID.self, forKey: .mediaID)
            self = .playAudio(mediaID, loop: try container.decodeIfPresent(Bool.self, forKey: .loop) ?? false)
        case .setAudioPaused:
            self = .setAudioPaused(try container.decode(Bool.self, forKey: .enabled))
        case .stopAudio:
            self = .stopAudio(fade: try container.decode(Double.self, forKey: .fade))
        case .seekAudio:
            self = .seekAudio(to: try container.decode(Double.self, forKey: .position))
        case .setAudioQueue:
            self = .setAudioQueue(try container.decode([MediaID].self, forKey: .queue))
        case .advanceAudio:
            self = .advanceAudio(playbackID: try container.decode(UUID.self, forKey: .playbackID))
        case .setLayerMedia:
            let layer = try container.decode(LayerKind.self, forKey: .layer)
            self = .setLayerMedia(layer, try container.decodeIfPresent(MediaID.self, forKey: .media))
        case .setTimer:
            let slot = try container.decode(Int.self, forKey: .slot)
            self = .setTimer(slot, try container.decode(TimerSetup.self, forKey: .setup))
        case .startTimer:
            self = .startTimer(try container.decode(Int.self, forKey: .slot))
        case .pauseTimer:
            self = .pauseTimer(try container.decode(Int.self, forKey: .slot))
        case .resetTimer:
            self = .resetTimer(try container.decode(Int.self, forKey: .slot))
        case .runMacro:
            self = .runMacro(try container.decode(UUID.self, forKey: .macroID))
        case .setAutoAdvancePaused:
            self = .setAutoAdvancePaused(try container.decode(Bool.self, forKey: .enabled))
        case .cancelAutoAdvance:
            self = .cancelAutoAdvance
        case .mediaDidEnd:
            let playbackID = try container.decode(UUID.self, forKey: .playbackID)
            let failed = try container.decodeIfPresent(Bool.self, forKey: .failed) ?? false
            self = .mediaDidEnd(playbackID: playbackID, failed: failed)
        case .setLayerEndAction:
            let layer = try container.decode(LayerKind.self, forKey: .layer)
            self = .setLayerEndAction(layer, try container.decodeIfPresent(EndAction.self, forKey: .endAction))
        case .setStageMessage:
            self = .setStageMessage(try container.decodeIfPresent(String.self, forKey: .text))
        case .flashStageMessage:
            self = .flashStageMessage(try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true)
        case .setStageInput:
            self = .setStageInput(try container.decode(StageInputMode.self, forKey: .mode))
        case .restartLayerMedia:
            self = .restartLayerMedia(try container.decode(LayerKind.self, forKey: .layer))
        case .setLayerMediaPaused:
            self = .setLayerMediaPaused(
                try container.decode(LayerKind.self, forKey: .layer), try container.decode(Bool.self, forKey: .enabled))
        case .seekLayerMedia:
            self = .seekLayerMedia(
                try container.decode(LayerKind.self, forKey: .layer),
                to: try container.decode(Double.self, forKey: .position))
        case .setPageTiming:
            self = .setPageTiming(trackID: try container.decodeIfPresent(UUID.self, forKey: .trackID))
        case .resumePageTiming:
            self = .resumePageTiming
        case .setLedCountdown:
            let slot = try container.decodeIfPresent(Int.self, forKey: .slot)
            self = .setLedCountdown(slot: slot, style: try container.decodeIfPresent(UUID.self, forKey: .style))
        case .setZoomRibbon:
            self = .setZoomRibbon(try container.decode(Bool.self, forKey: .enabled))
        case .setLayerInput:
            let layer = try container.decode(LayerKind.self, forKey: .layer)
            self = .setLayerInput(layer, try container.decodeIfPresent(InputSourceID.self, forKey: .input))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .loadPlan(let planID):
            try container.encode(Kind.loadPlan, forKey: .type)
            try container.encodeIfPresent(planID, forKey: .planID)
        case .selectItem(let source):
            try container.encode(Kind.selectItem, forKey: .type)
            try container.encode(source, forKey: .source)
        case .goLive(let source, let slideIndex, let runActions):
            try container.encode(Kind.goLive, forKey: .type)
            try container.encode(source, forKey: .source)
            try container.encode(slideIndex, forKey: .slideIndex)
            if !runActions {
                // Chỉ ghi khi khác mặc định: JSON của lệnh thường giữ y như trước TD.4.
                try container.encode(runActions, forKey: .runActions)
            }
        case .next:
            try container.encode(Kind.next, forKey: .type)
        case .previous:
            try container.encode(Kind.previous, forKey: .type)
        case .clearLayer(let layer, let fade):
            try container.encode(Kind.clearLayer, forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encodeIfPresent(fade, forKey: .fade)
        case .clearAll:
            try container.encode(Kind.clearAll, forKey: .type)
        case .setFreeze(let enabled):
            try container.encode(Kind.setFreeze, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .setRehearsal(let enabled):
            try container.encode(Kind.setRehearsal, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .contentDidChange(let ids):
            try container.encode(Kind.contentDidChange, forKey: .type)
            // Sắp xếp để chuỗi JSON ổn định giữa các lần chạy.
            try container.encode(ids.sorted { $0.uuidString < $1.uuidString }, forKey: .ids)
        case .setLook(let target, let lookID):
            try container.encode(Kind.setLook, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(lookID, forKey: .lookID)
        case .setCaptionsRunning(let enabled):
            try container.encode(Kind.setCaptionsRunning, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .setCaptionsPaused(let enabled):
            try container.encode(Kind.setCaptionsPaused, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .setCaptionsVisible(let target, let enabled):
            try container.encode(Kind.setCaptionsVisible, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(enabled, forKey: .enabled)
        case .setCaptionLanguage(let target, let language):
            try container.encode(Kind.setCaptionLanguage, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(language, forKey: .language)
        case .setCaptionStyle(let target, let style):
            try container.encode(Kind.setCaptionStyle, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(style, forKey: .style)
        case .updateCaptions(let frame):
            try container.encode(Kind.updateCaptions, forKey: .type)
            try container.encode(frame, forKey: .frame)
        case .clearCaptions:
            try container.encode(Kind.clearCaptions, forKey: .type)
        case .setInputLive(let input, let enabled):
            try container.encode(Kind.setInputLive, forKey: .type)
            try container.encode(input, forKey: .input)
            try container.encode(enabled, forKey: .enabled)
        case .setMediaMuted(let enabled):
            try container.encode(Kind.setMediaMuted, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .setLocked(let enabled):
            try container.encode(Kind.setLocked, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .playAudio(let mediaID, let loop):
            try container.encode(Kind.playAudio, forKey: .type)
            try container.encode(mediaID, forKey: .mediaID)
            try container.encode(loop, forKey: .loop)
        case .setAudioPaused(let enabled):
            try container.encode(Kind.setAudioPaused, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .stopAudio(let fade):
            try container.encode(Kind.stopAudio, forKey: .type)
            try container.encode(fade, forKey: .fade)
        case .seekAudio(let position):
            try container.encode(Kind.seekAudio, forKey: .type)
            try container.encode(position, forKey: .position)
        case .setAudioQueue(let queue):
            try container.encode(Kind.setAudioQueue, forKey: .type)
            try container.encode(queue, forKey: .queue)
        case .advanceAudio(let playbackID):
            try container.encode(Kind.advanceAudio, forKey: .type)
            try container.encode(playbackID, forKey: .playbackID)
        case .setLayerMedia(let layer, let media):
            try container.encode(Kind.setLayerMedia, forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encodeIfPresent(media, forKey: .media)
        case .setTimer(let slot, let setup):
            try container.encode(Kind.setTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
            try container.encode(setup, forKey: .setup)
        case .startTimer(let slot):
            try container.encode(Kind.startTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .pauseTimer(let slot):
            try container.encode(Kind.pauseTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .resetTimer(let slot):
            try container.encode(Kind.resetTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .runMacro(let id):
            try container.encode(Kind.runMacro, forKey: .type)
            try container.encode(id, forKey: .macroID)
        case .setAutoAdvancePaused(let enabled):
            try container.encode(Kind.setAutoAdvancePaused, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .cancelAutoAdvance:
            try container.encode(Kind.cancelAutoAdvance, forKey: .type)
        case .mediaDidEnd(let playbackID, let failed):
            try container.encode(Kind.mediaDidEnd, forKey: .type)
            try container.encode(playbackID, forKey: .playbackID)
            if failed {
                try container.encode(failed, forKey: .failed)
            }
        case .setLayerEndAction(let layer, let action):
            try container.encode(Kind.setLayerEndAction, forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encodeIfPresent(action, forKey: .endAction)
        case .setStageMessage(let text):
            try container.encode(Kind.setStageMessage, forKey: .type)
            try container.encodeIfPresent(text, forKey: .text)
        case .flashStageMessage(let enabled):
            try container.encode(Kind.flashStageMessage, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .setStageInput(let mode):
            try container.encode(Kind.setStageInput, forKey: .type)
            try container.encode(mode, forKey: .mode)
        case .restartLayerMedia(let layer):
            try container.encode(Kind.restartLayerMedia, forKey: .type)
            try container.encode(layer, forKey: .layer)
        case .setLayerMediaPaused(let layer, let enabled):
            try container.encode(Kind.setLayerMediaPaused, forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encode(enabled, forKey: .enabled)
        case .seekLayerMedia(let layer, let position):
            try container.encode(Kind.seekLayerMedia, forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encode(position, forKey: .position)
        case .setPageTiming(let trackID):
            try container.encode(Kind.setPageTiming, forKey: .type)
            try container.encodeIfPresent(trackID, forKey: .trackID)
        case .resumePageTiming:
            try container.encode(Kind.resumePageTiming, forKey: .type)
        case .setLedCountdown(let slot, let style):
            try container.encode(Kind.setLedCountdown, forKey: .type)
            try container.encodeIfPresent(slot, forKey: .slot)
            try container.encodeIfPresent(style, forKey: .style)
        case .setZoomRibbon(let enabled):
            try container.encode(Kind.setZoomRibbon, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .setLayerInput(let layer, let input):
            try container.encode(Kind.setLayerInput, forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encodeIfPresent(input, forKey: .input)
        }
    }
}
