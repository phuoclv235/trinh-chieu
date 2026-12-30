import Foundation

/// Chuỗi trang phẳng của một nguồn, theo đúng thứ tự chiếu.
public struct SlideSequence: Sendable, Equatable {
    public var source: LiveSource
    public var title: String
    /// Mẫu đã giải theo ưu tiên: mục chương trình > bộ trình chiếu > mặc định thư viện (`nil`).
    public var themeID: UUID?
    public var slides: [SequencedSlide]

    public init(source: LiveSource, title: String, themeID: UUID? = nil, slides: [SequencedSlide]) {
        self.source = source
        self.title = title
        self.themeID = themeID
        self.slides = slides
    }

    /// Chuỗi phẳng của một bộ trình chiếu theo thứ tự hát `arrangementID` (xem `Presentation.orderedGroups`). Bài tắt
    /// song ngữ (``Presentation/translationHidden``): trang song ngữ chỉ còn lời chính, nên mọi đầu ra, bản xem trước,
    /// màn nhắc, camera, trang hội chúng đều hiện như nhau. Bộ dịch không dùng lời bài hát làm bối cảnh nên không mất gì.
    public init(presentation: Presentation, source: LiveSource, arrangementID: UUID?, themeID: UUID?) {
        var slides: [SequencedSlide] = []
        let hidesTranslation = presentation.kind == .song && presentation.translationHidden
        for group in presentation.orderedGroups(arrangementID: arrangementID) {
            for (index, slide) in group.slides.enumerated() {
                var item = SequencedSlide(
                    slide: slide, groupID: group.id, groupLabel: group.label, indexInGroup: index,
                    presentationID: presentation.id
                )
                if hidesTranslation {
                    item.slide = BilingualLyrics.withoutTranslation(slide)
                }
                slides.append(item)
            }
        }
        self.init(source: source, title: presentation.title, themeID: themeID, slides: slides)
    }

    /// Chuỗi một trang có nền là media `id`, không có chữ.
    public init(media id: MediaID, source: LiveSource, title: String, loop: Bool = false) {
        let slide = Slide(id: id.contentUUID, background: .media(id, loop: loop))
        let item = SequencedSlide(slide: slide, groupID: nil, groupLabel: nil, indexInGroup: 0, presentationID: nil)
        self.init(source: source, title: title, slides: [item])
    }

    /// Trần chờ khi chưa đọc được thời lượng video của mục "Sang mục kế": tín hiệu hết video của bộ phát tới trước.
    public static let planMediaUnknownCeiling: Double = 3_600

    /// Chuỗi một trang của mục media trong chương trình (chiếu thay trang). Mục bật "Sang mục kế" (``PlanMediaItem/
    /// advanceOnEnd``) và media là video: trang tự sang mục kế khi video phát hết (T1.19 PR 3b), trần chờ là thời lượng
    /// cộng ``PreServiceLoop/videoCeilingMargin`` giây (chưa biết thời lượng: ``planMediaUnknownCeiling``). Mục có lớp
    /// chiếu riêng (``PlanMediaItem/layer``) không thay trang nên không tự sang.
    public init(planMedia item: PlanMediaItem, source: LiveSource, title: String, kind: MediaKind?, duration: Double?) {
        self.init(media: item.mediaID, source: source, title: title)
        guard item.advanceOnEnd == true, item.layer == nil, kind == .video, var first = slides.first else {
            return
        }
        let range = SlideAction.autoAdvanceRange
        var ceiling = Self.planMediaUnknownCeiling
        if let duration, duration.isFinite, duration > 0 {
            ceiling = duration + PreServiceLoop.videoCeilingMargin
        }
        ceiling = min(max(ceiling, range.lowerBound), range.upperBound)
        first.slide.setActions([.autoAdvance(after: ceiling, then: .nextItem, onMediaEnd: true)])
        slides[0] = first
    }

    /// Chỉ số của trang có `slideID`, `nil` nếu không còn.
    public func index(ofSlide slideID: UUID) -> Int? {
        slides.firstIndex { $0.slide.id == slideID }
    }

    /// Chỉ số của vị trí đang chiếu. Một trang có thể lặp lại trong chuỗi (điệp khúc hát lại), nên ưu tiên
    /// `slideIndex` khi trang ở đó vẫn đúng là `slideID`; không thì lấy lần xuất hiện của `slideID` gần `slideIndex`
    /// nhất (bằng nhau thì lần trước). Sửa thứ tự hát hay bật tắt Chiếu theo thứ tự khi đang chiếu: phủ cam ở lại
    /// đúng lần hát gần chỗ cũ, không nhảy về điệp khúc đầu bài.
    public func index(of live: LivePosition) -> Int? {
        if slides.indices.contains(live.slideIndex), slides[live.slideIndex].slide.id == live.slideID {
            return live.slideIndex
        }
        var best: Int?
        for index in slides.indices where slides[index].slide.id == live.slideID {
            guard let current = best else {
                best = index
                continue
            }
            if abs(index - live.slideIndex) < abs(current - live.slideIndex) {
                best = index
            }
        }
        return best
    }
}

/// Một trang trong chuỗi, kèm vị trí của nó trong bộ trình chiếu.
public struct SequencedSlide: Sendable, Equatable {
    public var slide: Slide
    public var groupID: UUID?
    public var groupLabel: GroupLabel?
    public var indexInGroup: Int
    public var presentationID: UUID?
    public init(slide: Slide, groupID: UUID?, groupLabel: GroupLabel?, indexInGroup: Int, presentationID: UUID?) {
        self.slide = slide
        self.groupID = groupID
        self.groupLabel = groupLabel
        self.indexInGroup = indexInGroup
        self.presentationID = presentationID
    }
}
