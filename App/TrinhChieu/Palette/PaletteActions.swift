import CoreModel
import Foundation
import LibraryIndex
import LibraryStore
import NodeSync
import Scripture

/// Việc chỉ khung cửa sổ làm được (đổi chế độ, mở cửa sổ Cài đặt), Bảng lệnh gọi qua đây.
struct PaletteHost {
    let setMode: @MainActor (WorkspaceMode) -> Void
    let openSettings: @MainActor () -> Void
    /// Mở cửa sổ Sửa mẫu với mẫu cho trước.
    var openThemeEditor: @MainActor (UUID) -> Void = { _ in }
}

/// Kết quả sau khi thực hiện một dòng.
enum PaletteOutcome: Equatable {
    /// Xong, đóng Bảng lệnh.
    case close
    /// Điền chữ vào ô và chờ gõ tiếp (chọn tên sách).
    case fill(String)
    /// Không làm được (chưa có bản dịch, mục đã bị xoá): giữ Bảng lệnh mở.
    case unavailable
}

/// Nối Bảng lệnh với lõi (đặc tả T1.10). Mọi thao tác lên màn đi qua ``AppEnvironment/send(_:)``.
extension AppEnvironment {
    // MARK: - Dữ liệu đưa vào xếp hạng

    /// Các lệnh, tên tiếng Việt; tên tiếng Anh làm tên khác để tìm. Lệnh có phím Trực tiếp gán được (F1 đến F4, tạm
    /// dừng video) để trống phím ở đây: Bảng lệnh điền theo bảng phím đang dùng qua ``PaletteShortcuts`` (K3b).
    nonisolated static func paletteCommands() -> [PaletteCommand] {
        typealias Key = String.LocalizationValue
        func command(_ id: PaletteCommandID, _ key: Key, _ en: String, _ keys: String?) -> PaletteCommand {
            PaletteCommand(id: id, title: String(localized: key), keywords: [en], shortcut: keys)
        }
        return [
            command(.clearAll, "Clear all", "clear all", nil),
            command(.clearText, "Clear text", "clear text", nil),
            command(.clearBackground, "Clear background", "clear background", nil),
            command(.toggleRehearsal, "Turn Rehearsal on or off", "rehearsal", "⌘R"),
            command(.toggleFreeze, "Turn Freeze on or off", "freeze", "⇧⌘F"),
            command(.liveMode, "Live mode", "live mode", "⌘1"),
            command(.editorMode, "Editor mode", "editor mode", "⌘2"),
            command(.newSong, "New song", "new song", "⌘N"),
            command(.importFiles, "Import files", "import files", "⌘I"),
            command(.openSettings, "Open Settings", "open settings", "⌘,"),
            command(.identifyScreens, "Show numbers on screens", "identify screens", nil),
            command(.toggleZoomSource, "Turn Zoom source on or off", "zoom source", nil),
            PaletteCommand(
                id: .setCountdown, title: String(localized: "Đặt đếm ngược màn hình nhắc"),
                keywords: ["countdown timer", "dong ho"],
                shortcut: nil),
            PaletteCommand(
                id: .toggleCountdown, title: String(localized: "Bắt đầu hoặc tạm dừng đếm ngược"),
                keywords: ["start pause countdown"],
                shortcut: "⌃⌘T"),
            PaletteCommand(
                id: .resetCountdown, title: String(localized: "Đặt lại đếm ngược"), keywords: ["reset countdown"],
                shortcut: nil),
            PaletteCommand(
                id: .sendStageMessage, title: String(localized: "Gửi thông báo lên màn hình nhắc"),
                keywords: ["stage message", "nhan tin"], shortcut: "⌃⌘M"),
            PaletteCommand(
                id: .stageTextLarger, title: String(localized: "Chữ màn hình nhắc to hơn"),
                keywords: ["stage text larger"],
                shortcut: "⌃⌘+"),
            PaletteCommand(
                id: .stageTextSmaller, title: String(localized: "Chữ màn hình nhắc nhỏ hơn"),
                keywords: ["stage text smaller"],
                shortcut: "⌃⌘−"),
            PaletteCommand(
                id: .cycleStageZoom, title: String(localized: "Hình Zoom trên màn hình nhắc"),
                keywords: ["stage zoom", "zoom man nhac"],
                shortcut: "⌃⌘Z"),
            PaletteCommand(
                id: .flashStageMessage, title: String(localized: "Nhấp nháy thông báo màn hình nhắc"),
                keywords: ["flash stage message", "nhap nhay", "chop"], shortcut: "⌃⇧⌘M"),
            PaletteCommand(
                id: .clearStageMessage, title: String(localized: "Xoá thông báo màn hình nhắc"),
                keywords: ["clear stage message"],
                shortcut: nil),
            PaletteCommand(
                id: .toggleBackgroundVideoPause, title: String(localized: "Tạm dừng hoặc phát tiếp video lớp Nền"),
                keywords: ["pause resume background video", "tam dung nen"], shortcut: nil),
            PaletteCommand(
                id: .toggleClipVideoPause, title: String(localized: "Tạm dừng hoặc phát tiếp video lớp Clip"),
                keywords: ["pause resume clip video", "tam dung clip"], shortcut: nil),
            PaletteCommand(
                id: .toggleOverlayVideoPause, title: String(localized: "Tạm dừng hoặc phát tiếp video lớp phủ"),
                keywords: ["pause resume overlay video", "tam dung lop phu"], shortcut: nil),
            PaletteCommand(
                id: .toggleLock, title: String(localized: "Khoá hoặc mở khoá khi đang nhóm"),
                keywords: ["lock show", "khoa chuong trinh"], shortcut: "⌘L"),
            PaletteCommand(
                id: .runPreflight, title: String(localized: "Kiểm tra trước buổi nhóm"),
                keywords: ["preflight check", "kiem tra"], shortcut: "⌥⌘P"),
            PaletteCommand(
                id: .toggleAutoAdvancePause, title: String(localized: "Tạm dừng hoặc chạy tiếp tự sang trang"),
                keywords: ["pause auto advance", "tu chay", "tam dung tu chay"], shortcut: "⌘."),
            PaletteCommand(
                id: .toggleSlideActions, title: String(localized: "Bật hoặc tắt hành động theo trang"),
                keywords: ["slide actions", "hanh dong theo trang", "chieu tran"], shortcut: nil),
            PaletteCommand(
                id: .newPreServiceLoop, title: String(localized: "Tạo Vòng trước giờ nhóm"),
                keywords: ["pre-service loop", "vong truoc gio nhom", "thong bao lap"], shortcut: nil),
            PaletteCommand(
                id: .manageMacros, title: String(localized: "Quản lý Thao tác nhanh…"),
                keywords: ["macros", "thao tac nhanh", "quan ly thao tac"], shortcut: "⌃⌥⌘M"),
            PaletteCommand(
                id: .saveLiveAsMacro, title: String(localized: "Lưu đang chiếu thành Thao tác nhanh…"),
                keywords: ["save live as macro", "luu dang chieu", "thao tac nhanh", "chup canh"], shortcut: "⌃⌥⌘S"),
            PaletteCommand(
                id: .attachMainOutput, title: String(localized: "Gắn màn LED"),
                keywords: ["live on", "attach led", "bat live"],
                shortcut: nil),
            PaletteCommand(
                id: .detachMainOutput, title: String(localized: "Gỡ màn LED"),
                keywords: ["live off", "detach led", "tat live"],
                shortcut: nil),
            PaletteCommand(
                id: .addCamera, title: String(localized: "Thêm camera…"),
                keywords: ["add camera", "them camera", "webcam", "fx30"],
                shortcut: nil),
            PaletteCommand(
                id: .startRecording, title: String(localized: "Bắt đầu ghi hình"),
                keywords: ["start recording", "record", "bat dau ghi hinh", "ghi hinh"], shortcut: nil),
            PaletteCommand(
                id: .stopRecording, title: String(localized: "Dừng ghi hình…"),
                keywords: ["stop recording", "dung ghi hinh", "ghi hinh"], shortcut: nil),
            PaletteCommand(
                id: .toggleSharedOutputs, title: String(localized: "Bật hoặc tắt chia sẻ hình (Syphon)"),
                keywords: ["syphon", "obs", "chia se hinh", "nen trong suot", "share output"], shortcut: nil),
            PaletteCommand(
                id: .addBuiltInGeneratedBackgrounds, title: String(localized: "Thêm bộ Nền chuyển động dựng sẵn"),
                keywords: ["motion background", "nen chuyen dong", "nen dong", "shader"], shortcut: nil),
            PaletteCommand(
                id: .disableAllOutputWarps, title: String(localized: "Tắt kéo góc mọi đầu ra"),
                keywords: ["keystone", "warp", "keo goc", "mat na", "che mep"], shortcut: nil),
            PaletteCommand(
                id: .testPatternGrid, title: String(localized: "Ảnh thử LED: Lưới"),
                keywords: ["test pattern", "grid", "anh thu", "luoi"], shortcut: nil),
            PaletteCommand(
                id: .testPatternColorBars, title: String(localized: "Ảnh thử LED: Dải màu"),
                keywords: ["test pattern", "color bars", "anh thu", "dai mau", "thang xam"], shortcut: nil),
            PaletteCommand(
                id: .testPatternBorder, title: String(localized: "Ảnh thử LED: Viền khung"),
                keywords: ["test pattern", "border", "anh thu", "vien khung", "cat mep"], shortcut: nil),
            PaletteCommand(
                id: .testPatternWhite, title: String(localized: "Ảnh thử LED: Toàn trắng"),
                keywords: ["test pattern", "white", "anh thu", "toan trang", "diem chet"], shortcut: nil),
            PaletteCommand(
                id: .clearTestPatterns, title: String(localized: "Tắt ảnh thử"),
                keywords: ["test pattern off", "tat anh thu", "anh thu"], shortcut: nil),
            PaletteCommand(
                id: .addMediaCue, title: String(localized: "Thêm mốc tại vị trí đang chạy của clip"),
                keywords: ["add cue", "marker", "them moc", "moc clip"], shortcut: nil),
            PaletteCommand(
                id: .editMediaCues, title: String(localized: "Mốc của clip đang chạy…"),
                keywords: ["cues", "markers", "moc cua clip", "moc"], shortcut: nil),
        ]
            + ledCountdownCommands
            + [
                PaletteCommand(
                    id: .toggleSongTranslation, title: String(localized: "Bật hoặc tắt song ngữ của bài đang chiếu"),
                    keywords: ["bilingual", "translation", "song ngu", "loi dich"], shortcut: "⌃⌘B"),
                PaletteCommand(
                    id: .showZoomRibbon, title: String(localized: "Dải Zoom lên LED"),
                    keywords: ["zoom ribbon", "zoom strip", "dai zoom", "zoom duoi led"], shortcut: "⌃⌘U"),
                PaletteCommand(
                    id: .clearZoomRibbon, title: String(localized: "Gỡ Dải Zoom khỏi LED"),
                    keywords: ["remove zoom ribbon", "go dai zoom", "tat dai zoom"], shortcut: nil),
                PaletteCommand(
                    id: .clearRoomSpotlight, title: String(localized: "Gỡ tiêu điểm phòng Zoom"),
                    keywords: [
                        "remove spotlight", "unspotlight", "spotlight for everyone", "go tieu diem phong",
                        "tieu diem zoom",
                    ], shortcut: nil),
                PaletteCommand(
                    id: .editTheme, title: String(localized: "Sửa mẫu trình bày…"),
                    keywords: ["edit theme", "sua mau", "mau trinh bay"], shortcut: nil),
                PaletteCommand(
                    id: .toggleProgramAudio, title: String(localized: "Gửi tiếng chương trình: bật / tắt"),
                    keywords: ["program audio", "send audio", "tieng chuong trinh", "tieng wing", "may con"],
                    shortcut: nil),
                PaletteCommand(
                    id: .handOverToStandby, title: StandbyText.handoverButton,
                    keywords: StandbyText.handoverKeywords, shortcut: nil),
                PaletteCommand(
                    id: .textMotionTheme, title: String(localized: "Hiệu ứng chữ: theo mẫu"),
                    keywords: ["text motion theme", "hieu ung chu theo mau"], shortcut: nil),
                PaletteCommand(
                    id: .textMotionOff, title: String(localized: "Hiệu ứng chữ: tắt (Mờ chéo cả buổi)"),
                    keywords: ["text motion off", "tat hieu ung chu", "mo cheo"], shortcut: nil),
                PaletteCommand(
                    id: .textMotionRise, title: String(localized: "Hiệu ứng chữ: Nổi từng dòng"),
                    keywords: ["text rise lines", "hieu ung chu noi tung dong"], shortcut: nil),
                PaletteCommand(
                    id: .textMotionFocus, title: String(localized: "Hiệu ứng chữ: Nhoè rõ"),
                    keywords: ["text focus blur", "hieu ung chu nhoe ro"], shortcut: nil),
                PaletteCommand(
                    id: .textMotionSweep, title: String(localized: "Hiệu ứng chữ: Quét sáng"),
                    keywords: ["text sweep", "hieu ung chu quet sang"], shortcut: nil),
                PaletteCommand(
                    id: .toggleBroadcastBlurCamera,
                    title: String(localized: "Mờ phông camera trên hình gửi Zoom: bật / tắt"),
                    keywords: ["blur camera background", "mo phong camera", "zoom"], shortcut: nil),
                PaletteCommand(
                    id: .toggleBroadcastSendInputs, title: String(localized: "Gửi cả nguồn vào lên Zoom: bật / tắt"),
                    keywords: ["send inputs zoom", "gui nguon vao", "chup cua so", "kahoot", "zoom"], shortcut: nil),
                PaletteCommand(
                    id: .toggleZoomBackdrop, title: String(localized: "Mờ nền khi bật Zoom: bật / tắt"),
                    keywords: ["zoom backdrop", "dim background", "mo nen", "toi nen", "lam mo", "zoom"],
                    shortcut: nil),
                PaletteCommand(
                    id: .adjustInputSource, title: String(localized: "Chỉnh hình nguồn vào: sáng, màu, xoay…"),
                    keywords: ["adjust input", "camera color", "chinh hinh", "can trang", "lay trang", "xoay camera"],
                    shortcut: nil),
                PaletteCommand(
                    id: .detachLiveSlideBackground, title: String(localized: "Gỡ nền riêng của trang đang chiếu"),
                    keywords: ["remove slide background", "go nen rieng", "nen mau", "bo nen"], shortcut: nil),
            ]
    }

    /// "Đếm ngược lên LED: Đồng hồ N" và "Gỡ đếm ngược khỏi LED" (TB.5 PR 2).
    nonisolated private static var ledCountdownCommands: [PaletteCommand] {
        let slots: [PaletteCommandID] = [
            .ledCountdownSlot1, .ledCountdownSlot2, .ledCountdownSlot3, .ledCountdownSlot4,
        ]
        return slots.enumerated().map { index, id in
            PaletteCommand(
                id: id, title: UIText.s("Đếm ngược lên LED: Đồng hồ %@", "\(index + 1)"),
                keywords: ["countdown led", "dem nguoc len led", "dong ho \(index + 1)"], shortcut: nil)
        }
            + [
                PaletteCommand(
                    id: .clearLedCountdown, title: String(localized: "Gỡ đếm ngược khỏi LED"),
                    keywords: ["remove countdown led", "go dem nguoc", "tat dem nguoc led"], shortcut: nil)
            ]
    }

    /// Bản dịch dùng cho Bảng lệnh: bản mặc định trong cài đặt, không thì bản đầu tiên đã mở.
    var paletteTranslation: TranslationInfo? {
        if let preferred = settings.value.defaultTranslation,
            let info = translations.first(where: { $0.code == preferred })
        {
            return info
        }
        return translations.first
    }

    /// Bản dịch và chữ của vài câu đầu cho dòng địa chỉ đầy đủ.
    func paletteScriptureContext(for parse: ParseResult?) -> PaletteScriptureContext? {
        guard let info = paletteTranslation else { return nil }
        var preview: String?
        if case .reference(let reference)? = parse, let translation = bibleTranslation(info.code),
            let verses = try? translation.verses(reference)
        {
            preview = verses.prefix(3).map(\.text).joined(separator: " ")
        }
        return PaletteScriptureContext(
            translationCode: info.code, abbreviation: info.displayAbbreviation, previewText: preview)
    }

    /// Mục chiếu được của chương trình buổi nhóm đang mở.
    func palettePlanItems() -> [PaletteItem] {
        guard let plan = activePlan else { return [] }
        return plan.items.filter(\.isLiveable).map { item in
            let info = PlanItemInfo(item: item, environment: self)
            return PaletteItem(target: .planItem(id: item.id), title: info.title, subtitle: info.subtitle)
        }
    }

    /// Loại bộ trình chiếu của các kết quả tìm (bài hát hay bộ trình chiếu khác).
    func palettePresentationKinds(_ hits: [SearchHit]) -> [String: PresentationKind] {
        guard let library else { return [:] }
        var kinds: [String: PresentationKind] = [:]
        for hit in hits where hit.kind == .presentation {
            if let id = UUID(uuidString: hit.id), let presentation = library.presentations[id] {
                kinds[hit.id] = presentation.kind
            }
        }
        return kinds
    }

    // MARK: - Mở

    /// Mở Bảng lệnh (`⌘K` hoặc bấm ô tìm) và ghi lúc bấm để đo thời gian mở.
    func openCommandPalette() {
        guard !isCommandPalettePresented else { return }
        commandPaletteRequestedAt = .now
        isCommandPalettePresented = true
    }

    /// Làm ấm Bảng lệnh khi thư viện vừa mở: nạp bảng tên sách, chuỗi đã dịch của lệnh, bộ gộp dấu và chạy thử một
    /// lần xếp hạng, để lần `⌘K` đầu tiên sau khi khởi động không chậm hơn các lần sau (đo trên Mac: 60 ms so với
    /// trung vị 36 ms).
    func warmUpCommandPalette() {
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            let ranker = PaletteRanker()
            let commands = AppEnvironment.paletteCommands()
            for sample in ["", "gi 3 16", "gi", "123", "xoa chu"] {
                let parse = sample.isEmpty ? nil : ranker.parser.parse(sample)
                _ = ranker.rank(
                    query: sample, scriptureParse: parse, scripture: paletteScriptureContext(for: parse), hits: [],
                    commands: commands, planItems: [], recents: settings.value.paletteRecents,
                    commandUsage: settings.value.paletteCommandUsage)
            }
            _ = await library?.search("chua", kinds: [.presentation, .media])
        }
    }

    // MARK: - Thực hiện

    /// `Enter` (`secondary == false`) hoặc `⌘Enter` trên một dòng (bảng hành động của đặc tả T1.10).
    func performPalette(_ row: PaletteRow, secondary: Bool, host: PaletteHost) -> PaletteOutcome {
        if secondary && !row.target.hasSecondaryAction {
            return .unavailable
        }
        let outcome: PaletteOutcome
        switch row.target {
        case .bookCompletion(let text):
            return .fill(text)
        case .command(let id):
            runPaletteCommand(id, host: host)
            settings.value.paletteCommandUsage = PaletteHistory.counting(id, in: settings.value.paletteCommandUsage)
            return .close
        case .scripture(let translation, let reference):
            outcome = performScripture(translation: translation, reference: reference, secondary: secondary)
        case .presentation(let id):
            outcome = performPresentation(id, secondary: secondary)
        case .media(let id):
            outcome = performMedia(id, secondary: secondary)
        case .planItem(let id):
            outcome = performPlanItem(id, secondary: secondary)
        case .look(let id):
            return setOutputLook(.program, lookID: id) ? .close : .unavailable
        case .planTemplate(let id):
            guard createPlan(fromTemplate: id) != nil else { return .unavailable }
            host.setMode(.live)
            return .close
        case .quickItem(let id):
            return runQuickItem(id) ? .close : .unavailable
        case .editQuickItem(let id):
            return openQuickCellEditor(id) ? .close : .unavailable
        case .lightScene(let id):
            guard lighting.sceneDirectory.scene(id) != nil else { return .unavailable }
            lighting.pressScene(id)
            return .close
        case .macro(let id):
            guard library?.macros[id] != nil else { return .unavailable }
            runMacroNow(id)
            return .close
        }
        if outcome == .close {
            host.setMode(.live)
            let title = row.detail.map { row.title + " " + $0 } ?? row.title
            let item = PaletteItem(target: row.target, title: title, subtitle: row.subtitle)
            settings.value.paletteRecents = PaletteHistory.recording(item, in: settings.value.paletteRecents)
        }
        return outcome
    }

    private func performScripture(translation: String?, reference: String, secondary: Bool) -> PaletteOutcome {
        guard let translation, show != nil else { return .unavailable }
        if secondary {
            appendToPlan(.scripture(PlanScriptureItem(reference: reference, translation: translation)))
            return .close
        }
        let source = LiveSource.scripture(translation: translation, reference: reference)
        guard let sequence = sequence(for: source), let first = SlideCards.firstEnabled(in: sequence) else {
            return .unavailable
        }
        send(.selectItem(source))
        send(.goLive(source, slideIndex: first))
        return .close
    }

    private func performPresentation(_ id: UUID, secondary: Bool) -> PaletteOutcome {
        guard library?.presentations[id] != nil, show != nil else { return .unavailable }
        if secondary {
            appendToPlan(.presentation(PlanPresentationItem(presentationID: id, arrangementID: nil)))
        } else {
            send(.selectItem(.presentation(id: id, arrangementID: nil)))
        }
        return .close
    }

    private func performMedia(_ id: MediaID, secondary: Bool) -> PaletteOutcome {
        guard let info = library?.media[id], show != nil else { return .unavailable }
        if secondary {
            let duration = info.duration.map { ($0 / 60).rounded(.up) * 60 }
            appendToPlan(.media(PlanMediaItem(mediaID: id, plannedDuration: duration)))
        } else {
            switch Self.paletteMediaRoute(info.kind) {
            case .playAudio:
                // Tệp âm thanh không có hình: phát ở lớp Âm thanh như bấm thẻ ở ngăn Âm thanh, không lên làm nền.
                guard content?.mediaURL(id) != nil else { return .unavailable }
                return playAudio(id, inPlaylist: nil, enqueue: false) ? .close : .unavailable
            case .background:
                // Chuỗi trang của media là một trang nền: lên màn là thay nền đang chiếu.
                send(.goLive(.media(id), slideIndex: 0))
            }
        }
        return .close
    }

    /// ↵ trên hàng media của Bảng lệnh: tệp âm thanh phát ở lớp Âm thanh, ảnh và video lên làm nền.
    enum PaletteMediaRoute: Equatable {
        case playAudio
        case background
    }

    nonisolated static func paletteMediaRoute(_ kind: MediaKind) -> PaletteMediaRoute {
        kind == .audio ? .playAudio : .background
    }

    private func performPlanItem(_ id: UUID, secondary: Bool) -> PaletteOutcome {
        guard let plan = activePlan, let item = plan.items.first(where: { $0.id == id }) else { return .unavailable }
        guard secondary else {
            selectPlanItem(item)
            return .close
        }
        let source = LiveSource.planItem(planID: plan.id, itemID: id)
        guard let sequence = sequence(for: source), let first = SlideCards.firstEnabled(in: sequence) else {
            return .unavailable
        }
        selectPlanItem(item)
        send(.goLive(source, slideIndex: first))
        return .close
    }

    private func runPaletteCommand(_ id: PaletteCommandID, host: PaletteHost) {
        switch id {
        case .clearAll: send(.clearAll)
        case .clearText: send(.clearLayer(.slide))
        case .clearBackground: send(.clearLayer(.background))
        case .toggleRehearsal: send(.setRehearsal(!(show?.state.isRehearsal ?? false)))
        case .toggleFreeze: send(.setFreeze(!(show?.state.isFrozen ?? false)))
        case .liveMode: host.setMode(.live)
        case .editorMode: host.setMode(.editor)
        case .newSong:
            createSong()
            host.setMode(.editor)
        case .importFiles:
            host.setMode(.editor)
            // Hộp chọn tệp mở sau khi Bảng lệnh đã đóng.
            Task { @MainActor [weak self] in
                guard let self else { return }
                EditorImport.choose(self)
            }
        case .openSettings: host.openSettings()
        case .identifyScreens: outputs.identifyScreens()
        // Mỗi cảnh một dòng, đích `.look(id:)`; không có dòng nào mang đích `.command(.setLook)`.
        case .setLook, .newPlanFromTemplate, .runQuickItem, .editQuickItem, .runMacro, .runLightScene: break
        case .releaseLightOverlays: lighting.releaseAllOverlays()
        case .toggleZoomSource: Task { await toggleZoomSource() }
        case .attachMainOutput: setMainOutputLive(true)
        case .detachMainOutput: setMainOutputLive(false)
        case .addCamera: Task { @MainActor [weak self] in await self?.chooseCamera() }
        case .startRecording: recording.startRecording()
        case .stopRecording: confirmStopRecording()
        case .toggleSharedOutputs: toggleSharedOutputs()
        case .disableAllOutputWarps: disableAllOutputWarps()
        case .testPatternGrid: Task { @MainActor [weak self] in self?.requestTestPattern(.grid, for: .program) }
        case .testPatternColorBars:
            Task { @MainActor [weak self] in self?.requestTestPattern(.colorBars, for: .program) }
        case .testPatternBorder: Task { @MainActor [weak self] in self?.requestTestPattern(.border, for: .program) }
        case .testPatternWhite: Task { @MainActor [weak self] in self?.requestTestPattern(.white, for: .program) }
        case .clearTestPatterns: clearTestPatterns()
        case .addMediaCue: Task { @MainActor [weak self] in self?.addMediaCueAtTransport() }
        case .editMediaCues: Task { @MainActor [weak self] in self?.editTransportMediaCues() }
        case .ledCountdownSlot1: setLedCountdown(slot: 1)
        case .ledCountdownSlot2: setLedCountdown(slot: 2)
        case .ledCountdownSlot3: setLedCountdown(slot: 3)
        case .ledCountdownSlot4: setLedCountdown(slot: 4)
        case .clearLedCountdown: setLedCountdown(slot: nil)
        case .toggleSongTranslation: toggleLiveSongTranslation()
        case .showZoomRibbon: setZoomRibbon(true)
        case .clearZoomRibbon: setZoomRibbon(false)
        case .clearRoomSpotlight: zoomMeeting.clearRoomSpotlight()
        case .toggleProgramAudio: nodes.toggleProgramAudio(self)
        case .textMotionTheme: setLiveTextMotion(.theme)
        case .textMotionOff: setLiveTextMotion(.off)
        case .textMotionRise: setLiveTextMotion(.fixed(TextMotion(kind: .rise, pace: liveTextMotionPace)))
        case .textMotionFocus: setLiveTextMotion(.fixed(TextMotion(kind: .focus, pace: liveTextMotionPace)))
        case .textMotionSweep: setLiveTextMotion(.fixed(TextMotion(kind: .sweep, pace: liveTextMotionPace)))
        case .toggleBroadcastBlurCamera: toggleBroadcastBlurCamera()
        case .toggleBroadcastSendInputs: setBroadcastSendInputs(!settings.value.broadcastSendInputs)
        case .toggleZoomBackdrop: setZoomBackdrop(!settings.value.zoomBackdrop)
        case .handOverToStandby: nodes.standby.requestHandover(self)
        // Hộp Chỉnh hình mở sau khi Bảng lệnh đã đóng.
        case .adjustInputSource: Task { @MainActor [weak self] in self?.openAdjustForLiveInput() }
        case .detachLiveSlideBackground: detachLiveSlideBackground()
        case .editTheme:
            if let id = editingPresentation?.themeID ?? library?.info.defaultThemeID { host.openThemeEditor(id) }
        case .addBuiltInGeneratedBackgrounds:
            Task { @MainActor [weak self] in await self?.addBuiltInGeneratedBackgrounds() }
        // Hộp nhập mở sau khi Bảng lệnh đã đóng.
        case .setCountdown: Task { @MainActor [weak self] in self?.askCountdown() }
        case .toggleCountdown: toggleCountdown()
        case .resetCountdown: send(.resetTimer(StageLayout.countdownSlot))
        case .sendStageMessage: Task { @MainActor [weak self] in self?.askStageMessage() }
        case .clearStageMessage: send(.setStageMessage(nil))
        case .flashStageMessage: toggleStageMessageFlash()
        case .stageTextLarger: adjustStageText(by: 0.1)
        case .stageTextSmaller: adjustStageText(by: -0.1)
        case .cycleStageZoom: Task { await cycleStageZoom() }
        case .toggleBackgroundVideoPause: toggleMediaPause(on: .background)
        case .toggleClipVideoPause: toggleMediaPause(on: .clip)
        case .toggleOverlayVideoPause: toggleMediaPause(on: .overlay)
        case .toggleLock: toggleShowLock()
        case .runPreflight: preflight.runFull(self)
        case .toggleAutoAdvancePause: toggleAutoAdvancePause()
        case .toggleSlideActions: setRunSlideActions(!runsSlideActions)
        case .newPreServiceLoop: Task { @MainActor [weak self] in self?.beginPreServiceLoop() }
        case .manageMacros: Task { @MainActor [weak self] in self?.openMacroManager() }
        case .saveLiveAsMacro: Task { @MainActor [weak self] in self?.openMacroCapture() }
        }
    }
}

extension AppEnvironment {
    /// Nguồn để chỉnh hình từ ⌘K: nguồn đang ghim làm Nền, không thì camera chính, không thì nguồn đầu tiên. Chưa có
    /// nguồn nào thì không làm gì (lệnh vẫn hiện, như các lệnh khác không có đích).
    func openAdjustForLiveInput() {
        let list = captureSources.list
        let pinned = show?.state.pinnedInput.flatMap { list[$0.id] != nil ? $0.id : nil }
        guard let id = pinned ?? list.mainCameraID ?? list.sources.first?.id else { return }
        captureSources.openAdjust(id)
    }
}
