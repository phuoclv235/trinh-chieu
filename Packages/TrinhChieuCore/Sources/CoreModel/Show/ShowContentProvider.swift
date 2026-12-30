import Foundation

/// Nguồn nội dung cho `ShowController` và `SceneResolving`. Chạy đồng bộ trên luồng chính:
/// thư viện giữ toàn bộ tài liệu trong bộ nhớ (T1.3) và tra Kinh Thánh dưới 1 ms (T1.2).
@MainActor public protocol ShowContentProvider: AnyObject {
    func plan(_ id: UUID) -> ServicePlan?
    /// Bộ trình chiếu theo mã, để biết loại (bài hát hay không). `nil` là không tìm thấy.
    func presentation(_ id: UUID) -> Presentation?
    /// `nil` là không tìm thấy hoặc không chiếu được (mục `header`, `note`).
    func sequence(for source: LiveSource) -> SlideSequence?
    /// `nil` hoặc không tìm thấy là mẫu mặc định của thư viện.
    func theme(_ id: UUID?) -> Theme
    /// `nil` là media không còn trên đĩa.
    func mediaURL(_ id: MediaID) -> URL?
    /// Cảnh đầu ra tự tạo trong thư viện (`looks/`). Bố cục dựng sẵn không qua đây (`OutputLook.builtIn`).
    func look(_ id: UUID) -> OutputLook?
    /// Khung vẽ đặt cho đầu ra (Cài đặt, Đầu ra), áp cho bố cục dựng sẵn. `nil` là khung vẽ của mẫu trình bày.
    func outputCanvas(for target: OutputTarget) -> PixelSize?
    /// Vùng xem chính của đầu ra (TB.4, Cài đặt, Đầu ra): phần khuất phía dưới mà Cảnh đầu ra phải tránh. Mặc định
    /// ``ViewingArea/full``.
    func viewingArea(for target: OutputTarget) -> ViewingArea
    /// Nguồn vào có mã `id` cùng vùng cắt do ứng dụng giữ (TZ.3). `nil` là không có nguồn đó.
    func inputRef(for id: InputSourceID) -> InputRef?
    /// Camera `id` (mã thật hay bí danh `camera-main`) được phép tách nền trên máy này (TV.5, công tắc "Tách nền" của
    /// camera). Mặc định `false`: mọi vùng xin tách vẽ nguyên khung.
    func allowsCutout(_ id: InputSourceID) -> Bool
    /// Nguồn `id` mang hình phần mềm họp (chụp cửa sổ Zoom bằng Nguồn bắt hình, ``InputSource/showsMeetingApp``).
    /// Nguồn Zoom (``InputSourceID/isZoom``) không cần báo ở đây. Mặc định `false`.
    func carriesMeeting(_ id: InputSourceID) -> Bool
    /// Nguồn `id` đang bật Khoá màu (TV.7): hình có phần trong suốt nên không bao giờ đục, kể cả khi phủ kín khung (P7).
    /// Mặc định `false`.
    func isKeyed(_ id: InputSourceID) -> Bool
    /// Hiệu ứng chữ ghi đè cả buổi (TE.1, ô "Hiệu ứng chữ" dưới khung LED): áp lên mẫu khi dựng lớp Trang chiếu.
    var textMotionChoice: TextMotionChoice { get }
    /// Ghi đè riêng cho hình gửi Zoom (TE.1, TV.6): chỉ Mờ chéo cho chữ, làm mờ phông camera nhanh.
    var broadcastOverrides: BroadcastOverrides { get }
    /// Bộ trình chiếu chứa trang `slideID`, để biết lớp nền hay lớp chữ đang lấy từ bộ nào (T1.14a). Chỉ
    /// ``ShowState/presentationsOnAir(provider:)`` dùng, khi trạng thái đổi; đường xử lý lệnh và `SceneResolver` không
    /// gọi. `nil` là không thuộc bộ nào (mẫu, media, Kinh Thánh) hoặc nguồn không tra được.
    func presentationID(containingSlide slideID: UUID) -> UUID?
    /// Thao tác nhanh theo mã (TD.4). `nil` là không tìm thấy (đã xoá): hành động gọi nó bị bỏ qua, có cảnh báo.
    func macro(_ id: UUID) -> Macro?
    /// Thông tin media (T1.19: Khi phát hết, có tiếng, thời lượng). `nil` là không tìm thấy hoặc nguồn không giữ thông
    /// tin: Hệ thống dùng mặc định gợi ý như media chưa đặt gì.
    func mediaInfo(_ id: MediaID) -> MediaAssetInfo?
    /// Nhịp trang đã ghi của một bộ trình chiếu (TA.6), mới ghi trước. Rỗng: không có nhịp.
    func pageTimings(for presentationID: UUID) -> [PageTimingTrack]
    /// Thông số Nền chuyển động (N7) của media `id`, từ bộ nhớ đệm (không đọc đĩa). `nil`: không phải Nền chuyển
    /// động, hoặc tệp `.tcbg` hỏng, hoặc chưa đọc xong. Bản mặc định trả `nil`.
    func generatedBackground(_ id: MediaID) -> GeneratedBackground?
    /// Thiết bị ngoài (N11) có trên máy này. Bản mặc định trả `nil`: máy chưa gửi được lệnh ra thiết bị.
    func externalDevice(_ id: UUID) -> ExternalDevice?
    /// Danh mục Cảnh đèn của máy này (TL.8): biết cảnh là nền hay chồng, Kiểm tra trước buổi nhóm. Bản mặc định trả
    /// ``LightSceneDirectory/unavailable``: hành động đèn bỏ im lặng.
    func lightSceneDirectory() -> LightSceneDirectory
}

extension ShowContentProvider {
    public var textMotionChoice: TextMotionChoice { .theme }

    public var broadcastOverrides: BroadcastOverrides { BroadcastOverrides() }

    public func lightSceneDirectory() -> LightSceneDirectory {
        .unavailable
    }

    public func allowsCutout(_ id: InputSourceID) -> Bool {
        false
    }

    public func carriesMeeting(_ id: InputSourceID) -> Bool {
        false
    }

    public func isKeyed(_ id: InputSourceID) -> Bool {
        false
    }

    public func macro(_ id: UUID) -> Macro? {
        nil
    }

    public func pageTimings(for presentationID: UUID) -> [PageTimingTrack] {
        []
    }

    public func mediaInfo(_ id: MediaID) -> MediaAssetInfo? {
        nil
    }

    public func presentationID(containingSlide slideID: UUID) -> UUID? {
        nil
    }

    public func presentation(_ id: UUID) -> Presentation? {
        nil
    }

    public func look(_ id: UUID) -> OutputLook? {
        nil
    }

    public func outputCanvas(for target: OutputTarget) -> PixelSize? {
        nil
    }

    public func viewingArea(for target: OutputTarget) -> ViewingArea {
        .full
    }

    public func inputRef(for id: InputSourceID) -> InputRef? {
        nil
    }

    public func generatedBackground(_ id: MediaID) -> GeneratedBackground? {
        nil
    }

    public func externalDevice(_ id: UUID) -> ExternalDevice? {
        nil
    }
}

/// Nguồn nội dung giữ trong bộ nhớ, dùng cho test và bản xem thử.
@MainActor public final class InMemoryContentProvider: ShowContentProvider {
    public var presentations: [UUID: Presentation]
    public var plans: [UUID: ServicePlan]
    public var themes: [UUID: Theme]
    public var defaultTheme: Theme
    public var mediaURLs: [MediaID: URL]
    /// Chuỗi Kinh Thánh dựng sẵn, khoá theo `(translation, reference)` qua `LiveSource.scripture`.
    public var scriptureSequences: [LiveSource: SlideSequence]
    /// Cảnh đầu ra tự tạo.
    public var looks: [UUID: OutputLook]
    /// Khung vẽ theo đầu ra.
    public var outputCanvases: [OutputTarget: PixelSize]
    /// Vùng xem chính theo đầu ra (TB.4). Thiếu là không có phần khuất.
    public var viewingAreas: [OutputTarget: ViewingArea] = [:]
    /// Nguồn vào đang có trên máy.
    public var inputs: [InputSourceID: InputRef] = [:]
    /// Thao tác nhanh.
    public var macros: [UUID: Macro] = [:]
    /// Thông tin media (T1.19). Thiếu là mặc định gợi ý.
    public var mediaInfos: [MediaID: MediaAssetInfo] = [:]
    /// Nhịp trang (TA.6).
    public var pageTimingTracks: [PageTimingTrack] = []
    /// Nền chuyển động (N7) theo mã media.
    public var generatedBackgrounds: [MediaID: GeneratedBackground] = [:]
    /// Thiết bị ngoài (N11) theo mã.
    public var externalDevices: [UUID: ExternalDevice] = [:]

    public init(
        presentations: [Presentation] = [], plans: [ServicePlan] = [], themes: [Theme] = [],
        defaultTheme: Theme = .fallback(), mediaURLs: [MediaID: URL] = [:],
        scriptureSequences: [LiveSource: SlideSequence] = [:], looks: [OutputLook] = [],
        outputCanvases: [OutputTarget: PixelSize] = [:]
    ) {
        self.presentations = Dictionary(presentations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.plans = Dictionary(plans.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.themes = Dictionary(themes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.defaultTheme = defaultTheme
        self.mediaURLs = mediaURLs
        self.scriptureSequences = scriptureSequences
        self.looks = Dictionary(looks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.outputCanvases = outputCanvases
    }

    public func look(_ id: UUID) -> OutputLook? {
        looks[id]
    }

    public func outputCanvas(for target: OutputTarget) -> PixelSize? {
        outputCanvases[target]
    }

    public func viewingArea(for target: OutputTarget) -> ViewingArea {
        viewingAreas[target] ?? .full
    }

    public func inputRef(for id: InputSourceID) -> InputRef? {
        inputs[id]
    }

    /// Mã thật các camera bật "Tách nền" (TV.5).
    public var cutoutCameras: Set<InputSourceID> = []

    public func allowsCutout(_ id: InputSourceID) -> Bool {
        cutoutCameras.contains(inputs[id]?.id ?? id)
    }

    /// Mã các Nguồn bắt hình chụp phần mềm họp (``InputSource/showsMeetingApp``).
    public var meetingCaptures: Set<InputSourceID> = []
    /// Mã thật các nguồn bật Khoá màu (P7).
    public var keyedInputs: Set<InputSourceID> = []

    public func isKeyed(_ id: InputSourceID) -> Bool {
        keyedInputs.contains(inputs[id]?.id ?? id)
    }

    public func carriesMeeting(_ id: InputSourceID) -> Bool {
        meetingCaptures.contains(id)
    }

    /// Hiệu ứng chữ ghi đè cả buổi (TE.1).
    public var textMotionChoice: TextMotionChoice = .theme
    public var broadcastOverrides = BroadcastOverrides()

    public func macro(_ id: UUID) -> Macro? {
        macros[id]
    }

    /// Danh mục Cảnh đèn (TL.8); mặc định như máy đang tắt điều khiển đèn.
    public var lightScenes: LightSceneDirectory = .unavailable

    public func lightSceneDirectory() -> LightSceneDirectory {
        lightScenes
    }

    public func mediaInfo(_ id: MediaID) -> MediaAssetInfo? {
        mediaInfos[id]
    }

    public func pageTimings(for presentationID: UUID) -> [PageTimingTrack] {
        pageTimingTracks.filter { $0.presentationID == presentationID }.sorted { $0.recordedAt > $1.recordedAt }
    }

    public func generatedBackground(_ id: MediaID) -> GeneratedBackground? {
        generatedBackgrounds[id]
    }

    public func externalDevice(_ id: UUID) -> ExternalDevice? {
        externalDevices[id]
    }

    public func plan(_ id: UUID) -> ServicePlan? {
        plans[id]
    }

    public func presentation(_ id: UUID) -> Presentation? {
        presentations[id]
    }

    /// Dò mọi bộ (nguồn trong bộ nhớ chỉ dùng cho test và bản xem thử).
    public func presentationID(containingSlide slideID: UUID) -> UUID? {
        presentations.values.first { $0.location(ofSlide: slideID) != nil }?.id
    }

    public func theme(_ id: UUID?) -> Theme {
        guard let id, let theme = themes[id] else {
            return defaultTheme
        }
        return theme
    }

    public func mediaURL(_ id: MediaID) -> URL? {
        mediaURLs[id]
    }

    public func sequence(for source: LiveSource) -> SlideSequence? {
        switch source {
        case .presentation(let id, let order):
            guard let presentation = presentations[id] else {
                return nil
            }
            let theme = presentation.themeID
            // Không chọn thứ tự hát là trang gốc (Phuoc 2026-12-30).
            return SlideSequence(
                presentation: presentation, source: source, arrangementID: order ?? Arrangement.originalOrderID,
                themeID: theme)
        case .scripture:
            return scriptureSequences[source]
        case .media(let id):
            guard mediaURLs[id] != nil else {
                return nil
            }
            return SlideSequence(media: id, source: source, title: id.rawValue)
        case .planItem(let planID, let itemID):
            guard let item = plans[planID]?.items.first(where: { $0.id == itemID }) else {
                return nil
            }
            return sequence(for: item, source: source)
        }
    }

    private func sequence(for item: ServicePlanItem, source: LiveSource) -> SlideSequence? {
        switch item {
        case .header, .note:
            return nil
        case .presentation(let entry):
            guard let presentation = presentations[entry.presentationID] else {
                return nil
            }
            let theme = entry.themeID ?? presentation.themeID
            let order = entry.sequenceArrangementID(in: presentation)
            return SlideSequence(presentation: presentation, source: source, arrangementID: order, themeID: theme)
        case .scripture(let entry):
            let key = LiveSource.scripture(translation: entry.translation, reference: entry.reference)
            guard var sequence = scriptureSequences[key] else {
                return nil
            }
            sequence.source = source
            sequence.themeID = entry.themeID ?? sequence.themeID
            return sequence
        case .media(let entry):
            guard let url = mediaURLs[entry.mediaID] else {
                return nil
            }
            let info = mediaInfos[entry.mediaID]
            return SlideSequence(
                planMedia: entry, source: source, title: entry.mediaID.rawValue,
                kind: info?.kind ?? MediaKind(fileExtension: url.pathExtension), duration: info?.duration)
        }
    }
}
