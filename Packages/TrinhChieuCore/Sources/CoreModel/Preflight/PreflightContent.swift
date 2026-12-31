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
        /// Đích của hành động khi vào mục (TD.9) không còn: `look:<mã>`, `input:<mã>`, `macro:<mã>`, `device:<mã>`,
        /// `lightScene:<mã>`, `lightBase:<mã>` (TL.8, tính cả hành động đèn của các trang trong mục), mỗi đích một lần.
        public var brokenActions: [String]
        /// Hành động ghi hình của mục theo thứ tự chạy (TG.2): `true` Bắt đầu, `false` Dừng. Gồm hành động khi vào mục,
        /// của các trang, bước Thao tác nhanh.
        public var recordingMarks: [Bool]
        /// Cảnh đi kèm (T1.31) của bài hay media trong mục mà thư viện không còn: lên màn thì giữ Cảnh đang chiếu. `nil`
        /// khi không có, còn dùng được, hoặc mục có Cảnh riêng.
        public var missingAttachedLook: UUID?

        public init(
            index: Int, item: ServicePlanItem, sequence: SlideSequence?, media: [MediaUse], missingThemes: [UUID],
            brokenActions: [String] = [], recordingMarks: [Bool] = [], missingAttachedLook: UUID? = nil
        ) {
            self.index = index
            self.item = item
            self.sequence = sequence
            self.media = media
            self.missingThemes = missingThemes
            self.brokenActions = brokenActions
            self.recordingMarks = recordingMarks
            self.missingAttachedLook = missingAttachedLook
        }

        public var id: UUID { item.id }
    }

    public var plan: ServicePlan
    public var items: [Item]
    /// Cảnh đầu ra từng đầu ra đang dùng mà không còn (không phải bố cục dựng sẵn, không có trong thư viện).
    public var missingLooks: [OutputTarget: UUID]
    /// Ô Nguồn vào (vùng đang hiện) của Cảnh đầu ra tự tạo đang dùng mà máy này không có nguồn đó (TZ.4). Mỗi đầu ra,
    /// mỗi nguồn một lần, sắp theo đầu ra rồi mã nguồn; mang tên Cảnh để bảng Kiểm tra chỉ đúng chỗ (Phuoc 31/12).
    public var missingInputs: [MissingInput]
    /// Nguồn vào mà Cảnh đầu ra tự tạo đang dùng (có hay không có trong danh sách), để tầng Mac dò camera thiếu.
    public var usedInputs: [InputSourceID] = []
    /// Mã các bản dịch Kinh Thánh đã nhập. `nil`: không biết, mục Kinh Thánh không tra được chỉ báo địa chỉ.
    public var translations: Set<String>?
    /// Giờ kết thúc dự kiến dạng `HH:mm` (cài đặt của Hội Thánh). `nil`: không kiểm giờ.
    public var plannedEnd: String?
    /// Số hành động đèn của chương trình (TL.8): hành động khi vào mục, của trang, bước Thao tác nhanh.
    public var lightActionCount = 0
    /// Điều khiển đèn đang bật trên máy này (danh mục Cảnh đèn dùng được).
    public var lightingAvailable = false
    /// Camera PTZ mà chương trình có hành động gửi lệnh tới (TV.4 PR 3c), theo thứ tự gặp, mỗi camera một lần.
    public var ptzDevices: [UUID] = []

    public init(
        plan: ServicePlan, items: [Item], missingLooks: [OutputTarget: UUID] = [:],
        missingInputs: [MissingInput] = [], translations: Set<String>? = nil, plannedEnd: String? = nil
    ) {
        self.plan = plan
        self.items = items
        self.missingLooks = missingLooks
        self.missingInputs = missingInputs
        self.translations = translations
        self.plannedEnd = plannedEnd
    }

    /// Một ô Nguồn vào của Cảnh đầu ra mà máy này không có nguồn.
    public struct MissingInput: Sendable, Hashable {
        public var target: OutputTarget
        public var lookID: UUID
        public var lookName: String
        public var inputID: InputSourceID
        /// Tên bạn đặt cho ô (vùng) trong Cảnh, nếu có.
        public var regionName: String?
        /// Ô đầu tiên dùng nguồn này, để "Mở Cảnh" chọn sẵn ô.
        public var regionID: UUID?

        public init(
            target: OutputTarget, lookID: UUID, lookName: String, inputID: InputSourceID, regionName: String? = nil,
            regionID: UUID? = nil
        ) {
            self.target = target
            self.lookID = lookID
            self.lookName = lookName
            self.inputID = inputID
            self.regionName = regionName
            self.regionID = regionID
        }

        /// `subject` của điểm cần xem, các phần cách nhau bằng `\u{1F}`: đầu ra, mã Cảnh, tên Cảnh, mã nguồn, tên ô,
        /// mã ô. Không đưa mã ô vào thì hai lần kiểm cùng Cảnh cho cùng `id`.
        public var subject: String {
            [
                target.rawValue, lookID.uuidString, lookName, inputID.rawValue, regionName ?? "",
                regionID?.uuidString ?? "",
            ].joined(separator: "\u{1F}")
        }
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
        let directory = provider.lightSceneDirectory()
        var lightActionCount = 0
        var ptzDevices: [UUID] = []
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
            // Hành động đèn của các trang trong mục cũng tính (TL.8 mục 5.5); hành động khác của trang chưa kiểm.
            let slideActions = sequence?.slides.flatMap(\.slide.actions) ?? []
            lightActionCount += Self.lightActions(in: item.entryActions + slideActions, provider: provider)
            for id in Self.ptzDevices(in: item.entryActions + slideActions, provider: provider)
            where !ptzDevices.contains(id) {
                ptzDevices.append(id)
            }
            let slideLightTargets = Self.actionTargets(
                slideActions, provider: provider, directory: directory, lightOnly: true)
            for target in Self.actionTargets(item.entryActions, provider: provider, directory: directory)
                + slideLightTargets
            {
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
            // Nền của mẫu trình bày (ảnh, video) cũng lên màn: tệp thiếu thì trang trống nền (dò lỗi 25/12, R6).
            for themeID in [item.preflightThemeID, sequence?.themeID].compactMap({ $0 }) {
                let theme = provider.theme(themeID)
                if theme.id == themeID {
                    use(theme.background.mediaID)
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
                    brokenActions: brokenActions,
                    recordingMarks: Self.recordingMarks(in: item.entryActions + slideActions, provider: provider),
                    missingAttachedLook: item.setsProgramLook(macro: provider.macro)
                        ? nil : provider.attachedLook(of: item).flatMap { provider.hasLook($0) ? nil : $0 }))
        }
        var missingLooks: [OutputTarget: UUID] = [:]
        var missingInputs: [MissingInput] = []
        var usedInputs: Set<InputSourceID> = []
        for (target, lookID) in looks.sorted(by: { $0.key.rawValue < $1.key.rawValue })
        where OutputLook.builtIn(id: lookID, canvas: .fullHD) == nil {
            // Bố cục dựng sẵn dùng Nguồn Zoom, nguồn dựng sẵn của mọi máy: chỉ Cảnh đầu ra tự tạo cần kiểm nguồn vào.
            guard let look = provider.look(lookID) else {
                missingLooks[target] = lookID
                continue
            }
            // Vùng "chỗ lớp Zoom" chỉ giữ chỗ cho nguồn đang ở lớp Zoom, không cần nguồn ghi trong tệp có trên máy.
            // Vùng đang ẩn không vẽ gì nên không cần nguồn (Phuoc 31/12: báo thiếu nguồn mà không biết ở đâu).
            let regions = look.regions.filter { $0.visible && !OutputLook.isZoomPlacementRegion($0) }
            var seen: Set<InputSourceID> = []
            for region in regions {
                guard case .input(let inputID) = region.component else { continue }
                usedInputs.insert(inputID)
                // Nguồn Zoom là nguồn dựng sẵn của mọi máy: chưa mở Zoom thì chưa có hình, không phải thiếu nguồn.
                guard !inputID.isZoom else { continue }
                if provider.inputRef(for: inputID) == nil, seen.insert(inputID).inserted {
                    missingInputs.append(
                        MissingInput(
                            target: target, lookID: look.id, lookName: look.name, inputID: inputID,
                            regionName: region.name, regionID: region.id))
                }
            }
        }
        var content = PreflightContent(
            plan: plan, items: items, missingLooks: missingLooks, missingInputs: missingInputs,
            translations: translations, plannedEnd: plannedEnd)
        content.lightActionCount = lightActionCount
        content.lightingAvailable = directory.isAvailable
        content.ptzDevices = ptzDevices
        content.usedInputs = usedInputs.sorted()
        return content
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
        _ actions: [SlideAction], provider: any ShowContentProvider, directory: LightSceneDirectory,
        inMacro: Bool = false, lightOnly: Bool = false
    ) -> [ActionTarget] {
        var targets: [ActionTarget] = []
        for action in actions {
            if lightOnly, action.lightSceneID == nil, !action.isMacro {
                continue
            }
            switch action {
            case .runLightScene(let id, _), .releaseLightScene(let id, _):
                // Điều khiển đèn tắt: không kiểm đích (một dòng Biết thôi cho cả chương trình).
                guard case .available = directory else { continue }
                guard let scene = directory.scene(id) else {
                    targets.append(.broken("lightScene:\(id.uuidString)"))
                    continue
                }
                if case .releaseLightScene = action, !scene.isOverlay {
                    targets.append(.broken("lightBase:\(id.uuidString)"))
                }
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
                targets += actionTargets(
                    macro.steps, provider: provider, directory: directory, inMacro: true, lightOnly: lightOnly)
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

    /// Hành động ghi hình trong `actions` theo thứ tự, tính cả bước của Thao tác nhanh (không lồng nhau).
    @MainActor fileprivate static func recordingMarks(in actions: [SlideAction], provider: any ShowContentProvider)
        -> [Bool]
    {
        actions.flatMap { action -> [Bool] in
            if let mark = action.recordingMark {
                return [mark]
            }
            guard case .runMacro(let id) = action, let macro = provider.macro(id) else {
                return []
            }
            return macro.steps.compactMap(\.recordingMark)
        }
    }

    /// Số hành động đèn trong `actions`, tính cả bước của Thao tác nhanh (không lồng nhau).
    /// Camera PTZ (thiết bị có trên máy này) mà `actions` gửi lệnh VISCA tới, tính cả bước Thao tác nhanh.
    @MainActor static func ptzDevices(in actions: [SlideAction], provider: any ShowContentProvider) -> [UUID] {
        let steps = actions.flatMap { action -> [SlideAction] in
            guard case .runMacro(let id) = action else { return [action] }
            return provider.macro(id)?.steps ?? []
        }
        return steps.compactMap { step in
            guard case .sendDeviceCommand(let device, .visca) = step,
                provider.externalDevice(device)?.isPTZCamera == true
            else { return nil }
            return device
        }
    }

    @MainActor fileprivate static func lightActions(in actions: [SlideAction], provider: any ShowContentProvider) -> Int
    {
        actions.reduce(0) { total, action in
            if action.lightSceneID != nil {
                return total + 1
            }
            guard case .runMacro(let id) = action, let macro = provider.macro(id) else {
                return total
            }
            return total + macro.steps.filter { $0.lightSceneID != nil }.count
        }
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
