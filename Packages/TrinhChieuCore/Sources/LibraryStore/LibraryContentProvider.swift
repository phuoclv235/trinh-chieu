import CoreModel
import Foundation
import Scripture

/// Nguồn nội dung thật cho `ShowController` và `SceneResolver`: đọc `LibraryStore` và các bản dịch Kinh Thánh đã mở.
///
/// Chuỗi trang được lưu đệm theo nguồn. Đệm của một nguồn bị xoá khi một ``LibraryChange`` chạm vào id mà chuỗi đó
/// dựa vào (bộ trình chiếu, chương trình, mục, mẫu trình bày, thông tin thư viện, media). Thứ tự đúng khi nối với
/// controller: gọi ``libraryDidChange(_:)`` trước, rồi mới gửi `ShowCommand.contentDidChange`; ``startObserving(_:)``
/// làm sẵn việc này.
///
/// Bản dịch Kinh Thánh mở bất đồng bộ qua `BibleStore`, rồi đăng ký bằng ``register(_:)`` để tra đồng bộ (dưới 1 ms).
@MainActor public final class LibraryContentProvider: ShowContentProvider {
    public let store: LibraryStore
    /// Khung vẽ đặt cho từng đầu ra (Cài đặt, Đầu ra), áp cho bố cục dựng sẵn. Thiếu khoá là khung vẽ của mẫu.
    public var outputCanvases: [OutputTarget: PixelSize] = [:]

    /// Mẫu dùng khi thư viện không còn mẫu nào. Mã cố định để lớp nền lấy từ mẫu này không đổi `contentID`.
    static let fallbackTheme = Theme.fallback(id: UUID(hashing: "theme:fallback"))

    private let parser: ReferenceParser
    private let builder: ScriptureSlideBuilder
    private let log: any LogSink
    /// Bản dịch đã mở, khoá theo mã viết thường.
    private var translations: [String: BibleTranslation] = [:]
    private var cache: [LiveSource: CacheEntry] = [:]
    private var observation: Task<Void, Never>?
    /// Lỗi đã ghi log, để nhịp mỗi giây của màn hình nhắc không ghi lặp lại.
    private var reportedProblems: Set<String> = []
    /// Bảng tra ngược mã trang sang mã bộ trình chiếu, dựng lười ở lần tra đầu, bỏ khi thư viện đổi.
    private var slideOwners: [UUID: UUID]?

    public init(
        store: LibraryStore, translations: [BibleTranslation] = [], catalog: BookCatalog = .standard,
        log: any LogSink = NullLogSink()
    ) {
        self.store = store
        self.parser = ReferenceParser(catalog: catalog)
        self.builder = ScriptureSlideBuilder(catalog: catalog)
        self.log = log
        for translation in translations {
            self.translations[Self.key(translation.info.code)] = translation
        }
    }

    public func outputCanvas(for target: OutputTarget) -> PixelSize? {
        outputCanvases[target]
    }

    /// Vùng xem chính của từng đầu ra (TB.4, Cài đặt, Đầu ra). Thiếu khoá là không có phần khuất.
    public var viewingAreas: [OutputTarget: ViewingArea] = [:]

    public func viewingArea(for target: OutputTarget) -> ViewingArea {
        viewingAreas[target] ?? .full
    }

    public func look(_ id: UUID) -> OutputLook? {
        store.looks[id]
    }

    /// Nguồn vào đang có trên máy cùng vùng cắt, do ứng dụng đặt (TZ.3).
    public var inputs: [InputSourceID: InputRef] = [:]

    public func inputRef(for id: InputSourceID) -> InputRef? {
        inputs[id]
    }

    /// Mã thật các camera bật "Tách nền" trên máy này (TV.5), do ứng dụng đặt từ ``InputSourceList``.
    public var cutoutCameras: Set<InputSourceID> = []

    /// Danh mục Cảnh đèn sống (TL.8): ứng dụng gắn vào mảng Đèn. `nil` là máy không có mảng Đèn.
    public var lightSceneSource: (@MainActor () -> LightSceneDirectory)?

    public func lightSceneDirectory() -> LightSceneDirectory {
        lightSceneSource?() ?? .unavailable
    }

    /// Hiệu ứng chữ ghi đè cả buổi (TE.1): "Theo mẫu", "Tắt" hay một kiểu cho mọi trang. Lưu theo máy ở cài đặt ứng
    /// dụng; người gọi gửi `ShowCommand.contentDidChange` sau khi đổi để trang đang chiếu dựng lại.
    public var textMotionChoice: TextMotionChoice = .theme
    public var broadcastOverrides = BroadcastOverrides()

    /// Bí danh (`camera-main`) đổi ra mã thật qua ``inputs`` trước khi tra.
    public func allowsCutout(_ id: InputSourceID) -> Bool {
        cutoutCameras.contains(inputs[id]?.id ?? id)
    }

    /// Mã các Nguồn bắt hình chụp phần mềm họp (cửa sổ Zoom…): hình gửi Zoom luôn bỏ chúng.
    public var meetingCaptures: Set<InputSourceID> = []
    /// Mã thật các nguồn bật Khoá màu (P7): không đục.
    public var keyedInputs: Set<InputSourceID> = []

    public func isKeyed(_ id: InputSourceID) -> Bool {
        keyedInputs.contains(inputs[id]?.id ?? id)
    }

    public func carriesMeeting(_ id: InputSourceID) -> Bool {
        meetingCaptures.contains(id)
    }

    // MARK: - Bản dịch

    /// Mã bản dịch thứ hai khi chiếu Kinh Thánh song ngữ (ví dụ `kjv`): câu của bản này hiện dưới câu của bản
    /// đang chiếu. `nil`, trùng bản đang chiếu hoặc chưa mở: chiếu một bản như cũ. Đổi giá trị thì xoá đệm Kinh
    /// Thánh; người gọi gửi `ShowCommand.contentDidChange` để màn dựng lại.
    public var bilingualTranslation: String? {
        didSet {
            guard oldValue != bilingualTranslation else { return }
            cache = cache.filter { $0.value.translation == nil }
        }
    }

    /// Mẫu chữ khi chiếu (Phuoc 2026-12-20, mẫu `design/theme-edit.html` trạng thái `live*`): một kiểu chữ áp cho ô
    /// lời chính (ô mẫu Thân) của mọi trang đang chiếu, để các bài trông đồng nhất. Chỉ đổi chuỗi trang đưa ra đầu ra
    /// và bản xem trước, không sửa bài trong thư viện. `nil` là "Theo từng bài". Đổi giá trị thì xoá đệm; người gọi gửi
    /// `ShowCommand.contentDidChange` để màn dựng lại.
    public var liveTextStyle: LiveTextStyle? {
        didSet {
            guard oldValue != liveTextStyle else { return }
            cache.removeAll()
        }
    }

    /// Thêm hoặc thay một bản dịch; xoá đệm Kinh Thánh của mã đó (cả mọi chuỗi Kinh Thánh nếu là bản song ngữ).
    public func register(_ translation: BibleTranslation) {
        let code = Self.key(translation.info.code)
        translations[code] = translation
        let secondary = bilingualTranslation.map(Self.key)
        cache = cache.filter { $0.value.translation != code && ($0.value.translation == nil || secondary != code) }
        reportedProblems.removeAll()
    }

    /// Chữ các câu của địa chỉ `reference` trong bản dịch `code` đã mở, nối bằng dấu cách (bối cảnh cho bộ dịch).
    /// `nil` khi chưa mở bản dịch, không hiểu địa chỉ hoặc không tra được.
    public func verseText(_ reference: String, translation code: String) -> String? {
        guard let translation = translations[Self.key(code)], case .reference(let parsed) = parser.parse(reference),
            let verses = try? translation.verses(parsed), !verses.isEmpty
        else { return nil }
        return verses.map { $0.text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .joined(separator: " ")
    }

    /// Bỏ một bản dịch (ví dụ khi xoá khỏi thư viện); xoá đệm Kinh Thánh của mã đó.
    public func unregisterTranslation(code: String) {
        let code = Self.key(code)
        translations[code] = nil
        let secondary = bilingualTranslation.map(Self.key)
        cache = cache.filter { $0.value.translation != code && ($0.value.translation == nil || secondary != code) }
        reportedProblems.removeAll()
    }

    // MARK: - Thay đổi thư viện

    /// Xoá đệm của mọi nguồn dựa vào id trong `change`.
    public func libraryDidChange(_ change: LibraryChange) {
        slideOwners = nil
        cache = cache.filter { _, entry in
            entry.documentIDs.isDisjoint(with: change.documentIDs) && entry.mediaIDs.isDisjoint(with: change.mediaIDs)
        }
    }

    /// Nghe ``LibraryStore/changes``: mỗi thay đổi xoá đệm liên quan rồi mới gọi `onChange` (nơi gửi
    /// `ShowCommand.contentDidChange`). Gọi lại thì thay lần nghe cũ.
    public func startObserving(_ onChange: @escaping @MainActor (LibraryChange) -> Void = { _ in }) {
        observation?.cancel()
        let stream = store.changes
        observation = Task { [weak self] in
            for await change in stream {
                guard let self else {
                    return
                }
                self.libraryDidChange(change)
                onChange(change)
            }
        }
    }

    public func stopObserving() {
        observation?.cancel()
        observation = nil
    }

    /// Số nguồn đang có trong đệm. Dùng cho test.
    var cachedSourceCount: Int { cache.count }

    // MARK: - ShowContentProvider

    public func plan(_ id: UUID) -> ServicePlan? {
        store.plans[id]
    }

    public func presentation(_ id: UUID) -> Presentation? {
        store.presentations[id]
    }

    /// Nhịp trang của bộ trình chiếu (TA.6); nhịp mà bản nhạc không còn trong thư viện bị bỏ (không tự bật).
    public func pageTimings(for presentationID: UUID) -> [PageTimingTrack] {
        store.pageTimings(for: presentationID).filter { store.pageTimingHasMedia($0) }
    }

    public func macro(_ id: UUID) -> Macro? {
        store.macros[id]
    }

    /// Tra qua bảng ngược dựng một lần cho cả thư viện; ``libraryDidChange(_:)`` bỏ bảng để dựng lại. Kết quả trong
    /// bảng được kiểm lại với bản đang có trong kho, nên một lần lưu chưa kịp báo thay đổi không làm trả về chủ cũ.
    public func presentationID(containingSlide slideID: UUID) -> UUID? {
        if let slideOwners {
            guard let owner = slideOwners[slideID] else {
                return nil
            }
            if store.presentations[owner]?.location(ofSlide: slideID) != nil {
                return owner
            }
        }
        var owners: [UUID: UUID] = [:]
        // Duyệt theo mã cho kết quả tất định khi hai bộ (hiếm) có cùng mã trang.
        for presentation in store.presentations.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            for group in presentation.groups {
                for slide in group.slides where owners[slide.id] == nil {
                    owners[slide.id] = presentation.id
                }
            }
        }
        slideOwners = owners
        return owners[slideID]
    }

    /// Bảng tra ngược đang có. Dùng cho test.
    var hasSlideOwners: Bool { slideOwners != nil }

    public func theme(_ id: UUID?) -> Theme {
        if let id, let theme = store.themes[id] {
            return theme
        }
        if let id = store.info.defaultThemeID, let theme = store.themes[id] {
            return theme
        }
        // Mẫu mặc định bị xoá: lấy mẫu có mã nhỏ nhất cho ổn định giữa các lần gọi.
        return store.themes.values.min { $0.id.uuidString < $1.id.uuidString } ?? Self.fallbackTheme
    }

    public func mediaURL(_ id: MediaID) -> URL? {
        store.mediaURL(id)
    }

    public func mediaInfo(_ id: MediaID) -> MediaAssetInfo? {
        store.media[id]
    }

    public func generatedBackground(_ id: MediaID) -> GeneratedBackground? {
        store.generatedBackgrounds[id]
    }

    /// Thiết bị ngoài của máy (N11.5, `AppSettings.externalDevices`): Kiểm tra trước buổi nhóm báo hành động trỏ tới
    /// thiết bị không có trên máy này.
    public var externalDevices: [UUID: ExternalDevice] = [:]

    public func externalDevice(_ id: UUID) -> ExternalDevice? {
        externalDevices[id]
    }

    public func sequence(for source: LiveSource) -> SlideSequence? {
        if let entry = cache[source] {
            return entry.sequence
        }
        guard var entry = makeEntry(for: source) else {
            return nil
        }
        if let liveTextStyle, liveTextStyle.applies(toScripture: entry.translation != nil) {
            entry.sequence = liveTextStyle.applied(to: entry.sequence, theme: theme(entry.sequence.themeID))
        }
        cache[source] = entry
        return entry.sequence
    }

    // MARK: - Dựng chuỗi

    private func makeEntry(for source: LiveSource) -> CacheEntry? {
        switch source {
        case .presentation(let id, let arrangementID):
            // Không chọn thứ tự hát là trang gốc (Phuoc 2026-12-30): chỉ chọn thứ tự mới nhân bản đoạn.
            return presentationEntry(
                id, arrangementID: arrangementID ?? Arrangement.originalOrderID, themeID: nil, source: source)
        case .scripture(let translation, let reference):
            return scriptureEntry(translation: translation, reference: reference, themeID: nil, source: source)
        case .media(let id):
            return mediaEntry(id, source: source)
        case .planItem(let planID, let itemID):
            guard let item = store.plans[planID]?.items.first(where: { $0.id == itemID }) else {
                return nil
            }
            var entry: CacheEntry?
            switch item {
            case .header, .note:
                return nil
            case .presentation(let value):
                let order = store.presentations[value.presentationID].map { value.sequenceArrangementID(in: $0) }
                entry = presentationEntry(
                    value.presentationID, arrangementID: order ?? value.arrangementID, themeID: value.themeID,
                    source: source)
            case .scripture(let value):
                entry = scriptureEntry(
                    translation: value.translation, reference: value.reference, themeID: value.themeID, source: source)
            case .media(let value):
                entry = planMediaEntry(value, source: source)
            }
            entry?.documentIDs.formUnion([planID, itemID])
            return entry
        }
    }

    /// Bộ trình chiếu: mẫu theo ưu tiên mục chương trình > bộ trình chiếu > mặc định thư viện.
    private func presentationEntry(
        _ id: UUID, arrangementID: UUID?, themeID override: UUID?, source: LiveSource
    ) -> CacheEntry? {
        guard let presentation = store.presentations[id] else {
            return nil
        }
        let themeID = override ?? presentation.themeID ?? store.info.defaultThemeID
        let sequence = SlideSequence(
            presentation: presentation, source: source, arrangementID: arrangementID, themeID: themeID)
        var ids: Set<UUID> = [id, store.info.id]
        ids.formUnion([override, presentation.themeID, store.info.defaultThemeID].compactMap { $0 })
        return CacheEntry(sequence: sequence, documentIDs: ids)
    }

    /// Kinh Thánh: phân tích lại địa chỉ, tra bản dịch, chia trang theo thiết lập Kinh Thánh của mẫu đang áp
    /// (mục chương trình đè, không thì mẫu Kinh Thánh mặc định của thư viện).
    private func scriptureEntry(
        translation code: String, reference: String, themeID override: UUID?, source: LiveSource
    ) -> CacheEntry? {
        let key = Self.key(code)
        guard let translation = translations[key] else {
            report(UIText.s("Chưa mở bản dịch %@ để chiếu %@.", "\(code)", "\(reference)"))
            return nil
        }
        guard case .reference(let parsed) = parser.parse(reference) else {
            report(UIText.s("Không hiểu địa chỉ câu \"%@\".", "\(reference)"))
            return nil
        }
        let themeID = override ?? store.info.defaultScriptureThemeID ?? store.info.defaultThemeID
        let theme = self.theme(themeID)
        let verses: [Verse]
        do {
            verses = try translation.verses(parsed)
        } catch {
            report(UIText.s("Không tra được %@ (%@): %@", "\(reference)", "\(code)", "\(error)"))
            return nil
        }
        let options = ScriptureLayoutOptions(settings: theme.scripture)
        var secondary: [Verse] = []
        if let second = bilingualTranslation.map(Self.key), second != key, let other = translations[second] {
            // Bản thứ hai lỗi hay thiếu câu: chiếu bản chính như cũ, không làm hỏng trang.
            secondary = (try? other.verses(parsed)) ?? []
        }
        let slides = builder.slides(
            for: parsed, verses: verses, translation: translation.info, options: options, secondary: secondary)
        let place = ReferenceFormatter.format(parsed.ranges, catalog: builder.catalog, dash: "–")
        let title = "\(place) (\(translation.info.displayAbbreviation))"
        let sequence = SlideSequence(
            source: source, title: title, themeID: themeID,
            slides: slides.enumerated().map { index, slide in
                SequencedSlide(slide: slide, groupID: nil, groupLabel: nil, indexInGroup: index, presentationID: nil)
            })
        var ids: Set<UUID> = [store.info.id, theme.id]
        ids.formUnion([override, store.info.defaultScriptureThemeID, store.info.defaultThemeID].compactMap { $0 })
        return CacheEntry(sequence: sequence, documentIDs: ids, translation: key)
    }

    /// Media đơn: một trang, nền là media đó, không có chữ.
    private func mediaEntry(_ id: MediaID, source: LiveSource) -> CacheEntry? {
        guard let info = store.media[id] else {
            return nil
        }
        let sequence = SlideSequence(media: id, source: source, title: info.originalName)
        return CacheEntry(sequence: sequence, documentIDs: [store.info.id], mediaIDs: [id])
    }

    /// Mục media của chương trình: như media bấm từ Thư viện, cộng "Sang mục kế khi phát hết" (T1.19 PR 3b).
    private func planMediaEntry(_ item: PlanMediaItem, source: LiveSource) -> CacheEntry? {
        guard let info = store.media[item.mediaID] else {
            return nil
        }
        let sequence = SlideSequence(
            planMedia: item, source: source, title: info.originalName, kind: info.kind, duration: info.duration)
        return CacheEntry(sequence: sequence, documentIDs: [store.info.id], mediaIDs: [item.mediaID])
    }

    private func report(_ message: String) {
        if reportedProblems.insert(message).inserted {
            log.log(.warning, message, category: "LibraryContentProvider", module: .lib)
        }
    }

    private static func key(_ code: String) -> String {
        code.lowercased()
    }
}

/// Chuỗi đã dựng cùng các id nó dựa vào.
/// Kiểu chữ chung áp khi chiếu (``LibraryContentProvider/liveTextStyle``).
public struct LiveTextStyle: Sendable, Equatable {
    /// Kiểu chữ đầy đủ của Mẫu chữ đang chọn.
    public var style: TextStyle
    /// Áp cho lời bài hát và bộ trình chiếu khác.
    public var lyrics: Bool
    /// Áp cho đoạn Kinh Thánh.
    public var scripture: Bool

    public init(style: TextStyle, lyrics: Bool = true, scripture: Bool = false) {
        self.style = style
        self.lyrics = lyrics
        self.scripture = scripture
    }

    public func applies(toScripture isScripture: Bool) -> Bool {
        isScripture ? scripture : lyrics
    }

    /// Thay phần đè kiểu chữ của mọi ô lời chính (ô mẫu Thân) bằng phần đè đưa ô về đúng `style` trên nền ô Thân
    /// của `theme`. Ô tự do, tiêu đề, địa chỉ câu giữ nguyên; vị trí, khung ô không đổi.
    public func applied(to sequence: SlideSequence, theme: Theme) -> SlideSequence {
        let base = theme.slots.body.style
        let override = TextStyleOverride(matching: style, base: base)
        var sequence = sequence
        for index in sequence.slides.indices {
            var slide = sequence.slides[index].slide
            for elementIndex in slide.elements.indices {
                guard case .text(var element) = slide.elements[elementIndex], element.slot == .body else { continue }
                element.style = override.isEmpty ? nil : override
                slide.elements[elementIndex] = .text(element)
            }
            sequence.slides[index].slide = slide
        }
        return sequence
    }
}

private struct CacheEntry {
    var sequence: SlideSequence
    var documentIDs: Set<UUID>
    var mediaIDs: Set<MediaID> = []
    /// Mã bản dịch (viết thường) với chuỗi Kinh Thánh.
    var translation: String?
}
