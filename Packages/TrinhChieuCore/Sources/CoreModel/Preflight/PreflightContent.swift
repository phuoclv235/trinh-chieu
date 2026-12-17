import Foundation

/// Dữ liệu một chương trình cần cho kiểm tra trước buổi nhóm (TD.8), chụp một lần trên luồng chính rồi kiểm ở nền.
/// `ShowContentProvider` gắn `@MainActor`, nên phép kiểm không gọi thẳng nó: `capture` tra mọi thứ cần một lần
/// (thư viện nằm trong bộ nhớ), phần đọc đĩa chạy sau ở nền.
public struct PreflightContent: Sendable {
    /// Một media mà mục dùng: của mục, nhạc của mục, nền trang, ảnh hay video trong trang.
    public struct MediaUse: Sendable, Hashable {
        public var mediaID: MediaID
        /// `nil`: thư viện không có media này.
        public var url: URL?

        public init(mediaID: MediaID, url: URL?) {
            self.mediaID = mediaID
            self.url = url
        }
    }

    /// Một mục của chương trình kèm thứ tra được trong thư viện.
    public struct Item: Sendable {
        public var index: Int
        public var item: ServicePlanItem
        /// Chuỗi trang của mục; `nil` là không chiếu được (bài bị xoá, Kinh Thánh không tra được) hoặc mục không chiếu
        /// (tiêu đề, ghi chú).
        public var sequence: SlideSequence?
        /// Media mục dùng, mỗi mã một lần, theo thứ tự gặp.
        public var media: [MediaUse]
        /// Mẫu mà mục hoặc bài trỏ tới nhưng thư viện không có.
        public var missingThemes: [UUID]
        /// Đích của hành động khi vào mục (TD.9) không còn: `look:<mã>`, `input:<mã>`, `macro:<mã>`, `device:<mã>`, mỗi đích một lần.
        public var brokenActions: [String]

        public init(
            index: Int, item: ServicePlanItem, sequence: SlideSequence?, media: [MediaUse], missingThemes: [UUID],
            brokenActions: [String] = []
        ) {
            self.index = index
            self.item = item
            self.sequence = sequence
            self.media = media
            self.missingThemes = missingThemes
            self.brokenActions = brokenActions
        }

        public var id: UUID { item.id }
    }

    public var plan: ServicePlan
    public var items: [Item]
    /// Cảnh đầu ra từng đầu ra đang dùng mà không còn (không phải bố cục dựng sẵn, không có trong thư viện).
    public var missingLooks: [OutputTarget: UUID]
    /// Nguồn vào mà Cảnh đầu ra tự tạo đang dùng có vùng, nhưng máy này không có (TZ.4). Mỗi mã một lần, đã sắp.
    public var missingInputs: [InputSourceID]
    /// Mã các bản dịch Kinh Thánh đã nhập. `nil`: không biết, mục Kinh Thánh không tra được chỉ báo địa chỉ.
    public var translations: Set<String>?
    /// Giờ kết thúc dự kiến dạng `HH:mm` (cài đặt của Hội Thánh). `nil`: không kiểm giờ.
    public var plannedEnd: String?

    public init(
        plan: ServicePlan, items: [Item], missingLooks: [OutputTarget: UUID] = [:],
        missingInputs: [InputSourceID] = [], translations: Set<String>? = nil, plannedEnd: String? = nil
    ) {
        self.plan = plan
        self.items = items
        self.missingLooks = missingLooks
        self.missingInputs = missingInputs
        self.translations = translations
        self.plannedEnd = plannedEnd
    }

    /// Thứ tự mục theo mã, để sắp các điểm cần xem.
    public var itemOrder: [UUID: Int] {
        Dictionary(items.map { ($0.id, $0.index) }, uniquingKeysWith: { first, _ in first })
    }

    /// Chụp dữ liệu của `plan` từ thư viện. `looks`: Cảnh đầu ra đang áp cho từng đầu ra.
    @MainActor public static func capture(
        plan: ServicePlan, provider: any ShowContentProvider, looks: [OutputTarget: UUID] = [:],
        translations: Set<String>? = nil, plannedEnd: String? = nil
    ) -> PreflightContent {
        var items: [Item] = []
        // Chỉ tra theo mục của chương trình đã lưu khi bản đang kiểm đúng là bản đã lưu; bản đang soạn khác bản lưu
        // (hay chưa lưu) thì tra thẳng theo nội dung của mục, để không kiểm nhầm bản cũ.
        let saved = provider.plan(plan.id) == plan
        for (index, item) in plan.items.enumerated() {
            var sequence: SlideSequence?
            if item.isLiveable {
                let byItem = saved ? provider.sequence(for: .planItem(planID: plan.id, itemID: item.id)) : nil
                sequence = byItem ?? item.preflightSource.flatMap { provider.sequence(for: $0) }
            }
            var media: [MediaUse] = []
            var seen: Set<MediaID> = []
            func use(_ id: MediaID?) {
                guard let id, seen.insert(id).inserted else {
                    return
                }
                media.append(MediaUse(mediaID: id, url: provider.mediaURL(id)))
            }
            if case .media(let mediaItem) = item {
                use(mediaItem.mediaID)
            }
            use(item.audio?.mediaID)
            // Hành động khi vào mục (TD.9): media đi theo kiểm media; Cảnh, nguồn, Thao tác nhanh đã mất ghi riêng.
            var brokenActions: [String] = []
            for target in Self.actionTargets(item.entryActions, provider: provider) {
                switch target {
                case .media(let id):
                    use(id)
                case .broken(let subject):
                    if !brokenActions.contains(subject) {
                        brokenActions.append(subject)
                    }
                }
            }
            for entry in sequence?.slides ?? [] {
                use(entry.slide.background.mediaID)
                for element in entry.slide.elements {
                    switch element {
                    case .image(let image):
                        use(image.mediaID)
                    case .video(let video):
                        use(video.mediaID)
                    case .text, .shape:
                        break
                    }
                }
            }
            // Mốc trên clip (N3b) trỏ tới Thao tác nhanh đã xoá: khi chiếu mốc bị bỏ qua.
            for use in media {
                for subject in Self.brokenCueSubjects(provider.mediaInfo(use.mediaID), provider: provider)
                where !brokenActions.contains(subject) {
                    brokenActions.append(subject)
                }
            }
            var missingThemes: [UUID] = []
            for themeID in [item.preflightThemeID, sequence?.themeID].compactMap({ $0 })
            where !missingThemes.contains(themeID) && provider.theme(themeID).id != themeID {
                missingThemes.append(themeID)
            }
            items.append(
                Item(
                    index: index, item: item, sequence: sequence, media: media, missingThemes: missingThemes,
                    brokenActions: brokenActions))
        }
        var missingLooks: [OutputTarget: UUID] = [:]
        var missingInputs: Set<InputSourceID> = []
        for (target, lookID) in looks where OutputLook.builtIn(id: lookID, canvas: .fullHD) == nil {
            // Bố cục dựng sẵn dùng Nguồn Zoom, nguồn dựng sẵn của mọi máy: chỉ Cảnh đầu ra tự tạo cần kiểm nguồn vào.
            guard let look = provider.look(lookID) else {
                missingLooks[target] = lookID
                continue
            }
            for case .input(let inputID) in look.regions.map(\.component) where provider.inputRef(for: inputID) == nil {
                missingInputs.insert(inputID)
            }
        }
        return PreflightContent(
            plan: plan, items: items, missingLooks: missingLooks, missingInputs: missingInputs.sorted(),
            translations: translations, plannedEnd: plannedEnd)
    }
}

extension PreflightContent {
    fileprivate enum ActionTarget {
        case media(MediaID)
        case broken(String)
    }

    /// Mốc của clip trỏ tới Thao tác nhanh không còn: `macro:<mã>`, mỗi đích một lần. Mốc tắt không tính.
    @MainActor static func brokenCueSubjects(_ info: MediaAssetInfo?, provider: any ShowContentProvider) -> [String] {
        var subjects: [String] = []
        for cue in info?.cues ?? [] where cue.enabled {
            guard case .runMacro(let id) = cue.effect, provider.macro(id) == nil else { continue }
            let subject = "macro:\(id.uuidString)"
            if !subjects.contains(subject) {
                subjects.append(subject)
            }
        }
        return subjects
    }

    /// Đích của các hành động, theo thứ tự; bước của Thao tác nhanh còn tồn tại cũng được xét (không lồng nhau).
    @MainActor fileprivate static func actionTargets(
        _ actions: [SlideAction], provider: any ShowContentProvider, inMacro: Bool = false
    ) -> [ActionTarget] {
        var targets: [ActionTarget] = []
        for action in actions {
            switch action {
            case .setLayerMedia(_, let media?), .playAudio(let media, _):
                targets.append(.media(media))
            case .setLook(let target, let lookID):
                let known =
                    OutputLook.builtIn(id: lookID, canvas: .fullHD) != nil || provider.look(lookID) != nil
                    || (target == .stage && lookID == StageLayout.promptLookID)
                if !known {
                    targets.append(.broken("look:\(lookID.uuidString)"))
                }
            case .setInputLive(let id, true) where provider.inputRef(for: id) == nil:
                targets.append(.broken("input:\(id.rawValue)"))
            case .runMacro(let id) where !inMacro:
                guard let macro = provider.macro(id) else {
                    targets.append(.broken("macro:\(id.uuidString)"))
                    continue
                }
                targets += actionTargets(macro.steps, provider: provider, inMacro: true)
            case .sendDeviceCommand(let device, let command):
                // Thiết bị không có trên máy này, hay không nhận loại lệnh đó (N11): lệnh sẽ bị bỏ.
                if provider.externalDevice(device)?.link.accepts(command) != true {
                    targets.append(.broken("device:\(device.uuidString)"))
                }
            default:
                break
            }
        }
        return targets
    }
}

extension ServicePlanItem {
    /// Mẫu riêng của mục (bài trình chiếu, Kinh Thánh).
    /// Nguồn chiếu thẳng của mục, không qua chương trình.
    var preflightSource: LiveSource? {
        switch self {
        case .presentation(let item):
            return .presentation(id: item.presentationID, arrangementID: item.arrangementID)
        case .scripture(let item):
            return .scripture(translation: item.translation, reference: item.reference)
        case .media(let item):
            return .media(item.mediaID)
        case .header, .note:
            return nil
        }
    }

    fileprivate var preflightThemeID: UUID? {
        switch self {
        case .presentation(let item):
            return item.themeID
        case .scripture(let item):
            return item.themeID
        case .header, .media, .note:
            return nil
        }
    }
}
