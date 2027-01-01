import Foundation

/// Lưu những gì đang chiếu thành các bước Thao tác nhanh (TD.10, Phuoc chọn 2A 2027-01-01, mẫu
/// `design/macro-slide-capture.html`). Phần thuần: đọc ``ShowState`` và nội dung, trả danh sách phần chọn được; người
/// điều khiển bỏ tích phần không muốn lặp lại rồi ``steps(including:clearEmpty:)`` dựng bước theo thứ tự chạy.
public struct MacroCapture: Sendable, Equatable {
    /// Một phần lấy được từ đang chiếu.
    public enum Part: Sendable, Hashable {
        /// Cảnh của một đầu ra.
        case look(OutputTarget)
        case slide
        case background
        case clip
        case overlay
        case audio
        /// Nguồn vào đang ở lớp Zoom.
        case zoom
        /// Lời nhắn trên màn hình nhắc.
        case stageMessage
    }

    /// Một dòng của bảng chọn.
    public struct Entry: Sendable, Equatable, Identifiable {
        public var part: Part
        /// Các bước của phần này (một bước, trừ khi ghi rõ).
        public var steps: [SlideAction]
        /// Tích sẵn: nguồn trực tiếp (Zoom) và lời nhắn một lần thì tắt sẵn.
        public var isDefaultOn: Bool
        public var id: Part { part }
    }

    /// Thứ đang chiếu mà không lưu được, hiện mờ kèm lý do.
    public enum Unavailable: Sendable, Hashable {
        /// Câu Kinh Thánh gõ tay hay media chiếu thẳng: chưa là trang trong Thư viện.
        case liveNotInLibrary
        /// Đồng hồ đang chạy: giờ đang chạy không lặp lại được.
        case runningTimers
    }

    public var entries: [Entry]
    public var unavailable: [Unavailable]
    /// Lớp đang trống mà bấm lại sẽ xoá (Clip, Lớp phủ) hay nhạc sẽ dừng, khi bật "Xoá lớp đang trống".
    public var emptyParts: [Part]

    /// Có gì để lưu không.
    public var isEmpty: Bool { entries.isEmpty }

    /// Đọc đang chiếu. Bước dọn lớp Âm thanh mờ dần theo cài đặt mờ khi dừng nhạc.
    @MainActor
    public static func capture(state: ShowState, provider: any ShowContentProvider) -> MacroCapture {
        var entries: [Entry] = []
        var unavailable: [Unavailable] = []
        var empty: [Part] = []
        for target in OutputTarget.allCases {
            if let look = state.looks[target], provider.look(look) != nil {
                entries.append(Entry(part: .look(target), steps: [.setLook(target, lookID: look)], isDefaultOn: true))
            }
        }
        if let live = state.live {
            if let step = slideStep(live, provider: provider) {
                entries.append(Entry(part: .slide, steps: [step], isDefaultOn: true))
            } else {
                unavailable.append(.liveNotInLibrary)
            }
        }
        if let id = state.backgroundOverride {
            entries.append(Entry(part: .background, steps: [.setLayerMedia(.background, id)], isDefaultOn: true))
        }
        if let id = state.clipMedia {
            entries.append(Entry(part: .clip, steps: [.setLayerMedia(.clip, id)], isDefaultOn: true))
        } else {
            empty.append(.clip)
        }
        if let id = state.overlayMedia {
            entries.append(Entry(part: .overlay, steps: [.setLayerMedia(.overlay, id)], isDefaultOn: true))
        } else if state.layers[.overlay] == nil {
            empty.append(.overlay)
        }
        if let audio = state.audio, audio.fadeOutUntil == nil {
            entries.append(
                Entry(part: .audio, steps: [.playAudio(audio.mediaID, loop: audio.loop)], isDefaultOn: true))
        } else {
            empty.append(.audio)
        }
        if case .input(let ref)? = state.layers[.zoom] {
            entries.append(Entry(part: .zoom, steps: [.setInputLive(ref.id, true)], isDefaultOn: false))
        }
        if let message = state.stageMessage, !message.isEmpty {
            entries.append(Entry(part: .stageMessage, steps: [.setStageMessage(message)], isDefaultOn: false))
        }
        if state.timers.values.contains(where: \.isRunning) {
            unavailable.append(.runningTimers)
        }
        return MacroCapture(
            entries: entries, unavailable: unavailable, emptyParts: empty, audioFade: state.settings.audioFadeDuration)
    }

    /// Bước theo thứ tự chạy: Cảnh, trang, Nền, Clip, Lớp phủ, Âm thanh, Zoom, lời nhắn; phần trống (khi `clearEmpty`)
    /// đứng đúng chỗ của lớp đó. Cắt còn ``Macro/maxSteps``.
    public func steps(including parts: Set<Part>, clearEmpty: Bool) -> [SlideAction] {
        let order: [Part] =
            OutputTarget.allCases.map { Part.look($0) } + [
                .slide, .background, .clip, .overlay, .audio, .zoom, .stageMessage,
            ]
        // Không tích phần nào đang lên thì không có gì để lưu: chỉ còn bước dọn lớp trống thì nút Lưu phải tắt.
        guard entries.contains(where: { parts.contains($0.part) }) else { return [] }
        var result: [SlideAction] = []
        for part in order {
            if let entry = entries.first(where: { $0.part == part }) {
                if parts.contains(part) {
                    result += entry.steps
                }
            } else if clearEmpty, emptyParts.contains(part) {
                switch part {
                case .clip: result.append(.clearLayer(.clip))
                case .overlay: result.append(.clearLayer(.overlay))
                case .audio: result.append(.stopAudio(fade: audioFade))
                default: break
                }
            }
        }
        return Array(result.prefix(Macro.maxSteps))
    }

    /// Giờ gắn vào tên gợi ý, luôn dạng 24 giờ "HH:mm" (không theo kiểu 12 giờ của máy, vì tiếng Anh thiếu AM/PM thì
    /// đọc sai giờ).
    public static func timeLabel(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        return (hour < 10 ? "0" : "") + "\(hour):" + (minute < 10 ? "0" : "") + "\(minute)"
    }

    /// Phần tích sẵn.
    public var defaultParts: Set<Part> {
        Set(entries.filter(\.isDefaultOn).map(\.part))
    }

    public init(entries: [Entry], unavailable: [Unavailable], emptyParts: [Part], audioFade: Double = 0) {
        self.entries = entries
        self.unavailable = unavailable
        self.emptyParts = emptyParts
        self.audioFade = audioFade
    }

    private var audioFade: Double

    /// Trang đang chiếu thành bước "Đưa trang lên": trang phải thuộc một bài hay tài liệu trong Thư viện (kể cả khi
    /// chiếu qua mục chương trình), và còn trong bài đó.
    @MainActor
    static func slideStep(_ live: LivePosition, provider: any ShowContentProvider) -> SlideAction? {
        let document: UUID?
        switch live.source {
        case .presentation(let id, _):
            document = id
        case .planItem:
            let slides = provider.sequence(for: live.source)?.slides ?? []
            document = slides.first { $0.slide.id == live.slideID }?.presentationID
        case .scripture, .media:
            document = nil
        }
        guard let document,
            let slides = provider.sequence(for: .presentation(id: document, arrangementID: nil))?.slides,
            slides.contains(where: { $0.slide.id == live.slideID })
        else {
            return nil
        }
        return .showSlide(document: document, slideID: live.slideID)
    }
}
