import CoreModel
import Foundation

/// Khung trên trang, tỉ lệ 0 đến 1 so với khổ trang (gốc ở góc trên trái).
public struct PPTXRect: Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Vai của một ô chữ theo ô giữ chỗ của PowerPoint.
public enum PPTXTextRole: String, Sendable, Hashable {
    /// Ô `title` hoặc `ctrTitle`.
    case title
    /// Ô `subTitle`.
    case subtitle
    /// Ô `body`, `obj` hoặc ô giữ chỗ không ghi loại.
    case body
    /// Hộp chữ tự vẽ, không phải ô giữ chỗ.
    case other
}

/// Một ô chữ trên trang.
public struct PPTXTextBox: Sendable, Hashable {
    public var role: PPTXTextRole
    /// `nil` khi khung kế thừa từ bố cục hoặc nằm trong nhóm hình.
    public var frame: PPTXRect?
    /// Các đoạn chữ khác rỗng; ngắt dòng mềm (`a:br`) thành `\n`.
    public var paragraphs: [String]

    public init(role: PPTXTextRole, frame: PPTXRect? = nil, paragraphs: [String]) {
        self.role = role
        self.frame = frame
        self.paragraphs = paragraphs
    }

    /// Chữ cả ô, mỗi đoạn một dòng.
    public var text: String { paragraphs.joined(separator: "\n") }
}

/// Một ảnh trên trang.
public struct PPTXPicture: Sendable, Hashable {
    public var frame: PPTXRect?
    /// Đường dẫn ảnh trong gói, ví dụ `ppt/media/image1.png`.
    public var mediaPath: String

    public init(frame: PPTXRect? = nil, mediaPath: String) {
        self.frame = frame
        self.mediaPath = mediaPath
    }
}

/// Một trang của tệp PPTX, theo thứ tự trình chiếu.
public struct PPTXSlide: Sendable, Hashable {
    /// Số thứ tự, đếm từ 1, kể cả trang ẩn.
    public var number: Int
    /// Đường dẫn tệp trang trong gói.
    public var path: String
    /// Trang bị ẩn khi trình chiếu (`show="0"`).
    public var isHidden: Bool
    /// Ô chữ theo thứ tự trong tệp; đã bỏ ô ngày, chân trang, số trang.
    public var textBoxes: [PPTXTextBox]
    public var pictures: [PPTXPicture]
    /// Ghi chú diễn giả.
    public var notes: String
    public var hasVideo: Bool
    public var hasAudio: Bool
    public var hasChart: Bool
    public var hasTable: Bool
    public var hasSmartArt: Bool

    public init(
        number: Int, path: String, isHidden: Bool = false, textBoxes: [PPTXTextBox] = [],
        pictures: [PPTXPicture] = [], notes: String = "", hasVideo: Bool = false, hasAudio: Bool = false,
        hasChart: Bool = false, hasTable: Bool = false, hasSmartArt: Bool = false
    ) {
        self.number = number
        self.path = path
        self.isHidden = isHidden
        self.textBoxes = textBoxes
        self.pictures = pictures
        self.notes = notes
        self.hasVideo = hasVideo
        self.hasAudio = hasAudio
        self.hasChart = hasChart
        self.hasTable = hasTable
        self.hasSmartArt = hasSmartArt
    }

    /// Tiêu đề trang: chữ của ô tiêu đề đầu tiên khác rỗng, gộp trên một dòng.
    public var title: String? {
        for box in textBoxes where box.role == .title {
            let line = box.paragraphs.joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    /// Ô chữ không phải tiêu đề, xếp trên xuống rồi trái sang phải (ô không có khung giữ thứ tự trong tệp, đứng sau).
    public var contentBoxes: [PPTXTextBox] {
        let boxes = textBoxes.enumerated().filter { $0.element.role != .title && !$0.element.paragraphs.isEmpty }
        return boxes.sorted { a, b in
            switch (a.element.frame, b.element.frame) {
            case (let fa?, let fb?):
                // Hai ô gần cùng hàng (lệch dưới 2% khổ trang) thì so trái phải.
                if abs(fa.y - fb.y) > 0.02 { return fa.y < fb.y }
                if fa.x != fb.x { return fa.x < fb.x }
                return a.offset < b.offset
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            case (nil, nil):
                return a.offset < b.offset
            }
        }.map(\.element)
    }

    /// Trang có phần mà Hệ thống không chuyển được (video, âm thanh, biểu đồ, bảng, SmartArt).
    public var unsupportedParts: [String] {
        var parts: [String] = []
        if hasVideo { parts.append("video") }
        if hasAudio { parts.append(UIText.t("âm thanh")) }
        if hasChart { parts.append(UIText.t("biểu đồ")) }
        if hasTable { parts.append(UIText.t("bảng")) }
        if hasSmartArt { parts.append("SmartArt") }
        return parts
    }
}

/// Nội dung đọc được từ một tệp PPTX (TN.1). Không giữ tệp mở; ảnh đọc lại khi cần bằng
/// ``PPTXReader/mediaData(at:in:)``.
public struct PPTXDeck: Sendable {
    public var filename: String
    /// Khổ trang theo EMU (914400 EMU một inch). Mặc định 16:9 khi tệp không ghi.
    public var slideWidth: Int64
    public var slideHeight: Int64
    public var slides: [PPTXSlide]

    public init(filename: String, slideWidth: Int64 = 12_192_000, slideHeight: Int64 = 6_858_000, slides: [PPTXSlide]) {
        self.filename = filename
        self.slideWidth = slideWidth
        self.slideHeight = slideHeight
        self.slides = slides
    }

    /// Các trang không ẩn, theo thứ tự trình chiếu.
    public var visibleSlides: [PPTXSlide] { slides.filter { !$0.isHidden } }
}
