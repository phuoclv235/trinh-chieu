import Foundation

/// Vòng trước giờ nhóm (TD.6): dựng một bộ trình chiếu thường từ danh sách ảnh, video. Mỗi media một trang làm nền,
/// mỗi trang tự sang trang (TD.4), trang cuối về trang đầu; tuỳ chọn một khối chữ đếm ngược tới giờ bắt đầu
/// (`{{countdown}}`, TD.5). Thuần, không I/O: thời lượng video do người gọi đọc sẵn.
public enum PreServiceLoop {
    /// Góc đặt đồng hồ đếm ngược.
    public enum Corner: String, Sendable, Hashable, Codable, CaseIterable {
        case topLeading
        case topTrailing
        case bottomLeading
        case bottomTrailing
    }

    public struct Options: Sendable, Hashable {
        /// Giây mỗi ảnh, kẹp ``imageSecondsRange``.
        public var secondsPerImage: Double
        /// Có khối chữ đếm ngược tới giờ bắt đầu.
        public var countdown: Bool
        public var countdownCorner: Corner

        public init(secondsPerImage: Double = 8, countdown: Bool = true, countdownCorner: Corner = .bottomTrailing) {
            self.secondsPerImage = secondsPerImage
            self.countdown = countdown
            self.countdownCorner = countdownCorner
        }
    }

    /// Một media của vòng. `duration` là giây của video (`nil` là chưa đọc được). `seconds` là số giây riêng của
    /// ảnh này (kẹp ``imageSecondsRange``); `nil` lấy ``Options/secondsPerImage`` (mặc định 8 giây). Video bỏ qua
    /// `seconds`: luôn sang trang khi phát hết (T1.19).
    public struct Entry: Sendable, Hashable {
        public var mediaID: MediaID
        public var kind: MediaKind
        public var duration: Double?
        public var seconds: Double?

        public init(mediaID: MediaID, kind: MediaKind, duration: Double? = nil, seconds: Double? = nil) {
            self.mediaID = mediaID
            self.kind = kind
            self.duration = duration
            self.seconds = seconds
        }
    }

    /// Cảnh báo khi dựng, để giao diện báo người dùng.
    public enum BuildWarning: Sendable, Hashable {
        /// Không có media nào dùng được: vòng không có trang.
        case empty
        /// Video không đọc được thời lượng: trần chờ là ``videoSecondsRange`` tối đa (video vẫn sang khi phát hết).
        case unknownDuration(MediaID)
        /// Tệp âm thanh không làm nền trang được: bỏ.
        case skippedAudio(MediaID)
        /// Quá ``maxSlides`` media: phần thừa bị bỏ.
        case truncated(Int)
    }

    /// Khoảng nhận của số giây mỗi ảnh.
    public static let imageSecondsRange: ClosedRange<Double> = 3...120
    /// Khoảng nhận của trần chờ một video trong vòng.
    public static let videoSecondsRange: ClosedRange<Double> = 3...600
    /// Trần chờ video dài hơn thời lượng chừng này giây: tín hiệu hết video tới trước, máy chậm không bị cắt đuôi.
    public static let videoCeilingMargin: Double = 2
    /// Tối đa số trang của một vòng.
    public static let maxSlides = 200

    /// Dựng vòng. Mã trang tạo mới mỗi lần; `id` là mã bộ trình chiếu.
    public static func build(
        title: String, entries: [Entry], options: Options = Options(), canvas: PixelSize, id: UUID = UUID(),
        at now: Date
    ) -> (presentation: Presentation, warnings: [BuildWarning]) {
        var warnings: [BuildWarning] = []
        var usable: [Entry] = []
        for entry in entries {
            if entry.kind == .audio {
                warnings.append(.skippedAudio(entry.mediaID))
            } else {
                usable.append(entry)
            }
        }
        if usable.count > maxSlides {
            warnings.append(.truncated(usable.count - maxSlides))
            usable = Array(usable.prefix(maxSlides))
        }
        let imageSeconds = clamp(options.secondsPerImage, imageSecondsRange, fallback: 8)
        var slides: [Slide] = []
        for (index, entry) in usable.enumerated() {
            // Số giây riêng không hữu hạn (giao diện lỗi): lấy số giây chung.
            var seconds = entry.seconds.map { clamp($0, imageSecondsRange, fallback: imageSeconds) } ?? imageSeconds
            let isVideo = entry.kind == .video
            if isVideo {
                // Video sang trang khi phát hết (T1.19); số giây chỉ là trần chờ khi không có tín hiệu.
                if let duration = entry.duration, duration.isFinite, duration > 0 {
                    let ceiling = duration + videoCeilingMargin
                    seconds = clamp(ceiling, videoSecondsRange, fallback: videoSecondsRange.upperBound)
                } else {
                    seconds = videoSecondsRange.upperBound
                    warnings.append(.unknownDuration(entry.mediaID))
                }
            }
            let isLast = index == usable.count - 1
            let then: AdvanceTarget = isLast ? .firstSlideOfItem : .next
            let advance = SlideAction.autoAdvance(after: seconds, then: then, onMediaEnd: isVideo)
            var elements: [Element] = []
            if options.countdown {
                elements.append(.text(countdownElement(corner: options.countdownCorner, canvas: canvas)))
            }
            // Video trong vòng không lặp: hết video thì vòng sang trang kế.
            let background = SlideBackground.media(entry.mediaID, loop: entry.kind != .video, muted: true)
            slides.append(Slide(background: background, elements: elements, actions: [advance]))
        }
        if slides.isEmpty {
            warnings.append(.empty)
        }
        let groups = slides.isEmpty ? [] : [SlideGroup(label: GroupLabel(kind: .custom, custom: title), slides: slides)]
        let presentation = Presentation(
            id: id, kind: .generic, title: title, createdAt: now, modifiedAt: now, tags: [tag], groups: groups)
        return (presentation, warnings)
    }

    /// Nhãn đánh dấu bộ trình chiếu là vòng, để giao diện nhận ra.
    public static let tag = "vong-truoc-gio-nhom"

    /// Bộ trình chiếu chạy thành vòng: có trang bật, mọi trang bật đều tự sang trang, trang bật cuối về trang đầu.
    public static func isLoop(_ presentation: Presentation) -> Bool {
        let enabled = presentation.groups.flatMap(\.slides).filter(\.enabled)
        guard let last = enabled.last else {
            return false
        }
        guard enabled.allSatisfy({ $0.autoAdvance != nil }) else {
            return false
        }
        return last.autoAdvance?.then == .firstSlideOfItem
    }

    /// Khối chữ đếm ngược ở góc: rộng 24%, cao 10% khung vẽ, cách mép 3% cạnh ngắn.
    static func countdownElement(corner: Corner, canvas: PixelSize) -> TextElement {
        let width = max(canvas.width, 1)
        let height = max(canvas.height, 1)
        let margin = min(width, height) * 0.03
        let boxWidth = width * 0.24
        let boxHeight = height * 0.1
        let leading = corner == .topLeading || corner == .bottomLeading
        let top = corner == .topLeading || corner == .topTrailing
        let frame = PixelRect(
            x: leading ? margin : width - margin - boxWidth, y: top ? margin : height - margin - boxHeight,
            width: boxWidth, height: boxHeight)
        let style = TextStyleOverride(fontSize: boxHeight * 0.6, alignment: leading ? .left : .right)
        return TextElement(frame: frame, text: "{{countdown}}", style: style)
    }

    private static func clamp(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else {
            return fallback
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
