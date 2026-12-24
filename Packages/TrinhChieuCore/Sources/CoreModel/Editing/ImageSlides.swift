import Foundation

/// Một ảnh sẽ thành một trang chiếu (TN.1): media đã nhập và tên trang.
public struct ImageSlideSource: Sendable, Hashable {
    public var mediaID: MediaID
    public var label: String?

    public init(mediaID: MediaID, label: String? = nil) {
        self.mediaID = mediaID
        self.label = label
    }
}

extension Slide {
    /// Trang chỉ có một ảnh: nền đen, phần tử ảnh `fit` phủ khung vẽ (không méo, không cắt).
    public static func image(_ source: ImageSlideSource, canvasSize: PixelSize) -> Slide {
        let frame = PixelRect(x: 0, y: 0, width: canvasSize.width, height: canvasSize.height)
        return Slide(
            label: source.label, background: .color(.black),
            elements: [.image(ImageElement(frame: frame, mediaID: source.mediaID, fit: .fit))])
    }
}

extension Presentation {
    /// Bộ trình chiếu `generic` loại Trình bày từ một loạt ảnh: một đoạn tên `groupName`, mỗi ảnh một trang.
    public static func fromImages(
        _ sources: [ImageSlideSource], title: String, groupName: String = UIText.t("Ảnh"),
        canvasSize: PixelSize = .fullHD,
        now: Date = Date()
    ) -> Presentation {
        let slides = sources.map { Slide.image($0, canvasSize: canvasSize) }
        let group = SlideGroup(label: GroupLabel(kind: .custom, custom: groupName), slides: slides)
        // Nhập PowerPoint, loạt ảnh (TN.1) mặc định là Trình bày ở kệ Nội dung (T1.26).
        return Presentation(
            kind: .generic, title: title, createdAt: now, modifiedAt: now, groups: [group], category: .talk)
    }

    /// Chèn mỗi ảnh thành một trang mới ngay sau `slideID`, theo thứ tự. `slideID` là `nil` hoặc không có thì thêm
    /// vào cuối đoạn cuối; bộ chưa có đoạn nào thì tạo một đoạn. Một lần gọi là một bước hoàn tác. Trả mã các trang.
    @discardableResult public mutating func insertImageSlides(
        _ sources: [ImageSlideSource], after slideID: UUID?, canvasSize: PixelSize
    ) -> [UUID] {
        if let slideID, let location = location(ofSlide: slideID) {
            return insertImageSlides(
                sources, at: SlideLocation(group: location.group, slide: location.slide + 1), canvasSize: canvasSize)
        }
        let group = groups.indices.last ?? -1
        let index = group >= 0 ? groups[group].slides.count : 0
        return insertImageSlides(sources, at: SlideLocation(group: group, slide: index), canvasSize: canvasSize)
    }

    /// Chèn mỗi ảnh thành một trang mới tại vị trí `location` (chỉ số trang bị kẹp vào khoảng hợp lệ). Đoạn không có
    /// thì thêm vào đoạn cuối; bộ chưa có đoạn nào thì tạo một đoạn (đưa vào thứ tự hát mặc định nếu có).
    @discardableResult public mutating func insertImageSlides(
        _ sources: [ImageSlideSource], at location: SlideLocation, canvasSize: PixelSize
    ) -> [UUID] {
        guard !sources.isEmpty else { return [] }
        let slides = sources.map { Slide.image($0, canvasSize: canvasSize) }
        guard !groups.isEmpty else {
            let group = SlideGroup(label: GroupLabel(kind: kind == .song ? .verse : .custom), slides: slides)
            groups.append(group)
            if let index = defaultArrangementIndex {
                arrangements[index].groupIDs.append(group.id)
            }
            return slides.map(\.id)
        }
        let group = groups.indices.contains(location.group) ? location.group : groups.count - 1
        let index = min(max(0, location.slide), groups[group].slides.count)
        groups[group].slides.insert(contentsOf: slides, at: index)
        return slides.map(\.id)
    }
}
